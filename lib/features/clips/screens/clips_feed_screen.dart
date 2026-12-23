import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../../../core/routing/deep_link_config.dart';
import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/bko_bounceable.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../../../core/widgets/bko_toast.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_modal.dart';
import '../../shell/shell_providers.dart';
import '../models/clip_model.dart';
import '../providers/clips_providers.dart';
import '../widgets/clip_comments_sheet.dart';
import '../../../core/widgets/skeleton_loaders.dart';

/// Écran plein écran vertical des Clips (format Reels / Shorts).
/// - Pause automatiquement l'audio podcast en cours à l'ouverture.
/// - Double-buffer YouTube (2 lecteurs alternés en IndexedStack) : le slot actif
///   joue le clip N pendant que le slot standby pré-charge N+1 (lecture muette cachée).
/// - Masque le flash natif `||` de YouTube grâce à un fondu différé de la miniature
///   (650 ms après `PlayerState.playing`, réapparition instantanée dès le swipe).
/// - Pré-initialise le `VideoPlayerController` MP4 du clip N+1 et précharge les
///   6 prochaines miniatures + cache local JSON dans SharedPreferences.
/// - Marque un clip comme vu après 3 secondes d'affichage (API + SharedPreferences).
class ClipsFeedScreen extends ConsumerStatefulWidget {
  final String? initialClipId;
  final String? podcastId;
  final bool isShellTab;
  final Duration viewMarkDelay;

  const ClipsFeedScreen({
    super.key,
    this.initialClipId,
    this.podcastId,
    this.isShellTab = false,
    this.viewMarkDelay = const Duration(seconds: 3),
  });

  @override
  ConsumerState<ClipsFeedScreen> createState() => _ClipsFeedScreenState();
}

class _YtPlayerSlot {
  YoutubePlayerController? controller;
  StreamSubscription<YoutubePlayerValue>? sub;
  String? videoId;
  bool isPlaying = false;
  bool hasError = false;
  int autoPlayAttempts = 0;
  DateTime? lastAutoPlayAttemptAt;

  void resetPlaybackFlags() {
    isPlaying = false;
    hasError = false;
    autoPlayAttempts = 0;
    lastAutoPlayAttemptAt = null;
  }

  void dispose() {
    sub?.cancel();
    sub = null;
    try {
      controller?.close();
    } catch (_) {}
    controller = null;
    videoId = null;
    resetPlaybackFlags();
  }
}

