import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../../core/network/bko_api.dart';
import '../../../core/theme/bko_theme.dart';
import '../../../core/utils/html_entity_decoder.dart';
import '../../../core/widgets/bko_bounceable.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../../../core/widgets/episode_publication_label.dart';
import '../../shell/shell_providers.dart';

class HeroBannerSlider extends ConsumerStatefulWidget {
  final List<dynamic> slides;
  final Function(Map<String, dynamic> ep) onPlay;
  final Function(Map<String, dynamic> slide)? onOpen;
  final int refreshToken;

  const HeroBannerSlider({
    super.key,
    required this.slides,
    required this.onPlay,
    this.onOpen,
    this.refreshToken = 0,
  });

  /// Résout la route de détail d'un slide « Pour toi » :
  /// - vers la fiche de l'épisode (`/podcasts/:podcastSlug/episodes/:episodeSlug`)
  ///   lorsqu'un épisode et son émission sont identifiés ;
  /// - sinon vers la fiche de l'émission (`/podcasts/:podcastSlug`).
  static String? resolveDetailRoute(Map slide) {
    final rawEpisode = slide['episode'] is Map
        ? Map<String, dynamic>.from(slide['episode'] as Map)
        : null;
    final rawPodcast = slide['podcast'] is Map
        ? Map<String, dynamic>.from(slide['podcast'] as Map)
        : null;

    if (rawEpisode != null) {
      final epPodcast = rawEpisode['podcast'] is Map
          ? Map<String, dynamic>.from(rawEpisode['podcast'] as Map)
          : rawPodcast;
      final podcastSlug = (epPodcast?['slug'] ??
              rawEpisode['podcastSlug'] ??
              slide['podcastSlug'] ??
              '')
          .toString()
          .trim();
      final episodeSlug = (rawEpisode['slug'] ?? '').toString().trim();
      if (podcastSlug.isNotEmpty && episodeSlug.isNotEmpty) {
        return '/podcasts/${Uri.encodeComponent(podcastSlug)}/episodes/${Uri.encodeComponent(episodeSlug)}';
      }
      if (podcastSlug.isNotEmpty) {
        return '/podcasts/${Uri.encodeComponent(podcastSlug)}';
      }
      return null;
    }

    if (rawPodcast != null) {
      final podcastSlug = (rawPodcast['slug'] ?? '').toString().trim();
      if (podcastSlug.isNotEmpty) {
        return '/podcasts/${Uri.encodeComponent(podcastSlug)}';
      }
      return null;
    }

    // Slide passé directement comme map d'épisode ou d'émission
    final nestedPodcast = slide['podcast'] is Map ? slide['podcast'] as Map : null;
    final podcastSlug =
        (nestedPodcast?['slug'] ?? slide['podcastSlug'] ?? '').toString().trim();
    final itemSlug = (slide['slug'] ?? '').toString().trim();
    if (podcastSlug.isNotEmpty && itemSlug.isNotEmpty) {
      return '/podcasts/${Uri.encodeComponent(podcastSlug)}/episodes/${Uri.encodeComponent(itemSlug)}';
    }
    if (podcastSlug.isNotEmpty) {
      return '/podcasts/${Uri.encodeComponent(podcastSlug)}';
    }
    if (itemSlug.isNotEmpty) {
      return '/podcasts/${Uri.encodeComponent(itemSlug)}';
    }
    return null;
  }

  @override
  ConsumerState<HeroBannerSlider> createState() => _HeroBannerSliderState();
}

