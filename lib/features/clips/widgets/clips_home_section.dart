import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/bko_bounceable.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../models/clip_model.dart';
import '../providers/clips_providers.dart';

/// Rangée horizontale « Clips » (cartes verticales 9:16) affichée sur l'accueil.
/// Se masque proprement lorsqu'aucun clip n'est disponible.
class ClipsHomeSection extends ConsumerWidget {
  const ClipsHomeSection({super.key});

  static const double _cardWidth = 136;
  static const double _cardHeight = 242; // 136 * 16 / 9 ≈ 241.8

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageAsync = ref.watch(homeClipsPageProvider);
    final page = pageAsync.asData?.value ?? ClipsPage.empty;
    final clips = page.items;
    if (clips.isEmpty) {
      return const SizedBox.shrink();
    }

    final textPri = BkoTheme.getTextPrimary(context);
    final accent = BkoTheme.getAccent(context);
    final badgeLabel = _buildCountBadgeLabel(page);

    return Column(
      key: const Key('home_clips_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Clips',
                      style: BkoTheme.fontPoppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        color: textPri,
                      ),
                    ),
                    if (badgeLabel != null) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          key: const Key('home_clips_count_badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: BkoTheme.getBgSurfaceElevated(context),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: BkoTheme.getBorderSubtle(context),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            badgeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: BkoTheme.fontLato(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: page.unseenTotal > 0 &&
                                      page.unseenTotal < page.totalAvailable
                                  ? accent
                                  : BkoTheme.getTextSecondary(context),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              BkoBounceable(
                onTap: () {
                  BkoHaptics.light();
                  context.go('/clips');
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Voir tout',
                        style: BkoTheme.fontLato(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        IconsaxPlusLinear.arrow_right_3,
                        size: 16,
                        color: accent,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: _cardHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: clips.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final clip = clips[index];
              return _ClipHomeCard(
                clip: clip,
                width: _cardWidth,
                height: _cardHeight,
                onTap: () {
                  BkoHaptics.light();
                  final uri = Uri(
                    path: '/clips',
                    queryParameters: {'start': clip.id},
                  );
                  context.go(uri.toString());
                },
              );
            },
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  static String? _buildCountBadgeLabel(ClipsPage page) {
    final available =
        page.totalAvailable > 0 ? page.totalAvailable : page.items.length;
    if (available <= 0) return null;
    if (page.unseenTotal > 0 && page.unseenTotal < available) {
      return '${page.unseenTotal} ${page.unseenTotal > 1 ? 'nouveaux' : 'nouveau'}';
    }
    return '$available ${available > 1 ? 'clips' : 'clip'}';
  }
}

class _ClipHomeCard extends StatelessWidget {
  final ClipModel clip;
  final double width;
  final double height;
  final VoidCallback onTap;

  const _ClipHomeCard({
    required this.clip,
    required this.width,
    required this.height,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);
    final thumbUrl = clip.effectiveThumbnailUrl;
    final durationLabel = clip.formattedDuration;
    final showName = clip.podcastName;
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return Semantics(
      button: true,
      label: showName.isNotEmpty ? '${clip.title}, $showName' : clip.title,
      child: BkoBounceable(
        onTap: onTap,
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: surfaceElevated,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Miniature 9:16 recadrée
              if (thumbUrl != null && thumbUrl.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: thumbUrl,
                  memCacheWidth: (width * dpr).round(),
                  fit: BoxFit.cover,
                  placeholder: (_, __) => ColoredBox(color: surfaceElevated),
                  errorWidget: (_, __, ___) => _ThumbnailFallback(
                    background: surfaceElevated,
                  ),
                )
              else
                _ThumbnailFallback(background: surfaceElevated),

              // Voile bas pour lisibilité du texte sur l'image
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.45, 1.0],
                    colors: [
                      Color(0x33000000),
                      Color(0x00000000),
                      Color(0xDD0B0B0B),
                    ],
                  ),
                ),
              ),

              // Icône lecture haut-gauche
              Positioned(
                top: 10,
                left: 10,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: BkoTheme.mediaScrim.withValues(alpha: 0.72),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: BkoTheme.onMedia.withValues(alpha: 0.22),
                      width: 1,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      IconsaxPlusBold.play,
                      size: 13,
                      color: BkoTheme.onMedia,
                    ),
                  ),
                ),
              ),

              // Badge durée haut-droite
              if (durationLabel != null)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: BkoTheme.mediaScrim.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      durationLabel,
                      style: BkoTheme.fontLato(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: BkoTheme.onMedia,
                      ),
                    ),
                  ),
                ),

              // Nom de l'émission (jaune Bamako Podcast) + titre max 2 lignes
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showName.isNotEmpty) ...[
                      Text(
                        showName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontLato(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: BkoTheme.goldAccent,
                        ),
                      ),
                      const SizedBox(height: 3),
                    ],
                    Text(
                      clip.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontPoppins(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: BkoTheme.onMedia,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThumbnailFallback extends StatelessWidget {
  final Color background;

  const _ThumbnailFallback({required this.background});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: background,
      child: Center(
        child: Icon(
          IconsaxPlusLinear.video_play,
          size: 32,
          color: BkoTheme.getAccent(context),
        ),
      ),
    );
  }
}
