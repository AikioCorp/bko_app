import 'dart:async';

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

/// Écran plein écran vertical des Clips (format Reels / Shorts).
/// - Pause automatiquement l'audio podcast en cours à l'ouverture.
/// - Utilise UN SEUL `YoutubePlayerController` partagé pour tout le flux YouTube
///   (jamais monté sur les slides inactifs ni lorsque l'onglet Clips est inactif).
/// - Lit les `UPLOADED_VIDEO` via `video_player` uniquement sur le slide actif.
/// - Précharge la page suivante via `nextCursor` et la miniature du clip suivant.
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

class _ClipsFeedScreenState extends ConsumerState<ClipsFeedScreen>
    with WidgetsBindingObserver {
  static const int _clipsTabIndex = 2;
  static const int _maxAutoPlayAttempts = 3;
  static const Duration _autoPlayCooldown = Duration(milliseconds: 450);

  PageController? _pageController;
  int _currentIndex = 0;
  bool _isScreenPaused = false;
  bool _isPausedByUser = false;
  bool _isMuted = false;
  bool _showPauseFlash = false;
  Timer? _flashTimer;
  Timer? _viewTimer;
  ProviderSubscription<int>? _tabSubscription;

  // Lecteur YouTube unique partagé pour tout le flux.
  // Note : YoutubePlayerController configure déjà
  // `setMediaPlaybackRequiresUserGesture(false)` sur Android et
  // `mediaTypesRequiringUserAction: {}` sur iOS.
  YoutubePlayerController? _sharedYtController;
  StreamSubscription<YoutubePlayerValue>? _sharedYtSub;
  String? _loadedYtVideoId;
  bool _ytIsPlaying = false;
  bool _ytFailed = false;
  int _ytAutoPlayAttempts = 0;
  DateTime? _lastAutoPlayAttemptAt;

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
        !_isPausedByUser) {
      _resumeSharedYoutubeIfNeeded();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _viewTimer?.cancel();
    _flashTimer?.cancel();
    _tabSubscription?.close();
    _disposeSharedYoutube();
    _pageController?.dispose();
    super.dispose();
  }

  void _onTabEntered() {
    setState(() {
      _isScreenPaused = false;
      _isPausedByUser = false;
      _showPauseFlash = false;
    });
    _pauseActivePodcastAudio();
    _loadInitialClips();
  }

  void _onTabExited() {
    _viewTimer?.cancel();
    _flashTimer?.cancel();
    _disposeSharedYoutube();
    setState(() {
      _isScreenPaused = true;
      _isPausedByUser = false;
      _showPauseFlash = false;
    });
    ref.invalidate(homeClipsPageProvider);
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

  void _precacheNextThumbnail(List<ClipModel> items, int index) {
    if (!mounted) return;
    final nextIndex = index + 1;
    if (nextIndex < 0 || nextIndex >= items.length) return;
    final thumbUrl = items[nextIndex].effectiveThumbnailUrl;
    if (thumbUrl == null || thumbUrl.isEmpty) return;
    unawaited(
      precacheImage(
        CachedNetworkImageProvider(thumbUrl),
        context,
        onError: (_, __) {},
      ),
    );
  }

  void _ensureSharedYoutubeForClip(ClipModel clip) {
    if (!_isTabActive || _isScreenPaused) return;

    if (!_isYoutubeClip(clip)) {
      _pauseSharedYoutube();
      if (_ytIsPlaying || _ytFailed) {
        setState(() {
          _ytIsPlaying = false;
          _ytFailed = false;
        });
      }
      return;
    }

    final ytId = clip.resolvedYoutubeVideoId;
    if (ytId == null || ytId.isEmpty) {
      setState(() {
        _ytIsPlaying = false;
        _ytFailed = true;
      });
      return;
    }

    if (_sharedYtController == null) {
      final controller = YoutubePlayerController.fromVideoId(
        videoId: ytId,
        autoPlay: !_isPausedByUser,
        params: YoutubePlayerParams(
          origin: 'https://www.youtube-nocookie.com',
          showControls: false,
          showFullscreenButton: false,
          loop: true,
          mute: _isMuted,
          strictRelatedVideos: true,
          playsInline: true,
          pointerEvents: PointerEvents.none,
        ),
      );
      _sharedYtController = controller;
      _loadedYtVideoId = ytId;
      _ytIsPlaying = false;
      _ytFailed = false;
      _ytAutoPlayAttempts = 0;
      _lastAutoPlayAttemptAt = null;
      _sharedYtSub = controller.listen(_onSharedYoutubeValue);
      setState(() {});
      return;
    }

    if (_loadedYtVideoId != ytId) {
      _loadedYtVideoId = ytId;
      _ytAutoPlayAttempts = 0;
      _lastAutoPlayAttemptAt = null;
      setState(() {
        _ytIsPlaying = false;
        _ytFailed = false;
      });
      unawaited(_sharedYtController!.loadVideoById(videoId: ytId));
      _applyYoutubeMuteState();
    } else if (!_isPausedByUser && !_ytIsPlaying && !_ytFailed) {
      _triggerAutoPlayWithGuard();
    }
  }

  void _onSharedYoutubeValue(YoutubePlayerValue value) {
    if (!mounted) return;

    if (value.hasError) {
      if (!_ytFailed) {
        setState(() {
          _ytFailed = true;
          _ytIsPlaying = false;
        });
      }
      return;
    }

    if (value.playerState == PlayerState.playing) {
      _ytAutoPlayAttempts = 0;
      _applyYoutubeMuteState();
      if (!_ytIsPlaying || _ytFailed) {
        setState(() {
          _ytIsPlaying = true;
          _ytFailed = false;
        });
      }
      return;
    }

    if (value.playerState == PlayerState.ended) {
      if (_isTabActive && !_isScreenPaused && !_isPausedByUser) {
        unawaited(
          _sharedYtController?.seekTo(seconds: 0, allowSeekAhead: true),
        );
        unawaited(_sharedYtController?.playVideo());
      }
      return;
    }

    if ((value.playerState == PlayerState.cued ||
            value.playerState == PlayerState.unStarted) &&
        _isTabActive &&
        !_isScreenPaused &&
        !_isPausedByUser &&
        !_ytFailed) {
      _triggerAutoPlayWithGuard();
    }
  }

  void _triggerAutoPlayWithGuard() {
    final controller = _sharedYtController;
    if (controller == null) return;
    if (_ytAutoPlayAttempts >= _maxAutoPlayAttempts) return;
    final now = DateTime.now();
    if (_lastAutoPlayAttemptAt != null &&
        now.difference(_lastAutoPlayAttemptAt!) < _autoPlayCooldown) {
      return;
    }
    _ytAutoPlayAttempts++;
    _lastAutoPlayAttemptAt = now;
    _applyYoutubeMuteState();
    unawaited(controller.playVideo());
  }

  void _applyYoutubeMuteState() {
    final controller = _sharedYtController;
    if (controller == null) return;
    if (_isMuted) {
      unawaited(controller.mute());
    } else {
      unawaited(controller.unMute());
    }
  }

  void _pauseSharedYoutube() {
    unawaited(_sharedYtController?.pauseVideo());
  }

  void _resumeSharedYoutubeIfNeeded() {
    final items = ref.read(clipsFeedProvider).items;
    if (items.isEmpty || _currentIndex < 0 || _currentIndex >= items.length) {
      return;
    }
    final activeClip = items[_currentIndex];
    if (_isYoutubeClip(activeClip) && !_ytFailed) {
      _applyYoutubeMuteState();
      unawaited(_sharedYtController?.playVideo());
    }
  }

  void _disposeSharedYoutube() {
    _sharedYtSub?.cancel();
    _sharedYtSub = null;
    _sharedYtController?.close();
    _sharedYtController = null;
    _loadedYtVideoId = null;
    _ytIsPlaying = false;
    _ytFailed = false;
    _ytAutoPlayAttempts = 0;
    _lastAutoPlayAttemptAt = null;
  }

  void _togglePlayPause() {
    if (!_isTabActive || _isScreenPaused) return;
    BkoHaptics.light();
    final nextPaused = !_isPausedByUser;
    setState(() {
      _isPausedByUser = nextPaused;
      _showPauseFlash = true;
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

    _flashTimer?.cancel();
    if (!nextPaused) {
      _flashTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) {
          setState(() => _showPauseFlash = false);
        }
      });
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
    String? seededClipId;
    if (widget.podcastId == null && ref.read(clipsFeedProvider).items.isEmpty) {
      final homePage = ref.read(homeClipsPageProvider).asData?.value;
      if (homePage != null && homePage.items.isNotEmpty) {
        final seededIdx = notifier.seedFromHomePage(
          homePage,
          initialClipId: widget.initialClipId,
        );
        final seededItems = ref.read(clipsFeedProvider).items;
        if (seededItems.isNotEmpty) {
          final clampedSeed = seededIdx.clamp(0, seededItems.length - 1);
          seededClipId = seededItems[clampedSeed].id;
          setState(() {
            _currentIndex = clampedSeed;
            _isPausedByUser = false;
            _showPauseFlash = false;
            _pageController?.dispose();
            _pageController = PageController(initialPage: clampedSeed);
          });
          _ensureSharedYoutubeForClip(seededItems[clampedSeed]);
          _scheduleMarkViewed(seededItems[clampedSeed].id);
          _precacheNextThumbnail(seededItems, clampedSeed);
        }
      }
    }

    final startIdx = await notifier.loadInitial(
      initialClipId: widget.initialClipId,
      podcastId: widget.podcastId,
      excludeSeen: true,
    );
    if (!mounted) return;

    final items = ref.read(clipsFeedProvider).items;
    if (items.isEmpty) {
      _disposeSharedYoutube();
      setState(() {
        _currentIndex = 0;
        _pageController?.dispose();
        _pageController = null;
      });
      return;
    }

    final clampedIndex = startIdx.clamp(0, items.length - 1);
    final activeClip = items[clampedIndex];

    // Si on était déjà sur le même clip issu du préchargement accueil,
    // on évite de recréer le PageController ou de relancer la vidéo.
    final sameActiveClip = seededClipId != null &&
        activeClip.id == seededClipId &&
        _pageController != null &&
        _currentIndex == clampedIndex;

    if (!sameActiveClip) {
      setState(() {
        _currentIndex = clampedIndex;
        _isPausedByUser = false;
        _showPauseFlash = false;
        _pageController?.dispose();
        _pageController = PageController(initialPage: clampedIndex);
      });
      _ensureSharedYoutubeForClip(activeClip);
    }

    _scheduleMarkViewed(activeClip.id);
    _maybePreloadMore(clampedIndex, items.length);
    _precacheNextThumbnail(items, clampedIndex);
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
      _showPauseFlash = false;
      _pageController?.dispose();
      _pageController = PageController(initialPage: clampedIndex);
    });

    if (items.isNotEmpty) {
      _ensureSharedYoutubeForClip(items[clampedIndex]);
      _scheduleMarkViewed(items[clampedIndex].id);
      _maybePreloadMore(clampedIndex, items.length);
      _precacheNextThumbnail(items, clampedIndex);
    }
  }

  void _onPageChanged(int index) {
    final items = ref.read(clipsFeedProvider).items;
    if (index < 0 || index >= items.length) return;
    _flashTimer?.cancel();
    setState(() {
      _currentIndex = index;
      _isPausedByUser = false;
      _showPauseFlash = false;
    });
    BkoHaptics.select();
    _ensureSharedYoutubeForClip(items[index]);
    _scheduleMarkViewed(items[index].id);
    _maybePreloadMore(index, items.length);
    _precacheNextThumbnail(items, index);
  }

  void _maybePreloadMore(int currentIndex, int totalLoaded) {
    if (totalLoaded - currentIndex <= 3) {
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
      if (podcast != null && podcast.slug.isNotEmpty) {
        await _navigateToRoute(
          '/podcasts/${Uri.encodeComponent(podcast.slug)}/episodes/${Uri.encodeComponent(episode.slug)}',
        );
      } else {
        await _navigateToRoute(
          '/episodes/${Uri.encodeComponent(episode.slug)}',
        );
      }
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
        _sharedYtController != null &&
        activeClip != null &&
        _isYoutubeClip(activeClip) &&
        !_ytFailed;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: BkoTheme.mediaBackground,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Couche unique du lecteur YouTube partagé (zéro WebView sur les slides inactifs)
            if (isTabActive && _sharedYtController != null)
              Positioned.fill(
                child: Offstage(
                  offstage: !showSharedYoutubeLayer,
                  child: IgnorePointer(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 9 / 16,
                        child: YoutubePlayer(
                          key: const ValueKey('shared_clips_youtube_player'),
                          controller: _sharedYtController!,
                          aspectRatio: 9 / 16,
                          backgroundColor: BkoTheme.mediaBackground,
                          enableFullScreenOnVerticalDrag: false,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            if (feedState.isLoading && feedState.items.isEmpty)
              const Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: BkoTheme.goldAccent,
                ),
              )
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
              PageView.builder(
                key: const Key('clips_vertical_pager'),
                controller: _pageController,
                scrollDirection: Axis.vertical,
                itemCount: feedState.items.length,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, index) {
                  final clip = feedState.items[index];
                  final isCurrent = index == _currentIndex;
                  final isActive = isCurrent && !_isScreenPaused && isTabActive;
                  final isYt = _isYoutubeClip(clip);
                  return _ClipSlideItem(
                    key: ValueKey('clip-${clip.id}'),
                    clip: clip,
                    isActive: isActive,
                    isYoutube: isYt,
                    isYoutubePlaying: isActive && isYt && _ytIsPlaying,
                    isYoutubeFailed: isActive && isYt && _ytFailed,
                    isPausedByUser: isCurrent && _isPausedByUser,
                    showPauseFlash: isCurrent && _showPauseFlash,
                    isMuted: _isMuted,
                    bottomInset: widget.isShellTab ? 96 : 18,
                    onTogglePlayPause: _togglePlayPause,
                    onToggleMute: _toggleMute,
                    onLike: () => _handleLike(clip),
                    onShare: () => _handleShare(clip),
                    onPrimaryCta: () => _handlePrimaryCta(clip),
                    onTapPodcast: clip.podcast != null &&
                            clip.podcast!.slug.isNotEmpty
                        ? () => _navigateToRoute(
                              '/podcasts/${Uri.encodeComponent(clip.podcast!.slug)}',
                            )
                        : null,
                  );
                },
              ),

            // Barre supérieure flottante (bouton retour + titre)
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
                    ],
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

class _ClipSlideItem extends StatefulWidget {
  final ClipModel clip;
  final bool isActive;
  final bool isYoutube;
  final bool isYoutubePlaying;
  final bool isYoutubeFailed;
  final bool isPausedByUser;
  final bool showPauseFlash;
  final bool isMuted;
  final double bottomInset;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onToggleMute;
  final VoidCallback onLike;
  final VoidCallback onShare;
  final VoidCallback onPrimaryCta;
  final VoidCallback? onTapPodcast;

  const _ClipSlideItem({
    super.key,
    required this.clip,
    required this.isActive,
    required this.isYoutube,
    required this.isYoutubePlaying,
    required this.isYoutubeFailed,
    required this.isPausedByUser,
    required this.showPauseFlash,
    required this.isMuted,
    this.bottomInset = 18,
    required this.onTogglePlayPause,
    required this.onToggleMute,
    required this.onLike,
    required this.onShare,
    required this.onPrimaryCta,
    this.onTapPodcast,
  });

  @override
  State<_ClipSlideItem> createState() => _ClipSlideItemState();
}

class _ClipSlideItemState extends State<_ClipSlideItem>
    with WidgetsBindingObserver {
  VideoPlayerController? _videoController;
  bool _videoInitialized = false;
  bool _videoFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.isYoutube && widget.isActive) {
      _initUploadedVideo();
    }
  }

  @override
  void didUpdateWidget(covariant _ClipSlideItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip.id != widget.clip.id) {
      _disposeUploadedVideo();
      if (!widget.isYoutube && widget.isActive) {
        _initUploadedVideo();
      }
      return;
    }

    if (widget.isYoutube) return;

    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        if (_videoController == null && !_videoFailed) {
          _initUploadedVideo();
        } else if (!widget.isPausedByUser) {
          _playUploadedVideo();
        }
      } else {
        _pauseUploadedVideo();
      }
    }

    if (oldWidget.isPausedByUser != widget.isPausedByUser && widget.isActive) {
      if (widget.isPausedByUser) {
        _pauseUploadedVideo();
      } else {
        _playUploadedVideo();
      }
    }

    if (oldWidget.isMuted != widget.isMuted && _videoInitialized) {
      unawaited(_videoController?.setVolume(widget.isMuted ? 0.0 : 1.0));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.isYoutube) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _pauseUploadedVideo();
    } else if (state == AppLifecycleState.resumed &&
        widget.isActive &&
        !widget.isPausedByUser) {
      _playUploadedVideo();
    }
  }

  void _initUploadedVideo() {
    _videoFailed = false;
    final rawUrl = widget.clip.videoUrl;
    final uri = rawUrl != null ? Uri.tryParse(rawUrl) : null;
    if (uri == null) {
      _videoFailed = true;
      return;
    }
    final controller = VideoPlayerController.networkUrl(uri);
    _videoController = controller;
    controller.initialize().then((_) async {
      if (!mounted || _videoController != controller) return;
      await controller.setLooping(true);
      await controller.setVolume(widget.isMuted ? 0.0 : 1.0);
      if (!mounted || _videoController != controller) return;
      setState(() => _videoInitialized = true);
      if (widget.isActive && !widget.isPausedByUser) {
        await controller.play();
      }
    }).catchError((_) {
      if (!mounted || _videoController != controller) return;
      setState(() => _videoFailed = true);
    });
  }

  void _playUploadedVideo() {
    if (_videoInitialized) {
      unawaited(_videoController?.setVolume(widget.isMuted ? 0.0 : 1.0));
      unawaited(_videoController?.play());
    }
  }

  void _pauseUploadedVideo() {
    if (_videoInitialized) {
      unawaited(_videoController?.pause());
    }
  }

  void _disposeUploadedVideo() {
    _videoController?.dispose();
    _videoController = null;
    _videoInitialized = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeUploadedVideo();
    super.dispose();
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
          thumbUrl: thumbUrl,
          youtubeVideoId: widget.clip.resolvedYoutubeVideoId,
        );
      }
      // Tant que PlayerState.playing n'est pas actif (ou sur les slides inactifs),
      // on affiche la miniature pour éviter tout écran noir ou double WebView.
      final hideThumbnail = widget.isActive && widget.isYoutubePlaying;
      return AnimatedOpacity(
        opacity: hideThumbnail ? 0.0 : 1.0,
        duration: const Duration(milliseconds: 200),
        child: _buildThumbnailCover(
          showSpinner: widget.isActive && !widget.isYoutubePlaying,
        ),
      );
    }

    if (!widget.isActive) {
      return _buildThumbnailCover(showSpinner: false);
    }

    if (_videoFailed) {
      return _ClipMediaFallback(thumbUrl: thumbUrl);
    }

    if (!_videoInitialized || _videoController == null) {
      return _buildThumbnailCover(showSpinner: true);
    }

    final size = _videoController!.value.size;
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
                child: VideoPlayer(_videoController!),
              ),
            )
          : Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: VideoPlayer(_videoController!),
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
        // Surface vidéo / miniature + tap pour pause/play
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTogglePlayPause,
          child: _buildVideoSurface(),
        ),

        // Voile haut et bas pour garantir la lisibilité de l'overlay
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.18, 0.58, 1.0],
                colors: [
                  Color(0x99000000),
                  Color(0x00000000),
                  Color(0x14000000),
                  Color(0xE60B0B0B),
                ],
              ),
            ),
          ),
        ),

        // Indicateur central play/pause au tap
        if (widget.isPausedByUser || widget.showPauseFlash)
          IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity:
                    (widget.isPausedByUser || widget.showPauseFlash) ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: BkoTheme.mediaScrim.withValues(alpha: 0.65),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: BkoTheme.onMedia.withValues(alpha: 0.28),
                      width: 1.2,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      widget.isPausedByUser
                          ? IconsaxPlusBold.play
                          : IconsaxPlusBold.pause,
                      size: 30,
                      color: BkoTheme.onMedia,
                    ),
                  ),
                ),
              ),
            ),
          ),

        // Overlay bas + colonne droite
        SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 14, widget.bottomInset),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Colonne gauche : émission, titre, description, bouton CTA jaune
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (podcast != null) ...[
                        BkoBounceable(
                          onTap: widget.onTapPodcast,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: BkoTheme.darkBgSurfaceElevated,
                                  border: Border.all(
                                    color: BkoTheme.goldAccent,
                                    width: 1.5,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: podcast.cover != null &&
                                        podcast.cover!.isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: podcast.cover!,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) => const Icon(
                                          IconsaxPlusLinear.microphone_2,
                                          size: 16,
                                          color: BkoTheme.goldAccent,
                                        ),
                                      )
                                    : const Icon(
                                        IconsaxPlusLinear.microphone_2,
                                        size: 16,
                                        color: BkoTheme.goldAccent,
                                      ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  podcast.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: BkoTheme.goldAccent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        clip.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontPoppins(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                          color: BkoTheme.onMedia,
                        ),
                      ),
                      if (clip.description != null &&
                          clip.description!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          clip.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: BkoTheme.fontLato(
                            fontSize: 12.5,
                            height: 1.3,
                            color: BkoTheme.onMedia.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                      if (ctaLabel != null) ...[
                        const SizedBox(height: 14),
                        BkoBounceable(
                          onTap: widget.onPrimaryCta,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: BkoTheme.goldAccent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  hasEpisode
                                      ? IconsaxPlusBold.headphone
                                      : IconsaxPlusBold.microphone_2,
                                  size: 16,
                                  color: BkoTheme.onBrand,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  ctaLabel,
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: BkoTheme.onBrand,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(width: 14),

                // Colonne droite : J'aime, Partager & Son/Muet
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ClipActionButton(
                      icon: clip.liked
                          ? IconsaxPlusBold.heart
                          : IconsaxPlusLinear.heart,
                      iconColor: clip.liked
                          ? const Color(0xFFFF4D67)
                          : BkoTheme.onMedia,
                      label: _formatCount(clip.likesCount),
                      semanticLabel: clip.liked ? 'Ne plus aimer' : 'J’aime',
                      onTap: widget.onLike,
                    ),
                    const SizedBox(height: 18),
                    _ClipActionButton(
                      icon: IconsaxPlusLinear.send_2,
                      iconColor: BkoTheme.onMedia,
                      label: 'Partager',
                      semanticLabel: 'Partager ce clip',
                      onTap: widget.onShare,
                    ),
                    const SizedBox(height: 18),
                    _ClipActionButton(
                      key: const Key('clips_mute_button'),
                      icon: widget.isMuted
                          ? IconsaxPlusLinear.volume_slash
                          : IconsaxPlusLinear.volume_high,
                      iconColor: widget.isMuted
                          ? BkoTheme.goldAccent
                          : BkoTheme.onMedia,
                      label: widget.isMuted ? 'Muet' : 'Son',
                      semanticLabel: widget.isMuted
                          ? 'Activer le son'
                          : 'Couper le son',
                      onTap: widget.onToggleMute,
                    ),
                    const SizedBox(height: 8),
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
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: BkoTheme.mediaScrim.withValues(alpha: 0.55),
                shape: BoxShape.circle,
                border: Border.all(
                  color: BkoTheme.onMedia.withValues(alpha: 0.18),
                  width: 1,
                ),
              ),
              child: Center(
                child: Icon(icon, size: 22, color: iconColor),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: BkoTheme.fontLato(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: BkoTheme.onMedia,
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

  const _ClipMediaFallback({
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
                'Lecture indisponible dans l’app',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: BkoTheme.onMedia,
                ),
              ),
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
