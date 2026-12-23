import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/auth_controller.dart';
import '../models/clip_model.dart';
import '../services/clips_service.dart';

final clipsServiceProvider = Provider<ClipsService>((ref) {
  return const ClipsService();
});

/// Page des clips affichés sur la rangée « Clips » de l'accueil.
/// Priorise les clips non vus, avec fallback automatique sur tous les clips si tout est déjà vu.
final homeClipsPageProvider = FutureProvider<ClipsPage>((ref) async {
  final service = ref.watch(clipsServiceProvider);
  final token = ref.watch(authProvider.select((s) => s.token));
  final localSeenIds = await service.getLocalSeenIds();

  final unseenPage = await service.fetchClips(
    limit: 12,
    excludeSeen: true,
    excludeIds: localSeenIds,
    token: token,
  );
  if (unseenPage.items.isNotEmpty) {
    return ClipsPage(
      items: ClipsService.interleaveByPodcast(unseenPage.items),
      nextCursor: unseenPage.nextCursor,
      total: unseenPage.total,
      totalAvailable: unseenPage.totalAvailable,
      unseenTotal: unseenPage.unseenTotal,
    );
  }

  // Fallback sur tous les clips si tout a déjà été vu
  if (unseenPage.totalAvailable > 0 || localSeenIds.isNotEmpty) {
    final allPage = await service.fetchClips(
      limit: 12,
      excludeSeen: false,
      token: token,
    );
    return ClipsPage(
      items: ClipsService.interleaveByPodcast(allPage.items),
      nextCursor: allPage.nextCursor,
      total: allPage.total,
      totalAvailable: allPage.totalAvailable > 0
          ? allPage.totalAvailable
          : unseenPage.totalAvailable,
      unseenTotal: 0,
    );
  }

  return unseenPage;
});

/// Liste des clips affichés sur la rangée « Clips » de l'accueil (compatibilité).
/// Retourne toujours une liste vide en cas de 404 ou d'erreur réseau.
final homeClipsProvider = FutureProvider<List<ClipModel>>((ref) async {
  final page = await ref.watch(homeClipsPageProvider.future);
  return page.items;
});

class ClipsFeedState {
  final bool requestFailed, offline;
  final List<ClipModel> items;
  final String? nextCursor;
  final int total;
  final int totalAvailable;
  final int unseenTotal;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasLoadedOnce;

  const ClipsFeedState({
    this.requestFailed = false, this.offline = false,
    this.items = const [],
    this.nextCursor,
    this.total = 0,
    this.totalAvailable = 0,
    this.unseenTotal = 0,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasLoadedOnce = false,
  });

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  /// Vrai lorsque tous les clips disponibles ont déjà été vus.
  bool get allSeen => hasLoadedOnce && items.isEmpty && totalAvailable > 0;

  /// Nombre total réel à afficher dans le compteur (ex. `1 / 134`),
  /// basé sur le serveur et jamais limité au seul lot chargé.
  int get displayTotal {
    final serverTotal =
        unseenTotal > 0 ? unseenTotal : (total > 0 ? total : totalAvailable);
    return serverTotal > items.length ? serverTotal : items.length;
  }

  ClipsFeedState copyWith({
    bool? requestFailed, bool? offline,
    List<ClipModel>? items,
    String? nextCursor,
    bool clearNextCursor = false,
    int? total,
    int? totalAvailable,
    int? unseenTotal,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasLoadedOnce,
  }) {
    return ClipsFeedState(
      requestFailed: requestFailed ?? this.requestFailed, offline: offline ?? this.offline,
      items: items ?? this.items,
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
      total: total ?? this.total,
      totalAvailable: totalAvailable ?? this.totalAvailable,
      unseenTotal: unseenTotal ?? this.unseenTotal,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasLoadedOnce: hasLoadedOnce ?? this.hasLoadedOnce,
    );
  }
}

class ClipsFeedNotifier extends StateNotifier<ClipsFeedState> {
  final ClipsService _service;
  final String? Function() _tokenReader;
  final Set<String> _viewedClipIds = <String>{};
  final Set<String> _likingClipIds = <String>{};
  bool _sessionExcludeSeen = true;
  List<String> _sessionExcludeIds = const <String>[];

  ClipsFeedNotifier({
    required ClipsService service,
    required String? Function() tokenReader,
  })  : _service = service,
        _tokenReader = tokenReader,
        super(const ClipsFeedState());

  /// Pré-remplit immédiatement l'état depuis les clips déjà chargés sur l'accueil
  /// pour une ouverture instantanée sans attendre un second appel réseau.
  int seedFromHomePage(ClipsPage page, {String? initialClipId}) {
    if (state.items.isNotEmpty || page.items.isEmpty) return 0;

    final list = ClipsService.interleaveByPodcast(page.items);
    final cleanStartId = initialClipId?.trim();
    var initialIndex = 0;
    if (cleanStartId != null && cleanStartId.isNotEmpty) {
      final idx = list.indexWhere((c) => c.id == cleanStartId);
      if (idx >= 0) {
        initialIndex = idx;
      }
    }

    state = ClipsFeedState(
      requestFailed: page.requestFailed, offline: page.offline,
      items: list,
      nextCursor: page.nextCursor,
      total: page.total,
      totalAvailable: page.totalAvailable,
      unseenTotal: page.unseenTotal,
      isLoading: false,
      isLoadingMore: false,
      hasLoadedOnce: false,
    );
    return initialIndex;
  }