class _HeroBannerSliderState extends ConsumerState<HeroBannerSlider>
    with WidgetsBindingObserver {
  static const double _carouselViewportFraction = 0.87;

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
    _pageController =
        PageController(viewportFraction: _carouselViewportFraction);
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
    final refreshed = widget.refreshToken != oldWidget.refreshToken;
    final oldIds = oldWidget.slides.map(_slideId).join(',');
    final newIds = widget.slides.map(_slideId).join(',');
    if (!refreshed && oldIds == newIds) return;
    if (refreshed) {
      _currentIndex = 0;
    } else {
      final currentId = oldWidget.slides.isNotEmpty
          ? _slideId(oldWidget
              .slides[_currentIndex.clamp(0, oldWidget.slides.length - 1)])
          : '';
      final retainedIndex =
          widget.slides.indexWhere((s) => _slideId(s) == currentId);
      _currentIndex = retainedIndex >= 0 ? retainedIndex : 0;
    }
    _isUserInteracting = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pageController.hasClients && widget.slides.length > 1) {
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
    String t = decodeHtmlEntities(input.replaceAll(RegExp(r'<[^>]+>'), ' '))
        .replaceAll(RegExp(r'https?:\/\/\S+'), '')
        .replaceAll(RegExp(r'[-_=]{4,}'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.length > max) {
      t = '${t.substring(0, max).trimRight()}…';
    }
    return t;
  }

  String _extractCategoryName(Map slide, Map<String, dynamic> ep, Map? podcast) {
    String? pick(dynamic raw) {
      if (raw is String && raw.trim().isNotEmpty) {
        return decodeHtmlEntities(raw).trim();
      }
      if (raw is Map) {
        final name = raw['name'] ?? raw['label'] ?? raw['title'];
        if (name is String && name.trim().isNotEmpty) {
          return decodeHtmlEntities(name).trim();
        }
      }
      return null;
    }

    String? pickFromTopics(dynamic rawTopics) {
      if (rawTopics is! List || rawTopics.isEmpty) return null;
      for (final item in rawTopics) {
        if (item is Map) {
          final nested = pick(item['topic']) ?? pick(item);
          if (nested != null && nested.isNotEmpty) return nested;
        } else {
          final direct = pick(item);
          if (direct != null && direct.isNotEmpty) return direct;
        }
      }
      return null;
    }

    return pick(ep['category']) ??
        pick(ep['categoryName']) ??
        pick(podcast?['category']) ??
        pick(podcast?['categoryName']) ??
        pickFromTopics(ep['topics']) ??
        pickFromTopics(podcast?['topics']) ??
        pick(slide['label']) ??
        'Sélection';
  }

  String _formatMetaLine(Map<String, dynamic> ep, Map? podcast) {
    final showName =
        decodeHtmlEntities(podcast?['name'] ?? ep['showName']).trim();
    final durationSeconds = (ep['durationSeconds'] as num?)?.toInt() ?? 0;
    final durationLabel =
        durationSeconds > 0 ? '${(durationSeconds / 60).round()} min' : '';
    return [
      if (showName.isNotEmpty) showName,
      if (durationLabel.isNotEmpty) durationLabel,
    ].join(' · ');
  }

  Widget _buildCard(BuildContext context, int index, double cardHeight) {
    final slide = widget.slides[index] as Map;
    final hasEpisodeMap = slide['episode'] is Map;
    final ep = Map<String, dynamic>.from(
      hasEpisodeMap
          ? slide['episode'] as Map
          : (slide['podcast'] is Map && slide['title'] == null
              ? slide['podcast'] as Map
              : slide),
    );
    final podcast = ep['podcast'] is Map
        ? ep['podcast'] as Map
        : (slide['podcast'] is Map ? slide['podcast'] as Map : null);
    final cover = BkoApi.extractCoverUrl(ep) ?? '';
    final isVideo = BkoApi.extractVideoUrl(ep) != null;

    final current = ref.watch(activeEpisodeProvider);
    final isCurrent =
        current.hasActiveEpisode && current.episodeId == ep['id']?.toString();
    final playing = isCurrent && current.isPlaying;
    final loading = isCurrent && current.isLoading;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = BkoTheme.getBgSurface(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final borderSubtle = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    final isEven = index.isEven;
    final gradientStart = isDark
        ? Color.lerp(surfaceElevated, BkoTheme.goldAccent, isEven ? 0.14 : 0.08)!
        : Color.lerp(surface, BkoTheme.goldAccent, isEven ? 0.12 : 0.07)!;
    final gradientMid = isDark
        ? Color.lerp(surfaceElevated, surface, 0.45)!
        : Color.lerp(surface, surfaceElevated, 0.35)!;
    final cardBorder = isDark
        ? Color.lerp(borderSubtle, BkoTheme.goldAccent, isEven ? 0.24 : 0.16)!
        : Color.lerp(borderSubtle, BkoTheme.goldAccent, isEven ? 0.45 : 0.30)!;

    final categoryLabel = _extractCategoryName(slide, ep, podcast);
    final title = _cleanText(
      ep['title']?.toString() ?? ep['name']?.toString() ?? podcast?['name']?.toString(),
      max: 96,
    );
    final rawMetaLine = _formatMetaLine(ep, podcast);
    final metaLine = rawMetaLine == title ? '' : rawMetaLine;

    void triggerPlay() {
      BkoHaptics.light();
      widget.onPlay(ep);
    }

    void openDetails() {
      BkoHaptics.light();
      if (widget.onOpen != null) {
        widget.onOpen!(Map<String, dynamic>.from(slide));
        return;
      }
      final route = HeroBannerSlider.resolveDetailRoute(slide);
      if (route != null && route.isNotEmpty) {
        GoRouter.maybeOf(context)?.push(route);
      }
    }

    return Semantics(
      container: true,
      label: '$categoryLabel, $title',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: openDetails,
        child: Container(
          key: Key('hero_slide_card_$index'),
          height: cardHeight,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: cardBorder, width: 1),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [gradientStart, gradientMid, surface],
              stops: const [0.0, 0.52, 1.0],
            ),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BkoBounceable(
                        onTap: openDetails,
                        child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: borderSubtle,
                            width: 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(15),
                          child: SizedBox(
                            width: 96,
                            height: 96,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                cover.isEmpty
                                    ? ColoredBox(
                                        color: surfaceElevated,
                                        child: Center(
                                          child: Icon(
                                            IconsaxPlusLinear.microphone_2,
                                            size: 28,
                                            color: accent,
                                          ),
                                        ),
                                      )
                                    : CachedNetworkImage(
                                        imageUrl: cover,
                                        fit: BoxFit.cover,
                                        memCacheWidth: (96 * dpr).round(),
                                        placeholder: (_, __) =>
                                            ColoredBox(color: surfaceElevated),
                                        errorWidget: (_, __, ___) => ColoredBox(
                                          color: surfaceElevated,
                                          child: Center(
                                            child: Icon(
                                              IconsaxPlusLinear.microphone_2,
                                              size: 28,
                                              color: accent,
                                            ),
                                          ),
                                        ),
                                      ),
                                if (playing)
                                  ColoredBox(
                                    color: BkoTheme.mediaBackground
                                        .withValues(alpha: 0.42),
                                    child: const Center(
                                      child: Icon(
                                        IconsaxPlusBold.pause,
                                        size: 22,
                                        color: BkoTheme.goldAccent,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? BkoTheme.goldAccent.withValues(alpha: 0.16)
                                  : BkoTheme.goldAccent,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: isDark
                                    ? BkoTheme.goldAccent.withValues(alpha: 0.32)
                                    : BkoTheme.goldAccent,
                              ),
                            ),
                            child: Text(
                              categoryLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BkoTheme.fontPoppins(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                height: 1.25,
                                color: isDark
                                    ? BkoTheme.goldAccent
                                    : BkoTheme.onBrand,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: BkoTheme.fontPoppins(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              height: 1.24,
                              letterSpacing: -0.2,
                              color: textPri,
                            ),
                          ),
                          if (metaLine.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Text(
                              metaLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BkoTheme.fontLato(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                height: 1.25,
                                color: textSec,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                EpisodePublicationLabel(episode: ep),
              ],
            ),
            Row(
              children: [
                Semantics(
                  button: true,
                  label: loading
                      ? 'Chargement'
                      : playing
                          ? 'Pause'
                          : 'Écouter',
                  child: BkoBounceable(
                    onTap: triggerPlay,
                    child: Container(
                      key: Key('hero_listen_pill_$index'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: BkoTheme.goldAccent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (loading)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: BkoTheme.onBrand,
                              ),
                            )
                          else
                            Icon(
                              playing
                                  ? IconsaxPlusBold.pause
                                  : IconsaxPlusBold.play,
                              size: 14,
                              color: BkoTheme.onBrand,
                            ),
                          const SizedBox(width: 7),
                          Text(
                            loading
                                ? 'Chargement'
                                : playing
                                    ? 'En lecture'
                                    : 'Écouter',
                            maxLines: 1,
                            softWrap: false,
                            style: BkoTheme.fontPoppins(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                              color: BkoTheme.onBrand,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (isVideo) ...[
                  const SizedBox(width: 10),
                  Tooltip(
                    message: 'Épisode vidéo',
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: surfaceElevated,
                        shape: BoxShape.circle,
                        border: Border.all(color: borderSubtle),
                      ),
                      child: Icon(
                        IconsaxPlusLinear.video_play,
                        size: 14,
                        color: textSec,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.slides.isEmpty) return const SizedBox.shrink();

    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final cardHeight = (206 + 112 * (scale - 1)).clamp(206.0, 320.0);
    final isSingle = widget.slides.length == 1;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isSingle)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _buildCard(context, 0, cardHeight),
          )
        else
          SizedBox(
            height: cardHeight,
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
                key: const Key('hero_banner_page_view'),
                controller: _pageController,
                padEnds: false,
                itemCount: widget.slides.length,
                onPageChanged: (index) => setState(() => _currentIndex = index),
                itemBuilder: (context, index) {
                  final isFirst = index == 0;
                  final isLast = index == widget.slides.length - 1;
                  return Padding(
                    padding: EdgeInsets.only(
                      left: isFirst ? 20 : 12,
                      right: isLast ? 20 : 0,
                    ),
                    child: _buildCard(context, index, cardHeight),
                  );
                },
              ),
            ),
          ),
        if (widget.slides.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                widget.slides.length,
                (index) => Semantics(
                  label: 'Suggestion ${index + 1}',
                  selected: index == _currentIndex,
                  button: true,
                  child: GestureDetector(
                    onTap: () => _pageController.animateToPage(
                      index,
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeInOutCubic,
                    ),
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          width: index == _currentIndex ? 18 : 5,
                          height: 4,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            color: index == _currentIndex
                                ? BkoTheme.goldAccent
                                : BkoTheme.getTextMuted(context)
                                    .withValues(alpha: 0.45),
                          ),
                        ),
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
