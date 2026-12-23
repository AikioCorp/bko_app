import 'dart:collection';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/bko_api.dart';
import '../models/clip_comment_model.dart';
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
  static const String onboardingSeenStorageKey = 'bko_clips_onboarding_seen_v1';
  static const String cachedFeedStorageKey = 'bko_clips_cached_feed_v1';
  static const int maxSeenClipIds = 500;
  static const int maxCachedClips = 30;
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
    } catch (error) {
      if (error is ApiException && error.statusCode == 404) return ClipsPage.empty;
      return ClipsPage(items: const [], requestFailed: true, offline: error is ApiException && error.statusCode == null);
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

  /// Récupère les commentaires paginés d'un clip.
  Future<ClipCommentsPage> fetchComments(
    String clipId, {
    int limit = 20,
    String? cursor,
    String? token,
  }) async {
    final cleanId = clipId.trim();
    if (cleanId.isEmpty) return ClipCommentsPage.empty;

    final queryParams = <String, String>{
      'limit': '$limit',
      if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
    };
    final path = Uri(
      path: '/clips/${Uri.encodeComponent(cleanId)}/comments',
      queryParameters: queryParams,
    ).toString();

    final raw = await _get(
      path,
      token: token,
      bypassCache: true,
    );
    return _parseCommentsPage(raw);
  }

  /// Publie un nouveau commentaire ou une réponse (`parentId`).
  Future<AddClipCommentResult> addComment(
    String clipId, {
    required String content,
    String? parentId,
    required String token,
  }) async {
    final cleanId = clipId.trim();
    final cleanContent = content.trim();
    if (cleanId.isEmpty || cleanContent.isEmpty) {
      throw const ApiException('Le commentaire ne peut pas être vide.');
    }

    final body = <String, dynamic>{
      'content': cleanContent,
      if (parentId != null && parentId.trim().isNotEmpty)
        'parentId': parentId.trim(),
    };

    final raw = await _post(
      '/clips/${Uri.encodeComponent(cleanId)}/comments',
      body,
      token: token,
    );
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      final commentRaw = map['comment'];
      if (commentRaw is Map) {
        final comment =
            ClipCommentModel.fromJson(Map<String, dynamic>.from(commentRaw));
        final commentsCount = _parseInt(map['commentsCount']) ?? 0;
        return AddClipCommentResult(
          comment: comment,
          commentsCount: commentsCount,
        );
      }
    }
    throw const ApiException('Impossible de publier le commentaire.');
  }

  /// Bascule le J'aime sur un commentaire.
  Future<ClipLikeResult> toggleCommentLike(
    String clipId,
    String commentId, {
    required String token,
  }) async {
    final cleanClipId = clipId.trim();
    final cleanCommentId = commentId.trim();
    final raw = await _post(
      '/clips/${Uri.encodeComponent(cleanClipId)}/comments/${Uri.encodeComponent(cleanCommentId)}/like',
      const {},
      token: token,
    );
    if (raw is Map) {
      final liked = raw['liked'] == true;
      final likesCount = _parseInt(raw['likesCount']) ?? 0;
      return ClipLikeResult(liked: liked, likesCount: likesCount);
    }
    throw const ApiException('Impossible de mettre à jour votre J’aime.');
  }

  /// Supprime un commentaire appartenant à l'utilisateur.
  Future<DeleteClipCommentResult> deleteComment(
    String clipId,
    String commentId, {
    required String token,
  }) async {
    final cleanClipId = clipId.trim();
    final cleanCommentId = commentId.trim();
    final raw = await _delete(
      '/clips/${Uri.encodeComponent(cleanClipId)}/comments/${Uri.encodeComponent(cleanCommentId)}',
      token: token,
    );
    if (raw is Map) {
      final deleted = raw['deleted'] == true;
      final commentsCount = _parseInt(raw['commentsCount']) ?? 0;
      return DeleteClipCommentResult(
        deleted: deleted,
        commentsCount: commentsCount,
      );
    }
    throw const ApiException('Impossible de supprimer ce commentaire.');
  }

  /// Récupère les IDs des émissions suivies par l'utilisateur connecté.
  Future<Set<String>> fetchFollowedPodcastIds({required String token}) async {
    if (token.trim().isEmpty) return const <String>{};
    try {
      final raw = await _get('/me/following', token: token, bypassCache: true);
      if (raw is List) {
        final ids = <String>{};
        for (final item in raw) {
          if (item is Map) {
            final podcast = item['podcast'];
            final id = (podcast is Map ? podcast['id'] : null) ??
                item['podcastId'] ??
                item['id'];
            final clean = '${id ?? ''}'.trim();
            if (clean.isNotEmpty) ids.add(clean);
          }
        }
        return ids;
      }
      return const <String>{};
    } catch (_) {
      return const <String>{};
    }
  }

  /// Suit ou cesse de suivre une émission.
  Future<bool> toggleFollowPodcast(
    String podcastId, {
    required bool currentlyFollowing,
    required String token,
  }) async {
    final cleanId = podcastId.trim();
    if (cleanId.isEmpty) return currentlyFollowing;
    if (currentlyFollowing) {
      await _delete(
        '/podcasts/${Uri.encodeComponent(cleanId)}/follow',
        token: token,
      );
      return false;
    } else {
      await _post(
        '/podcasts/${Uri.encodeComponent(cleanId)}/follow',
        const {},
        token: token,
      );
      return true;
    }
  }

  /// Indique si le tutoriel de première visite des Clips a déjà été vu.
  Future<bool> hasSeenClipsOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(onboardingSeenStorageKey) ?? false;
    } catch (_) {
      return true;
    }
  }

  /// Mémorise que le tutoriel de première visite des Clips a été vu.
  Future<void> markClipsOnboardingSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(onboardingSeenStorageKey, true);
    } catch (_) {}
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

  /// Alterne les clips par émission (round-robin) lorsque plusieurs émissions
  /// sont présentes dans le lot, afin d'éviter une longue série d'une seule émission.
  static List<ClipModel> interleaveByPodcast(List<ClipModel> items) {
    if (items.length <= 2) return List<ClipModel>.from(items);

    final buckets = <String, Queue<ClipModel>>{};
    for (final clip in items) {
      final podId = clip.podcast?.id.trim() ?? '';
      final podName = clip.podcast?.name.trim() ?? '';
      final key = podId.isNotEmpty
          ? 'id:$podId'
          : (podName.isNotEmpty ? 'name:$podName' : 'clip:${clip.id}');
      buckets.putIfAbsent(key, Queue<ClipModel>.new).add(clip);
    }

    if (buckets.length <= 1) {
      return List<ClipModel>.from(items);
    }

    final result = <ClipModel>[];
    final activeQueues = buckets.values.toList();
    while (activeQueues.isNotEmpty) {
      for (var i = 0; i < activeQueues.length;) {
        final queue = activeQueues[i];
        result.add(queue.removeFirst());
        if (queue.isEmpty) {
          activeQueues.removeAt(i);
        } else {
          i++;
        }
      }
    }
    return result;
  }

  /// Sauvegarde localement les derniers clips chargés pour affichage instantané
  /// au lancement, même sur réseau lent ou instable.
  Future<void> saveCachedClipsPage(ClipsPage page) async {
    if (page.items.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cappedItems = page.items.length > maxCachedClips
          ? page.items.sublist(0, maxCachedClips)
          : page.items;
      final cachedPage = ClipsPage(
        items: cappedItems,
        nextCursor: page.nextCursor,
        total: page.total,
        totalAvailable: page.totalAvailable,
        unseenTotal: page.unseenTotal,
      );
      await prefs.setString(
        cachedFeedStorageKey,
        jsonEncode(cachedPage.toJson()),
      );
    } catch (_) {}
  }

  /// Lit la dernière liste de clips sauvegardée localement.
  Future<ClipsPage?> getCachedClipsPage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(cachedFeedStorageKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final page = ClipsPage.fromJson(Map<String, dynamic>.from(decoded));
      return page.items.isEmpty ? null : page;
    } catch (_) {
      return null;
    }
  }

  /// Vide le cache local des clips.
  Future<void> clearCachedClipsPage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(cachedFeedStorageKey);
    } catch (_) {}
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
    await clearCachedClipsPage();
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

  ClipCommentsPage _parseCommentsPage(dynamic raw) {
    if (raw == null) return ClipCommentsPage.empty;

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
            .map((m) => ClipCommentModel.fromJson(Map<String, dynamic>.from(m)))
            .where((c) => c.id.isNotEmpty)
            .toList(growable: false);
        return ClipCommentsPage(items: items, total: items.length);
      }
      return ClipCommentsPage.empty;
    }

    final rawItems = payload['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((m) => ClipCommentModel.fromJson(Map<String, dynamic>.from(m)))
            .where((c) => c.id.isNotEmpty)
            .toList(growable: false)
        : <ClipCommentModel>[];

    final rawCursor = payload['nextCursor']?.toString().trim();
    final nextCursor =
        rawCursor != null && rawCursor.isNotEmpty ? rawCursor : null;
    final total = _parseInt(payload['total']) ?? items.length;

    return ClipCommentsPage(
      items: items,
      nextCursor: nextCursor,
      total: total,
    );
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value.toString().trim());
  }
}