  /// Pré-remplit immédiatement l'état depuis le cache local JSON (SharedPreferences)
  /// pour un affichage instantané même si la connexion est lente ou instable.
  Future<int> seedFromCache({String? initialClipId}) async {
    if (state.items.isNotEmpty) return 0;
    final cached = await _service.getCachedClipsPage();
    if (!mounted || cached == null || cached.items.isEmpty) return 0;

    final seenIds = (await _service.getLocalSeenIds()).toSet();
    if (!mounted) return 0;

    final cleanStartId = initialClipId?.trim();
    final filtered = cached.items
        .where((c) => !seenIds.contains(c.id) || c.id == cleanStartId)
        .toList(growable: false);
    final sourceList = filtered.isNotEmpty ? filtered : cached.items;
    final list = ClipsService.interleaveByPodcast(sourceList);

    var initialIndex = 0;
    if (cleanStartId != null && cleanStartId.isNotEmpty) {
      final idx = list.indexWhere((c) => c.id == cleanStartId);
      if (idx >= 0) {
        initialIndex = idx;
      }
    }

    state = ClipsFeedState(
      items: list,
      nextCursor: cached.nextCursor,
      total: cached.total,
      totalAvailable: cached.totalAvailable,
      unseenTotal: cached.unseenTotal,
      isLoading: false,
      isLoadingMore: false,
      hasLoadedOnce: false,
    );
    return initialIndex;
  }

  Future<int> loadInitial({
    String? initialClipId,
    String? podcastId,
    bool excludeSeen = true,
  }) async {
    if (state.isLoading) return 0;
    state = state.copyWith(isLoading: true);

    final token = _tokenReader();
    final cleanStartId = initialClipId?.trim();
    final localSeen = excludeSeen
        ? await _service.getLocalSeenIds()
        : const <String>[];
    final effectiveExcludeIds = cleanStartId != null && cleanStartId.isNotEmpty
        ? localSeen.where((id) => id != cleanStartId).toList(growable: false)
        : localSeen;

    _sessionExcludeSeen = excludeSeen;
    _sessionExcludeIds = effectiveExcludeIds;

    final page = await _service.fetchClips(
      limit: 20,
      podcastId: podcastId,
      excludeSeen: excludeSeen,
      excludeIds: effectiveExcludeIds,
      token: token,
      bypassCache: true,
    );

    final rawList = podcastId == null
        ? ClipsService.interleaveByPodcast(page.items)
        : List<ClipModel>.from(page.items);
    final list = List<ClipModel>.from(rawList);
    int initialIndex = 0;

    if (cleanStartId != null && cleanStartId.isNotEmpty) {
      final existingIdx = list.indexWhere((c) => c.id == cleanStartId);
      if (existingIdx >= 0) {
        initialIndex = existingIdx;
      } else {
        final targetClip = await _service.fetchClipById(
          cleanStartId,
          token: token,
        );
        if (targetClip != null) {
          list.insert(0, targetClip);
          initialIndex = 0;
        }
      }
    }

    if (!mounted) return initialIndex;

    // Si le réseau a échoué (réponse vide sans totalAvailable) mais qu'on avait déjà
    // des clips préchargés (cache local ou accueil), on les conserve pour rester fluide hors-ligne.
    if (page.requestFailed && list.isEmpty && podcastId == null && state.items.isNotEmpty) {
      state = state.copyWith(
        requestFailed: true, offline: page.offline,
        isLoading: false,
        hasLoadedOnce: true,
      );
      return 0;
    }

    if (podcastId == null && list.isNotEmpty) {
      unawaited(
        _service.saveCachedClipsPage(
          ClipsPage(
            items: list,
            nextCursor: page.nextCursor,
            total: page.total,
            totalAvailable: page.totalAvailable,
            unseenTotal: page.unseenTotal,
          ),
        ),
      );
    }

    state = ClipsFeedState(
      requestFailed: page.requestFailed, offline: page.offline,
      items: list,
      nextCursor: page.nextCursor,
      total: page.total,
      totalAvailable: page.totalAvailable,
      unseenTotal: page.unseenTotal,
      isLoading: false,
      isLoadingMore: false,
      hasLoadedOnce: true,
    );
    return initialIndex;
  }

  Future<void> loadMore({String? podcastId}) async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    state = state.copyWith(isLoadingMore: true);

    final page = await _service.fetchClips(
      limit: 20,
      cursor: state.nextCursor,
      podcastId: podcastId,
      excludeSeen: _sessionExcludeSeen,
      excludeIds: _sessionExcludeIds,
      token: _tokenReader(),
    );

