import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/utils/html_entity_decoder.dart';

/// Descripteur visuel et de navigation d'une tuile Explorer (catégorie, langue
/// ou raccourci spécial). Partagé entre la grille Explorer et les pages dédiées
/// pour garantir une transition Hero et une identité visuelle cohérentes.
class ExploreTileDescriptor {
  final String title;
  final IconData icon;
  final Color startColor;
  final Color endColor;
  final String? categorySlug;
  final String? langCode;
  final String? sortOrder;
  final bool videoOnly;

  const ExploreTileDescriptor({
    required this.title,
    required this.icon,
    required this.startColor,
    required this.endColor,
    this.categorySlug,
    this.langCode,
    this.sortOrder,
    this.videoOnly = false,
  });

  bool get isCategory => categorySlug != null && categorySlug!.isNotEmpty;
  bool get isLanguage => langCode != null && langCode!.isNotEmpty;
  bool get isCharts => !isCategory && !isLanguage && sortOrder == 'popular';
  bool get isVideos => !isCategory && !isLanguage && videoOnly;
  bool get hasDedicatedCollection =>
      isCategory || isLanguage || isCharts || isVideos;

  String get heroTag {
    if (isCategory) return 'explore-hero-category-${categorySlug!.toLowerCase()}';
    if (isLanguage) return 'explore-hero-language-${langCode!.toLowerCase()}';
    if (isCharts) return 'explore-hero-charts';
    if (isVideos) return 'explore-hero-videos';
    return 'explore-hero-special-${title.toLowerCase()}';
  }

  String get favoriteKey {
    if (isCategory) return 'category:${categorySlug!.toLowerCase()}';
    if (isLanguage) return 'language:${langCode!.toLowerCase()}';
    if (isCharts) return 'special:charts';
    if (isVideos) return 'special:videos';
    return 'special:${title.toLowerCase()}';
  }
}

String normalizeExploreKey(String input) {
  return input
      .toLowerCase()
      .replaceAll(RegExp(r'[àáâãäå]'), 'a')
      .replaceAll(RegExp(r'[èéêë]'), 'e')
      .replaceAll(RegExp(r'[ìíîï]'), 'i')
      .replaceAll(RegExp(r'[òóôõö]'), 'o')
      .replaceAll(RegExp(r'[ùúûü]'), 'u')
      .replaceAll('ç', 'c');
}

String resolveCategorySlugFromList(
  List<dynamic> categories,
  List<String> keywords,
  String fallbackSlug,
) {
  for (final cat in categories.whereType<Map>()) {
    final slug = '${cat['slug'] ?? ''}'.trim();
    final name = normalizeExploreKey('${cat['name'] ?? ''}');
    final normSlug = normalizeExploreKey(slug);
    if (slug.isEmpty) continue;
    for (final kw in keywords) {
      if (normSlug.contains(kw) || name.contains(kw)) {
        return slug;
      }
    }
  }
  return fallbackSlug;
}

String languageDisplayName(String code, {List<dynamic> languages = const []}) {
  final lower = code.trim().toLowerCase();
  for (final l in languages.whereType<Map>()) {
    final c = '${l['code'] ?? ''}'.trim().toLowerCase();
    if (c == lower) {
      final name = decodeHtmlEntities(l['name']).trim();
      if (name.isNotEmpty) return name;
    }
  }
  switch (lower) {
    case 'bm':
      return 'Bamanakan';
    case 'fr':
      return 'Français';
    case 'en':
      return 'English';
    case 'ff':
      return 'Fulfulde';
    case 'ar':
      return 'Arabe';
    default:
      return code.toUpperCase();
  }
}

class _PaletteSpec {
  final List<String> keywords;
  final Color startColor;
  final Color endColor;
  final IconData icon;

  const _PaletteSpec({
    required this.keywords,
    required this.startColor,
    required this.endColor,
    required this.icon,
  });
}

