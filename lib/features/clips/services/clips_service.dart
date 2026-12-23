import '../../../core/network/bko_api.dart';
import '../models/clip_model.dart';

typedef ClipsGetFn = Future<dynamic> Function(
  String path, {
  String? token,
  bool bypassCache,
});

typedef ClipsPostFn = Future<dynamic> Function(
  String path,
  Map<String, dynamic> body, {
  String? token,
});

/// Service API pour la rubrique Clips (`/api/v1/clips`).
/// Résilient en cas de 404 ou de backend non déployé afin de ne jamais casser l'accueil.
class ClipsService {
  final ClipsGetFn _get;
  final ClipsPostFn _post;

  const ClipsService({
    ClipsGetFn getFn = BkoApi.get,
    ClipsPostFn postFn = BkoApi.post,
  })  : _get = getFn,
        _post = postFn;

  Future<ClipsPage> fetchClips({
    int limit = 20,
    String? cursor,
    String? podcastId,
    String? token,
    bool bypassCache = false,
  }) async {
    final queryParams = <String, String>{
      'limit': '$limit',
      if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      if (podcastId != null && podcastId.trim().isNotEmpty)
        'podcastId': podcastId.trim(),
    };
    final path = Uri(path: '/clips', queryParameters: queryParams).toString();

    try {
      final raw = await _get(
        path,
        token: token,
        bypassCache: bypassCache,
      );
      return _parsePage(raw);
    } catch (_) {
      return ClipsPage.empty;
    }
  }

  Future<ClipModel?> fetchClipById(
    String id, {
    String? token,
  }) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;

    try {
      final raw = await _get(
        '/clips/${Uri.encodeComponent(cleanId)}',
        token: token,
      );
      if (raw is Map) {
        final map = Map<String, dynamic>.from(raw);
        final clipRaw = map['clip'];
        if (clipRaw is Map) {
          final clip = ClipModel.fromJson(Map<String, dynamic>.from(clipRaw));
          return clip.id.isNotEmpty ? clip : null;
        }
        if (map['id'] != null) {
          final clip = ClipModel.fromJson(map);
          return clip.id.isNotEmpty ? clip : null;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<int?> recordView(
    String id, {
    String? token,
  }) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;

    try {
      final raw = await _post(
        '/clips/${Uri.encodeComponent(cleanId)}/view',
        const {},
        token: token,
      );
      if (raw is Map && raw['viewsCount'] is num) {
        return (raw['viewsCount'] as num).round();
      }
      if (raw is Map && raw['viewsCount'] != null) {
        return int.tryParse('${raw['viewsCount']}');
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<ClipLikeResult> toggleLike(
    String id, {
    required String token,
  }) async {
    final cleanId = id.trim();
    final raw = await _post(
      '/clips/${Uri.encodeComponent(cleanId)}/like',
      const {},
      token: token,
    );
    if (raw is Map) {
      final liked = raw['liked'] == true;
      final countRaw = raw['likesCount'];
      final likesCount = countRaw is num
          ? countRaw.round()
          : int.tryParse('$countRaw') ?? 0;
      return ClipLikeResult(liked: liked, likesCount: likesCount);
    }
    throw const ApiException('Impossible de mettre à jour votre mention J’aime.');
  }

  ClipsPage _parsePage(dynamic raw) {
    if (raw == null) return ClipsPage.empty;

    Map<String, dynamic>? payload;
    if (raw is Map) {
      payload = Map<String, dynamic>.from(raw);
      if (payload['items'] == null && payload['data'] is Map) {
        payload = Map<String, dynamic>.from(payload['data'] as Map);
      }
    }

    if (payload == null) {
      if (raw is List) {
        final items = raw
            .whereType<Map>()
            .map((m) => ClipModel.fromJson(Map<String, dynamic>.from(m)))
            .where((c) => c.id.isNotEmpty)
            .toList();
        return ClipsPage(items: items, total: items.length);
      }
      return ClipsPage.empty;
    }

    final rawItems = payload['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((m) => ClipModel.fromJson(Map<String, dynamic>.from(m)))
            .where((c) => c.id.isNotEmpty)
            .toList()
        : <ClipModel>[];

    final rawCursor = payload['nextCursor']?.toString().trim();
    final nextCursor =
        rawCursor != null && rawCursor.isNotEmpty ? rawCursor : null;
    final rawTotal = payload['total'];
    final total = rawTotal is num
        ? rawTotal.round()
        : int.tryParse('$rawTotal') ?? items.length;

    return ClipsPage(
      items: items,
      nextCursor: nextCursor,
      total: total,
    );
  }
}