    if (!mounted) return;
    final existingIds = state.items.map((c) => c.id).toSet();
    final deduplicated =
        page.items.where((c) => existingIds.add(c.id)).toList(growable: false);
    final appended = podcastId == null
        ? ClipsService.interleaveByPodcast(deduplicated)
        : deduplicated;

    final merged = [...state.items, ...appended];
    if (podcastId == null && appended.isNotEmpty) {
      unawaited(
        _service.saveCachedClipsPage(
          ClipsPage(
            items: merged,
            nextCursor: page.nextCursor,
            total: page.total > 0 ? page.total : state.total,
            totalAvailable: page.totalAvailable > 0
                ? page.totalAvailable
                : state.totalAvailable,
            unseenTotal:
                page.unseenTotal > 0 ? page.unseenTotal : state.unseenTotal,
          ),
        ),
      );
    }

    state = state.copyWith(
      items: merged,
      nextCursor: page.nextCursor,
      clearNextCursor: page.nextCursor == null || page.nextCursor!.isEmpty,
      total: page.total > 0 ? page.total : state.total,
      totalAvailable: page.totalAvailable > 0
          ? page.totalAvailable
          : state.totalAvailable,
      unseenTotal:
          page.unseenTotal > 0 ? page.unseenTotal : state.unseenTotal,
      isLoadingMore: false,
    );
  }

  /// Marque un clip comme vu (API + SharedPreferences) sans le retirer de la session en cours.
  Future<void> markViewed(String clipId) async {
    if (clipId.isEmpty || !_viewedClipIds.add(clipId)) return;
    await _service.markLocalSeen(clipId);
    final updatedViews = await _service.recordView(
      clipId,
      token: _tokenReader(),
    );
    if (!mounted || updatedViews == null) return;
    _replaceClip(clipId, (c) => c.copyWith(viewsCount: updatedViews));
  }

  /// Vide les clips vus (serveur + local) et recharge le flux complet.
  Future<int> resetSeenAndReload({String? podcastId}) async {
    if (state.isLoading) return 0;
    state = state.copyWith(isLoading: true);
    await _service.clearSeenClips(token: _tokenReader());
    _viewedClipIds.clear();
    _sessionExcludeIds = const <String>[];
    if (!mounted) return 0;
    state = state.copyWith(isLoading: false);
    return loadInitial(podcastId: podcastId, excludeSeen: false);
  }

  Future<bool> toggleLike(String clipId) async {
    final token = _tokenReader();
    if (token == null || token.isEmpty) return false;
    if (_likingClipIds.contains(clipId)) return true;

    final idx = state.items.indexWhere((c) => c.id == clipId);
    if (idx < 0) return false;

    final previous = state.items[idx];
    final nextLiked = !previous.liked;
    final nextCount =
        (previous.likesCount + (nextLiked ? 1 : -1)).clamp(0, 1 << 30);

    _likingClipIds.add(clipId);
    // Mise à jour optimiste
    _replaceClip(
      clipId,
      (c) => c.copyWith(liked: nextLiked, likesCount: nextCount),
    );

    try {
      final result = await _service.toggleLike(clipId, token: token);
      if (mounted) {
        _replaceClip(
          clipId,
          (c) => c.copyWith(
            liked: result.liked,
            likesCount: result.likesCount,
          ),
        );
      }
      return true;
    } catch (_) {
      // Rollback optimiste
      if (mounted) {
        _replaceClip(clipId, (_) => previous);
      }
      rethrow;
    } finally {
      _likingClipIds.remove(clipId);
    }
  }

  /// Passe le clip en J'aime sans jamais retirer un J'aime déjà actif (double-tap TikTok).
  Future<bool> likeOnly(String clipId) async {
    final idx = state.items.indexWhere((c) => c.id == clipId);
    if (idx < 0) return false;
    if (state.items[idx].liked) return true;
    return toggleLike(clipId);
  }

  /// Met à jour immédiatement le compteur de commentaires d'un clip dans le flux.
  void setCommentsCount(String clipId, int commentsCount) {
    final safeCount = commentsCount < 0 ? 0 : commentsCount;
    _replaceClip(clipId, (c) => c.copyWith(commentsCount: safeCount));
  }

  void _replaceClip(String clipId, ClipModel Function(ClipModel) transform) {
    final idx = state.items.indexWhere((c) => c.id == clipId);
    if (idx < 0) return;
    final updated = List<ClipModel>.from(state.items);
    updated[idx] = transform(updated[idx]);
    state = state.copyWith(items: updated);
  }
}

final clipsFeedProvider =
    StateNotifierProvider.autoDispose<ClipsFeedNotifier, ClipsFeedState>((ref) {
  final service = ref.watch(clipsServiceProvider);
  return ClipsFeedNotifier(
    service: service,
    tokenReader: () => ref.read(authProvider).token,
  );
});
