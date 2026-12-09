import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/utils/episode_publication_formatter.dart';
import '../../core/utils/html_entity_decoder.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/skeleton_loaders.dart';
import '../shell/shell_providers.dart';
import 'explore_favorites_provider.dart';
import 'explore_tiles_config.dart';

enum ExploreCollectionKind { category, language, charts, videos }

/// Page dédiée façon Apple Podcasts pour une catégorie (`/explore/category/:slug`),
/// une langue (`/explore/language/:code`), les classements (`/explore/charts`)
/// ou les vidéos (`/explore/videos`).
///
/// Toutes les sections sont dérivées exclusivement des vraies données renvoyées
/// par l'API : aucune section vide ni remplissage artificiel n'est affiché.
class ExploreCollectionScreen extends ConsumerStatefulWidget {
  final ExploreCollectionKind kind;
  final String identifier;
  final ExploreTileDescriptor? initialTile;

  const ExploreCollectionScreen({
    super.key,
    required this.kind,
    required this.identifier,
    this.initialTile,
  });

  const ExploreCollectionScreen.category({
    super.key,
    required String slug,
    this.initialTile,
  })  : kind = ExploreCollectionKind.category,
        identifier = slug;

  const ExploreCollectionScreen.language({
    super.key,
    required String code,
    this.initialTile,
  })  : kind = ExploreCollectionKind.language,
        identifier = code;

  const ExploreCollectionScreen.charts({
    super.key,
    this.initialTile,
  })  : kind = ExploreCollectionKind.charts,
        identifier = 'charts';

  const ExploreCollectionScreen.videos({
    super.key,
    this.initialTile,
  })  : kind = ExploreCollectionKind.videos,
        identifier = 'videos';

  @override
  ConsumerState<ExploreCollectionScreen> createState() =>
      _ExploreCollectionScreenState();
}

