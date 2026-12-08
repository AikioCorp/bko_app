import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/local_discovery.dart';
import '../../core/network/bko_api.dart';
import '../auth/auth_controller.dart';

// Independent from /home: a slow or unavailable recommendation service must
// never hold up the catalogue. The screen uses its local ranking until ready.

/// Génère une nouvelle graine de session strictement différente de [current]
/// pour garantir un renouvellement réel à chaque pull-to-refresh.
int nextRecommendationSessionSeed(int current) {
  final now = DateTime.now().microsecondsSinceEpoch;
  final candidate =
      (((now ^ (current * 2654435761)) & 0x7fffffff) % 899999) + 100000;
  if (candidate != current) return candidate;
  return current >= 999999 ? 100000 : current + 1;
}

/// Graine de session générée au démarrage et régénérée au pull-to-refresh
/// pour faire varier les rangées et recommandations à chaque visite.
final recommendationSessionSeedProvider = StateProvider<int>((ref) {
  return (DateTime.now().millisecondsSinceEpoch % 900000) + 100000;
});

/// Compteur de pull-to-refresh explicites de l'accueil.
/// Permet de contourner le cache HTTP/mémoire et de renouveler l'ordre
/// des suggestions à chaque tirage vers le bas.
final homeRefreshNonceProvider = StateProvider<int>((ref) => 0);

final trendingRecommendationsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  final authKey = ref.watch(authProvider.select((auth) => (
        isAuthenticated: auth.isAuthenticated,
        token: auth.token,
        userId: auth.user?['id']?.toString(),
      )));
  final refreshNonce = ref.watch(homeRefreshNonceProvider);
  final token = authKey.isAuthenticated ? authKey.token : null;
  if (refreshNonce <= 0) {
    return _fetchItems('/recommendations/trending?limit=12', token);
  }
  final sessionSeed = ref.watch(recommendationSessionSeedProvider);
  final path = Uri(path: '/recommendations/trending', queryParameters: {
    'limit': '12',
    'seed': '$sessionSeed',
    'refresh': '$refreshNonce',
  }).toString();
  return _fetchItems(path, token, bypassCache: true);
});

final forYouRecommendationsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final authKey = ref.watch(authProvider.select((auth) => (
        isAuthenticated: auth.isAuthenticated,
        token: auth.token,
        userId: auth.user?['id']?.toString(),
      )));
  final selection = ref.watch(localDiscoveryProvider.select((local) {
    final excluded = <String>{
      ...local.recentEpisodeIds,
      ...local.hiddenEpisodeIds,
    }.take(100).toList();
    return (
      loaded: local.loaded,
      topics: local.effectiveTopics.join(','),
      podcasts: local.recentPodcastIds.join(','),
      recent: excluded.join(','),
      hidden: local.hiddenEpisodeIds.join(','),
    );
  }));
  if (!selection.loaded) return [];
  final hasToken = authKey.isAuthenticated &&
      authKey.token != null &&
      authKey.token!.isNotEmpty;
  final hasLocalSignals = selection.topics.isNotEmpty ||
      selection.podcasts.isNotEmpty ||
      selection.recent.isNotEmpty;
  // Un invité neuf sans aucun historique ni thème local ne doit pas recevoir
  // un faux « Pour toi » identique au catalogue générique.
  if (!hasToken && !hasLocalSignals) return [];
  final sessionSeed = ref.watch(recommendationSessionSeedProvider);
  final refreshNonce = ref.watch(homeRefreshNonceProvider);
  return _fetchItems(
    Uri(path: '/recommendations/for-you', queryParameters: {
      'limit': '12',
      'seed': '$sessionSeed',
      if (refreshNonce > 0) 'refresh': '$refreshNonce',
      if (selection.topics.isNotEmpty) 'topics': selection.topics,
      if (selection.podcasts.isNotEmpty) 'podcastIds': selection.podcasts,
      if (selection.recent.isNotEmpty) 'recentEpisodeIds': selection.recent,
      if (selection.hidden.isNotEmpty) 'hiddenEpisodeIds': selection.hidden,
    }).toString(),
    hasToken ? authKey.token : null,
    bypassCache: refreshNonce > 0,
  );
});

