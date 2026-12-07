import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/local_discovery.dart';
import '../../core/network/bko_api.dart';
import '../auth/auth_controller.dart';

// Independent from /home: a slow or unavailable recommendation service must
// never hold up the catalogue. The screen uses its local ranking until ready.
final trendingRecommendationsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  final token = ref.watch(authProvider.select((auth) => auth.token));
  return _fetch('/recommendations/trending?limit=12', token);
});

final forYouRecommendationsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final token = ref.watch(authProvider.select((auth) => auth.token));
  final selection = ref.watch(localDiscoveryProvider.select((local) => (
        loaded: local.loaded,
        topics: local.interests.take(20).join(','),
        recent: local.recent
            .map((episode) => '${episode['id'] ?? ''}')
            .where((id) => id.isNotEmpty && !id.startsWith('podcast:'))
            .take(100)
            .join(','),
      )));
  if (!selection.loaded) return [];
  return _fetch(
      Uri(path: '/recommendations/for-you', queryParameters: {
        'limit': '12',
        if (selection.topics.isNotEmpty) 'topics': selection.topics,
        if (selection.recent.isNotEmpty) 'recentEpisodeIds': selection.recent,
      }).toString(),
      token);
});

Future<List<Map<String, dynamic>>> _fetch(String path, String? token) async {
  try {
    final data = await BkoApi.get(path, token: token);
    final items = data is Map ? data['items'] : null;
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