class _ExploreCollectionScreenState
    extends ConsumerState<ExploreCollectionScreen> {
  bool _isLoading = true;
  String? _errorMessage;

  List<Map<String, dynamic>> _popularPodcasts = const [];
  List<Map<String, dynamic>> _recentPodcasts = const [];
  List<Map<String, dynamic>> _trendingPodcasts = const [];
  List<Map<String, dynamic>> _popularEpisodes = const [];
  List<Map<String, dynamic>> _recentEpisodes = const [];
  List<Map<String, dynamic>> _videoEpisodes = const [];
  List<dynamic> _allCategories = const [];
  List<dynamic> _allLanguages = const [];

  @override
  void initState() {
    super.initState();
    _loadCollectionData();
  }

  @override
  void didUpdateWidget(covariant ExploreCollectionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind ||
        oldWidget.identifier != widget.identifier) {
      _loadCollectionData();
    }
  }

  ExploreTileDescriptor _resolveDescriptor() {
    if (widget.initialTile != null) {
      // Si /explore a renvoyé un nom officiel plus précis, on l'utilise tout en
      // conservant exactement la même couleur, icône et heroTag.
      if (widget.kind == ExploreCollectionKind.category &&
          _allCategories.isNotEmpty) {
        final resolved = resolveCategoryTileDescriptor(
          widget.identifier,
          categories: _allCategories,
        );
        return ExploreTileDescriptor(
          title: resolved.title,
          icon: widget.initialTile!.icon,
          startColor: widget.initialTile!.startColor,
          endColor: widget.initialTile!.endColor,
          categorySlug: widget.identifier,
        );
      }
      return widget.initialTile!;
    }
    switch (widget.kind) {
      case ExploreCollectionKind.category:
        return resolveCategoryTileDescriptor(
          widget.identifier,
          categories: _allCategories,
        );
      case ExploreCollectionKind.language:
        return resolveLanguageTileDescriptor(
          widget.identifier,
          languages: _allLanguages,
        );
      case ExploreCollectionKind.charts:
        return resolveChartsTileDescriptor();
      case ExploreCollectionKind.videos:
        return resolveVideosTileDescriptor();
    }
  }

  List<Map<String, dynamic>> _extractList(dynamic raw) {
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (raw is Map && raw['data'] is List) {
      return (raw['data'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  Future<void> _loadCollectionData({bool forceRefresh = false}) async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      if (widget.kind == ExploreCollectionKind.charts) {
        await _loadChartsData(forceRefresh: forceRefresh);
        return;
      }
      if (widget.kind == ExploreCollectionKind.videos) {
        await _loadVideosData(forceRefresh: forceRefresh);
        return;
      }

      final isCat = widget.kind == ExploreCollectionKind.category;
      final idParam = Uri.encodeQueryComponent(widget.identifier);

      final podcastsPopularPath = isCat
          ? '/podcasts?category=$idParam&sort=popular&limit=30&hasContent=true'
          : '/podcasts?language=$idParam&sort=popular&limit=40&hasContent=true';
      final podcastsRecentPath = isCat
          ? '/podcasts?category=$idParam&sort=recent&limit=20&hasContent=true'
          : '/podcasts?language=$idParam&sort=recent&limit=20&hasContent=true';
      final episodesPopularPath = isCat
          ? '/episodes/catalog?category=$idParam&sort=popular&limit=30'
          : '/episodes/catalog?lang=$idParam&sort=popular&limit=30';
      final episodesRecentPath = isCat
          ? '/episodes/catalog?category=$idParam&sort=recent&limit=20'
          : '/episodes/catalog?lang=$idParam&sort=recent&limit=20';

      final results = await Future.wait<dynamic>([
        BkoApi.get(podcastsPopularPath, bypassCache: forceRefresh)
            .catchError((_) => null),
        BkoApi.get(podcastsRecentPath, bypassCache: forceRefresh)
            .catchError((_) => null),
        BkoApi.get(episodesPopularPath, bypassCache: forceRefresh)
            .catchError((_) => null),
        BkoApi.get(episodesRecentPath, bypassCache: forceRefresh)
            .catchError((_) => null),
        BkoApi.get('/explore', bypassCache: forceRefresh)
            .catchError((_) => null),
      ]);

      if (!mounted) return;

      final popPodcasts = _extractList(results[0]);
      final recPodcasts = _extractList(results[1]);
      final popEpisodes = _extractList(results[2]);
      final recEpisodes = _extractList(results[3]);
      final exploreRaw = results[4];

      final seenVideoIds = <String>{};
      final videos = <Map<String, dynamic>>[];
      for (final ep in [...popEpisodes, ...recEpisodes]) {
        final id = '${ep['id'] ?? ep['slug'] ?? ''}';
        if (id.isNotEmpty && seenVideoIds.contains(id)) continue;
        if (BkoApi.extractVideoUrl(ep) != null) {
          if (id.isNotEmpty) seenVideoIds.add(id);
          videos.add(ep);
        }
      }

      List<dynamic> categories = _allCategories;
      List<dynamic> languages = _allLanguages;
      if (exploreRaw is Map) {
        categories = (exploreRaw['categories'] as List?) ?? categories;
        languages = (exploreRaw['languages'] as List?) ?? languages;
      }

      final allFailed = results[0] == null &&
          results[1] == null &&
          results[2] == null &&
          results[3] == null;

      setState(() {
        _popularPodcasts = popPodcasts;
        _recentPodcasts = recPodcasts;
        _trendingPodcasts = const [];
        _popularEpisodes = popEpisodes;
        _recentEpisodes = recEpisodes;
        _videoEpisodes = videos;
        _allCategories = categories;
        _allLanguages = languages;
        _errorMessage =
            allFailed ? 'Impossible de charger cette sélection.' : null;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Impossible de charger cette sélection.';
        _isLoading = false;
      });
    }
  }

  int _followerCountOf(Map<String, dynamic> pod) {
    final direct = (pod['followersCount'] as num?)?.toInt();
    if (direct != null) return direct;
    final nested = (pod['_count']?['followers'] as num?)?.toInt() ??
        (pod['_count']?['subscriptions'] as num?)?.toInt();
    return nested ?? 0;
  }

  Future<void> _loadChartsData({bool forceRefresh = false}) async {
    final results = await Future.wait<dynamic>([
      BkoApi.get('/podcasts?sort=popular&limit=30&hasContent=true',
              bypassCache: forceRefresh)
          .catchError((_) => null),
      BkoApi.get('/episodes/catalog?sort=popular&limit=30',
              bypassCache: forceRefresh)
          .catchError((_) => null),
      BkoApi.get('/trending?country=all', bypassCache: forceRefresh)
          .catchError((_) => null),
      BkoApi.get('/podcasts?sort=recent&limit=20&hasContent=true',
              bypassCache: forceRefresh)
          .catchError((_) => null),
      BkoApi.get('/explore', bypassCache: forceRefresh)
          .catchError((_) => null),
    ]);

    if (!mounted) return;

    final popPodcasts = _extractList(results[0]);
    final popEpisodes = _extractList(results[1]);
    final rawTrending = _extractList(results[2]);
    final recPodcasts = _extractList(results[3]);
    final exploreRaw = results[4];

    // Tendances / Les plus suivies : priorité à /trending, complété par les
    // émissions les plus suivies (triées par abonnés si renseigné) sans doublon.
    final trending = <Map<String, dynamic>>[];
    final seenTrending = <String>{};
    for (final item in rawTrending) {
      final hasPodcastShape =
          '${item['name'] ?? ''}'.trim().isNotEmpty && item['podcast'] == null;
      if (!hasPodcastShape) continue;
      final key = '${item['id'] ?? item['slug'] ?? ''}';
      if (key.isNotEmpty && !seenTrending.add(key)) continue;
      trending.add(item);
    }

    if (trending.isEmpty) {
      final combined = <Map<String, dynamic>>[];
      final seen = <String>{};
      for (final pod in [...popPodcasts, ...recPodcasts]) {
        final key = '${pod['id'] ?? pod['slug'] ?? ''}';
        if (key.isNotEmpty && !seen.add(key)) continue;
        combined.add(pod);
      }
      final withFollowers =
          combined.where((p) => _followerCountOf(p) > 0).toList();
      if (withFollowers.isNotEmpty) {
        withFollowers
            .sort((a, b) => _followerCountOf(b).compareTo(_followerCountOf(a)));
        trending.addAll(withFollowers);
      } else {
        trending.addAll(recPodcasts.isNotEmpty ? recPodcasts : popPodcasts);
      }
    }

    List<dynamic> categories = _allCategories;
    List<dynamic> languages = _allLanguages;
    if (exploreRaw is Map) {
      categories = (exploreRaw['categories'] as List?) ?? categories;
      languages = (exploreRaw['languages'] as List?) ?? languages;
    }

    final allFailed = results[0] == null &&
        results[1] == null &&
        results[2] == null &&
        results[3] == null;

    setState(() {
      _popularPodcasts = popPodcasts;
      _recentPodcasts = recPodcasts;
      _trendingPodcasts = trending;
      _popularEpisodes = popEpisodes;
      _recentEpisodes = const [];
      _videoEpisodes = const [];
      _allCategories = categories;
      _allLanguages = languages;
      _errorMessage =
          allFailed ? 'Impossible de charger les classements.' : null;
      _isLoading = false;
    });
  }

  Future<void> _loadVideosData({bool forceRefresh = false}) async {
    final results = await Future.wait<dynamic>([
      BkoApi.get('/episodes/catalog?hasVideo=true&sort=popular&limit=40',
              bypassCache: forceRefresh)
          .catchError((_) => null),
      BkoApi.get('/episodes/catalog?hasVideo=true&sort=recent&limit=30',
              bypassCache: forceRefresh)
          .catchError((_) => null),
      BkoApi.get('/podcasts?sort=popular&limit=50&hasContent=true',
              bypassCache: forceRefresh)
          .catchError((_) => null),
      BkoApi.get('/explore', bypassCache: forceRefresh)
          .catchError((_) => null),
    ]);

    if (!mounted) return;

    final rawPopVideos = _extractList(results[0]);
    final rawRecVideos = _extractList(results[1]);
    final allPopPodcasts = _extractList(results[2]);
    final exploreRaw = results[3];

    // Filtrage strict sur la présence réelle d'une source vidéo exploitable.
    final popVideos = rawPopVideos
        .where((ep) => BkoApi.extractVideoUrl(ep) != null)
        .toList();
    final recVideos = rawRecVideos
        .where((ep) => BkoApi.extractVideoUrl(ep) != null)
        .toList();

    // Index des émissions complètes (avec catégories, langue, _count...) pour
    // enrichir les émissions dérivées des épisodes vidéo.
    final podcastById = <String, Map<String, dynamic>>{};
    final podcastBySlug = <String, Map<String, dynamic>>{};
    for (final p in allPopPodcasts) {
      final id = '${p['id'] ?? ''}'.trim();
      final slug = '${p['slug'] ?? ''}'.trim().toLowerCase();
      if (id.isNotEmpty) podcastById[id] = p;
      if (slug.isNotEmpty) podcastBySlug[slug] = p;
    }

    // Top Émissions Vidéo : émissions uniques extraites des vrais épisodes vidéo.
    final videoShows = <Map<String, dynamic>>[];
    final seenShows = <String>{};
    for (final ep in [...popVideos, ...recVideos]) {
      final rawPod = ep['podcast'];
      if (rawPod is! Map) continue;
      final podMap = Map<String, dynamic>.from(rawPod);
      final id = '${podMap['id'] ?? ep['podcastId'] ?? ''}'.trim();
      final slug = '${podMap['slug'] ?? ''}'.trim().toLowerCase();
      final key = id.isNotEmpty ? id : slug;
      if (key.isEmpty || !seenShows.add(key)) continue;

      final enriched = podcastById[id] ?? podcastBySlug[slug];
      if (enriched != null) {
        videoShows.add(enriched);
      } else {
        // Rattacher aussi la catégorie directe de l'épisode si le podcast n'en
        // embarque pas encore.
        if (podMap['categories'] == null && ep['category'] is Map) {
          podMap['categories'] = [
            {'category': ep['category']},
          ];
        }
        videoShows.add(podMap);
      }
    }

    List<dynamic> categories = _allCategories;
    List<dynamic> languages = _allLanguages;
    if (exploreRaw is Map) {
      categories = (exploreRaw['categories'] as List?) ?? categories;
      languages = (exploreRaw['languages'] as List?) ?? languages;
    }

    final allFailed = results[0] == null && results[1] == null;

    setState(() {
      _popularPodcasts = videoShows;
      _recentPodcasts = const [];
      _trendingPodcasts = const [];
      _popularEpisodes = popVideos;
      _recentEpisodes = recVideos;
      _videoEpisodes = popVideos.isNotEmpty ? popVideos : recVideos;
      _allCategories = categories;
      _allLanguages = languages;
      _errorMessage = allFailed ? 'Impossible de charger les vidéos.' : null;
      _isLoading = false;
    });
  }

  /// Regroupe les émissions d'une page langue par leurs vraies catégories actives.
  List<_CategoryGroup> _buildActiveCategoryGroups() {
    final groups = <String, _CategoryGroup>{};
    final seenPodInCat = <String, Set<String>>{};

    for (final pod in _popularPodcasts) {
      final podId = '${pod['id'] ?? pod['slug'] ?? ''}';
      final rawCats = pod['categories'];
      if (rawCats is! List) continue;
      for (final entry in rawCats) {
        Map? catMap;
        if (entry is Map && entry['category'] is Map) {
          catMap = entry['category'] as Map;
        } else if (entry is Map && entry['slug'] != null) {
          catMap = entry;
        }
        if (catMap == null) continue;
        final slug = '${catMap['slug'] ?? ''}'.trim();
        final name = decodeHtmlEntities(catMap['name']).trim();
        if (slug.isEmpty || name.isEmpty) continue;
        final key = slug.toLowerCase();
        seenPodInCat.putIfAbsent(key, () => <String>{});
        if (podId.isNotEmpty && !seenPodInCat[key]!.add(podId)) continue;
        groups.putIfAbsent(
          key,
          () => _CategoryGroup(slug: slug, name: name, podcasts: []),
        );
        groups[key]!.podcasts.add(pod);
      }
    }

    final list = groups.values.where((g) => g.podcasts.isNotEmpty).toList()
      ..sort((a, b) => b.podcasts.length.compareTo(a.podcasts.length));
    return list;
  }

  /// Extrait les sous-thèmes réels présents dans les données de la catégorie
  /// (topics renvoyés par l'API ou sous-sections réelles pour Religion si des
  /// contenus correspondants existent).
  List<_SubthemeSection> _buildSubthemeSections(ExploreTileDescriptor tile) {
    final topicMap = <String, _SubthemeSection>{};
    final seenInTopic = <String, Set<String>>{};

    for (final pod in [..._popularPodcasts, ..._recentPodcasts]) {
      final podId = '${pod['id'] ?? pod['slug'] ?? ''}';
      final rawTopics = pod['topics'];
      if (rawTopics is! List) continue;
      for (final entry in rawTopics) {
        Map? tMap;
        if (entry is Map && entry['topic'] is Map) {
          tMap = entry['topic'] as Map;
        } else if (entry is Map && entry['name'] != null) {
          tMap = entry;
        }
        if (tMap == null) continue;
        final name = decodeHtmlEntities(tMap['name']).trim();
        if (name.isEmpty) continue;
        final key = normalizeExploreKey(name);
        seenInTopic.putIfAbsent(key, () => <String>{});
        if (podId.isNotEmpty && !seenInTopic[key]!.add(podId)) continue;
        topicMap.putIfAbsent(
          key,
          () => _SubthemeSection(title: name, podcasts: [], episodes: []),
        );
        topicMap[key]!.podcasts.add(pod);
      }
    }

    final fromTopics = topicMap.values
        .where((s) => s.podcasts.isNotEmpty || s.episodes.isNotEmpty)
        .toList()
      ..sort((a, b) => b.totalCount.compareTo(a.totalCount));
    if (fromTopics.isNotEmpty) {
      return fromTopics.take(4).toList();
    }

    // Pour Religion / Spiritualité, regrouper uniquement sur les vrais contenus
    // présents sans jamais créer de sous-section vide.
    final normTile =
        '${normalizeExploreKey(widget.identifier)} ${normalizeExploreKey(tile.title)}';
    final isReligion = normTile.contains('relig') ||
        normTile.contains('spirit') ||
        normTile.contains('islam') ||
        normTile.contains('coran');
    if (!isReligion) return const [];

    const religionBuckets = [
      (
        'Coran & Tafsir',
        ['coran', 'quran', 'tafsir', 'sourat', 'verset', 'recit']
      ),
      (
        'Prêches & Sermons',
        ['preche', 'sermon', 'khutba', 'imam', 'vendredi', 'causerie', 'rappel']
      ),
      (
        'Spiritualité & Douas',
        ['doua', 'invocation', 'priere', 'ramadan', 'foi', 'spirit', 'zikr']
      ),
      (
        'Histoire & Enseignements',
        ['prophete', 'sira', 'hadith', 'fiqh', 'histoire', 'compagnon', 'savoir']
      ),
    ];

    final sections = <_SubthemeSection>[];
    final allEpisodes = <Map<String, dynamic>>[];
    final seenEp = <String>{};
    for (final ep in [..._popularEpisodes, ..._recentEpisodes]) {
      final id = '${ep['id'] ?? ep['slug'] ?? ''}';
      if (id.isNotEmpty && !seenEp.add(id)) continue;
      allEpisodes.add(ep);
    }

    for (final bucket in religionBuckets) {
      final matchingPods = _popularPodcasts.where((p) {
        final haystack = normalizeExploreKey(
          '${p['name'] ?? ''} ${p['description'] ?? ''}',
        );
        return bucket.$2.any(haystack.contains);
      }).toList();
      final matchingEps = allEpisodes.where((e) {
        final haystack = normalizeExploreKey(
          '${e['title'] ?? ''} ${e['description'] ?? ''} ${e['podcast']?['name'] ?? ''}',
        );
        return bucket.$2.any(haystack.contains);
      }).toList();

      if (matchingPods.isNotEmpty || matchingEps.isNotEmpty) {
        sections.add(_SubthemeSection(
          title: bucket.$1,
          podcasts: matchingPods,
          episodes: matchingEps,
        ));
      }
    }

    return sections;
  }

  List<ExploreTileDescriptor> _buildExploreMoreTiles() {
    final currentLower = widget.identifier.trim().toLowerCase();
    final tiles = buildExploreTiles(
      categories: _allCategories,
      languages: _allLanguages,
    );

    if (widget.kind == ExploreCollectionKind.category) {
      return tiles
          .where((t) =>
              t.isCategory &&
              t.categorySlug!.trim().toLowerCase() != currentLower)
          .toList();
    }

    if (widget.kind == ExploreCollectionKind.charts ||
        widget.kind == ExploreCollectionKind.videos) {
      return tiles.where((t) => t.isCategory).toList();
    }

    // Sur une page langue : proposer les autres langues puis les catégories.
    final otherLanguages = tiles
        .where((t) =>
            t.isLanguage && t.langCode!.trim().toLowerCase() != currentLower)
        .toList();
    final otherCategories = tiles.where((t) => t.isCategory).take(6).toList();
    return [...otherLanguages, ...otherCategories];
  }

  void _triggerPlayEpisode(Map<String, dynamic> ep) {
    BkoHaptics.light();
    final title = decodeHtmlEntities(ep['title'], fallback: 'Épisode');
    final podcastName =
        decodeHtmlEntities(ep['podcast']?['name'] ?? ep['showName']);
    final durationSeconds = (ep['durationSeconds'] as num?)?.toInt() ?? 1800;
    final duration = '${(durationSeconds / 60).round()} min';
    final cover = BkoApi.extractCoverUrl(ep) ??
        '${ep['cover'] ?? ep['podcast']?['cover'] ?? ''}';
    final audioUrl = BkoApi.extractAudioUrl(ep);
    final videoUrl = BkoApi.extractVideoUrl(ep);
    final episodeId = '${ep['id'] ?? ''}';

    ref.read(activeEpisodeProvider.notifier).handlePlayOrPause(
          title: title,
          showName: podcastName,
          duration: duration,
          coverUrl: cover,
          audioUrl: audioUrl,
          videoUrl: videoUrl,
          hasAudio: audioUrl != null,
          hasVideo: videoUrl != null,
          episodeId: episodeId,
          podcastId: '${ep['podcastId'] ?? ep['podcast']?['id'] ?? ''}',
          podcastSlug: '${ep['podcast']?['slug'] ?? ''}',
          episodeSlug: '${ep['slug'] ?? ''}',
        );
  }

  void _openEpisode(Map<String, dynamic> ep) {
    final podSlug = '${ep['podcast']?['slug'] ?? ''}'.trim();
    final epSlug = '${ep['slug'] ?? ''}'.trim();
    if (podSlug.isEmpty || epSlug.isEmpty) {
      _triggerPlayEpisode(ep);
      return;
    }
    BkoHaptics.select();
    context.push('/podcasts/$podSlug/episodes/$epSlug');
  }

  void _openPodcast(Map<String, dynamic> pod) {
    final slug = '${pod['slug'] ?? ''}'.trim();
    if (slug.isEmpty) return;
    BkoHaptics.select();
    context.push('/podcasts/$slug');
  }

  String _podcastSubtitle(Map<String, dynamic> pod) {
    final authorRaw = pod['author']?['name'] ??
        pod['author']?['fullName'] ??
        pod['organization']?['name'];
    final author = decodeHtmlEntities(authorRaw).trim();
    final lang = decodeHtmlEntities(pod['primaryLanguage']?['name']).trim();
    final epCount = (pod['_count']?['episodes'] as num?)?.toInt() ?? 0;

    final parts = <String>[
      if (author.isNotEmpty && author.toLowerCase() != 'bamako podcast') author,
      if (lang.isNotEmpty) lang,
      if (epCount > 0) '$epCount ép.',
    ];
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final tile = _resolveDescriptor();
    final favorites = ref.watch(exploreFavoritesProvider);
    final isFavorite = favorites.contains(tile.favoriteKey);

    final bgObsidian = BkoTheme.getBgObsidian(context);
    final surface = BkoTheme.getBgSurface(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);

    final hasAnyContent = _popularPodcasts.isNotEmpty ||
        _recentPodcasts.isNotEmpty ||
        _trendingPodcasts.isNotEmpty ||
        _popularEpisodes.isNotEmpty ||
        _recentEpisodes.isNotEmpty ||
        _videoEpisodes.isNotEmpty;

    final activeCatGroups = (widget.kind == ExploreCollectionKind.language ||
            widget.kind == ExploreCollectionKind.videos)
        ? _buildActiveCategoryGroups()
        : const <_CategoryGroup>[];
    final subthemes = widget.kind == ExploreCollectionKind.category
        ? _buildSubthemeSections(tile)
        : const <_SubthemeSection>[];
    final exploreMore = _buildExploreMoreTiles();

    // Émissions « Les indispensables » : combinaison dédupliquée des populaires et récentes
    final essentialPodcasts = <Map<String, dynamic>>[];
    final seenEss = <String>{};
    for (final p in [..._popularPodcasts, ..._recentPodcasts]) {
      final id = '${p['id'] ?? p['slug'] ?? ''}';
      if (id.isNotEmpty && !seenEss.add(id)) continue;
      essentialPodcasts.add(p);
    }

    final statsParts = <String>[
      if (_popularPodcasts.isNotEmpty)
        '${_popularPodcasts.length} émission${_popularPodcasts.length > 1 ? 's' : ''}',
      if (widget.kind == ExploreCollectionKind.videos &&
          _videoEpisodes.isNotEmpty)
        '${_videoEpisodes.length} vidéo${_videoEpisodes.length > 1 ? 's' : ''}'
      else if (_popularEpisodes.isNotEmpty)
        '${_popularEpisodes.length} épisode${_popularEpisodes.length > 1 ? 's' : ''}',
    ];

    final badgeLabel = switch (widget.kind) {
      ExploreCollectionKind.category => 'Catégorie',
      ExploreCollectionKind.language => 'Langue',
      ExploreCollectionKind.charts => 'Classements',
      ExploreCollectionKind.videos => 'Vidéo',
    };

    return Scaffold(
      backgroundColor: bgObsidian,
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) =>
            handleShellScrollNotification(notification, ref),
        child: RefreshIndicator(
          color: BkoTheme.goldAccent,
          backgroundColor: surface,
          onRefresh: () async {
            BkoHaptics.light();
            await _loadCollectionData(forceRefresh: true);
            BkoHaptics.select();
          },
          child: CustomScrollView(
            key: const Key('explore_collection_scroll_view'),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // 1. En-tête coloré dépliable avec transition Hero + bouton étoile favori
              SliverAppBar(
                pinned: true,
                stretch: true,
                expandedHeight: 196,
                elevation: 0,
                scrolledUnderElevation: 0,
                backgroundColor: tile.endColor,
                leading: Padding(
                  padding: const EdgeInsets.all(8),
                  child: BkoBounceable(
                    onTap: () {
                      BkoHaptics.light();
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/explore');
                      }
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: BkoTheme.mediaScrim.withValues(alpha: 0.38),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: BkoTheme.onMedia.withValues(alpha: 0.18),
                        ),
                      ),
                      child: const Icon(
                        IconsaxPlusLinear.arrow_left_1,
                        size: 18,
                        color: BkoTheme.onMedia,
                      ),
                    ),
                  ),
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Tooltip(
                      message: isFavorite
                          ? 'Retirer des favoris'
                          : 'Ajouter aux favoris',
                      child: Semantics(
                        button: true,
                        label: isFavorite
                            ? 'Retirer des favoris'
                            : 'Ajouter aux favoris',
                        child: BkoBounceable(
                          onTap: () {
                            BkoHaptics.select();
                            ref
                                .read(exploreFavoritesProvider.notifier)
                                .toggle(tile.favoriteKey);
                          },
                          child: Container(
                            key: const Key('explore_collection_favorite_button'),
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: BkoTheme.mediaScrim.withValues(alpha: 0.38),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isFavorite
                                    ? BkoTheme.goldAccent.withValues(alpha: 0.7)
                                    : BkoTheme.onMedia.withValues(alpha: 0.18),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              isFavorite
                                  ? IconsaxPlusBold.star_1
                                  : IconsaxPlusLinear.star_1,
                              size: 19,
                              color: isFavorite
                                  ? BkoTheme.goldAccent
                                  : BkoTheme.onMedia,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.parallax,
                  titlePadding:
                      const EdgeInsetsDirectional.fromSTEB(56, 0, 56, 16),
                  title: Text(
                    tile.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BkoTheme.fontPoppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: BkoTheme.onMedia,
                    ),
                  ),
                  background: Hero(
                    tag: tile.heroTag,
                    child: Material(
                      type: MaterialType.transparency,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [tile.startColor, tile.endColor],
                          ),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned(
                              right: -18,
                              bottom: -18,
                              child: Transform.rotate(
                                angle: 0.18,
                                child: Icon(
                                  tile.icon,
                                  size: 148,
                                  color: BkoTheme.onMedia
                                      .withValues(alpha: 0.18),
                                ),
                              ),
                            ),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                if (constraints.maxHeight < 140 ||
                                    constraints.maxWidth < 260) {
                                  return const SizedBox.shrink();
                                }
                                return SafeArea(
                                  bottom: false,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        20, 56, 20, 48),
                                    child: Align(
                                      alignment: Alignment.bottomLeft,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: BkoTheme.mediaScrim
                                                  .withValues(alpha: 0.30),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              border: Border.all(
                                                color: BkoTheme.onMedia
                                                    .withValues(alpha: 0.2),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  tile.icon,
                                                  size: 13,
                                                  color: BkoTheme.onMedia,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    statsParts.isNotEmpty
                                                        ? '$badgeLabel • ${statsParts.join(' • ')}'
                                                        : badgeLabel,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: BkoTheme.fontLato(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: BkoTheme.onMedia,
                                                    ),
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
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              if (_isLoading)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      BkoSkeletonBox(
                        width: 180,
                        height: 20,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      const SizedBox(height: 14),
                      const BkoEpisodeRowSkeleton(),
                      const SizedBox(height: 10),
                      const BkoEpisodeRowSkeleton(),
                      const SizedBox(height: 10),
                      const BkoEpisodeRowSkeleton(),
                      const SizedBox(height: 24),
                      BkoSkeletonBox(
                        width: 150,
                        height: 20,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 160,
                        child: Row(
                          children: [
                            Expanded(
                              child: BkoSkeletonBox(
                                height: 160,
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: BkoSkeletonBox(
                                height: 160,
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ]),
                  ),
                )
              else if (_errorMessage != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            IconsaxPlusLinear.warning_2,
                            size: 42,
                            color: BkoTheme.getError(context),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: BkoTheme.fontLato(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: textPri,
                            ),
                          ),
                          const SizedBox(height: 16),
                          BkoBounceable(
                            onTap: () =>
                                _loadCollectionData(forceRefresh: true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: BkoTheme.getPrimaryButtonBg(context),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                'Réessayer',
                                style: BkoTheme.fontLato(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: BkoTheme.getPrimaryButtonText(context),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                if (!hasAnyContent)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 36, 24, 16),
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: BkoTheme.getBorderSubtle(context),
                          ),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              tile.icon,
                              size: 36,
                              color: BkoTheme.getAccent(context),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Aucun contenu publié pour le moment',
                              textAlign: TextAlign.center,
                              style: BkoTheme.fontPoppins(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: textPri,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Les prochaines émissions et épisodes de « ${tile.title} » apparaîtront ici dès leur publication.',
                              textAlign: TextAlign.center,
                              style: BkoTheme.fontLato(
                                fontSize: 13,
                                color: textSec,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                if (widget.kind == ExploreCollectionKind.charts) ...[
                  // 2. Classements — Top Émissions (1, 2, 3…)
                  if (_popularPodcasts.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildRankedShowsSection(
                        context,
                        title: 'Top Émissions',
                        podcasts: _popularPodcasts,
                      ),
                    ),

                  // 3. Classements — Top Épisodes (colonnes de 3)
                  if (_popularEpisodes.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildEpisodesColumnsSection(
                        context,
                        sectionKey: const Key('collection_popular_episodes'),
                        title: 'Top Épisodes',
                        episodes: _popularEpisodes,
                      ),
                    ),

                  // 4. Classements — Tendances & les plus suivies
                  if (_trendingPodcasts.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildShowsCarouselSection(
                        context,
                        sectionKey: const Key('charts_trending_shows_section'),
                        title: 'Tendances & les plus suivies',
                        podcasts: _trendingPodcasts,
                      ),
                    ),
                ] else if (widget.kind == ExploreCollectionKind.videos) ...[
                  // 2. Vidéo — Top Émissions Vidéo (1, 2, 3…)
                  if (_popularPodcasts.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildRankedShowsSection(
                        context,
                        title: 'Top Émissions Vidéo',
                        podcasts: _popularPodcasts,
                      ),
                    ),

                  // 3. Vidéo — Épisodes Vidéo populaires (cartes 16:9)
                  if (_videoEpisodes.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildVideosSection(
                        context,
                        title: 'Épisodes Vidéo populaires',
                        episodes: _videoEpisodes,
                      ),
                    ),

                  // 4. Vidéo — Nouveautés Vidéo (colonnes de 3)
                  if (_recentEpisodes.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildEpisodesColumnsSection(
                        context,
                        sectionKey: const Key('collection_recent_episodes'),
                        title: 'Nouveautés Vidéo',
                        episodes: _recentEpisodes,
                      ),
                    ),

                  // 5. Vidéo — Regroupement par catégories ayant des vidéos
                  if (activeCatGroups.isNotEmpty)
                    for (final group in activeCatGroups)
                      SliverToBoxAdapter(
                        child: _buildShowsCarouselSection(
                          context,
                          sectionKey: Key('video_category_group_${group.slug}'),
                          title: group.name,
                          podcasts: group.podcasts,
                          onSeeAll: () {
                            final targetTile = resolveCategoryTileDescriptor(
                              group.slug,
                              nameOverride: group.name,
                              categories: _allCategories,
                            );
                            context.push(
                              '/explore/category/${Uri.encodeComponent(group.slug)}',
                              extra: targetTile,
                            );
                          },
                        ),
                      ),
                ] else ...[
                  // 2. Classement des séries (1, 2, 3…) — colonnes de 3
                  if (_popularPodcasts.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildRankedShowsSection(
                        context,
                        title: 'Classement des séries',
                        podcasts: _popularPodcasts,
                      ),
                    ),

                  // 3. Sur page Langue : regroupement par catégories actives
                  if (widget.kind == ExploreCollectionKind.language &&
                      activeCatGroups.isNotEmpty)
                    for (final group in activeCatGroups)
                      SliverToBoxAdapter(
                        child: _buildShowsCarouselSection(
                          context,
                          sectionKey: Key('lang_category_group_${group.slug}'),
                          title: group.name,
                          podcasts: group.podcasts,
                          onSeeAll: () {
                            final targetTile = resolveCategoryTileDescriptor(
                              group.slug,
                              nameOverride: group.name,
                              categories: _allCategories,
                            );
                            context.push(
                              '/explore/category/${Uri.encodeComponent(group.slug)}',
                              extra: targetTile,
                            );
                          },
                        ),
                      ),

                  // 4. Sur page Catégorie : Les indispensables (émissions populaires)
                  if (widget.kind == ExploreCollectionKind.category &&
                      essentialPodcasts.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildShowsCarouselSection(
                        context,
                        sectionKey: const Key('category_essentials_section'),
                        title: 'Les indispensables',
                        podcasts: essentialPodcasts,
                      ),
                    ),

                  // 5. Épisodes populaires (colonnes de 3 façon Apple Podcasts)
                  if (_popularEpisodes.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildEpisodesColumnsSection(
                        context,
                        sectionKey: const Key('collection_popular_episodes'),
                        title: 'Épisodes populaires',
                        episodes: _popularEpisodes,
                      ),
                    ),

                  // 6. Nouveautés (colonnes de 3)
                  if (_recentEpisodes.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildEpisodesColumnsSection(
                        context,
                        sectionKey: const Key('collection_recent_episodes'),
                        title: 'Nouveautés',
                        episodes: _recentEpisodes,
                      ),
                    ),

                  // 7. Vidéos (uniquement si des vidéos réelles existent)
                  if (_videoEpisodes.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _buildVideosSection(
                        context,
                        episodes: _videoEpisodes,
                      ),
                    ),

                  // 8. Sous-thèmes réels (ex. Religion avec ses vraies sous-sections)
                  for (final sub in subthemes)
                    SliverToBoxAdapter(
                      child: _buildSubthemeBlock(context, sub),
                    ),
                ],

                // 9. Explorez plus de catégories en bas
                if (exploreMore.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _buildExploreMoreSection(
                      context,
                      tiles: exploreMore,
                    ),
                  ),

                const SliverToBoxAdapter(child: SizedBox(height: 110)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required String title,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final textPri = BkoTheme.getTextPrimary(context);
    final accent = BkoTheme.getAccent(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: textPri,
              ),
            ),
          ),
          if (onAction != null)
            BkoBounceable(
              onTap: onAction,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    actionLabel ?? 'Voir tout',
                    style: BkoTheme.fontLato(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    IconsaxPlusLinear.arrow_right_3,
                    size: 15,
                    color: accent,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Carrousel horizontal en colonnes de 3 pour le « Classement des séries » (1, 2, 3…).
  Widget _buildRankedShowsSection(
    BuildContext context, {
    required String title,
    required List<Map<String, dynamic>> podcasts,
  }) {
    final capped = podcasts.take(12).toList();
    final colCount = (capped.length / 3).ceil();
    final rowsInFirstCol = math.min(3, capped.length);
    const itemHeight = 76.0;
    final listHeight = rowsInFirstCol * itemHeight + (rowsInFirstCol - 1) * 8.0;
    final screenW = MediaQuery.sizeOf(context).width;
    final colWidth = math.min(310.0, screenW * 0.84);

    return Column(
      key: const Key('collection_ranked_shows_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(context, title: title),
        SizedBox(
          height: listHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: colCount,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, colIndex) {
              final start = colIndex * 3;
              final end = math.min(start + 3, capped.length);
              return SizedBox(
                width: colWidth,
                child: Column(
                  children: [
                    for (var i = start; i < end; i++) ...[
                      if (i > start) const SizedBox(height: 8),
                      _buildRankedShowRow(context, i + 1, capped[i]),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRankedShowRow(
    BuildContext context,
    int rank,
    Map<String, dynamic> pod,
  ) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final cover = '${pod['cover'] ?? ''}';
    final name = decodeHtmlEntities(pod['name'], fallback: 'Émission');
    final subtitle = _podcastSubtitle(pod);

    return BkoBounceable(
      onTap: () => _openPodcast(pod),
      child: Container(
        height: 76,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: rank <= 3
                  ? Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: BkoTheme.goldAccent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$rank',
                        textAlign: TextAlign.center,
                        style: BkoTheme.fontPoppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: BkoTheme.onBrand,
                        ),
                      ),
                    )
                  : Text(
                      '$rank',
                      textAlign: TextAlign.center,
                      style: BkoTheme.fontPoppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textSec,
                      ),
                    ),
            ),
            const SizedBox(width: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 56,
                height: 56,
                child: cover.startsWith('http')
                    ? CachedNetworkImage(
                        imageUrl: cover,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _coverFallback(context),
                      )
                    : _coverFallback(context),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BkoTheme.fontLato(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: textPri,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontLato(
                        fontSize: 12,
                        color: textSec,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              IconsaxPlusLinear.arrow_right_3,
              size: 16,
              color: textSec,
            ),
          ],
        ),
      ),
    );
  }

  /// Carrousel horizontal de grandes cartes d'émissions carrées.
  Widget _buildShowsCarouselSection(
    BuildContext context, {
    Key? sectionKey,
    required String title,
    required List<Map<String, dynamic>> podcasts,
    VoidCallback? onSeeAll,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);

    return Column(
      key: sectionKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(context, title: title, onAction: onSeeAll),
        SizedBox(
          height: 212,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: podcasts.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final pod = podcasts[index];
              final cover = '${pod['cover'] ?? ''}';
              final name =
                  decodeHtmlEntities(pod['name'], fallback: 'Émission');
              final subtitle = _podcastSubtitle(pod);

              return BkoBounceable(
                onTap: () => _openPodcast(pod),
                child: Container(
                  width: 152,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: cover.startsWith('http')
                              ? CachedNetworkImage(
                                  imageUrl: cover,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, __, ___) =>
                                      _coverFallback(context),
                                )
                              : _coverFallback(context),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontLato(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: textPri,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: BkoTheme.fontLato(
                            fontSize: 11,
                            color: textSec,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Carrousel horizontal d'épisodes en colonnes de 3 (style Apple Podcasts).
  Widget _buildEpisodesColumnsSection(
    BuildContext context, {
    Key? sectionKey,
    required String title,
    required List<Map<String, dynamic>> episodes,
  }) {
    final capped = episodes.take(15).toList();
    final colCount = (capped.length / 3).ceil();
    final rowsInFirstCol = math.min(3, capped.length);
    const itemHeight = 82.0;
    final listHeight =
        rowsInFirstCol * itemHeight + (rowsInFirstCol - 1) * 8.0;
    final screenW = MediaQuery.sizeOf(context).width;
    final colWidth = math.min(324.0, screenW * 0.86);

    return Column(
      key: sectionKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(context, title: title),
        SizedBox(
          height: listHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: colCount,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, colIndex) {
              final start = colIndex * 3;
              final end = math.min(start + 3, capped.length);
              return SizedBox(
                width: colWidth,
                child: Column(
                  children: [
                    for (var i = start; i < end; i++) ...[
                      if (i > start) const SizedBox(height: 8),
                      _buildCompactEpisodeRow(context, capped[i]),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCompactEpisodeRow(
    BuildContext context,
    Map<String, dynamic> ep,
  ) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);

    final active = ref.watch(activeEpisodeProvider);
    final epId = '${ep['id'] ?? ''}';
    final isCurrentPlaying = active.hasActiveEpisode &&
        active.episodeId == epId &&
        active.isPlaying;

    final cover = BkoApi.extractCoverUrl(ep) ??
        '${ep['cover'] ?? ep['podcast']?['cover'] ?? ''}';
    final title = decodeHtmlEntities(ep['title'], fallback: 'Épisode');
    final showName = decodeHtmlEntities(ep['podcast']?['name']);
    final durationSec = (ep['durationSeconds'] as num?)?.toInt() ?? 0;
    final durationLabel =
        durationSec > 0 ? '${math.max(1, (durationSec / 60).round())} min' : '';
    final pub = formatEpisodePublication(ep);
    final metaParts = <String>[
      if (showName.isNotEmpty) showName,
      if (durationLabel.isNotEmpty) durationLabel,
      if (pub.isNotEmpty) pub,
    ];

    return BkoBounceable(
      onTap: () => _openEpisode(ep),
      child: Container(
        height: 82,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 60,
                height: 60,
                child: cover.startsWith('http')
                    ? CachedNetworkImage(
                        imageUrl: cover,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _coverFallback(context),
                      )
                    : _coverFallback(context),
              ),
            ),
            const SizedBox(width: 10),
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
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                      color: textPri,
                    ),
                  ),
                  if (metaParts.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      metaParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontLato(
                        fontSize: 11,
                        color: textSec,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            BkoBounceable(
              onTap: () => _triggerPlayEpisode(ep),
              child: Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: BkoTheme.goldAccent,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  isCurrentPlaying
                      ? IconsaxPlusBold.pause
                      : IconsaxPlusBold.play,
                  size: 16,
                  color: BkoTheme.onBrand,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Carrousel 16:9 pour les épisodes vidéo réels de la collection.
  Widget _buildVideosSection(
    BuildContext context, {
    String title = 'Vidéos',
    required List<Map<String, dynamic>> episodes,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);

    return Column(
      key: const Key('collection_videos_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(context, title: title),
        SizedBox(
          height: 204,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: episodes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final ep = episodes[index];
              final cover = BkoApi.extractCoverUrl(ep) ??
                  '${ep['cover'] ?? ep['podcast']?['cover'] ?? ''}';
              final title = decodeHtmlEntities(ep['title'], fallback: 'Vidéo');
              final showName = decodeHtmlEntities(ep['podcast']?['name']);
              final durationSec = (ep['durationSeconds'] as num?)?.toInt() ?? 0;
              final durationLabel = durationSec > 0
                  ? '${math.max(1, (durationSec / 60).round())} min'
                  : '';

              return BkoBounceable(
                onTap: () => _openEpisode(ep),
                child: Container(
                  width: 236,
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(15),
                        ),
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              cover.startsWith('http')
                                  ? CachedNetworkImage(
                                      imageUrl: cover,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) =>
                                          _coverFallback(context),
                                    )
                                  : _coverFallback(context),
                              Positioned(
                                bottom: 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: BkoTheme.mediaScrim
                                        .withValues(alpha: 0.8),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        IconsaxPlusBold.video_play,
                                        size: 13,
                                        color: BkoTheme.goldAccent,
                                      ),
                                      if (durationLabel.isNotEmpty) ...[
                                        const SizedBox(width: 4),
                                        Text(
                                          durationLabel,
                                          style: BkoTheme.fontLato(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: BkoTheme.onMedia,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BkoTheme.fontLato(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: textPri,
                              ),
                            ),
                            if (showName.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                showName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: BkoTheme.fontLato(
                                  fontSize: 11,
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
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSubthemeBlock(BuildContext context, _SubthemeSection sub) {
    if (sub.podcasts.isNotEmpty) {
      return _buildShowsCarouselSection(
        context,
        sectionKey: Key('subtheme_${normalizeExploreKey(sub.title)}'),
        title: sub.title,
        podcasts: sub.podcasts,
      );
    }
    return _buildEpisodesColumnsSection(
      context,
      sectionKey: Key('subtheme_${normalizeExploreKey(sub.title)}'),
      title: sub.title,
      episodes: sub.episodes,
    );
  }

  /// Section « Explorez plus de catégories » en bas de page.
  Widget _buildExploreMoreSection(
    BuildContext context, {
    required List<ExploreTileDescriptor> tiles,
  }) {
    final displayTiles = tiles.take(8).toList();
    return Column(
      key: const Key('collection_explore_more_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          context,
          title: 'Explorez plus de catégories',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: displayTiles.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 2.25,
            ),
            itemBuilder: (context, index) {
              final t = displayTiles[index];
              return BkoBounceable(
                onTap: () {
                  BkoHaptics.light();
                  if (t.isCategory) {
                    context.push(
                      '/explore/category/${Uri.encodeComponent(t.categorySlug!)}',
                      extra: t,
                    );
                  } else if (t.isLanguage) {
                    context.push(
                      '/explore/language/${Uri.encodeComponent(t.langCode!)}',
                      extra: t,
                    );
                  } else if (t.isCharts) {
                    context.push('/explore/charts', extra: t);
                  } else if (t.isVideos) {
                    context.push('/explore/videos', extra: t);
                  }
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [t.startColor, t.endColor],
                      ),
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          right: -6,
                          bottom: -8,
                          child: Transform.rotate(
                            angle: 0.2,
                            child: Icon(
                              t.icon,
                              size: 46,
                              color: BkoTheme.onMedia.withValues(alpha: 0.22),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 22),
                              child: Text(
                                t.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: BkoTheme.fontPoppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  height: 1.15,
                                  color: BkoTheme.onMedia,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _coverFallback(BuildContext context) {
    return Container(
      color: BkoTheme.getBgSurfaceElevated(context),
      alignment: Alignment.center,
      child: Icon(
        IconsaxPlusLinear.microphone_2,
        color: BkoTheme.getAccent(context),
        size: 24,
      ),
    );
  }
}

class _CategoryGroup {
  final String slug;
  final String name;
  final List<Map<String, dynamic>> podcasts;

  _CategoryGroup({
    required this.slug,
    required this.name,
    required this.podcasts,
  });
}

class _SubthemeSection {
  final String title;
  final List<Map<String, dynamic>> podcasts;
  final List<Map<String, dynamic>> episodes;

  _SubthemeSection({
    required this.title,
    required this.podcasts,
    required this.episodes,
  });

  int get totalCount => podcasts.length + episodes.length;
}
