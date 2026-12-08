import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/utils/youtube_url_parser.dart';
import '../../core/routing/app_router.dart';
import '../shell/shell_providers.dart';
import 'full_audio_player_sheet.dart';
import 'video_platform_bridge.dart';
import 'youtube_player_widget.dart';

final videoPlayerLink = LayerLink();

/// Space reserved by the sheet. The actual player lives above the navigator.
class VideoPlayerSlot extends StatelessWidget {
  const VideoPlayerSlot({super.key});

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
        link: videoPlayerLink,
        child: LayoutBuilder(
            builder: (context, constraints) => SizedBox(
                  height: math.max(200.0, constraints.maxWidth * 9 / 16),
                  width: constraints.maxWidth,
                )),
      );
}

class VideoPlayerHost extends ConsumerStatefulWidget {
  final Widget child;
  const VideoPlayerHost({super.key, required this.child});

  @override
  ConsumerState<VideoPlayerHost> createState() => _VideoPlayerHostState();
}

class _VideoPlayerHostState extends ConsumerState<VideoPlayerHost> {
  final _floatingLink = LayerLink();
  late final OverlayEntry _entry;

  @override
  void initState() {
    super.initState();
    _entry = OverlayEntry(
        builder: (_) => _VideoPlayerSurface(
            floatingLink: _floatingLink, child: widget.child));
    VideoPlatformBridge.channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'pauseRequested') {
        ref.read(activeEpisodeProvider.notifier).pauseVideo();
      }
      if (mounted && call.method == 'pipChanged') {
        ref.read(nativeVideoPipProvider.notifier).state =
            call.arguments == true;
      }
    });
  }

  @override
  void dispose() {
    VideoPlatformBridge.channel.setMethodCallHandler(null);
    _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

class _VideoPlayerSurface extends ConsumerStatefulWidget {
  final Widget child;
  final LayerLink floatingLink;
  const _VideoPlayerSurface({required this.child, required this.floatingLink});

  @override
  ConsumerState<_VideoPlayerSurface> createState() =>
      _VideoPlayerSurfaceState();
}

class _VideoPlayerSurfaceState extends ConsumerState<_VideoPlayerSurface> {
  static const double _edgeMargin = 16.0;
  static const double _dragHandleHeight = 22.0;
  static const double _progressBarHeight = 2.5;
  static const double _controlsBarHeight = 54.0;

  Offset? _floatingOffset;
  bool _isDragging = false;

  Offset _clampOffset(
    Offset raw,
    Size screenSize,
    EdgeInsets padding,
    double width,
    double totalHeight,
  ) {
    const minX = _edgeMargin;
    final maxX = math.max(minX, screenSize.width - width - _edgeMargin);
    final minY = padding.top + 12.0;
    final maxY = math.max(
      minY,
      screenSize.height - padding.bottom - totalHeight - 92.0,
    );
    return Offset(
      raw.dx.clamp(minX, maxX),
      raw.dy.clamp(minY, maxY),
    );
  }

  Offset _defaultOffset(
    Size screenSize,
    EdgeInsets padding,
    double width,
    double totalHeight,
  ) {
    return _clampOffset(
      Offset(
        screenSize.width - width - _edgeMargin,
        screenSize.height - padding.bottom - totalHeight - 104.0,
      ),
      screenSize,
      padding,
      width,
      totalHeight,
    );
  }

  void _onDragStart(
    DragStartDetails details,
    Size screenSize,
    EdgeInsets padding,
    double width,
    double totalHeight,
  ) {
    setState(() {
      _isDragging = true;
      _floatingOffset ??=
          _defaultOffset(screenSize, padding, width, totalHeight);
    });
  }

  void _onDragUpdate(
    DragUpdateDetails details,
    Size screenSize,
    EdgeInsets padding,
    double width,
    double totalHeight,
  ) {
    final current = _floatingOffset ??
        _defaultOffset(screenSize, padding, width, totalHeight);
    setState(() {
      _floatingOffset = _clampOffset(
        current + details.delta,
        screenSize,
        padding,
        width,
        totalHeight,
      );
    });
  }

  void _onDragEnd(
    Size screenSize,
    EdgeInsets padding,
    double width,
    double totalHeight,
  ) {
    final current = _floatingOffset ??
        _defaultOffset(screenSize, padding, width, totalHeight);
    final centerX = current.dx + width / 2;
    final snapLeft = centerX < screenSize.width / 2;
    final snappedX = snapLeft
        ? _edgeMargin
        : math.max(_edgeMargin, screenSize.width - width - _edgeMargin);
    setState(() {
      _isDragging = false;
      _floatingOffset = _clampOffset(
        Offset(snappedX, current.dy),
        screenSize,
        padding,
        width,
        totalHeight,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(activeEpisodeProvider);
    final full = ref.watch(isFullPlayerOpenProvider);
    final pip = ref.watch(nativeVideoPipProvider);
    final inlineVideoEpisodeId = ref.watch(inlineVideoEpisodeIdProvider);
    final isHandledInline = !full &&
        !pip &&
        inlineVideoEpisodeId != null &&
        inlineVideoEpisodeId.isNotEmpty &&
        inlineVideoEpisodeId == active.episodeId;
    final visible =
        active.hasActiveEpisode && active.mode == 'VIDEO' && !isHandledInline;
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final youtube = YoutubeUrlParser.tryParseVideoId(active.videoUrl) != null;
    final width = pip
        ? size.width
        : (full
            ? math.min(size.width, 600.0) - 48
            : math.min(size.width - 32, youtube ? 344.0 : 256.0));
    final videoHeight =
        full || youtube ? math.max(200.0, width * 9 / 16) : width * 9 / 16;
    final chromeHeight =
        full || pip ? 0.0 : _dragHandleHeight + _progressBarHeight + _controlsBarHeight;
    final totalHeight = pip ? size.height : videoHeight + chromeHeight;
    final notifier = ref.read(activeEpisodeProvider.notifier);

    final floatingPos = !full && !pip
        ? _clampOffset(
            _floatingOffset ??
                _defaultOffset(size, padding, width, totalHeight),
            size,
            padding,
            width,
            totalHeight,
          )
        : Offset.zero;

    final progress = active.totalDuration > Duration.zero
        ? (active.currentPosition.inMilliseconds /
                active.totalDuration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;

    final glassBg = BkoTheme.getLiquidGlassBg(context).withValues(alpha: 0.96);
    final glassBorder = BkoTheme.getLiquidGlassBorder(context);
    final accent = BkoTheme.getAccent(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Keep navigation mounted when the Android activity enters PiP.
        Offstage(offstage: pip, child: widget.child),
        if (visible)
          AnimatedPositioned(
            duration: _isDragging ||
                    pip ||
                    MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            left: full && !pip ? 0 : (pip ? 0 : floatingPos.dx),
            top: full || pip ? 0 : floatingPos.dy,
            width: width,
            height: totalHeight,
            child: CompositedTransformFollower(
              link: full && !pip ? videoPlayerLink : widget.floatingLink,
              showWhenUnlinked: !full || pip,
              // A linked follower is only used for the full sheet.
              targetAnchor:
                  full && !pip ? Alignment.topLeft : Alignment.topLeft,
              followerAnchor:
                  full && !pip ? Alignment.topLeft : Alignment.topLeft,
              child: RepaintBoundary(
                key: const ValueKey('video-player-repaint'),
                child: Container(
                  key: const Key('video_player_host_surface'),
                  decoration: BoxDecoration(
                    color: BkoTheme.getBgSurfaceElevated(context),
                    borderRadius: BorderRadius.circular(pip ? 0 : 20),
                    border: full || pip
                        ? null
                        : Border.all(color: glassBorder, width: 1.2),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(pip ? 0 : 20),
                    child: Material(
                      color: Colors.transparent,
                      child: Column(
                        children: [
                          if (!full && !pip)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanStart: (d) => _onDragStart(
                                  d, size, padding, width, totalHeight),
                              onPanUpdate: (d) => _onDragUpdate(
                                  d, size, padding, width, totalHeight),
                              onPanEnd: (_) => _onDragEnd(
                                  size, padding, width, totalHeight),
                              child: Container(
                                height: _dragHandleHeight,
                                color: glassBg,
                                alignment: Alignment.center,
                                child: Container(
                                  width: 36,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: BkoTheme.getTextSecondary(context)
                                        .withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            ),
                          Expanded(
                            key: const ValueKey('video-player-expanded-slot'),
                            child: Stack(fit: StackFit.expand, children: [
                              BkoYoutubePlayerWidget(
                                key: ValueKey(active.videoUrl),
                                coverUrl: active.coverUrl,
                                videoUrl: active.videoUrl,
                                isPlaying:
                                    active.isPlaying || active.isBuffering,
                                startPosition: active.currentPosition,
                                videoSeekRequestId: active.videoSeekRequestId,
                                videoSeekTarget: active.videoSeekTarget,
                                playbackSpeed: active.playbackSpeed,
                                compact: !full || pip,
                                onProgressChanged: notifier.onVideoProgress,
                                onPlayingChanged: (playing) => notifier
                                    .onVideoStateChanged(isPlaying: playing),
                                onEnded: notifier.onVideoEnded,
                                onPlaybackError: notifier.onVideoError,
                              ),
                              if (!full && !pip)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Tooltip(
                                    message: 'Fermer',
                                    child: Semantics(
                                      button: true,
                                      label: 'Fermer le lecteur vidéo',
                                      child: Material(
                                        key: const Key(
                                            'floating_video_close_button'),
                                        color: BkoTheme.mediaScrim
                                            .withValues(alpha: 0.78),
                                        shape: CircleBorder(
                                          side: BorderSide(
                                            color: BkoTheme.onMedia
                                                .withValues(alpha: 0.22),
                                            width: 1,
                                          ),
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          onTap: notifier.stopAndClear,
                                          child: const SizedBox(
                                            width: 32,
                                            height: 32,
                                            child: Icon(
                                              IconsaxPlusLinear.close_circle,
                                              size: 18,
                                              color: BkoTheme.onMedia,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (full && !pip)
                                Positioned(
                                    top: 0,
                                    right: 0,
                                    child: IconButton.filled(
                                      tooltip: 'Réduire',
                                      style: IconButton.styleFrom(
                                          backgroundColor:
                                              BkoTheme.getBgSurfaceElevated(
                                                  context),
                                          foregroundColor:
                                              BkoTheme.getTextPrimary(context)),
                                      icon: const Icon(
                                          IconsaxPlusLinear.arrow_down_1),
                                      onPressed: () {
                                        appRouter.routerDelegate.navigatorKey
                                            .currentState
                                            ?.pop();
                                      },
                                    )),
                            ]),
                          ),
                          if (!full && !pip) ...[
                            SizedBox(
                              height: _progressBarHeight,
                              width: double.infinity,
                              child: Stack(
                                children: [
                                  Container(
                                    color: BkoTheme.getBorderSubtle(context),
                                  ),
                                  FractionallySizedBox(
                                    widthFactor: progress,
                                    child: Container(color: accent),
                                  ),
                                ],
                              ),
                            ),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanStart: (d) => _onDragStart(
                                  d, size, padding, width, totalHeight),
                              onPanUpdate: (d) => _onDragUpdate(
                                  d, size, padding, width, totalHeight),
                              onPanEnd: (_) => _onDragEnd(
                                  size, padding, width, totalHeight),
                              child: Container(
                                height: _controlsBarHeight,
                                color: glassBg,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () {
                                          final navContext = appRouter
                                              .routerDelegate
                                              .navigatorKey
                                              .currentContext;
                                          if (navContext != null) {
                                            FullAudioPlayerSheet.show(
                                                navContext);
                                          }
                                        },
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              active.title.isNotEmpty
                                                  ? active.title
                                                  : 'Bamako Podcast',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: BkoTheme.fontLato(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w800,
                                                color: BkoTheme.getTextPrimary(
                                                    context),
                                              ),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              active.showName.isNotEmpty
                                                  ? active.showName
                                                  : 'Vidéo en cours',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: BkoTheme.fontLato(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w500,
                                                color:
                                                    BkoTheme.getTextSecondary(
                                                        context),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _FloatingActionIconButton(
                                      tooltip:
                                          active.isPlaying ? 'Pause' : 'Lire',
                                      backgroundColor: accent,
                                      foregroundColor: BkoTheme.onBrand,
                                      icon: active.isPlaying
                                          ? IconsaxPlusBold.pause
                                          : IconsaxPlusBold.play,
                                      size: 34,
                                      iconSize: 16,
                                      onPressed: notifier.togglePlayPause,
                                    ),
                                    const SizedBox(width: 6),
                                    _FloatingActionIconButton(
                                      tooltip: 'Agrandir',
                                      backgroundColor:
                                          BkoTheme.getBgSurfaceElevated(
                                              context),
                                      foregroundColor:
                                          BkoTheme.getTextPrimary(context),
                                      icon: IconsaxPlusLinear.maximize_4,
                                      size: 32,
                                      iconSize: 16,
                                      onPressed: () {
                                        final navContext = appRouter
                                            .routerDelegate
                                            .navigatorKey
                                            .currentContext;
                                        if (navContext != null) {
                                          FullAudioPlayerSheet.show(navContext);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FloatingActionIconButton extends StatelessWidget {
  final String tooltip;
  final Color backgroundColor;
  final Color foregroundColor;
  final IconData icon;
  final double size;
  final double iconSize;
  final VoidCallback onPressed;

  const _FloatingActionIconButton({
    required this.tooltip,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: iconSize, color: foregroundColor),
          ),
        ),
      ),
    );
  }
}
