import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../../core/local_discovery.dart';
import '../../../core/theme/bko_theme.dart';

class InterestPrompt extends ConsumerWidget {
  final List<dynamic> categories;
  const InterestPrompt({super.key, required this.categories});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(localDiscoveryProvider);
    final available = categories.whereType<Map>().toList();
    final options = available.isNotEmpty
        ? available.take(6).toList()
        : const [
            {'name': 'Culture', 'slug': 'culture'},
            {'name': 'Sport', 'slug': 'sport'},
            {'name': 'Société', 'slug': 'societe'},
            {'name': 'Sciences', 'slug': 'sciences'},
            {'name': 'Histoires', 'slug': 'histoires'},
            {'name': 'Musique', 'slug': 'musique'},
          ];
    final visible = local.loaded && !local.dismissed && options.isNotEmpty;
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !visible
          ? const SizedBox.shrink()
          : Container(
              margin: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
              decoration: BoxDecoration(
                color: BkoTheme.getBgSurface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: BkoTheme.getBorderSubtle(context)),
              ),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text("Qu'est-ce qui t'intéresse ?",
                              style: BkoTheme.fontLato(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: BkoTheme.getTextPrimary(context)))),
                      IconButton(
                          tooltip: 'Masquer les thèmes',
                          onPressed: local.dismiss,
                          icon: Icon(IconsaxPlusLinear.close_square,
                              color: BkoTheme.getTextSecondary(context)),
                          constraints: const BoxConstraints(
                              minWidth: 48, minHeight: 48)),
                    ]),
                    SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                            children: options
                                .map((category) => Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: ActionChip(
                                      label: Text(
                                          '${category['name'] ?? category['slug'] ?? ''}'),
                                      labelStyle: BkoTheme.fontLato(
                                          color: BkoTheme.getAccent(context)),
                                      backgroundColor:
                                          BkoTheme.getBgSurfaceElevated(
                                              context),
                                      side: BorderSide(
                                          color: BkoTheme.getBorderSubtle(
                                              context)),
                                      onPressed: () => local.choose([
                                        for (final key in [
                                          'id',
                                          'slug',
                                          'name'
                                        ])
                                          if (category[key] != null)
                                            '${category[key]}',
                                      ],
                                          topic:
                                              '${category['slug'] ?? category['id'] ?? category['name'] ?? ''}'),
                                    )))
                                .toList())),
                  ]),
            ),
    );
  }
}