class _ClipsFeedScreenState extends ConsumerState<ClipsFeedScreen>
    with WidgetsBindingObserver {
  static const int _clipsTabIndex = 2;
  static const int _maxAutoPlayAttempts = 3;
  static const int _precacheThumbnailAheadCount = 6;
  static const int _preloadMoreThreshold = 8;
  static const Duration _autoPlayCooldown = Duration(milliseconds: 450);
  static const Duration _ytRevealDelay = Duration(milliseconds: 80);

  PageController? _pageController;
  int _currentIndex = 0;
  bool _isScreenPaused = false;
  bool _isPausedByUser = false;
  bool _isLongPressPaused = false;
  bool _isScrolling = false;
  bool _isMuted = false;
  bool _showOnboardingTutorial = false;
  bool _hasCheckedOnboarding = false;
  final Set<String> _followedPodcastIds = <String>{};
  final Set<String> _followingBusyIds = <String>{};
  final Set<String> _precachedThumbUrls = <String>{};
  Timer? _viewTimer;
  Timer? _ytRevealTimer;
  ProviderSubscription<int>? _tabSubscription;

  // Double-buffer YouTube : slot actif joue N, slot standby pré-charge N+1 (lecture muette cachée).
  final List<_YtPlayerSlot> _ytSlots = <_YtPlayerSlot>[
    _YtPlayerSlot(),
    _YtPlayerSlot(),
  ];
  int _activeYtSlotIndex = 0;
  bool _ytOverlayRevealed = false;
  String? _revealedYtVideoId;

  // Pré-initialisation MP4 (UPLOADED_VIDEO) pour le clip actif et N+1.
  final Map<String, VideoPlayerController> _mp4Controllers =
      <String, VideoPlayerController>{};
  final Set<String> _mp4ReadyIds = <String>{};
  final Set<String> _mp4FailedIds = <String>{};

  _YtPlayerSlot get _activeYtSlot => _ytSlots[_activeYtSlotIndex];
  _YtPlayerSlot get _standbyYtSlot => _ytSlots[1 - _activeYtSlotIndex];
  bool get _hasAnyYtController =>
      _ytSlots[0].controller != null || _ytSlots[1].controller != null;
  bool get _ytIsPlaying => _activeYtSlot.isPlaying;
  bool get _ytFailed => _activeYtSlot.hasError;

  bool get _isTabActive =>
      !widget.isShellTab ||
      ref.read(activeShellTabIndexProvider) == _clipsTabIndex;

  bool _isYoutubeClip(ClipModel clip) =>
      clip.isYoutubeShort ||
      (clip.resolvedYoutubeVideoId != null &&
          clip.resolvedYoutubeVideoId!.isNotEmpty);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isShellTab) {
      _tabSubscription = ref.listenManual<int>(
        activeShellTabIndexProvider,
        (prev, next) {
          if (!mounted) return;
          if (next == _clipsTabIndex && prev != _clipsTabIndex) {
            _onTabEntered();
          } else if (prev == _clipsTabIndex && next != _clipsTabIndex) {
            _onTabExited();
          }
        },
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_isTabActive) {
        _pauseActivePodcastAudio();
        _loadFollowedPodcasts();
        _loadInitialClips();
      }
    });
  }

  @override
  void didUpdateWidget(covariant ClipsFeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialClipId != widget.initialClipId &&
        widget.initialClipId != null &&
        widget.initialClipId!.trim().isNotEmpty &&
        _isTabActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pauseActivePodcastAudio();
        _loadInitialClips();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _pauseSharedYoutube();
    } else if (state == AppLifecycleState.resumed &&
        _isTabActive &&
        !_isScreenPaused &&
        !_isPausedByUser &&
        !_isLongPressPaused) {
      _resumeSharedYoutubeIfNeeded();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _viewTimer?.cancel();
    _ytRevealTimer?.cancel();
    _tabSubscription?.close();
    _disposeSharedYoutube();
    _disposeAllMp4Controllers();
    _pageController?.dispose();
    super.dispose();
  }

  void _onTabEntered() {
    setState(() {
      _isScreenPaused = false;
      _isPausedByUser = false;
      _isLongPressPaused = false;
      _isScrolling = false;
    });
    _pauseActivePodcastAudio();
    _loadFollowedPodcasts();
    _loadInitialClips();
  }

  void _onTabExited() {
    _viewTimer?.cancel();
    _ytRevealTimer?.cancel();
    _disposeSharedYoutube();
    _disposeAllMp4Controllers();
    setState(() {
      _isScreenPaused = true;
      _isPausedByUser = false;
      _isLongPressPaused = false;
      _isScrolling = false;
      _ytOverlayRevealed = false;
      _revealedYtVideoId = null;
    });
    ref.invalidate(homeClipsPageProvider);
  }

  Future<void> _loadFollowedPodcasts() async {
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null || auth.token!.isEmpty) {
      return;
    }
    final ids = await ref
        .read(clipsServiceProvider)
        .fetchFollowedPodcastIds(token: auth.token!);
    if (!mounted) return;
    setState(() {
      _followedPodcastIds
        ..clear()
        ..addAll(ids);
    });
  }

  Future<void> _maybeShowOnboardingTutorial() async {
    if (_hasCheckedOnboarding) return;
    _hasCheckedOnboarding = true;
    final seen = await ref.read(clipsServiceProvider).hasSeenClipsOnboarding();
    if (!mounted || seen) return;
    if (ref.read(clipsFeedProvider).items.isEmpty) return;
    setState(() => _showOnboardingTutorial = true);
  }

  void _dismissOnboardingTutorial() {
    if (!_showOnboardingTutorial) return;
    BkoHaptics.light();
    setState(() => _showOnboardingTutorial = false);
    unawaited(ref.read(clipsServiceProvider).markClipsOnboardingSeen());
  }

  Future<void> _pauseActivePodcastAudio() async {
    try {
      await ref.read(activeEpisodeProvider.notifier).pause();
    } catch (_) {}
  }

  void _scheduleMarkViewed(String clipId) {
    _viewTimer?.cancel();
    if (clipId.isEmpty || _isScreenPaused || !_isTabActive) return;
    _viewTimer = Timer(widget.viewMarkDelay, () {
      if (!mounted || _isScreenPaused || !_isTabActive) return;
      unawaited(ref.read(clipsFeedProvider.notifier).markViewed(clipId));
    });
  }

  void _precacheUpcomingThumbnails(List<ClipModel> items, int index) {
    if (!mounted || items.isEmpty) return;
    final maxIdx =
        math.min(items.length - 1, index + _precacheThumbnailAheadCount);
    for (var i = index; i <= maxIdx; i++) {
      if (i < 0) continue;
      final thumbUrl = items[i].effectiveThumbnailUrl;
      if (thumbUrl == null ||
          thumbUrl.isEmpty ||
          !_precachedThumbUrls.add(thumbUrl)) {
        continue;
      }
      unawaited(
        precacheImage(
          CachedNetworkImageProvider(thumbUrl),
          context,
          onError: (_, __) {
            _precachedThumbUrls.remove(thumbUrl);
          },
        ),
      );
    }
  }

  YoutubePlayerParams _buildYoutubeParams({required bool mute}) {
    return YoutubePlayerParams(
      origin: 'https://www.youtube-nocookie.com',
      showControls: false,
      showVideoAnnotations: false,
      enableCaption: false,
      showFullscreenButton: false,
      loop: true,
      mute: mute,
      strictRelatedVideos: true,
      playsInline: true,
      pointerEvents: PointerEvents.none,
    );
  }

  YoutubePlayerController? _createYtController({
    required String videoId,
    required bool autoPlay,
    required bool mute,
  }) {
    try {
      return YoutubePlayerController.fromVideoId(
        videoId: videoId,
        autoPlay: autoPlay,
        params: _buildYoutubeParams(mute: mute),
      );
    } catch (_) {
      return null;
    }
  }

  void _hideYoutubeOverlayImmediately() {
    _ytRevealTimer?.cancel();
    _ytRevealTimer = null;
    if (_ytOverlayRevealed) {
      setState(() => _ytOverlayRevealed = false);
    }
  }

  void _scheduleYoutubeOverlayReveal(String videoId) {
    if (_ytOverlayRevealed && _revealedYtVideoId == videoId) return;
    if (_ytRevealTimer?.isActive == true && _revealedYtVideoId == videoId) {
      return;
    }
    _ytRevealTimer?.cancel();
    _revealedYtVideoId = videoId;
    _ytRevealTimer = Timer(_ytRevealDelay, () {
      if (!mounted) return;
      if (_isScrolling ||
          !_isTabActive ||
          _isScreenPaused ||
          !_activeYtSlot.isPlaying ||
          _activeYtSlot.videoId != videoId) {
        return;
      }
      setState(() => _ytOverlayRevealed = true);
    });
  }

  void _syncMediaForIndex(List<ClipModel> items, int index) {
    if (!_isTabActive || _isScreenPaused) return;
    if (index < 0 || index >= items.length) return;
    _ensureSharedYoutubeForClip(items, index);
    _syncMp4Preload(items, index);
    _precacheUpcomingThumbnails(items, index);
  }

  void _ensureSharedYoutubeForClip(List<ClipModel> items, int index) {
    if (!_isTabActive || _isScreenPaused) return;
    if (index < 0 || index >= items.length) return;

    final clip = items[index];
    if (!_isYoutubeClip(clip)) {
      _pauseSharedYoutube();
      _hideYoutubeOverlayImmediately();
      _preloadNextYoutubeClip(items, index);
      return;
    }

    final ytId = clip.resolvedYoutubeVideoId;
    if (ytId == null || ytId.isEmpty) {
      _hideYoutubeOverlayImmediately();
      _activeYtSlot.isPlaying = false;
      _activeYtSlot.hasError = true;
      setState(() {});
      return;
    }

    final activeSlot = _activeYtSlot;
    final standbySlot = _standbyYtSlot;

    // Cas 1 : le slot standby a déjà pré-chargé ce clip N+1 -> bascule instantanée !
    if (standbySlot.controller != null && standbySlot.videoId == ytId) {
      _pauseSlot(activeSlot);
      activeSlot.isPlaying = false;
      _activeYtSlotIndex = 1 - _activeYtSlotIndex;
      final newActive = _activeYtSlot;
      newActive.hasError = false;
      newActive.autoPlayAttempts = 0;
      newActive.lastAutoPlayAttemptAt = null;
      _ytRevealTimer?.cancel();
      _ytOverlayRevealed = false;
      _revealedYtVideoId = ytId;

      _applyYoutubeMuteState();
      if (!_isPausedByUser && !_isLongPressPaused) {
        try {
          // Le lecteur a déjà joué muet : retour au début, avec le son.
          unawaited(
            newActive.controller?.seekTo(seconds: 0, allowSeekAhead: true),
          );
          unawaited(newActive.controller?.playVideo());
        } catch (_) {}
      }
      setState(() {});
      if (newActive.isPlaying && !_isScrolling) {
        _scheduleYoutubeOverlayReveal(ytId);
      }
      _preloadNextYoutubeClip(items, index);
      return;
    }

    // Cas 2 : premier chargement sur le slot actif
    if (activeSlot.controller == null) {
      final controller = _createYtController(
        videoId: ytId,
        autoPlay: !_isPausedByUser && !_isLongPressPaused,
        mute: _isMuted,
      );
      if (controller == null) {
        activeSlot.hasError = true;
        setState(() {});
        return;
      }
      final slotIdx = _activeYtSlotIndex;
      activeSlot.controller = controller;
      activeSlot.videoId = ytId;
      activeSlot.resetPlaybackFlags();
      _ytRevealTimer?.cancel();
      _ytOverlayRevealed = false;
      _revealedYtVideoId = ytId;
      activeSlot.sub = controller.listen(
        (value) => _onSlotYoutubeValue(slotIdx, value),
      );
      setState(() {});
      _preloadNextYoutubeClip(items, index);
      return;
    }

    // Cas 3 : changement de vidéo sur le slot actif (saut non préchargé)
    if (activeSlot.videoId != ytId) {
      activeSlot.videoId = ytId;
      activeSlot.resetPlaybackFlags();
      _ytRevealTimer?.cancel();
      _ytOverlayRevealed = false;
      _revealedYtVideoId = ytId;
      setState(() {});
      try {
        unawaited(activeSlot.controller!.loadVideoById(videoId: ytId));
      } catch (_) {}
      _applyYoutubeMuteState();
      _preloadNextYoutubeClip(items, index);
    } else if (!_isPausedByUser &&
        !_isLongPressPaused &&
        !activeSlot.isPlaying &&
        !activeSlot.hasError) {
      _triggerAutoPlayWithGuard();
      _preloadNextYoutubeClip(items, index);
    } else {
      _preloadNextYoutubeClip(items, index);
    }
  }

  /// Pré-charge le prochain clip YouTube (N+1) dans le slot standby via `cueVideoById`.
  void _preloadNextYoutubeClip(List<ClipModel> items, int currentIndex) {
    if (!_isTabActive || _isScreenPaused) return;
    String? nextYtId;
    final activeYtId = _activeYtSlot.videoId;
    final limit = math.min(items.length - 1, currentIndex + 2);
    for (var i = currentIndex + 1; i <= limit; i++) {
      final candidate = items[i];
      if (!_isYoutubeClip(candidate)) continue;
      final id = candidate.resolvedYoutubeVideoId;
      if (id != null && id.isNotEmpty && id != activeYtId) {
        nextYtId = id;
        break;
      }
    }
    if (nextYtId == null) return;

    final standbyIdx = 1 - _activeYtSlotIndex;
    final standbySlot = _ytSlots[standbyIdx];
    if (standbySlot.videoId == nextYtId && standbySlot.controller != null) {
      return;
    }

    if (standbySlot.controller == null) {
      final controller = _createYtController(
        videoId: nextYtId,
        autoPlay: !_isScreenPaused,
        mute: true,
      );
      if (controller == null) return;
      standbySlot.controller = controller;
      standbySlot.videoId = nextYtId;
      standbySlot.resetPlaybackFlags();
      standbySlot.sub = controller.listen(
        (value) => _onSlotYoutubeValue(standbyIdx, value),
      );
      if (mounted) setState(() {});
      return;
    }

    standbySlot.videoId = nextYtId;
    standbySlot.resetPlaybackFlags();
    try {
      unawaited(standbySlot.controller!.mute());
      unawaited(standbySlot.controller!.loadVideoById(videoId: nextYtId));
    } catch (_) {}
  }

  void _onSlotYoutubeValue(int slotIndex, YoutubePlayerValue value) {
    if (!mounted) return;
    final slot = _ytSlots[slotIndex];
    final isActiveSlot = slotIndex == _activeYtSlotIndex;

    if (!isActiveSlot) {
      // Le slot standby joue muet et caché pour être prêt au défilement.
      if (value.playerState == PlayerState.playing) {
        slot.isPlaying = true;
        try {
          unawaited(slot.controller?.mute());
          if (_isScreenPaused || !_isTabActive) {
            unawaited(slot.controller?.pauseVideo());
          }
        } catch (_) {}
      } else if (value.playerState == PlayerState.paused ||
          value.playerState == PlayerState.ended) {
        slot.isPlaying = false;
      }
      return;
    }

    if (value.hasError) {
      if (!slot.hasError) {
        _ytRevealTimer?.cancel();
        setState(() {
          slot.hasError = true;
          slot.isPlaying = false;
          _ytOverlayRevealed = false;
        });
      }
      return;
    }

    if (value.playerState == PlayerState.playing) {
      slot.autoPlayAttempts = 0;
      _applyYoutubeMuteState();
      final wasPlaying = slot.isPlaying;
      slot.isPlaying = true;
      slot.hasError = false;
      if (!wasPlaying) {
        setState(() {});
      }
      if (!_isScrolling && slot.videoId != null) {
        _scheduleYoutubeOverlayReveal(slot.videoId!);
      }
      return;
    }

    // Cause du « || » parasite : l'iframe YouTube dessine sa propre icône
    // pause/play dès que l'état n'est plus `playing` (mise en mémoire tampon,
    // pause automatique, boucle, cue...). Hors pause volontaire, on recouvre
    // aussitôt la vidéo par la miniature (+ petit loader) jusqu'à la reprise.
    final voluntaryPause = _isPausedByUser || _isLongPressPaused;
    if (!voluntaryPause &&
        (value.playerState == PlayerState.buffering ||
            value.playerState == PlayerState.paused ||
            value.playerState == PlayerState.ended ||
            value.playerState == PlayerState.cued ||
            value.playerState == PlayerState.unStarted)) {
      _ytRevealTimer?.cancel();
      _ytRevealTimer = null;
      if (slot.isPlaying || _ytOverlayRevealed) {
        setState(() {
          slot.isPlaying = false;
          _ytOverlayRevealed = false;
        });
      }
    }

    if (value.playerState == PlayerState.ended) {
      if (_isTabActive &&
          !_isScreenPaused &&
          !_isPausedByUser &&
          !_isLongPressPaused) {
        try {
          unawaited(slot.controller?.seekTo(seconds: 0, allowSeekAhead: true));
          unawaited(slot.controller?.playVideo());
        } catch (_) {}
      }
      return;
    }

    if ((value.playerState == PlayerState.cued ||
            value.playerState == PlayerState.unStarted) &&
        _isTabActive &&
        !_isScreenPaused &&
        !_isPausedByUser &&
        !_isLongPressPaused &&
        !slot.hasError) {
      _triggerAutoPlayWithGuard();
    }
  }

  void _triggerAutoPlayWithGuard() {
    final slot = _activeYtSlot;
    final controller = slot.controller;
    if (controller == null) return;
    if (slot.autoPlayAttempts >= _maxAutoPlayAttempts) return;
    final now = DateTime.now();
    if (slot.lastAutoPlayAttemptAt != null &&
        now.difference(slot.lastAutoPlayAttemptAt!) < _autoPlayCooldown) {
      return;
    }
    slot.autoPlayAttempts++;
    slot.lastAutoPlayAttemptAt = now;
    _applyYoutubeMuteState();
    try {
      unawaited(controller.playVideo());
    } catch (_) {}
  }

  void _applyYoutubeMuteState() {
    final controller = _activeYtSlot.controller;
    if (controller == null) return;
    try {
      if (_isMuted) {
        unawaited(controller.mute());
      } else {
        unawaited(controller.unMute());
      }
    } catch (_) {}
  }

  void _pauseSlot(_YtPlayerSlot slot) {
    try {
      unawaited(slot.controller?.pauseVideo());
    } catch (_) {}
  }

  void _pauseSharedYoutube() {
    for (final slot in _ytSlots) {
      _pauseSlot(slot);
    }
  }

  void _resumeSharedYoutubeIfNeeded() {
    final items = ref.read(clipsFeedProvider).items;
    if (items.isEmpty || _currentIndex < 0 || _currentIndex >= items.length) {
      return;
    }
    final activeClip = items[_currentIndex];
    if (_isYoutubeClip(activeClip) && !_ytFailed) {
      _applyYoutubeMuteState();
      try {
        unawaited(_activeYtSlot.controller?.playVideo());
        final standby = _standbyYtSlot;
        if (standby.controller != null && standby.videoId != null) {
          unawaited(standby.controller?.mute());
          unawaited(standby.controller?.playVideo());
        }
      } catch (_) {}
    }
  }

  void _disposeSharedYoutube() {
    _ytRevealTimer?.cancel();
    _ytRevealTimer = null;
    for (final slot in _ytSlots) {
      slot.dispose();
    }
    _activeYtSlotIndex = 0;
    _ytOverlayRevealed = false;
    _revealedYtVideoId = null;
  }

  /// Pré-initialise les clips MP4 (`UPLOADED_VIDEO`) pour `index` et `index + 1`
  /// afin de démarrer instantanément sans latence au swipe.
  void _syncMp4Preload(List<ClipModel> items, int currentIndex) {
    if (!_isTabActive || _isScreenPaused || items.isEmpty) return;

    final keepIds = <String>{};
    final maxIdx = math.min(items.length - 1, currentIndex + 1);
    for (var i = currentIndex; i <= maxIdx; i++) {
      if (i < 0) continue;
      final clip = items[i];
      if (_isYoutubeClip(clip)) continue;
      keepIds.add(clip.id);
      _ensureMp4Preloaded(clip, autoPlay: i == currentIndex);
    }

    // Libère les contrôleurs hors fenêtre [N, N+1]
    final toRemove = _mp4Controllers.keys
        .where((id) => !keepIds.contains(id))
        .toList(growable: false);
    for (final id in toRemove) {
      final controller = _mp4Controllers.remove(id);
      _mp4ReadyIds.remove(id);
      _mp4FailedIds.remove(id);
      try {
        unawaited(controller?.dispose());
      } catch (_) {}
    }

    // Met en pause le MP4 préchargé N+1 et lance/met à jour le MP4 actif N
    for (final entry in _mp4Controllers.entries) {
      final id = entry.key;
      final controller = entry.value;
      if (!_mp4ReadyIds.contains(id)) continue;
      final isCurrent = currentIndex >= 0 &&
          currentIndex < items.length &&
          items[currentIndex].id == id;
      if (isCurrent && _isTabActive && !_isScreenPaused && !_isPausedByUser && !_isLongPressPaused) {
        unawaited(controller.setVolume(_isMuted ? 0.0 : 1.0));
        unawaited(controller.play());
      } else {
        unawaited(controller.pause());
      }
    }
  }

  void _ensureMp4Preloaded(ClipModel clip, {required bool autoPlay}) {
    if (_mp4Controllers.containsKey(clip.id) ||
        _mp4FailedIds.contains(clip.id)) {
      return;
    }
    final rawUrl = clip.videoUrl;
    final uri = rawUrl != null ? Uri.tryParse(rawUrl) : null;
    if (uri == null) {
      _mp4FailedIds.add(clip.id);
      return;
    }
    try {
      final controller = VideoPlayerController.networkUrl(uri);
      _mp4Controllers[clip.id] = controller;
      controller.initialize().then((_) async {
        if (!mounted || _mp4Controllers[clip.id] != controller) return;
        await controller.setLooping(true);
        await controller.setVolume(_isMuted ? 0.0 : 1.0);
        if (!mounted || _mp4Controllers[clip.id] != controller) return;
        _mp4ReadyIds.add(clip.id);
        final items = ref.read(clipsFeedProvider).items;
        final isStillCurrent = items.isNotEmpty &&
            _currentIndex >= 0 &&
            _currentIndex < items.length &&
            items[_currentIndex].id == clip.id;
        if (autoPlay &&
            isStillCurrent &&
            _isTabActive &&
            !_isScreenPaused &&
            !_isPausedByUser &&
            !_isLongPressPaused) {
          await controller.play();
        }
        if (mounted) setState(() {});
      }).catchError((_) {
        if (!mounted || _mp4Controllers[clip.id] != controller) return;
        _mp4FailedIds.add(clip.id);
        setState(() {});
      });
    } catch (_) {
      _mp4FailedIds.add(clip.id);
    }
  }

  void _disposeAllMp4Controllers() {
    for (final controller in _mp4Controllers.values) {
      try {
        unawaited(controller.dispose());
      } catch (_) {}
    }
    _mp4Controllers.clear();
    _mp4ReadyIds.clear();
    _mp4FailedIds.clear();
  }

  void _togglePlayPause() {
    if (!_isTabActive || _isScreenPaused || _isScrolling) return;
    BkoHaptics.light();
    final nextPaused = !_isPausedByUser;
    setState(() {
      _isPausedByUser = nextPaused;
      _isLongPressPaused = false;
    });

    final items = ref.read(clipsFeedProvider).items;
    if (items.isNotEmpty &&
        _currentIndex >= 0 &&
        _currentIndex < items.length &&
        _isYoutubeClip(items[_currentIndex])) {
      if (nextPaused) {
        _pauseSharedYoutube();
      } else {
        _resumeSharedYoutubeIfNeeded();
      }
    }
  }

  void _handleLongPressStart() {
    if (!_isTabActive || _isScreenPaused || _isScrolling) return;
    BkoHaptics.select();
    setState(() => _isLongPressPaused = true);
    _pauseSharedYoutube();
  }

  void _handleLongPressEnd() {
    if (!_isLongPressPaused) return;
    setState(() => _isLongPressPaused = false);
    if (!_isPausedByUser && !_isScreenPaused && _isTabActive) {
      _resumeSharedYoutubeIfNeeded();
    }
  }

  void _toggleMute() {
    BkoHaptics.light();
    setState(() => _isMuted = !_isMuted);
    _applyYoutubeMuteState();
  }

  Future<void> _loadInitialClips() async {
    _viewTimer?.cancel();
    final notifier = ref.read(clipsFeedProvider.notifier);

    // Ouverture instantanée : réutilise les clips déjà chargés sur l'accueil
    // ou, à défaut, la dernière liste mise en cache localement (SharedPreferences).
    String? seededClipId;
    if (widget.podcastId == null && ref.read(clipsFeedProvider).items.isEmpty) {
      int? seededIdx;
      final homePage = ref.read(homeClipsPageProvider).asData?.value;
      if (homePage != null && homePage.items.isNotEmpty) {
        seededIdx = notifier.seedFromHomePage(
          homePage,
          initialClipId: widget.initialClipId,
        );
      } else {
        final cacheIdx = await notifier.seedFromCache(
          initialClipId: widget.initialClipId,
        );
        if (!mounted) return;
        if (ref.read(clipsFeedProvider).items.isNotEmpty) {
          seededIdx = cacheIdx;
        }
      }

      final seededItems = ref.read(clipsFeedProvider).items;
      if (seededIdx != null && seededItems.isNotEmpty) {
        final clampedSeed = seededIdx.clamp(0, seededItems.length - 1);
        seededClipId = seededItems[clampedSeed].id;
        setState(() {
          _currentIndex = clampedSeed;
          _isPausedByUser = false;
          _isLongPressPaused = false;
          _pageController?.dispose();
          _pageController = PageController(initialPage: clampedSeed);
        });
        _syncMediaForIndex(seededItems, clampedSeed);
        _scheduleMarkViewed(seededItems[clampedSeed].id);
        unawaited(_maybeShowOnboardingTutorial());
      }
    }

    final startIdx = await notifier.loadInitial(
      initialClipId: widget.initialClipId,
      podcastId: widget.podcastId,
      excludeSeen: widget.podcastId == null,
    );
    if (!mounted) return;

    final items = ref.read(clipsFeedProvider).items;
    if (items.isEmpty) {
      _disposeSharedYoutube();
      _disposeAllMp4Controllers();
      setState(() {
        _currentIndex = 0;
        _pageController?.dispose();
        _pageController = null;
      });
      return;
    }

    final clampedIndex = startIdx.clamp(0, items.length - 1);
    final activeClip = items[clampedIndex];

    // Si on était déjà sur le même clip issu du préchargement accueil/cache,
    // on évite de recréer le PageController ou de relancer la vidéo.
    final sameActiveClip = seededClipId != null &&
        activeClip.id == seededClipId &&
        _pageController != null &&
        _currentIndex == clampedIndex;

    if (!sameActiveClip) {
      setState(() {
        _currentIndex = clampedIndex;
        _isPausedByUser = false;
        _isLongPressPaused = false;
        _pageController?.dispose();
        _pageController = PageController(initialPage: clampedIndex);
      });
      _syncMediaForIndex(items, clampedIndex);
    } else {
      _preloadNextYoutubeClip(items, clampedIndex);
      _syncMp4Preload(items, clampedIndex);
      _precacheUpcomingThumbnails(items, clampedIndex);
    }

    _scheduleMarkViewed(activeClip.id);
    _maybePreloadMore(clampedIndex, items.length);
    unawaited(_maybeShowOnboardingTutorial());
  }

  Future<void> _handleReplayClips() async {
    BkoHaptics.light();
    _viewTimer?.cancel();
    final notifier = ref.read(clipsFeedProvider.notifier);
    final startIdx = await notifier.resetSeenAndReload(
      podcastId: widget.podcastId,
    );
    if (!mounted) return;

    ref.invalidate(homeClipsPageProvider);

    final items = ref.read(clipsFeedProvider).items;
    final clampedIndex =
        items.isEmpty ? 0 : startIdx.clamp(0, items.length - 1);

    setState(() {
      _currentIndex = clampedIndex;
      _isPausedByUser = false;
      _isLongPressPaused = false;
      _pageController?.dispose();
      _pageController = PageController(initialPage: clampedIndex);
    });

    if (items.isNotEmpty) {
      _syncMediaForIndex(items, clampedIndex);
      _scheduleMarkViewed(items[clampedIndex].id);
      _maybePreloadMore(clampedIndex, items.length);
      unawaited(_maybeShowOnboardingTutorial());
    }
  }

  void _onPageChanged(int index) {
    final items = ref.read(clipsFeedProvider).items;
    if (index < 0 || index >= items.length) return;
    if (_showOnboardingTutorial) {
      _dismissOnboardingTutorial();
    }
    setState(() {
      _currentIndex = index;
      _isPausedByUser = false;
      _isLongPressPaused = false;
    });
    BkoHaptics.select();
    _syncMediaForIndex(items, index);
    _scheduleMarkViewed(items[index].id);
    _maybePreloadMore(index, items.length);
  }

  void _maybePreloadMore(int currentIndex, int totalLoaded) {
    if (totalLoaded - currentIndex <= _preloadMoreThreshold) {
      unawaited(
        ref.read(clipsFeedProvider.notifier).loadMore(
              podcastId: widget.podcastId,
            ),
      );
    }
  }

  Future<void> _handleLike(ClipModel clip) async {
    BkoHaptics.light();
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null || auth.token!.isEmpty) {
      setState(() => _isScreenPaused = true);
      _pauseSharedYoutube();
      await AuthRequiredModal.show(
        context,
        actionTitle: 'Connectez-vous pour aimer ce clip',
        onAuthenticated: () async {
          try {
            await ref.read(clipsFeedProvider.notifier).toggleLike(clip.id);
          } catch (_) {
            if (mounted) {
              BkoToast.showError(
                context,
                title: 'Action impossible',
                message: 'Impossible d’enregistrer votre J’aime pour le moment.',
              );
            }
          }
        },
      );
      if (mounted) {
        setState(() => _isScreenPaused = false);
        if (!_isPausedByUser) {
          _resumeSharedYoutubeIfNeeded();
        }
      }
      return;
    }

    try {
      await ref.read(clipsFeedProvider.notifier).toggleLike(clip.id);
    } catch (_) {
      if (mounted) {
        BkoToast.showError(
          context,
          title: 'Action impossible',
          message: 'Impossible d’enregistrer votre J’aime pour le moment.',
        );
      }
    }
  }

  Future<void> _handleDoubleTapLike(ClipModel clip) async {
    BkoHaptics.medium();
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null || auth.token!.isEmpty) {
      setState(() => _isScreenPaused = true);
      _pauseSharedYoutube();
      await AuthRequiredModal.show(
        context,
        actionTitle: 'Connectez-vous pour aimer ce clip',
        onAuthenticated: () async {
          try {
            await ref.read(clipsFeedProvider.notifier).likeOnly(clip.id);
          } catch (_) {
            if (mounted) {
              BkoToast.showError(
                context,
                title: 'Action impossible',
                message: 'Impossible d’enregistrer votre J’aime pour le moment.',
              );
            }
          }
        },
      );
      if (mounted) {
        setState(() => _isScreenPaused = false);
        if (!_isPausedByUser && !_isLongPressPaused) {
          _resumeSharedYoutubeIfNeeded();
        }
      }
      return;
    }

    if (clip.liked) return;
    try {
      await ref.read(clipsFeedProvider.notifier).likeOnly(clip.id);
    } catch (_) {
      if (mounted) {
        BkoToast.showError(
          context,
          title: 'Action impossible',
          message: 'Impossible d’enregistrer votre J’aime pour le moment.',
        );
      }
    }
  }

  Future<void> _handleToggleFollow(ClipPodcastRef podcast) async {
    if (podcast.id.isEmpty || _followingBusyIds.contains(podcast.id)) return;
    BkoHaptics.select();

    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null || auth.token!.isEmpty) {
      setState(() => _isScreenPaused = true);
      _pauseSharedYoutube();
      await AuthRequiredModal.show(
        context,
        actionTitle: 'suivre cette émission',
        onAuthenticated: () async {
          if (mounted) {
            await _handleToggleFollow(podcast);
          }
        },
      );
      if (mounted) {
        setState(() => _isScreenPaused = false);
        if (!_isPausedByUser && !_isLongPressPaused) {
          _resumeSharedYoutubeIfNeeded();
        }
      }
      return;
    }

    final currentlyFollowing = _followedPodcastIds.contains(podcast.id);
    _followingBusyIds.add(podcast.id);
    setState(() {
      if (currentlyFollowing) {
        _followedPodcastIds.remove(podcast.id);
      } else {
        _followedPodcastIds.add(podcast.id);
      }
    });

    try {
      final nowFollowing =
          await ref.read(clipsServiceProvider).toggleFollowPodcast(
                podcast.id,
                currentlyFollowing: currentlyFollowing,
                token: auth.token!,
              );
      if (!mounted) return;
      setState(() {
        if (nowFollowing) {
          _followedPodcastIds.add(podcast.id);
        } else {
          _followedPodcastIds.remove(podcast.id);
        }
      });
      if (nowFollowing) {
        BkoHaptics.success();
        BkoToast.showSuccess(
          context,
          title: 'Abonné à l’émission',
          message: podcast.name,
        );
      } else {
        BkoToast.showInfo(
          context,
          title: 'Désabonné',
          message: podcast.name,
          icon: IconsaxPlusLinear.archive_minus,
        );
      }
    } catch (_) {
      if (!mounted) return;
      // Rollback
      setState(() {
        if (currentlyFollowing) {
          _followedPodcastIds.add(podcast.id);
        } else {
          _followedPodcastIds.remove(podcast.id);
        }
      });
      BkoToast.showError(
        context,
        title: 'Action impossible',
        message: 'Impossible de mettre à jour votre abonnement.',
      );
    } finally {
      _followingBusyIds.remove(podcast.id);
    }
  }

  Future<void> _handleOpenComments(ClipModel clip) async {
    BkoHaptics.light();
    await ClipCommentsSheet.show(
      context,
      clip: clip,
      onCommentsCountChanged: (count) {
        ref.read(clipsFeedProvider.notifier).setCommentsCount(clip.id, count);
      },
    );
  }

  Future<void> _handleShare(ClipModel clip) async {
    BkoHaptics.light();
    final shareUrl = BkoDeepLinks.clipShareUrl(clip.id);
    final showPrefix =
        clip.podcastName.isNotEmpty ? '${clip.podcastName} — ' : '';
    try {
      await SharePlus.instance.share(
        ShareParams(text: '$showPrefix${clip.title}\n$shareUrl'),
      );
    } catch (_) {}
  }

  Future<void> _navigateToRoute(String route) async {
    setState(() => _isScreenPaused = true);
    _pauseSharedYoutube();
    for (final controller in _mp4Controllers.values) {
      if (controller.value.isInitialized) await controller.pause();
    }
    if (!mounted) return;
    await context.push(route);
    if (mounted) {
      await _pauseActivePodcastAudio();
      if (mounted) {
        setState(() => _isScreenPaused = false);
        if (!_isPausedByUser) {
          _resumeSharedYoutubeIfNeeded();
        }
      }
    }
  }

  Future<void> _handlePrimaryCta(ClipModel clip) async {
    BkoHaptics.light();
    final episode = clip.episode;
    final podcast = clip.podcast;

    if (episode != null && episode.slug.isNotEmpty) {
      final segments = [if (podcast != null && podcast.slug.isNotEmpty) ...['podcasts', podcast.slug], 'episodes', episode.slug];
      await _navigateToRoute(Uri(pathSegments: ['', ...segments], queryParameters: {
        'play': '1', if (clip.episodeStartSeconds != null) 't': '${clip.episodeStartSeconds}',
      }).toString());
      return;
    }

    if (podcast != null && podcast.slug.isNotEmpty) {
      await _navigateToRoute('/podcasts/${Uri.encodeComponent(podcast.slug)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final feedState = ref.watch(clipsFeedProvider);
    final isTabActive = !widget.isShellTab ||
        ref.watch(activeShellTabIndexProvider) == _clipsTabIndex;

    final ClipModel? activeClip =
        feedState.items.isNotEmpty &&
                _currentIndex >= 0 &&
                _currentIndex < feedState.items.length
            ? feedState.items[_currentIndex]
            : null;
    final showSharedYoutubeLayer = isTabActive &&
        _hasAnyYtController &&
        activeClip != null &&
        _isYoutubeClip(activeClip) &&
        !_ytFailed;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: BkoTheme.mediaBackground,
        // Onglet du shell : la vidéo s'arrête AU-DESSUS de la barre de
        // navigation (hauteur barre + zone système), avec un petit espace.
        body: Padding(
          padding: EdgeInsets.only(
            bottom: widget.isShellTab
                ? MediaQuery.paddingOf(context).bottom + 6
                : 0,
          ),
          child: Stack(
          fit: StackFit.expand,
          children: [
            // Double-buffer YouTube (slot actif + slot standby pré-chargé, lecture muette cachée)
            if (isTabActive && _hasAnyYtController)
              Positioned.fill(
                key: const ValueKey('shared_clips_youtube_player'),
                child: Offstage(
                  offstage: !showSharedYoutubeLayer,
                  child: IgnorePointer(
                    child: IndexedStack(
                      index: _activeYtSlotIndex,
                      children: [
                        for (var slotIdx = 0; slotIdx < 2; slotIdx++)
                          _ytSlots[slotIdx].controller != null
                              ? Center(
                                  child: AspectRatio(
                                    aspectRatio: 9 / 16,
                                    child: YoutubePlayer(
                                      key: ValueKey(
                                        'shared_clips_youtube_player_$slotIdx',
                                      ),
                                      controller:
                                          _ytSlots[slotIdx].controller!,
                                      aspectRatio: 9 / 16,
                                      backgroundColor:
                                          BkoTheme.mediaBackground,
                                      enableFullScreenOnVerticalDrag: false,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ),
              ),

            if (feedState.isLoading && feedState.items.isEmpty)
              const ExcludeSemantics(child: Padding(padding: EdgeInsets.all(16),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start,
                  children: [BkoSkeletonBox(width: 150, height: 18), SizedBox(height: 8), BkoSkeletonBox(height: 48)])))
            else if (feedState.requestFailed && feedState.items.isEmpty)
              Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(IconsaxPlusLinear.warning_2, color: BkoTheme.onMedia),
                const Text('Impossible de charger les clips.', style: TextStyle(color: BkoTheme.onMedia)),
                TextButton(onPressed: _loadInitialClips, child: const Text('Réessayer')),
              ]))
            else if (feedState.allSeen)
              _AllSeenClipsView(
                onReplay: _handleReplayClips,
              )
            else if (feedState.hasLoadedOnce && feedState.items.isEmpty)
              _EmptyClipsView(
                onClose: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/');
                  }
                },
              )
            else if (_pageController != null && feedState.items.isNotEmpty)
              NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification is ScrollStartNotification) {
                    if (!_isScrolling) {
                      _ytRevealTimer?.cancel();
                      setState(() {
                        _isScrolling = true;
                        _ytOverlayRevealed = false;
                      });
                    }
                  } else if (notification is ScrollEndNotification) {
                    if (_isScrolling) {
                      setState(() => _isScrolling = false);
                      if (_activeYtSlot.isPlaying &&
                          _activeYtSlot.videoId != null) {
                        _scheduleYoutubeOverlayReveal(_activeYtSlot.videoId!);
                      }
                    }
                  }
                  return false;
                },
                child: PageView.builder(
                  key: const Key('clips_vertical_pager'),
                  controller: _pageController,
                  scrollDirection: Axis.vertical,
                  itemCount: feedState.items.length,
                  onPageChanged: _onPageChanged,
                  itemBuilder: (context, index) {
                    final clip = feedState.items[index];
                    final isCurrent = index == _currentIndex;
                    final isActive =
                        isCurrent && !_isScreenPaused && isTabActive;
                    final isYt = _isYoutubeClip(clip);
                    final isVideoPaused = isCurrent &&
                        (_isPausedByUser || _isLongPressPaused);
                    final showCenterPlayIcon = isCurrent &&
                        _isPausedByUser &&
                        !_isScrolling &&
                        !_isLongPressPaused;
                    final isFollowingPodcast = clip.podcast != null &&
                        _followedPodcastIds.contains(clip.podcast!.id);
                    return _ClipSlideItem(
                      key: ValueKey('clip-${clip.id}'),
                      clip: clip,
                      isActive: isActive,
                      isYoutube: isYt,
                      isYoutubePlaying: isActive && isYt && _ytIsPlaying,
                      isYoutubeRevealed: isActive &&
                          isYt &&
                          _ytOverlayRevealed &&
                          !_isScrolling,
                      isYoutubeFailed: isActive && isYt && _ytFailed,
                      preloadedVideoController:
                          !isYt ? _mp4Controllers[clip.id] : null,
                      isPreloadedVideoReady:
                          !isYt && _mp4ReadyIds.contains(clip.id),
                      isPreloadedVideoFailed:
                          !isYt && _mp4FailedIds.contains(clip.id),
                      isVideoPaused: isVideoPaused,
                      showCenterPlayIcon: showCenterPlayIcon,
                      isMuted: _isMuted,
                      isFollowingPodcast: isFollowingPodcast,
                      bottomInset: widget.isShellTab ? 10 : 14,
                      onRetry: () {
                        if (isYt) {
                          _disposeSharedYoutube();
                        } else {
                          final failed = _mp4Controllers.remove(clip.id);
                          if (failed != null) unawaited(failed.dispose());
                          _mp4FailedIds.remove(clip.id);
                          _mp4ReadyIds.remove(clip.id);
                        }
                        _syncMediaForIndex(feedState.items, _currentIndex);
                        setState(() {});
                      },
                      onTogglePlayPause: _togglePlayPause,
                      onLongPressStart: _handleLongPressStart,
                      onLongPressEnd: _handleLongPressEnd,
                      onDoubleTapLike: () => _handleDoubleTapLike(clip),
                      onLike: () => _handleLike(clip),
                      onOpenComments: () => _handleOpenComments(clip),
                      onShare: () => _handleShare(clip),
                      onPrimaryCta: () => _handlePrimaryCta(clip),
                      onFollowPodcast: clip.podcast != null &&
                              clip.podcast!.id.isNotEmpty
                          ? () => _handleToggleFollow(clip.podcast!)
                          : null,
                      onTapPodcast: clip.podcast != null &&
                              clip.podcast!.slug.isNotEmpty
                          ? () => _navigateToRoute(
                                '/podcasts/${Uri.encodeComponent(clip.podcast!.slug)}',
                              )
                          : null,
                    );
                  },
                ),
              ),

            // Barre supérieure flottante (bouton retour + titre + bouton discret Son / Muet en haut à droite)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    widget.isShellTab ? 18 : 8,
                    widget.isShellTab ? 10 : 6,
                    16,
                    8,
                  ),
                  child: Row(
                    children: [
                      if (!widget.isShellTab) ...[
                        Container(
                          decoration: BoxDecoration(
                            color: BkoTheme.mediaScrim.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                          ),
                          child: const AppBackButton(
                            color: BkoTheme.onMedia,
                            fallbackLocation: '/',
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        'Clips',
                        style: BkoTheme.fontPoppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: BkoTheme.onMedia,
                        ),
                      ),
                      const Spacer(),
                      if (feedState.items.isNotEmpty)
                        Semantics(
                          button: true,
                          label: _isMuted
                              ? 'Activer le son'
                              : 'Couper le son',
                          child: BkoBounceable(
                            key: const Key('clips_mute_button'),
                            onTap: _toggleMute,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: BkoTheme.mediaScrim
                                    .withValues(alpha: 0.52),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: BkoTheme.onMedia
                                      .withValues(alpha: 0.18),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isMuted
                                        ? IconsaxPlusLinear.volume_slash
                                        : IconsaxPlusLinear.volume_high,
                                    size: 16,
                                    color: _isMuted
                                        ? BkoTheme.goldAccent
                                        : BkoTheme.onMedia,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _isMuted ? 'Muet' : 'Son',
                                    style: BkoTheme.fontPoppins(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _isMuted
                                          ? BkoTheme.goldAccent
                                          : BkoTheme.onMedia,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            if (feedState.requestFailed && feedState.items.isNotEmpty)
              Positioned(top: MediaQuery.paddingOf(context).top + 56, left: 12, child: ActionChip(
                label: Text(feedState.offline ? 'Hors ligne · Clips en cache' : 'Actualisation impossible'),
                onPressed: _loadInitialClips)),
            // Tuto animé de première visite (affiché une seule fois)
            if (_showOnboardingTutorial && feedState.items.isNotEmpty)
              Positioned.fill(
                child: _ClipsOnboardingOverlay(
                  onDismiss: _dismissOnboardingTutorial,
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }
}

class _ClipSlideItem extends StatefulWidget {
  final ClipModel clip;
  final bool isActive;
  final bool isYoutube;
  final bool isYoutubePlaying;
  final bool isYoutubeRevealed;
  final bool isYoutubeFailed;
  final VideoPlayerController? preloadedVideoController;
  final bool isPreloadedVideoReady;
  final bool isPreloadedVideoFailed;
  final bool isVideoPaused;
  final bool showCenterPlayIcon;
  final bool isMuted;
  final bool isFollowingPodcast;
  final double bottomInset;
  final VoidCallback onRetry;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onLongPressStart;
  final VoidCallback onLongPressEnd;
  final VoidCallback onDoubleTapLike;
  final VoidCallback onLike;
  final VoidCallback onOpenComments;
  final VoidCallback onShare;
  final VoidCallback onPrimaryCta;
  final VoidCallback? onFollowPodcast;
  final VoidCallback? onTapPodcast;

  const _ClipSlideItem({
    super.key,
    required this.clip,
    required this.isActive,
    required this.isYoutube,
    required this.isYoutubePlaying,
    required this.isYoutubeRevealed,
    required this.isYoutubeFailed,
    this.preloadedVideoController,
    this.isPreloadedVideoReady = false,
    this.isPreloadedVideoFailed = false,
    required this.isVideoPaused,
    required this.showCenterPlayIcon,
    required this.isMuted,
    required this.isFollowingPodcast,
    this.bottomInset = 14,
    required this.onRetry,
    required this.onTogglePlayPause,
    required this.onLongPressStart,
    required this.onLongPressEnd,
    required this.onDoubleTapLike,
    required this.onLike,
    required this.onOpenComments,
    required this.onShare,
    required this.onPrimaryCta,
    this.onFollowPodcast,
    this.onTapPodcast,
  });

  @override
  State<_ClipSlideItem> createState() => _ClipSlideItemState();
}

class _HeartBurstData {
  final int id;
  final Offset position;
  final double angle;

  const _HeartBurstData({
    required this.id,
    required this.position,
    required this.angle,
  });
}

class _ClipSlideItemState extends State<_ClipSlideItem>
    with WidgetsBindingObserver {
  final List<_HeartBurstData> _heartBursts = <_HeartBurstData>[];
  Offset _lastDoubleTapPosition = Offset.zero;
  int _nextBurstId = 0;
  final math.Random _random = math.Random();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant _ClipSlideItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isYoutube) return;

    final controller = widget.preloadedVideoController;
    if (controller == null || !widget.isPreloadedVideoReady) return;

    if (oldWidget.isActive != widget.isActive ||
        oldWidget.isVideoPaused != widget.isVideoPaused ||
        oldWidget.isPreloadedVideoReady != widget.isPreloadedVideoReady) {
      if (widget.isActive && !widget.isVideoPaused) {
        unawaited(controller.setVolume(widget.isMuted ? 0.0 : 1.0));
        unawaited(controller.play());
      } else {
        unawaited(controller.pause());
      }
    }

    if (oldWidget.isMuted != widget.isMuted) {
      unawaited(controller.setVolume(widget.isMuted ? 0.0 : 1.0));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.isYoutube) return;
    final controller = widget.preloadedVideoController;
    if (controller == null || !widget.isPreloadedVideoReady) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(controller.pause());
    } else if (state == AppLifecycleState.resumed &&
        widget.isActive &&
        !widget.isVideoPaused) {
      unawaited(controller.setVolume(widget.isMuted ? 0.0 : 1.0));
      unawaited(controller.play());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _spawnHeartBurst(Offset position) {
    final id = _nextBurstId++;
    final angle = (_random.nextDouble() - 0.5) * 0.48; // ~ +/- 14 deg
    setState(() {
      _heartBursts.add(
        _HeartBurstData(id: id, position: position, angle: angle),
      );
    });
  }

  void _removeHeartBurst(int id) {
    if (!mounted) return;
    setState(() {
      _heartBursts.removeWhere((b) => b.id == id);
    });
  }

  String _formatCount(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}k';
    }
    return '$value';
  }

  Widget _buildThumbnailCover({required bool showSpinner}) {
    final thumbUrl = widget.clip.effectiveThumbnailUrl;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: BkoTheme.mediaBackground),
        if (thumbUrl != null && thumbUrl.isNotEmpty)
          CachedNetworkImage(
            imageUrl: thumbUrl,
            fit: BoxFit.cover,
            placeholder: (_, __) =>
                const ColoredBox(color: BkoTheme.mediaBackground),
            errorWidget: (_, __, ___) =>
                const ColoredBox(color: BkoTheme.mediaBackground),
          ),
        if (showSpinner)
          const Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: BkoTheme.goldAccent,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildVideoSurface() {
    final thumbUrl = widget.clip.effectiveThumbnailUrl;

    if (widget.isYoutube) {
      if (widget.isYoutubeFailed) {
        return _ClipMediaFallback(
          onRetry: widget.onRetry,
          thumbUrl: thumbUrl,
          youtubeVideoId: widget.clip.resolvedYoutubeVideoId,
        );
      }
      // Garde la miniature affichée pendant le chargement ET durant le délai
      // anti-flash (~650 ms après PlayerState.playing) pour masquer le `||` natif YouTube.
      // Fade-out doux sur 220 ms, mais réapparition instantanée dès le début du swipe.
      final hideThumbnail = widget.isActive && widget.isYoutubeRevealed;
      return AnimatedOpacity(
        opacity: hideThumbnail ? 0.0 : 1.0,
        duration: hideThumbnail
            ? const Duration(milliseconds: 220)
            : Duration.zero,
        curve: Curves.easeOut,
        child: _buildThumbnailCover(
          showSpinner: widget.isActive && !widget.isYoutubePlaying,
        ),
      );
    }

    if (!widget.isActive) {
      return _buildThumbnailCover(showSpinner: false);
    }

    if (widget.isPreloadedVideoFailed) {
      return _ClipMediaFallback(thumbUrl: thumbUrl, onRetry: widget.onRetry);
    }

    final controller = widget.preloadedVideoController;
    if (!widget.isPreloadedVideoReady || controller == null) {
      return _buildThumbnailCover(showSpinner: true);
    }

    final size = controller.value.size;
    final hasDimensions = size.width > 0 && size.height > 0;
    return ColoredBox(
      color: BkoTheme.mediaBackground,
      child: hasDimensions
          ? FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: VideoPlayer(controller),
              ),
            )
          : Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: VideoPlayer(controller),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    final podcast = clip.podcast;
    final hasEpisode = clip.episode != null && clip.episode!.slug.isNotEmpty;
    final hasPodcast = podcast != null && podcast.slug.isNotEmpty;
    final ctaLabel = hasEpisode
        ? 'Écouter l’épisode'
        : (hasPodcast ? 'Voir l’émission' : null);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Surface vidéo / miniature + gestes TikTok (tap simple, double-tap J'aime, appui long)
        GestureDetector(
          key: Key('clip_gesture_surface_${clip.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTogglePlayPause,
          onDoubleTapDown: (details) {
            _lastDoubleTapPosition = details.localPosition;
          },
          onDoubleTap: () {
            final fallbackPos = Offset(
              MediaQuery.of(context).size.width / 2,
              MediaQuery.of(context).size.height / 2,
            );
            final pos = _lastDoubleTapPosition == Offset.zero
                ? fallbackPos
                : _lastDoubleTapPosition;
            if (!MediaQuery.disableAnimationsOf(context)) _spawnHeartBurst(pos);
            widget.onDoubleTapLike();
          },
          onLongPressStart: (_) => widget.onLongPressStart(),
          onLongPressEnd: (_) => widget.onLongPressEnd(),
          onLongPressCancel: widget.onLongPressEnd,
          child: HeroMode(enabled: widget.isActive && !MediaQuery.disableAnimationsOf(context),
            child: Hero(tag: 'podcast-clip-${clip.id}',
              flightShuttleBuilder: (_, __, ___, ____, _____) => _buildThumbnailCover(showSpinner: false),
              child: _buildVideoSurface())),
        ),

        // Cœurs animés du double-tap aux coordonnées exactes du tap
        for (final burst in _heartBursts)
          Positioned(
            left: burst.position.dx - 54,
            top: burst.position.dy - 54,
            child: IgnorePointer(
              child: _DoubleTapHeartAnimation(
                key: ValueKey('heart-burst-${burst.id}'),
                angle: burst.angle,
                onComplete: () => _removeHeartBurst(burst.id),
              ),
            ),
          ),

        // Voile haut discret et dégradé bas court (~30 % du bas) pour laisser respirer la vidéo
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.14, 0.70, 1.0],
                colors: [
                  Color(0x66000000),
                  Color(0x00000000),
                  Color(0x00000000),
                  Color(0xD90A0A0A),
                ],
              ),
            ),
          ),
        ),

        // Icône Play centrale UNIQUEMENT quand l'utilisateur a tapé pour mettre en pause
        if (widget.showCenterPlayIcon)
          IgnorePointer(
            child: Center(
              child: Container(
                key: const Key('clips_center_play_icon'),
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: BkoTheme.mediaScrim.withValues(alpha: 0.62),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: BkoTheme.onMedia.withValues(alpha: 0.28),
                    width: 1.2,
                  ),
                ),
                child: const Center(
                  child: Icon(
                    IconsaxPlusBold.play,
                    size: 30,
                    color: BkoTheme.onMedia,
                  ),
                ),
              ),
            ),
          ),

        // Overlay minimaliste tout en bas + colonne droite alignée au même niveau
        SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 0, 12, widget.bottomInset),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Colonne gauche : ligne 1 (avatar 22px + émission + pill compact), ligne 2 (titre max 2 lignes)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!hasEpisode && (podcast != null || ctaLabel != null)) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (podcast != null)
                              BkoBounceable(
                                onTap: widget.onTapPodcast,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: BkoTheme.darkBgSurfaceElevated,
                                        border: Border.all(
                                          color: BkoTheme.goldAccent
                                              .withValues(alpha: 0.85),
                                          width: 1,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: podcast.cover != null &&
                                              podcast.cover!.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: podcast.cover!,
                                              fit: BoxFit.cover,
                                              errorWidget: (_, __, ___) =>
                                                  const Icon(
                                                IconsaxPlusLinear.microphone_2,
                                                size: 11,
                                                color: BkoTheme.goldAccent,
                                              ),
                                            )
                                          : const Icon(
                                              IconsaxPlusLinear.microphone_2,
                                              size: 11,
                                              color: BkoTheme.goldAccent,
                                            ),
                                    ),
                                    const SizedBox(width: 6),
                                    ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 150),
                                      child: Text(
                                        podcast.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: BkoTheme.fontPoppins(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: BkoTheme.onMedia,
                                        ).copyWith(
                                          shadows: const [
                                            Shadow(
                                              color: Color(0xB3000000),
                                              blurRadius: 6,
                                              offset: Offset(0, 1),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (ctaLabel != null)
                              BkoBounceable(
                                key: const Key('clips_primary_cta'),
                                onTap: widget.onPrimaryCta,
                                child: Container(
                                  height: 30,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: BkoTheme.goldAccent,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        hasEpisode
                                            ? IconsaxPlusBold.headphone
                                            : IconsaxPlusBold.microphone_2,
                                        size: 13,
                                        color: BkoTheme.onBrand,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        ctaLabel,
                                        style: BkoTheme.fontPoppins(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: BkoTheme.onBrand,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                      ],
                      if (hasEpisode) ...[
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: BkoTheme.getBgSurface(context),
                            border: Border.all(color: BkoTheme.getBorderSubtle(context)), borderRadius: BorderRadius.circular(14)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Row(children: [
                              ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 48, height: 48,
                                child: (clip.episode!.cover ?? podcast?.cover ?? '').isEmpty
                                  ? const Icon(IconsaxPlusLinear.headphone) : CachedNetworkImage(
                                    imageUrl: (clip.episode!.cover ?? podcast?.cover)!, fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) => const Icon(IconsaxPlusLinear.headphone)))),
                              const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(clip.episode!.title, key: const Key('clips_episode_title'), maxLines: 2, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.w700, color: BkoTheme.getTextPrimary(context))),
                                Text([if (podcast != null) podcast.name, if ((clip.episode!.durationSeconds ?? 0) > 0)
                                  '${(clip.episode!.durationSeconds! / 60).ceil()} min'].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: BkoTheme.getTextSecondary(context))),
                              ])),
                            ]),
                            const SizedBox(height: 8),
                            FilledButton(key: const Key('clips_primary_cta'), onPressed: widget.onPrimaryCta,
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 8),
                                backgroundColor: BkoTheme.getPrimaryButtonBg(context), foregroundColor: BkoTheme.getPrimaryButtonText(context)),
                              child: const Text('Écouter l’épisode complet', textAlign: TextAlign.center)),
                          ]),
                        ),
                        const SizedBox(height: 3),
                      ],
                      Text(
                        clip.cleanDisplayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontPoppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                          color: BkoTheme.onMedia.withValues(alpha: 0.94),
                        ).copyWith(
                          shadows: const [
                            Shadow(
                              color: Color(0xCC000000),
                              blurRadius: 6,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                // Colonne droite sobre et descendue au même niveau bas
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (podcast != null) ...[
                      _PodcastFollowAvatar(
                        podcast: podcast,
                        isFollowing: widget.isFollowingPodcast,
                        onTapAvatar: widget.onTapPodcast,
                        onTapFollow: widget.onFollowPodcast,
                      ),
                      const SizedBox(height: 16),
                    ],
                    _ClipActionButton(
                      key: const Key('clips_like_button'),
                      icon: clip.liked
                          ? IconsaxPlusBold.heart
                          : IconsaxPlusLinear.heart,
                      iconColor: clip.liked
                          ? BkoTheme.errorColor
                          : BkoTheme.onMedia,
                      label: _formatCount(clip.likesCount),
                      semanticLabel: clip.liked ? 'Ne plus aimer' : 'J’aime',
                      onTap: widget.onLike,
                    ),
                    const SizedBox(height: 14),
                    _ClipActionButton(
                      key: const Key('clips_comments_button'),
                      icon: IconsaxPlusLinear.message_text,
                      iconColor: BkoTheme.onMedia,
                      label: _formatCount(clip.commentsCount),
                      semanticLabel: 'Commentaires',
                      onTap: widget.onOpenComments,
                    ),
                    const SizedBox(height: 14),
                    _ClipActionButton(
                      icon: IconsaxPlusLinear.send_2,
                      iconColor: BkoTheme.onMedia,
                      label: 'Partager',
                      semanticLabel: 'Partager ce clip',
                      onTap: widget.onShare,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ClipActionButton extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  const _ClipActionButton({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: BkoBounceable(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: BkoTheme.mediaScrim.withValues(alpha: 0.45),
                shape: BoxShape.circle,
                border: Border.all(
                  color: BkoTheme.onMedia.withValues(alpha: 0.16),
                  width: 1,
                ),
              ),
              child: Center(
                child: Icon(icon, size: 20, color: iconColor),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: BkoTheme.fontLato(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: BkoTheme.onMedia,
              ).copyWith(
                shadows: const [
                  Shadow(
                    color: Color(0xB3000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClipMediaFallback extends StatelessWidget {
  final String? thumbUrl;
  final String? youtubeVideoId;

  final VoidCallback onRetry;
  const _ClipMediaFallback({
    required this.onRetry,
    this.thumbUrl,
    this.youtubeVideoId,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (thumbUrl != null && thumbUrl!.isNotEmpty)
          CachedNetworkImage(
            imageUrl: thumbUrl!,
            fit: BoxFit.cover,
            errorWidget: (_, __, ___) =>
                const ColoredBox(color: BkoTheme.darkBgSurface),
          )
        else
          const ColoredBox(color: BkoTheme.darkBgSurface),
        Container(
          color: BkoTheme.mediaScrim.withValues(alpha: 0.65),
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                IconsaxPlusLinear.video_slash,
                size: 38,
                color: BkoTheme.goldAccent,
              ),
              const SizedBox(height: 12),
              Text(
                'Lecture impossible',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: BkoTheme.onMedia,
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('Réessayer')),
              if (youtubeVideoId != null && youtubeVideoId!.isNotEmpty) ...[
                const SizedBox(height: 14),
                BkoBounceable(
                  onTap: () async {
                    final uri = Uri.parse(
                      'https://www.youtube.com/shorts/$youtubeVideoId',
                    );
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: BkoTheme.goldAccent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Ouvrir sur YouTube',
                      style: BkoTheme.fontPoppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: BkoTheme.onBrand,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _AllSeenClipsView extends StatelessWidget {
  final VoidCallback onReplay;

  const _AllSeenClipsView({
    required this.onReplay,
  });

  @override
  Widget build(BuildContext context) {
    const subtitle = 'Tu as déjà parcouru tous les clips disponibles.';

    return Center(
      key: const Key('clips_all_seen_view'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: BkoTheme.goldAccent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
                border: Border.all(
                  color: BkoTheme.goldAccent.withValues(alpha: 0.35),
                  width: 1.5,
                ),
              ),
              child: const Center(
                child: Icon(
                  IconsaxPlusBold.tick_circle,
                  size: 36,
                  color: BkoTheme.goldAccent,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Tu as tout vu !',
              textAlign: TextAlign.center,
              style: BkoTheme.fontPoppins(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: BkoTheme.onMedia,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: BkoTheme.fontLato(
                fontSize: 13.5,
                height: 1.35,
                color: BkoTheme.onMedia.withValues(alpha: 0.74),
              ),
            ),
            const SizedBox(height: 22),
            BkoBounceable(
              key: const Key('clips_replay_button'),
              onTap: onReplay,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: BkoTheme.goldAccent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      IconsaxPlusLinear.refresh,
                      size: 18,
                      color: BkoTheme.onBrand,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Revoir les clips',
                      style: BkoTheme.fontPoppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: BkoTheme.onBrand,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyClipsView extends StatelessWidget {
  final VoidCallback onClose;

  const _EmptyClipsView({required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              IconsaxPlusLinear.video_play,
              size: 46,
              color: BkoTheme.goldAccent,
            ),
            const SizedBox(height: 14),
            Text(
              'Aucun clip disponible pour le moment',
              textAlign: TextAlign.center,
              style: BkoTheme.fontPoppins(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: BkoTheme.onMedia,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Les prochains extraits vidéo apparaîtront ici dès leur publication.',
              textAlign: TextAlign.center,
              style: BkoTheme.fontLato(
                fontSize: 13,
                color: BkoTheme.onMedia.withValues(alpha: 0.72),
              ),
            ),
            const SizedBox(height: 20),
            BkoBounceable(
              onTap: onClose,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: BkoTheme.goldAccent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'Retour à l’accueil',
                  style: BkoTheme.fontPoppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: BkoTheme.onBrand,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Avatar d'émission dans la colonne droite avec badge `+` jaune Suivre façon TikTok.
class _PodcastFollowAvatar extends StatelessWidget {
  final ClipPodcastRef podcast;
  final bool isFollowing;
  final VoidCallback? onTapAvatar;
  final VoidCallback? onTapFollow;

  const _PodcastFollowAvatar({
    required this.podcast,
    required this.isFollowing,
    this.onTapAvatar,
    this.onTapFollow,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 46,
      height: 52,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          Semantics(
            button: true,
            label: 'Voir l’émission ${podcast.name}',
            child: BkoBounceable(
              onTap: onTapAvatar,
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: BkoTheme.darkBgSurfaceElevated,
                  border: Border.all(
                    color: BkoTheme.onMedia.withValues(alpha: 0.9),
                    width: 1.4,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: podcast.cover != null && podcast.cover!.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: podcast.cover!,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const Icon(
                          IconsaxPlusLinear.microphone_2,
                          size: 18,
                          color: BkoTheme.goldAccent,
                        ),
                      )
                    : const Icon(
                        IconsaxPlusLinear.microphone_2,
                        size: 18,
                        color: BkoTheme.goldAccent,
                      ),
              ),
            ),
          ),
          if (onTapFollow != null)
            Positioned(
              bottom: 0,
              child: Semantics(
                button: true,
                label: isFollowing
                    ? 'Suivi — ne plus suivre ${podcast.name}'
                    : 'Suivre ${podcast.name}',
                child: BkoBounceable(
                  key: Key('clips_follow_badge_${podcast.id}'),
                  onTap: onTapFollow,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: isFollowing
                          ? BkoTheme.darkBgSurfaceElevated
                          : BkoTheme.goldAccent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isFollowing
                            ? BkoTheme.goldAccent
                            : BkoTheme.mediaBackground,
                        width: 1.4,
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        isFollowing
                            ? IconsaxPlusBold.tick_circle
                            : IconsaxPlusLinear.add,
                        size: isFollowing ? 13 : 14,
                        color: isFollowing
                            ? BkoTheme.goldAccent
                            : BkoTheme.onBrand,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Animation de gros cœur au double-tap (scale + légère rotation + montée + fade out).
class _DoubleTapHeartAnimation extends StatefulWidget {
  final double angle;
  final VoidCallback onComplete;

  const _DoubleTapHeartAnimation({
    super.key,
    required this.angle,
    required this.onComplete,
  });

  @override
  State<_DoubleTapHeartAnimation> createState() =>
      _DoubleTapHeartAnimationState();
}

class _DoubleTapHeartAnimationState extends State<_DoubleTapHeartAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _opacity;
  late final Animation<double> _translateY;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );

    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.35, end: 1.22)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 34,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.22, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 22,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.18)
            .chain(CurveTween(curve: Curves.easeIn)),
        weight: 44,
      ),
    ]).animate(_controller);

    _opacity = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 18,
      ),
      TweenSequenceItem(
        tween: ConstantTween(1.0),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeIn)),
        weight: 42,
      ),
    ]).animate(_controller);

    _translateY = Tween<double>(begin: 0, end: -46)
        .chain(CurveTween(curve: Curves.easeOutCubic))
        .animate(_controller);

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onComplete();
      }
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, child) {
        return Opacity(
          opacity: _opacity.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, _translateY.value),
            child: Transform.rotate(
              angle: widget.angle,
              child: Transform.scale(
                scale: _scale.value,
                child: child,
              ),
            ),
          ),
        );
      },
      child: const SizedBox(
        width: 108,
        height: 108,
        child: Center(
          child: Icon(
            IconsaxPlusBold.heart,
            size: 86,
            color: BkoTheme.errorColor,
          ),
        ),
      ),
    );
  }
}

/// Overlay léger de première visite sur l'onglet Clips (affiché une seule fois).
class _ClipsOnboardingOverlay extends StatefulWidget {
  final VoidCallback onDismiss;

  const _ClipsOnboardingOverlay({
    required this.onDismiss,
  });

  @override
  State<_ClipsOnboardingOverlay> createState() =>
      _ClipsOnboardingOverlayState();
}

class _ClipsOnboardingOverlayState extends State<_ClipsOnboardingOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _slideUp;
  late final Animation<double> _arrowOpacity;
  late final Animation<double> _heartScale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )..repeat();

    _slideUp = Tween<double>(begin: 18, end: -22)
        .chain(CurveTween(curve: Curves.easeInOutCubic))
        .animate(_controller);

    _arrowOpacity = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.25, end: 1.0), weight: 35),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 35),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.25), weight: 30),
    ]).animate(_controller);

    _heartScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.2), weight: 25),
      TweenSequenceItem(tween: Tween(begin: 1.2, end: 1.0), weight: 25),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 50),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('clips_onboarding_overlay'),
      behavior: HitTestBehavior.opaque,
      onTap: widget.onDismiss,
      onVerticalDragStart: (_) => widget.onDismiss(),
      child: Container(
        color: BkoTheme.mediaScrim.withValues(alpha: 0.72),
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icône/flèche animée qui glisse vers le haut
              SizedBox(
                height: 76,
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (_, __) {
                    return Transform.translate(
                      offset: Offset(0, _slideUp.value),
                      child: Opacity(
                        opacity: _arrowOpacity.value.clamp(0.0, 1.0),
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: BkoTheme.goldAccent.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: BkoTheme.goldAccent,
                              width: 1.6,
                            ),
                          ),
                          child: const Center(
                            child: Icon(
                              IconsaxPlusLinear.arrow_up_1,
                              size: 26,
                              color: BkoTheme.goldAccent,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Glisse vers le haut pour le clip suivant',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: BkoTheme.onMedia,
                ),
              ),
              const SizedBox(height: 22),

              // Petite icône cœur animée pour le double-tap
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _heartScale,
                    builder: (_, child) => Transform.scale(
                      scale: _heartScale.value,
                      child: child,
                    ),
                    child: const Icon(
                      IconsaxPlusBold.heart,
                      size: 20,
                      color: BkoTheme.errorColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Double-tape pour aimer',
                    style: BkoTheme.fontPoppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: BkoTheme.onMedia.withValues(alpha: 0.88),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              BkoBounceable(
                key: const Key('clips_onboarding_dismiss_button'),
                onTap: widget.onDismiss,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: BkoTheme.goldAccent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Compris',
                    style: BkoTheme.fontPoppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: BkoTheme.onBrand,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
