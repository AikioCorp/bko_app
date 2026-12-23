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
/// - Lit les `YOUTUBE_SHORT` via `youtube_player_iframe` et les `UPLOADED_VIDEO` via `video_player`.
/// - Précharge la page suivante via `nextCursor`.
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

class _ClipsFeedScreenState extends ConsumerState<ClipsFeedScreen> {
  static const int _clipsTabIndex = 2;

  PageController? _pageController;
  int _currentIndex = 0;
  bool _isScreenPaused = false;
  Timer? _viewTimer;
  ProviderSubscription<int>? _tabSubscription;

  bool get _isTabActive =>
      !widget.isShellTab ||
      ref.read(activeShellTabIndexProvider) == _clipsTabIndex;

  @override
  void initState() {
    super.initState();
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
  void dispose() {
    _viewTimer?.cancel();
    _tabSubscription?.close();
    _pageController?.dispose();
    super.dispose();
  }

  void _onTabEntered() {
    setState(() => _isScreenPaused = false);
    _pauseActivePodcastAudio();
    _loadInitialClips();
  }

  void _onTabExited() {
    _viewTimer?.cancel();
    setState(() => _isScreenPaused = true);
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

  Future<void> _loadInitialClips() async {
    _viewTimer?.cancel();
    final notifier = ref.read(clipsFeedProvider.notifier);
    final startIdx = await notifier.loadInitial(
      initialClipId: widget.initialClipId,
      podcastId: widget.podcastId,
      excludeSeen: true,
    );
    if (!mounted) return;

    final items = ref.read(clipsFeedProvider).items;
    final clampedIndex =
        items.isEmpty ? 0 : startIdx.clamp(0, items.length - 1);

    setState(() {
      _currentIndex = clampedIndex;
      _pageController?.dispose();
      _pageController = PageController(initialPage: clampedIndex);
    });

    if (items.isNotEmpty) {
      _scheduleMarkViewed(items[clampedIndex].id);
      _maybePreloadMore(clampedIndex, items.length);
    }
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
      _pageController?.dispose();
      _pageController = PageController(initialPage: clampedIndex);
    });

    if (items.isNotEmpty) {
      _scheduleMarkViewed(items[clampedIndex].id);
      _maybePreloadMore(clampedIndex, items.length);
    }
  }

