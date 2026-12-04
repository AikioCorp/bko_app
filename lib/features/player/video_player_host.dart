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

class _VideoPlayerSurface extends ConsumerWidget {
  final Widget child;
  final LayerLink floatingLink;
  const _VideoPlayerSurface({required this.child, required this.floatingLink});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeEpisodeProvider);
    final full = ref.watch(isFullPlayerOpenProvider);
    final pip = ref.watch(nativeVideoPipProvider);
    final visible = active.hasActiveEpisode && active.mode == 'VIDEO';
    final size = MediaQuery.sizeOf(context);
    final youtube = YoutubeUrlParser.tryParseVideoId(active.videoUrl) != null;
    final width = pip
        ? size.width
        : (full
            ? math.min(size.width, 600.0) - 48
            : math.min(size.width - 32, youtube ? 356.0 : 240.0));
    final videoHeight =
        full || youtube ? math.max(200.0, width * 9 / 16) : width * 9 / 16;
    final notifier = ref.read(activeEpisodeProvider.notifier);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Keep navigation mounted when the Android activity enters PiP.
        Offstage(offstage: pip, child: child),
        if (visible)
          AnimatedPositioned(
            duration: pip || MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            right: full && !pip ? null : (pip ? 0 : 16),
            left: full && !pip ? 0 : null,
            top: full || pip ? 0 : null,
            bottom:
                full || pip ? null : MediaQuery.paddingOf(context).bottom + 160,
            width: width,
            height: pip ? size.height : videoHeight + (full ? 0 : 48),
            child: CompositedTransformFollower(
              link: full && !pip ? videoPlayerLink : floatingLink,
              showWhenUnlinked: !full || pip,
              // A linked follower is only used for the full sheet.
              targetAnchor:
                  full && !pip ? Alignment.topLeft : Alignment.bottomRight,
              followerAnchor:
                  full && !pip ? Alignment.topLeft : Alignment.bottomRight,
              child: RepaintBoundary(
                key: const ValueKey('video-player-repaint'),
                child: Material(
                  color: BkoTheme.getBgSurfaceElevated(context),
                  borderRadius: BorderRadius.circular(pip ? 0 : 16),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Expanded(
                        child: Stack(fit: StackFit.expand, children: [
                          BkoYoutubePlayerWidget(
                            key: ValueKey(active.videoUrl),
                            coverUrl: active.coverUrl,
                            videoUrl: active.videoUrl,
                            isPlaying: active.isPlaying || active.isBuffering,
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
                      if (!full && !pip)
                        Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              IconButton(
                                  tooltip: active.isPlaying ? 'Pause' : 'Lire',
                                  icon: Icon(active.isPlaying
                                      ? IconsaxPlusBold.pause
                                      : IconsaxPlusBold.play),
                                  onPressed: notifier.togglePlayPause),
                              IconButton(
                                  tooltip: 'Agrandir',
                                  icon:
                                      const Icon(IconsaxPlusLinear.maximize_4),
                                  onPressed: () {
                                    final context = appRouter.routerDelegate
                                        .navigatorKey.currentContext;
                                    if (context != null) {
                                      FullAudioPlayerSheet.show(context);
                                    }
                                  }),
                              IconButton(
                                  tooltip: 'Fermer',
                                  icon: const Icon(
                                      IconsaxPlusLinear.close_circle),
                                  onPressed: notifier.stopAndClear),
                            ]),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