const List<_PaletteSpec> _categoryPalettes = [
  _PaletteSpec(
    keywords: ['actualit', 'media', 'news', 'info'],
    startColor: Color(0xFFDC2626),
    endColor: Color(0xFF991B1B),
    icon: IconsaxPlusBold.global,
  ),
  _PaletteSpec(
    keywords: ['business', 'econom', 'entrepren', 'finance'],
    startColor: Color(0xFF059669),
    endColor: Color(0xFF065F46),
    icon: IconsaxPlusBold.briefcase,
  ),
  _PaletteSpec(
    keywords: ['culture', 'societ', 'art'],
    startColor: Color(0xFF7C3AED),
    endColor: Color(0xFF4C1D95),
    icon: IconsaxPlusBold.music_filter,
  ),
  _PaletteSpec(
    keywords: ['educat', 'savoir', 'format', 'science'],
    startColor: Color(0xFF2563EB),
    endColor: Color(0xFF1E3A8A),
    icon: IconsaxPlusBold.book_1,
  ),
  _PaletteSpec(
    keywords: ['sport', 'foot'],
    startColor: Color(0xFFEA580C),
    endColor: Color(0xFF9A3412),
    icon: IconsaxPlusBold.cup,
  ),
  _PaletteSpec(
    keywords: ['relig', 'spirit', 'islam', 'coran', 'foi'],
    startColor: Color(0xFF0F766E),
    endColor: Color(0xFF134E4A),
    icon: IconsaxPlusBold.moon,
  ),
  _PaletteSpec(
    keywords: ['tech', 'numer', 'digital', 'innov'],
    startColor: Color(0xFF0284C7),
    endColor: Color(0xFF0C4A6E),
    icon: IconsaxPlusBold.cpu,
  ),
  _PaletteSpec(
    keywords: ['humour', 'comed', 'divertiss', 'rire'],
    startColor: Color(0xFFDB2777),
    endColor: Color(0xFF831843),
    icon: IconsaxPlusBold.emoji_happy,
  ),
  _PaletteSpec(
    keywords: ['sante', 'bien-etre', 'bienetre', 'medecin'],
    startColor: Color(0xFF16A34A),
    endColor: Color(0xFF14532D),
    icon: IconsaxPlusBold.health,
  ),
  _PaletteSpec(
    keywords: ['histoir', 'patrimoin'],
    startColor: Color(0xFFB45309),
    endColor: Color(0xFF78350F),
    icon: IconsaxPlusBold.scroll,
  ),
];

const List<(Color, Color, IconData)> _fallbackPalettes = [
  (Color(0xFF0891B2), Color(0xFF155E75), IconsaxPlusBold.discover_1),
  (Color(0xFFC026D3), Color(0xFF701A75), IconsaxPlusBold.microphone_2),
  (Color(0xFF16A34A), Color(0xFF14532D), IconsaxPlusBold.headphone),
  (Color(0xFF9333EA), Color(0xFF581C87), IconsaxPlusBold.radio),
];

ExploreTileDescriptor resolveCategoryTileDescriptor(
  String slug, {
  String? nameOverride,
  List<dynamic> categories = const [],
}) {
  final cleanSlug = slug.trim();
  String displayName = (nameOverride ?? '').trim();
  if (displayName.isEmpty) {
    for (final cat in categories.whereType<Map>()) {
      if ('${cat['slug'] ?? ''}'.trim().toLowerCase() ==
          cleanSlug.toLowerCase()) {
        displayName = decodeHtmlEntities(cat['name']).trim();
        break;
      }
    }
  }
  if (displayName.isEmpty) {
    displayName = cleanSlug
        .split('-')
        .where((s) => s.isNotEmpty)
        .map((s) => '${s[0].toUpperCase()}${s.substring(1)}')
        .join(' ');
  }

  final norm = '${normalizeExploreKey(cleanSlug)} ${normalizeExploreKey(displayName)}';
  for (final spec in _categoryPalettes) {
    for (final kw in spec.keywords) {
      if (norm.contains(kw)) {
        return ExploreTileDescriptor(
          title: displayName,
          icon: spec.icon,
          startColor: spec.startColor,
          endColor: spec.endColor,
          categorySlug: cleanSlug,
        );
      }
    }
  }

  final fallback =
      _fallbackPalettes[cleanSlug.hashCode.abs() % _fallbackPalettes.length];
  return ExploreTileDescriptor(
    title: displayName,
    icon: fallback.$3,
    startColor: fallback.$1,
    endColor: fallback.$2,
    categorySlug: cleanSlug,
  );
}

ExploreTileDescriptor resolveLanguageTileDescriptor(
  String code, {
  String? nameOverride,
  List<dynamic> languages = const [],
}) {
  final lower = code.trim().toLowerCase();
  final displayName = (nameOverride != null && nameOverride.trim().isNotEmpty)
      ? nameOverride.trim()
      : languageDisplayName(lower, languages: languages);

  switch (lower) {
    case 'bm':
      return ExploreTileDescriptor(
        title: displayName,
        icon: IconsaxPlusBold.translate,
        startColor: const Color(0xFFB45309),
        endColor: const Color(0xFF78350F),
        langCode: lower,
      );
    case 'fr':
      return ExploreTileDescriptor(
        title: displayName,
        icon: IconsaxPlusBold.message_text_1,
        startColor: const Color(0xFF4F46E5),
        endColor: const Color(0xFF312E81),
        langCode: lower,
      );
    case 'en':
      return ExploreTileDescriptor(
        title: displayName,
        icon: IconsaxPlusBold.language_square,
        startColor: const Color(0xFF0D9488),
        endColor: const Color(0xFF115E59),
        langCode: lower,
      );
    default:
      final fallback =
          _fallbackPalettes[lower.hashCode.abs() % _fallbackPalettes.length];
      return ExploreTileDescriptor(
        title: displayName,
        icon: IconsaxPlusBold.translate,
        startColor: fallback.$1,
        endColor: fallback.$2,
        langCode: lower,
      );
  }
}

