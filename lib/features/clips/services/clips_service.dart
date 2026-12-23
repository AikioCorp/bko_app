import 'package:shared_preferences/shared_preferences.dart';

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

typedef ClipsDeleteFn = Future<dynamic> Function(
  String path, {
  Map<String, dynamic>? body,
  String? token,
});

/// Service API pour la rubrique Clips (`/api/v1/clips`).
/// Résilient en cas de 404 ou de backend non déployé afin de ne jamais casser l'accueil.
class ClipsService {
  static const String seenStorageKey = 'bko_seen_clip_ids';
  static const int maxSeenClipIds = 500;
  static const int _maxQueryExcludeIds = 150;

  final ClipsGetFn _get;
  final ClipsPostFn _post;
  final ClipsDeleteFn _delete;

  const ClipsService({
    ClipsGetFn getFn = BkoApi.get,
    ClipsPostFn postFn = BkoApi.post,
    ClipsDeleteFn deleteFn = BkoApi.delete,
  })  : _get = getFn,
        _post = postFn,
        _delete = deleteFn;

  Future<ClipsPage> fetchClips({
    int limit = 20,
    String? cursor,
    String? podcastId,
    bool excludeSeen = false,
    List<String>? excludeIds,
    String? token,
    bool bypassCache = false,
  }) async {
    final sanitizedExcludeIds = excludeIds
            ?.map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toList(growable: false) ??
        const <String>[];
    final queryExcludeIds = sanitizedExcludeIds.length > _maxQueryExcludeIds
        ? sanitizedExcludeIds
            .sublist(sanitizedExcludeIds.length - _maxQueryExcludeIds)
        : sanitizedExcludeIds;

    final queryParams = <String, String>{
      'limit': '$limit',
      if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      if (podcastId != null && podcastId.trim().isNotEmpty)
        'podcastId': podcastId.trim(),
      if (excludeSeen) 'excludeSeen': 'true',
      if (queryExcludeIds.isNotEmpty) 'excludeIds': queryExcludeIds.join(','),
    };
    final path = Uri(path: '/clips', queryParameters: queryParams).toString();

    try {
      final raw = await _get(
        path,
        token: token,
        bypassCache: bypassCache || excludeSeen || queryExcludeIds.isNotEmpty,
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

  /// Lit les IDs des clips déjà vus stockés localement (max 500).
  Future<List<String>> getLocalSeenIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(seenStorageKey);
      if (stored == null || stored.isEmpty) return const [];
      return stored
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Ajoute un ID de clip aux vus locaux en plafonnant aux 500 derniers IDs.
  Future<List<String>> markLocalSeen(String clipId) async {
    final cleanId = clipId.trim();
    if (cleanId.isEmpty) return getLocalSeenIds();

    try {
      final prefs = await SharedPreferences.getInstance();
      final current = List<String>.from(
        prefs.getStringList(seenStorageKey) ?? const <String>[],
      );
      current.remove(cleanId);
      current.add(cleanId);
      final trimmed = current.length > maxSeenClipIds
          ? current.sublist(current.length - maxSeenClipIds)
          : current;
      await prefs.setStringList(seenStorageKey, trimmed);
      return trimmed;
    } catch (_) {
      return const [];
    }
  }

  /// Efface la liste locale des clips vus.
  Future<void> clearLocalSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(seenStorageKey);
    } catch (_) {}
  }

  /// Vide les clips vus côté serveur (si authentifié) + localement.
  Future<int> clearSeenClips({String? token}) async {
    await clearLocalSeen();
    if (token == null || token.trim().isEmpty) {
      return 0;
    }
    try {
      final raw = await _delete('/clips/seen', token: token);
      if (raw is Map) {
        return _parseInt(raw['cleared']) ?? 0;
      }
      return 0;
    } catch (_) {
      return 0;
    }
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
    final total = _parseInt(payload['total']) ?? items.length;
    final totalAvailable = _parseInt(payload['totalAvailable']) ?? total;
    final unseenTotal = _parseInt(payload['unseenTotal']) ?? total;

    return ClipsPage(
      items: items,
      nextCursor: nextCursor,
      total: total,
      totalAvailable: totalAvailable,
      unseenTotal: unseenTotal,
    );
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value.toString().trim());
  }
}