/// Rangées dynamiques intelligentes (Parce que tu as écouté…, Les auditeurs
/// écoutent aussi…, Selon le moment) servies par GET /recommendations/shelves.
/// Fonctionne pour les utilisateurs connectés ET les invités dès la 1re écoute.
final recommendationShelvesProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final authKey = ref.watch(authProvider.select((auth) => (
        isAuthenticated: auth.isAuthenticated,
        token: auth.token,
        userId: auth.user?['id']?.toString(),
      )));
  final selection = ref.watch(localDiscoveryProvider.select((local) {
    final excluded = <String>{
      ...local.recentEpisodeIds,
      ...local.hiddenEpisodeIds,
    }.take(100).toList();
    return (
      loaded: local.loaded,
      topics: local.effectiveTopics.join(','),
      podcasts: local.recentPodcastIds.join(','),
      recent: excluded.join(','),
      hidden: local.hiddenEpisodeIds.join(','),
    );
  }));
  if (!selection.loaded) return [];
  final hasToken = authKey.isAuthenticated &&
      authKey.token != null &&
      authKey.token!.isNotEmpty;

  final sessionSeed = ref.watch(recommendationSessionSeedProvider);
  final refreshNonce = ref.watch(homeRefreshNonceProvider);
  final path = Uri(path: '/recommendations/shelves', queryParameters: {
    'limit': '10',
    'hour': '${DateTime.now().hour}',
    'seed': '$sessionSeed',
    if (refreshNonce > 0) 'refresh': '$refreshNonce',
    if (selection.topics.isNotEmpty) 'topics': selection.topics,
    if (selection.podcasts.isNotEmpty) 'podcastIds': selection.podcasts,
    if (selection.recent.isNotEmpty) 'recentEpisodeIds': selection.recent,
    if (selection.hidden.isNotEmpty) 'hiddenEpisodeIds': selection.hidden,
  }).toString();

  return _fetchShelves(
    path,
    hasToken ? authKey.token : null,
    bypassCache: refreshNonce > 0,
  );
});

/// Récupère le prochain épisode recommandé (« À suivre ») pour l'auto-play
/// à la fin d'une lecture audio ou vidéo.
Future<Map<String, dynamic>?> fetchUpNextRecommendation({
  required String episodeId,
  String? token,
  LocalDiscovery? localDiscovery,
  Set<String> extraExcludedIds = const {},
}) async {
  final cleanId = episodeId.trim();
  if (cleanId.isEmpty) return null;

  final topics = localDiscovery?.effectiveTopics.join(',') ?? '';
  final podcasts = localDiscovery?.recentPodcastIds.join(',') ?? '';
  final excludedIds = <String>{
    cleanId,
    ...?localDiscovery?.recentEpisodeIds,
    ...?localDiscovery?.hiddenEpisodeIds,
    ...extraExcludedIds,
  }.take(100).toList();
  final hiddenIds = localDiscovery?.hiddenEpisodeIds.join(',') ?? '';

  final path = Uri(
    path: '/recommendations/up-next/${Uri.encodeComponent(cleanId)}',
    queryParameters: {
      'limit': '5',
      if (topics.isNotEmpty) 'topics': topics,
      if (podcasts.isNotEmpty) 'podcastIds': podcasts,
      if (excludedIds.isNotEmpty) 'recentEpisodeIds': excludedIds.join(','),
      if (hiddenIds.isNotEmpty) 'hiddenEpisodeIds': hiddenIds,
    },
  ).toString();

  try {
    final data = await BkoApi.get(path, token: token);
    final candidates = _extractUpNextCandidates(data);
    for (final candidate in candidates) {
      final ep = candidate['episode'] is Map
          ? Map<String, dynamic>.from(candidate['episode'] as Map)
          : Map<String, dynamic>.from(candidate);
      final nextId = '${ep['id'] ?? ''}'.trim();
      if (nextId.isEmpty || nextId == cleanId) continue;
      if (extraExcludedIds.contains(nextId)) continue;
      if (localDiscovery != null && !localDiscovery.allows(ep)) continue;

      final resolved = await _resolvePlayableEpisode(ep, token: token);
      if (resolved != null) return resolved;
    }
  } catch (_) {}
  return null;
}

List<Map<String, dynamic>> _extractUpNextCandidates(dynamic data) {
  if (data is List) {
    return data
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }
  if (data is! Map) return const [];

  final list = data['items'] ?? data['upNext'] ?? data['episodes'];
  if (list is List) {
    return list
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }
  for (final key in ['item', 'next', 'episode']) {
    if (data[key] is Map) {
      return [Map<String, dynamic>.from(data[key] as Map)];
    }
  }
  if (data['id'] != null && data['title'] != null) {
    return [Map<String, dynamic>.from(data)];
  }
  return const [];
}