ExploreTileDescriptor resolveChartsTileDescriptor() {
  return const ExploreTileDescriptor(
    title: 'Classements',
    icon: IconsaxPlusBold.crown_1,
    startColor: Color(0xFFD97706),
    endColor: Color(0xFF92400E),
    sortOrder: 'popular',
  );
}

ExploreTileDescriptor resolveVideosTileDescriptor() {
  return const ExploreTileDescriptor(
    title: 'Vidéo',
    icon: IconsaxPlusBold.video_play,
    startColor: Color(0xFFE11D48),
    endColor: Color(0xFF9F1239),
    videoOnly: true,
  );
}

/// Construit la liste complète des tuiles affichées sur la grille Explorer.
List<ExploreTileDescriptor> buildExploreTiles({
  required List<dynamic> categories,
  required List<dynamic> languages,
}) {
  final curated = <ExploreTileDescriptor>[
    resolveChartsTileDescriptor(),
    resolveVideosTileDescriptor(),
    ExploreTileDescriptor(
      title: 'Actualité & Médias',
      icon: IconsaxPlusBold.global,
      startColor: const Color(0xFFDC2626),
      endColor: const Color(0xFF991B1B),
      categorySlug: resolveCategorySlugFromList(
          categories, ['actualit', 'media', 'news', 'info'], 'actualite-medias'),
    ),
    ExploreTileDescriptor(
      title: 'Business',
      icon: IconsaxPlusBold.briefcase,
      startColor: const Color(0xFF059669),
      endColor: const Color(0xFF065F46),
      categorySlug: resolveCategorySlugFromList(
          categories, ['business', 'econom', 'entrepren', 'finance'], 'business'),
    ),
    ExploreTileDescriptor(
      title: 'Culture & Société',
      icon: IconsaxPlusBold.music_filter,
      startColor: const Color(0xFF7C3AED),
      endColor: const Color(0xFF4C1D95),
      categorySlug: resolveCategorySlugFromList(
          categories, ['culture', 'societ', 'art'], 'culture-societe'),
    ),
    ExploreTileDescriptor(
      title: 'Éducation',
      icon: IconsaxPlusBold.book_1,
      startColor: const Color(0xFF2563EB),
      endColor: const Color(0xFF1E3A8A),
      categorySlug: resolveCategorySlugFromList(
          categories, ['educat', 'savoir', 'format', 'science'], 'education'),
    ),
    ExploreTileDescriptor(
      title: 'Sport',
      icon: IconsaxPlusBold.cup,
      startColor: const Color(0xFFEA580C),
      endColor: const Color(0xFF9A3412),
      categorySlug: resolveCategorySlugFromList(
          categories, ['sport', 'foot'], 'sport'),
    ),
    resolveLanguageTileDescriptor('bm', languages: languages),
    resolveLanguageTileDescriptor('fr', languages: languages),
    resolveLanguageTileDescriptor('en', languages: languages),
  ];

  final coveredSlugs = curated
      .map((t) => t.categorySlug)
      .whereType<String>()
      .map((s) => s.toLowerCase())
      .toSet();

  for (final cat in categories.whereType<Map>()) {
    final slug = '${cat['slug'] ?? ''}'.trim();
    final name = decodeHtmlEntities(cat['name']).trim();
    if (slug.isEmpty || name.isEmpty) continue;
    if (coveredSlugs.contains(slug.toLowerCase())) continue;
    coveredSlugs.add(slug.toLowerCase());
    curated.add(resolveCategoryTileDescriptor(
      slug,
      nameOverride: name,
      categories: categories,
    ));
  }

  final coveredLangs = curated
      .map((t) => t.langCode)
      .whereType<String>()
      .map((s) => s.toLowerCase())
      .toSet();

  for (final lang in languages.whereType<Map>()) {
    final code = '${lang['code'] ?? ''}'.trim().toLowerCase();
    final name = decodeHtmlEntities(lang['name']).trim();
    if (code.isEmpty || name.isEmpty) continue;
    if (coveredLangs.contains(code)) continue;
    coveredLangs.add(code);
    curated.add(resolveLanguageTileDescriptor(
      code,
      nameOverride: name,
      languages: languages,
    ));
  }

  return curated;
}