  void _onPageChanged(int index) {
    final items = ref.read(clipsFeedProvider).items;
    if (index < 0 || index >= items.length) return;
    setState(() => _currentIndex = index);
    BkoHaptics.select();
    _scheduleMarkViewed(items[index].id);
    _maybePreloadMore(index, items.length);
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
    await context.push(route);
    if (mounted) {
      await _pauseActivePodcastAudio();
      if (mounted) {
        setState(() => _isScreenPaused = false);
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

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: BkoTheme.mediaBackground,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (feedState.isLoading && feedState.items.isEmpty)
              const Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: BkoTheme.goldAccent,
                ),
              )
            else if (feedState.allSeen)
              _AllSeenClipsView(
                totalAvailable: feedState.totalAvailable,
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
                  final isActive =
                      index == _currentIndex && !_isScreenPaused && isTabActive;
                  return _ClipSlideItem(
                    key: ValueKey('clip-${clip.id}'),
                    clip: clip,
                    isActive: isActive,
                    bottomInset: widget.isShellTab ? 96 : 18,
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

            // Barre supérieure flottante (bouton retour + titre + compteur réel)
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
                        Container(
                          key: const Key('clips_counter_badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: BkoTheme.mediaScrim.withValues(alpha: 0.56),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: BkoTheme.onMedia.withValues(alpha: 0.16),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            '${_currentIndex + 1} / ${feedState.displayTotal}',
                            style: BkoTheme.fontLato(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: BkoTheme.onMedia,
                            ),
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
  final double bottomInset;
  final VoidCallback onLike;
  final VoidCallback onShare;
  final VoidCallback onPrimaryCta;
  final VoidCallback? onTapPodcast;

  const _ClipSlideItem({
    super.key,
    required this.clip,
    required this.isActive,
    this.bottomInset = 18,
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

  YoutubePlayerController? _ytController;
  StreamSubscription<YoutubePlayerValue>? _ytSub;
  bool _ytFailed = false;

  bool _isPausedByUser = false;
  bool _showPauseFlash = false;
  Timer? _flashTimer;

  bool get _isYoutubeClip =>
      widget.clip.isYoutubeShort ||
      (widget.clip.resolvedYoutubeVideoId != null &&
          widget.clip.resolvedYoutubeVideoId!.isNotEmpty);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initMedia();
  }

  @override
  void didUpdateWidget(covariant _ClipSlideItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip.id != widget.clip.id) {
      _disposeMedia();
      _isPausedByUser = false;
      _initMedia();
      return;
    }

    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        if (!_isPausedByUser) {
          _playMedia();
        }
      } else {
        _pauseMedia();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _pauseMedia();
    } else if (state == AppLifecycleState.resumed &&
        widget.isActive &&
        !_isPausedByUser) {
      _playMedia();
    }
  }

  void _initMedia() {
    _videoFailed = false;
    _ytFailed = false;

    if (_isYoutubeClip) {
      final ytId = widget.clip.resolvedYoutubeVideoId;
      if (ytId == null || ytId.isEmpty) {
        _ytFailed = true;
        return;
      }
      final controller = YoutubePlayerController.fromVideoId(
        videoId: ytId,
        autoPlay: widget.isActive,
        params: const YoutubePlayerParams(
          origin: 'https://www.youtube-nocookie.com',
          showControls: false,
          showFullscreenButton: false,
          loop: true,
          mute: false,
          strictRelatedVideos: true,
          playsInline: true,
          pointerEvents: PointerEvents.none,
        ),
      );
      _ytController = controller;
      _ytSub = controller.listen((value) {
        if (!mounted) return;
        if (value.hasError && !_ytFailed) {
          setState(() => _ytFailed = true);
        } else if (value.playerState == PlayerState.ended &&
            widget.isActive &&
            !_isPausedByUser) {
          controller.seekTo(seconds: 0, allowSeekAhead: true);
          controller.playVideo();
        }
      });
    } else {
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
        if (!mounted || _videoController != controller) return;
        setState(() => _videoInitialized = true);
        if (widget.isActive && !_isPausedByUser) {
          await controller.play();
        }
      }).catchError((_) {
        if (!mounted || _videoController != controller) return;
        setState(() => _videoFailed = true);
      });
    }
  }

  void _playMedia() {
    if (_isYoutubeClip) {
      _ytController?.playVideo();
    } else if (_videoInitialized) {
      _videoController?.play();
    }
  }

  void _pauseMedia() {
    if (_isYoutubeClip) {
      _ytController?.pauseVideo();
    } else if (_videoInitialized) {
      _videoController?.pause();
    }
  }

  void _togglePlayPause() {
    if (!widget.isActive) return;
    BkoHaptics.light();
    setState(() {
      _isPausedByUser = !_isPausedByUser;
      _showPauseFlash = true;
    });
    if (_isPausedByUser) {
      _pauseMedia();
    } else {
      _playMedia();
    }
    _flashTimer?.cancel();
    if (!_isPausedByUser) {
      _flashTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) {
          setState(() => _showPauseFlash = false);
        }
      });
    }
  }

  void _disposeMedia() {
    _flashTimer?.cancel();
    _ytSub?.cancel();
    _ytSub = null;
    _ytController?.close();
    _ytController = null;

    _videoController?.dispose();
    _videoController = null;
    _videoInitialized = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeMedia();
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

  Widget _buildVideoSurface() {
    final thumbUrl = widget.clip.effectiveThumbnailUrl;

    if (_isYoutubeClip) {
      if (_ytFailed || _ytController == null) {
        return _ClipMediaFallback(
          thumbUrl: thumbUrl,
          youtubeVideoId: widget.clip.resolvedYoutubeVideoId,
        );
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          if (thumbUrl != null && thumbUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: thumbUrl,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) =>
                  const ColoredBox(color: BkoTheme.mediaBackground),
            ),
          Center(
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: YoutubePlayer(
                controller: _ytController!,
                aspectRatio: 9 / 16,
              ),
            ),
          ),
        ],
      );
    }

    if (_videoFailed) {
      return _ClipMediaFallback(thumbUrl: thumbUrl);
    }

    if (!_videoInitialized || _videoController == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          if (thumbUrl != null && thumbUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: thumbUrl,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) =>
                  const ColoredBox(color: BkoTheme.mediaBackground),
            ),
          const Center(
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: BkoTheme.goldAccent,
            ),
          ),
        ],
      );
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
        // Surface vidéo plein écran + tap pour pause/play
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _togglePlayPause,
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
        if (_isPausedByUser || _showPauseFlash)
          IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity: (_isPausedByUser || _showPauseFlash) ? 1.0 : 0.0,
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
                      _isPausedByUser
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

                // Colonne droite : J'aime & Partager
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
  final int totalAvailable;
  final VoidCallback onReplay;

  const _AllSeenClipsView({
    required this.totalAvailable,
    required this.onReplay,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = totalAvailable == 1
        ? 'Tu as déjà parcouru le clip disponible.'
        : 'Tu as déjà parcouru les $totalAvailable clips disponibles.';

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
