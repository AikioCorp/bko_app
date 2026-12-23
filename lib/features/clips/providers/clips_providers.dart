import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/auth_controller.dart';
import '../models/clip_model.dart';
import '../services/clips_service.dart';

final clipsServiceProvider = Provider<ClipsService>((ref) {
  return const ClipsService();
});

/// Liste des clips affichés sur la rangée « Clips » de l'accueil.
/// Retourne toujours une liste vide en cas de 404 ou d'erreur réseau.
final homeClipsProvider = FutureProvider<List<ClipModel>>((ref) async {
  final service = ref.watch(clipsServiceProvider);
  final token = ref.watch(authProvider.select((s) => s.token));
  final page = await service.fetchClips(limit: 12, token: token);
  return page.items;
});

class ClipsFeedState {
  final List<ClipModel> items;
  final String? nextCursor;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasLoadedOnce;

  const ClipsFeedState({
    this.items = const [],
    this.nextCursor,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasLoadedOnce = false,
  });

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  ClipsFeedState copyWith({
    List<ClipModel>? items,
    String? nextCursor,
    bool clearNextCursor = false,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasLoadedOnce,
  }) {
    return ClipsFeedState(
      items: items ?? this.items,
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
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

  ClipsFeedNotifier({
    required ClipsService service,
    required String? Function() tokenReader,
  })  : _service = service,
        _tokenReader = tokenReader,
        super(const ClipsFeedState());

  Future<int> loadInitial({String? initialClipId, String? podcastId}) async {
    if (state.isLoading) return 0;
    state = state.copyWith(isLoading: true);

    final token = _tokenReader();
    final page = await _service.fetchClips(
      limit: 20,
      podcastId: podcastId,
      token: token,
    );

    final list = List<ClipModel>.from(page.items);
    int initialIndex = 0;

    final cleanStartId = initialClipId?.trim();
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
    state = ClipsFeedState(
      items: list,
      nextCursor: page.nextCursor,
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
      token: _tokenReader(),
    );

    if (!mounted) return;
    final existingIds = state.items.map((c) => c.id).toSet();
    final appended =
        page.items.where((c) => existingIds.add(c.id)).toList(growable: false);

    state = state.copyWith(
      items: [...state.items, ...appended],
      nextCursor: page.nextCursor,
      clearNextCursor: page.nextCursor == null || page.nextCursor!.isEmpty,
      isLoadingMore: false,
    );
  }

  Future<void> markViewed(String clipId) async {
    if (clipId.isEmpty || !_viewedClipIds.add(clipId)) return;
    final updatedViews = await _service.recordView(
      clipId,
      token: _tokenReader(),
    );
    if (!mounted || updatedViews == null) return;
    _replaceClip(clipId, (c) => c.copyWith(viewsCount: updatedViews));
  }

  Future<bool> toggleLike(String clipId) async {
    final token = _tokenReader();
    if (token == null || token.isEmpty) return false;
    if (_likingClipIds.contains(clipId)) return true;

    final idx = state.items.indexWhere((c) => c.id == clipId);
    if (idx < 0) return false;

    final previous = state.items[idx];
    final nextLiked = !previous.liked;
    final nextCount = (previous.likesCount + (nextLiked ? 1 : -1)).clamp(0, 1 << 30);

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