Future<Map<String, dynamic>?> _resolvePlayableEpisode(
  Map<String, dynamic> ep, {
  String? token,
}) async {
  if (BkoApi.extractAudioUrl(ep) != null ||
      BkoApi.extractVideoUrl(ep) != null) {
    return ep;
  }

  final podcast = ep['podcast'] is Map ? ep['podcast'] as Map : null;
  final podcastSlug = '${podcast?['slug'] ?? ep['podcastSlug'] ?? ''}'.trim();
  final episodeSlug = '${ep['slug'] ?? ''}'.trim();
  final epId = '${ep['id'] ?? ''}'.trim();

  final destination = (podcastSlug.isNotEmpty && episodeSlug.isNotEmpty)
      ? '/podcasts/${Uri.encodeComponent(podcastSlug)}/episodes/${Uri.encodeComponent(episodeSlug)}'
      : (epId.isNotEmpty ? '/episodes/${Uri.encodeComponent(epId)}' : '');
  if (destination.isEmpty) return null;

  try {
    final details = await BkoApi.get(destination, token: token);
    if (details is Map) {
      final merged = <String, dynamic>{
        ...ep,
        ...Map<String, dynamic>.from(details),
      };
      if (BkoApi.extractAudioUrl(merged) != null ||
          BkoApi.extractVideoUrl(merged) != null) {
        return merged;
      }
    }
  } catch (_) {}
  return null;
}

Map<String, dynamic> _normalizeCard(Map item) {
  final map = Map<String, dynamic>.from(item);
  final ep = map['episode'] is Map
      ? Map<String, dynamic>.from(map['episode'] as Map)
      : map;
  final needsResolve =
      BkoApi.extractAudioUrl(ep) == null && BkoApi.extractVideoUrl(ep) == null;
  if (map['episode'] is Map) {
    return {
      ...map,
      'episode': {
        ...ep,
        if (needsResolve) '_recommendationCard': true,
      },
    };
  }
  return {
    ...map,
    if (needsResolve) '_recommendationCard': true,
  };
}

Future<List<Map<String, dynamic>>> _fetchItems(
  String path,
  String? token, {
  bool bypassCache = false,
}) async {
  try {
    final data = await BkoApi.get(
      path,
      token: token,
      bypassCache: bypassCache,
    );
    final items = data is Map ? data['items'] : (data is List ? data : null);
    if (items is! List) return [];
    final seen = <String>{};
    return items
        .whereType<Map>()
        .where((item) {
          final id = '${item['id'] ?? ''}';
          return id.isNotEmpty && item['title'] is String && seen.add(id);
        })
        .map((item) => <String, dynamic>{
              ...Map<String, dynamic>.from(item),
              // API cards deliberately omit media URLs. Resolve only on play.
              '_recommendationCard': true,
            })
        .toList();
  } catch (_) {
    return [];
  }
}

Future<List<Map<String, dynamic>>> _fetchShelves(
  String path,
  String? token, {
  bool bypassCache = false,
}) async {
  try {
    final data = await BkoApi.get(
      path,
      token: token,
      bypassCache: bypassCache,
    );
    final rawShelves = data is List
        ? data
        : (data is Map
            ? (data['shelves'] ?? data['sections'] ?? data['items'])
            : null);
    if (rawShelves is! List) return [];

    final shelves = <Map<String, dynamic>>[];
    final seenTitles = <String>{};
    for (final raw in rawShelves.whereType<Map>()) {
      final title = '${raw['title'] ?? ''}'.trim();
      final rawItems = raw['items'];
      if (title.isEmpty || rawItems is! List || rawItems.isEmpty) continue;

      final type = '${raw['type'] ?? 'EPISODE_ROW'}'.trim();
      final isPodcastRow = type == 'PODCAST_ROW';
      final seenItemIds = <String>{};
      final items = <Map<String, dynamic>>[];
      for (final item in rawItems.whereType<Map>()) {
        if (isPodcastRow) {
          final pod = item['podcast'] is Map ? item['podcast'] as Map : item;
          final id = '${pod['id'] ?? pod['slug'] ?? ''}'.trim();
          if (id.isNotEmpty && seenItemIds.add(id)) {
            items.add(item['podcast'] is Map
                ? Map<String, dynamic>.from(item)
                : {'podcast': Map<String, dynamic>.from(item)});
          }
        } else {
          final ep = item['episode'] is Map ? item['episode'] as Map : item;
          final id = '${ep['id'] ?? ''}'.trim();
          if (id.isNotEmpty && ep['title'] is String && seenItemIds.add(id)) {
            items.add(_normalizeCard(item));
          }
        }
      }
      if (items.isEmpty) continue;
      final dedupeKey = title.toLowerCase();
      if (!seenTitles.add(dedupeKey)) continue;

      final slug = '${raw['slug'] ?? raw['id'] ?? raw['key'] ?? ''}'.trim();
      final subtitle = raw['subtitle']?.toString().trim();
      shelves.add({
        if (raw['id'] != null) 'id': raw['id'],
        if (slug.isNotEmpty) 'slug': slug,
        'title': title,
        if (subtitle != null && subtitle.isNotEmpty) 'subtitle': subtitle,
        'type': type.isNotEmpty ? type : 'EPISODE_ROW',
        if (raw['kind'] != null) 'kind': raw['kind'],
        if (raw['reason'] != null) 'reason': raw['reason'],
        'items': items,
        '_dynamicShelf': true,
      });
    }
    return shelves;
  } catch (_) {
    return [];
  }
}
