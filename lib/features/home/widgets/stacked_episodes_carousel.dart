import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../../core/network/bko_api.dart';
import '../../../core/theme/bko_theme.dart';
import '../../../core/utils/episode_publication_formatter.dart';
import '../../../core/utils/html_entity_decoder.dart';
import '../../../core/widgets/bko_bounceable.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../../shell/shell_providers.dart';
import 'episode_actions_sheet.dart';

/// Carrousel paginé horizontal de colonnes de 3 épisodes empilés
/// (style Apple Podcasts « Épisodes populaires > »).
class StackedEpisodesCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final void Function(
    Map<String, dynamic> episode,
    Map<String, dynamic>? attribution,
  ) onPlay;

  const StackedEpisodesCarousel({
    super.key,
    required this.items,
    required this.onPlay,
  });

  @override
  State<StackedEpisodesCarousel> createState() =>
      _StackedEpisodesCarouselState();
}

class _StackedEpisodesCarouselState extends State<StackedEpisodesCarousel> {
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.88);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _extractEpisode(Map<String, dynamic> item) {
    if (item['episode'] is Map) {
      return Map<String, dynamic>.from(item['episode'] as Map);
    }
    return item;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();

    const int rowsPerColumn = 3;
    final int pageCount = (widget.items.length / rowsPerColumn).ceil();
    final int visibleRows = math.min(widget.items.length, rowsPerColumn);
    final double scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final double rowHeight = (62 + 12 * scale).clamp(72.0, 108.0);
    final double totalHeight =
        visibleRows * rowHeight + math.max(0, visibleRows - 1) * 1.0;

    return SizedBox(
      key: const Key('stacked_episodes_carousel'),
      height: totalHeight,
      child: PageView.builder(
        controller: _pageController,
        padEnds: false,
        itemCount: pageCount,
        itemBuilder: (context, pageIndex) {
          final start = pageIndex * rowsPerColumn;
          final end = math.min(start + rowsPerColumn, widget.items.length);
          final columnItems = widget.items.sublist(start, end);
          final isFirst = pageIndex == 0;
          final isLast = pageIndex == pageCount - 1;

          return Padding(
            padding: EdgeInsets.only(
              left: isFirst ? 20 : 12,
              right: isLast ? 20 : 4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < columnItems.length; i++) ...[
                  _StackedEpisodeRow(
                    episode: _extractEpisode(columnItems[i]),
                    attribution: columnItems[i]['attribution'] is Map
                        ? Map<String, dynamic>.from(
                            columnItems[i]['attribution'] as Map)
                        : null,
                    rowHeight: rowHeight,
                    onPlay: widget.onPlay,
                  ),
                  if (i < columnItems.length - 1)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 68,
                      color: BkoTheme.getBorderSubtle(context)
                          .withValues(alpha: 0.6),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StackedEpisodeRow extends ConsumerWidget {
  final Map<String, dynamic> episode;
  final Map<String, dynamic>? attribution;
  final double rowHeight;
  final void Function(
    Map<String, dynamic> episode,
    Map<String, dynamic>? attribution,
  ) onPlay;

  const _StackedEpisodeRow({
    required this.episode,
    required this.attribution,
    required this.rowHeight,
    required this.onPlay,
  });

  String _metaLine() {
    final published = formatEpisodePublication(episode);
    final durationSeconds = (episode['durationSeconds'] as num?)?.toInt() ?? 0;
    final durationLabel =
        durationSeconds > 0 ? '${(durationSeconds / 60).round()} min' : '';
    final podcastName = decodeHtmlEntities(
      episode['podcast']?['name'] ?? episode['showName'],
    ).trim();

    if (published.isNotEmpty) {
      return [
        published,
        if (durationLabel.isNotEmpty) durationLabel,
      ].join(' · ');
    }
    return [
      if (podcastName.isNotEmpty) podcastName,
      if (durationLabel.isNotEmpty) durationLabel,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final accent = BkoTheme.getAccent(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    final episodeId = '${episode['id'] ?? ''}';
    final isPlaying = ref.watch(activeEpisodeProvider.select((active) =>
        active.hasActiveEpisode &&
        active.episodeId == episodeId &&
        active.isPlaying));

    final title = decodeHtmlEntities(episode['title'], fallback: 'Épisode');
    final meta = _metaLine();
    final cover = BkoApi.extractCoverUrl(episode) ??
        '${episode['cover'] ?? episode['podcast']?['cover'] ?? ''}'.trim();

    return SizedBox(
      height: rowHeight,
      child: GestureDetector(
        onLongPress: () {
          BkoHaptics.light();
          EpisodeActionsSheet.show(context, episode);
        },
        child: Row(
          children: [
            Expanded(
              child: BkoBounceable(
                onTap: () {
                  BkoHaptics.light();
                  onPlay(episode, attribution);
                },
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        children: [
                          SizedBox(
                            width: 56,
                            height: 56,
                            child: cover.isEmpty
                                ? ColoredBox(
                                    color: surfaceElevated,
                                    child: Center(
                                      child: Icon(
                                        IconsaxPlusLinear.microphone_2,
                                        size: 20,
                                        color: accent,
                                      ),
                                    ),
                                  )
                                : CachedNetworkImage(
                                    imageUrl: cover,
                                    width: 56,
                                    height: 56,
                                    memCacheWidth: (56 * dpr).round(),
                                    fit: BoxFit.cover,
                                    placeholder: (_, __) => ColoredBox(
                                      color: surfaceElevated,
                                    ),
                                    errorWidget: (_, __, ___) => ColoredBox(
                                      color: surfaceElevated,
                                      child: Center(
                                        child: Icon(
                                          IconsaxPlusLinear.microphone_2,
                                          size: 20,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                          if (isPlaying)
                            Positioned.fill(
                              child: ColoredBox(
                                color: BkoTheme.mediaBackground
                                    .withValues(alpha: 0.45),
                                child: const Center(
                                  child: Icon(
                                    IconsaxPlusBold.pause,
                                    size: 18,
                                    color: BkoTheme.goldAccent,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: BkoTheme.fontLato(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.22,
                              color: isPlaying ? accent : textPri,
                            ),
                          ),
                          if (meta.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BkoTheme.fontLato(
                                fontSize: 11.5,
                                color: textSec,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Plus d\'options',
              onPressed: () {
                BkoHaptics.light();
                EpisodeActionsSheet.show(context, episode);
              },
              icon: Icon(
                IconsaxPlusLinear.more,
                size: 18,
                color: textSec,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              splashRadius: 20,
            ),
          ],
        ),
      ),
    );
  }
}
