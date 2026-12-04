import '../../../core/widgets/episode_publication_label.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../../core/network/bko_api.dart';
import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/bko_bounceable.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../../shell/shell_providers.dart';

class HeroBannerSlider extends ConsumerStatefulWidget {
  final List<dynamic> slides;
  final Function(Map<String, dynamic> ep) onPlay;

  const HeroBannerSlider({
    super.key,
    required this.slides,
    required this.onPlay,
  });

  @override
  ConsumerState<HeroBannerSlider> createState() => _HeroBannerSliderState();
}

class _HeroBannerSliderState extends ConsumerState<HeroBannerSlider>
    with WidgetsBindingObserver {
  late final PageController _pageController;
  int _currentIndex = 0;
  Timer? _autoSlideTimer;
  bool _isUserInteracting = false;
  bool _foreground = true;

  String _slideId(dynamic slide) {
    if (slide is! Map) return '';
    final episode = slide['episode'] is Map ? slide['episode'] as Map : slide;
    return episode['id']?.toString() ?? '';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageController = PageController();
    _startAutoSlide();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoSlideTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
  }

  @override
  void didUpdateWidget(covariant HeroBannerSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.slides.map(_slideId).join(',');
    final newIds = widget.slides.map(_slideId).join(',');
    if (oldIds == newIds) return;
    final currentId = oldWidget.slides.isNotEmpty
        ? _slideId(oldWidget
            .slides[_currentIndex.clamp(0, oldWidget.slides.length - 1)])
        : '';
    final retainedIndex =
        widget.slides.indexWhere((s) => _slideId(s) == currentId);
    _currentIndex = retainedIndex >= 0 ? retainedIndex : 0;
    _isUserInteracting = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pageController.hasClients && widget.slides.isNotEmpty) {
        _pageController.jumpToPage(_currentIndex);
      }
      _startAutoSlide();
    });
  }

  void _startAutoSlide() {
    _autoSlideTimer?.cancel();
    if (widget.slides.length <= 1) return;
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 7), (timer) {
      if (_isUserInteracting || !mounted || !_foreground) return;
      if (!TickerMode.valuesOf(context).enabled ||
          MediaQuery.of(context).disableAnimations ||
          GoRouterState.of(context).uri.path != '/' ||
          ModalRoute.of(context)?.isCurrent == false ||
          widget.slides.length <= 1) {
        return;
      }
      if (_pageController.hasClients) {
        final nextIndex = (_currentIndex + 1) % widget.slides.length;
        _pageController.animateToPage(
          nextIndex,
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeInOutCubic,
        );
      }
    });
  }

  String _cleanText(String? input, {int max = 140}) {
    if (input == null || input.isEmpty) return '';
    String t = input
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'&#39;|&#x27;|&apos;'), "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'https?:\/\/\S+'), '')
        .replaceAll(RegExp(r'[-_=]{4,}'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.length > max) {
      t = '${t.substring(0, max).trimRight()}…';
    }
    return t;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.slides.isEmpty) return const SizedBox.shrink();

    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Column(children: [
      SizedBox(
        height: 156 + 106 * (scale - 1),
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification is ScrollStartNotification &&
                notification.dragDetails != null) {
              _isUserInteracting = true;
            } else if (notification is ScrollEndNotification) {
              _isUserInteracting = false;
            }
            return false;
          },
          child: PageView.builder(
            controller: _pageController,
            itemCount: widget.slides.length,
            onPageChanged: (index) => setState(() => _currentIndex = index),
            itemBuilder: (context, index) {
              final slide = widget.slides[index] as Map;
              final ep = Map<String, dynamic>.from(
                  slide['episode'] is Map ? slide['episode'] : slide);
              final podcast =
                  ep['podcast'] is Map ? ep['podcast'] as Map : null;
              final cover = BkoApi.extractCoverUrl(ep) ?? '';
              final current = ref.watch(activeEpisodeProvider);
              final isCurrent = current.hasActiveEpisode &&
                  current.episodeId == ep['id']?.toString();
              final playing = isCurrent && current.isPlaying;
              final loading = isCurrent && current.isLoading;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: BkoTheme.getBgSurface(context),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BkoBounceable(
                      onTap: () => widget.onPlay(ep),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: SizedBox(
                          width: 88,
                          height: 88,
                          child: cover.isEmpty
                              ? ColoredBox(
                                  color: BkoTheme.getBgSurfaceElevated(context),
                                  child: Icon(IconsaxPlusLinear.microphone_2,
                                      size: 24,
                                      color: BkoTheme.getAccent(context)))
                              : CachedNetworkImage(
                                  imageUrl: cover,
                                  fit: BoxFit.cover,
                                  placeholder: (_, url) => ColoredBox(
                                      color: BkoTheme.getBgSurfaceElevated(
                                          context)),
                                  errorWidget: (_, url, error) => ColoredBox(
                                      color: BkoTheme.getBgSurfaceElevated(
                                          context),
                                      child: Icon(
                                          IconsaxPlusLinear.microphone_2,
                                          color: BkoTheme.getAccent(context)))),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_cleanText(ep['title'], max: 90),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: BkoTheme.fontPoppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  height: 1.3,
                                  color: BkoTheme.getTextPrimary(context))),
                          EpisodePublicationLabel(episode: ep),
                          const SizedBox(height: 4),
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Text('${podcast?['name'] ?? ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: BkoTheme.fontPoppins(
                                            fontSize: 11,
                                            color: BkoTheme.getTextSecondary(
                                                context))),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Center(
                                    child: IconButton.filled(
                                      tooltip: loading
                                          ? 'Chargement'
                                          : playing
                                              ? 'Pause'
                                              : 'Lire',
                                      style: IconButton.styleFrom(
                                        backgroundColor:
                                            BkoTheme.getPrimaryButtonBg(
                                                context),
                                        foregroundColor:
                                            BkoTheme.getPrimaryButtonText(
                                                context),
                                        minimumSize: const Size(32, 32),
                                        maximumSize: const Size(32, 32),
                                        padding: EdgeInsets.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                      ),
                                      onPressed: () {
                                        BkoHaptics.light();
                                        widget.onPlay(ep);
                                      },
                                      icon: loading
                                          ? SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: BkoTheme
                                                      .getPrimaryButtonText(
                                                          context)))
                                          : Icon(
                                              playing
                                                  ? IconsaxPlusLinear.pause
                                                  : IconsaxPlusLinear.play,
                                              size: 15),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
      if (widget.slides.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                widget.slides.length,
                (index) => Semantics(
                    label: 'Suggestion ${index + 1}',
                    selected: index == _currentIndex,
                    button: true,
                    child: GestureDetector(
                        onTap: () => _pageController.animateToPage(index,
                            duration: const Duration(milliseconds: 400),
                            curve: Curves.easeInOutCubic),
                        child: SizedBox(
                            width: 32,
                            height: 32,
                            child: Center(
                                child: AnimatedContainer(
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeOutCubic,
                              width: index == _currentIndex ? 16 : 4,
                              height: 4,
                              decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  color: index == _currentIndex
                                      ? BkoTheme.getTextPrimary(context)
                                      : BkoTheme.getTextMuted(context)),
                            ))))),
              )),
        ),
    ]);
  }
}
