import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../../core/network/bko_api.dart';
import '../../../core/theme/bko_theme.dart';
import '../../../core/utils/html_entity_decoder.dart';
import '../../../core/widgets/bko_bounceable.dart';
import '../../../core/widgets/bko_haptics.dart';

/// Grille rapide 2 colonnes (4 à 6 petites cartes façon Spotify) en haut de l'accueil
/// pour accéder en 1 tap aux émissions récentes, suivies ou populaires.
class QuickShowsGrid extends StatelessWidget {
  final List<Map<String, dynamic>> shows;
  final void Function(Map<String, dynamic> show) onTapShow;

  const QuickShowsGrid({
    super.key,
    required this.shows,
    required this.onTapShow,
  });

  @override
  Widget build(BuildContext context) {
    // Garde un nombre pair équilibré sur 2 colonnes (6, 4 ou 2 cartes).
    final int visibleCount = shows.length >= 6
        ? 6
        : shows.length >= 4
            ? 4
            : shows.length >= 2
                ? 2
                : 0;
    if (visibleCount == 0) return const SizedBox.shrink();

    final visibleShows = shows.take(visibleCount).toList();
    final surface = BkoTheme.getBgSurface(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final accent = BkoTheme.getAccent(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final rows = <Widget>[];

    for (var i = 0; i < visibleShows.length; i += 2) {
      final left = visibleShows[i];
      final right = visibleShows[i + 1];
      rows.add(
        Row(
          children: [
            Expanded(
              child: _QuickShowCard(
                show: left,
                surface: surface,
                surfaceElevated: surfaceElevated,
                border: border,
                textPri: textPri,
                accent: accent,
                dpr: dpr,
                onTap: () {
                  BkoHaptics.light();
                  onTapShow(left);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickShowCard(
                show: right,
                surface: surface,
                surfaceElevated: surfaceElevated,
                border: border,
                textPri: textPri,
                accent: accent,
                dpr: dpr,
                onTap: () {
                  BkoHaptics.light();
                  onTapShow(right);
                },
              ),
            ),
          ],
        ),
      );
      if (i + 2 < visibleShows.length) {
        rows.add(const SizedBox(height: 8));
      }
    }

    return Padding(
      key: const Key('home_quick_shows_grid'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: rows,
      ),
    );
  }
}

class _QuickShowCard extends StatelessWidget {
  final Map<String, dynamic> show;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color textPri;
  final Color accent;
  final double dpr;
  final VoidCallback onTap;

  const _QuickShowCard({
    required this.show,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPri,
    required this.accent,
    required this.dpr,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final name = decodeHtmlEntities(show['name'], fallback: 'Émission');
    final cover =
        BkoApi.extractCoverUrl(show) ?? '${show['cover'] ?? ''}'.trim();

    return Semantics(
      button: true,
      label: name,
      child: BkoBounceable(
        onTap: onTap,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              SizedBox(
                width: 52,
                height: 52,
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
                        width: 52,
                        height: 52,
                        memCacheWidth: (52 * dpr).round(),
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
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: BkoTheme.fontLato(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      color: textPri,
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
