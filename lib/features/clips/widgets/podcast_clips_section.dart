import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../models/clip_model.dart';
import '../../../core/widgets/skeleton_loaders.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../providers/clips_providers.dart';
import 'clips_home_section.dart';

/// Clips d'une émission (page émission). Vide = section masquée.
final podcastClipsProvider =
    FutureProvider.family<List<ClipModel>, String>((ref, podcastId) async {
  final service = ref.watch(clipsServiceProvider);
  final page = await service.fetchClips(limit: 12, podcastId: podcastId);
  if (page.requestFailed) throw StateError('Clips indisponibles');
  return page.items;
});

class PodcastClipsSection extends ConsumerWidget {
  final String podcastId;

  const PodcastClipsSection({super.key, required this.podcastId});

  static const double _cardWidth = 120;
  static const double _cardHeight = 214;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (podcastId.trim().isEmpty) return const SizedBox.shrink();
    final result = ref.watch(podcastClipsProvider(podcastId));
    if (result.isLoading && !result.hasValue) {
      return SizedBox(height: _cardHeight, child: ListView.separated(
        scrollDirection: Axis.horizontal, itemCount: 4,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, __) => const BkoSkeletonBox(width: _cardWidth)));
    }
    if (result.hasError && !result.hasValue) {
      return ListTile(leading: const Icon(IconsaxPlusLinear.warning_2),
        title: const Text('Clips indisponibles'), trailing: TextButton(
          onPressed: () => ref.invalidate(podcastClipsProvider(podcastId)), child: const Text('Réessayer')));
    }
    final clips = result.valueOrNull ?? const <ClipModel>[];
    if (clips.isEmpty) return const SizedBox.shrink();

    return Column(
      key: const Key('podcast_clips_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(
          'CLIPS',
          style: BkoTheme.fontLato(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
            color: BkoTheme.getAccent(context),
          ),
        ), TextButton(onPressed: () => context.push(Uri(path: '/podcast-clips', queryParameters: {
          'start': clips.first.id, 'podcastId': podcastId,
        }).toString()), child: const Text('Voir tout'))]),
        const SizedBox(height: 12),
        SizedBox(
          height: _cardHeight + 8 + 2 * MediaQuery.textScalerOf(context).scale(14) * 1.4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: clips.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final clip = clips[i];
              void openClip() {
                BkoHaptics.light();
                context.push(Uri(path: '/podcast-clips', queryParameters: {
                  'start': clip.id, 'podcastId': podcastId,
                }).toString());
              }
              return SizedBox(width: _cardWidth, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Hero(tag: 'podcast-clip-${clip.id}', child: ClipThumbCard(
                clip: clip,
                width: _cardWidth,
                height: _cardHeight,
                showFormatBadge: true,
                externalTitle: true, onTap: openClip,
              )), const SizedBox(height: 6),
              GestureDetector(onTap: openClip, child: Text(clip.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, height: 1.3, color: BkoTheme.getTextPrimary(context)))),
              ]));
            },
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }
}
