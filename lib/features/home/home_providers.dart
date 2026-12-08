import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/bko_api.dart';
import '../auth/auth_controller.dart';

class HomeDataState {
  final Map<String, dynamic>? homeData;
  final List<dynamic> categories;
  final List<dynamic> historyData;
  final String selectedCategory;
  final List<dynamic> feedItems;
  final String? nextCursor;
  final bool hasMore;
  final bool isLoading;
  final bool isRefreshing;
  final bool isLoadingMore;
  final String? error;
  final String? feedError;
  final DateTime? lastFetched;

  const HomeDataState({
    this.homeData,
    this.categories = const [],
    this.historyData = const [],
    this.selectedCategory = 'all',
    this.feedItems = const [],
    this.nextCursor,
    this.hasMore = false,
    this.isLoading = false,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.error,
    this.feedError,
    this.lastFetched,
  });

  bool get hasData => homeData != null;

  HomeDataState copyWith({
    Map<String, dynamic>? homeData,
    List<dynamic>? categories,
    List<dynamic>? historyData,
    String? selectedCategory,
    List<dynamic>? feedItems,
    String? nextCursor,
    bool? hasMore,
    bool? isLoading,
    bool? isRefreshing,
    bool? isLoadingMore,
    String? error,
    String? feedError,
    DateTime? lastFetched,
    bool clearError = false,
    bool clearFeedError = false,
    bool clearCursor = false,
    bool clearHomeData = false,
  }) {
    return HomeDataState(
      homeData: clearHomeData ? null : (homeData ?? this.homeData),
      categories: categories ?? this.categories,
      historyData: historyData ?? this.historyData,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      feedItems: feedItems ?? this.feedItems,
      nextCursor: clearCursor ? null : (nextCursor ?? this.nextCursor),
      hasMore: hasMore ?? this.hasMore,
      isLoading: isLoading ?? this.isLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: clearError ? null : (error ?? this.error),
      feedError: clearFeedError ? null : (feedError ?? this.feedError),
      lastFetched: lastFetched ?? this.lastFetched,
    );
  }
}

class HomeDataNotifier extends StateNotifier<HomeDataState> {
  final Ref ref;
  Future<void>? _inFlightFetch;
  int _requestGeneration = 0;
  String _activeAuthKey = '';

  HomeDataNotifier(this.ref) : super(const HomeDataState()) {
    _activeAuthKey = _authKeyOf(ref.read(authProvider));
    fetchInitial();
  }

  static String _authKeyOf(AuthState auth) {
    final userId = auth.user?['id']?.toString() ?? '';
    final token = auth.token ?? '';
    return '${auth.isAuthenticated}|$userId|$token';
  }

  List<dynamic> _asList(dynamic value) {
    if (value is List) return List<dynamic>.from(value);
    if (value is Map && value['data'] is List) {
      return List<dynamic>.from(value['data'] as List);
    }
    return [];
  }

  Future<void> fetchInitial() async {
    if (state.hasData && state.feedItems.isNotEmpty) {
      final now = DateTime.now();
      if (state.lastFetched == null ||
          now.difference(state.lastFetched!) > const Duration(minutes: 5)) {
        refresh(silent: true);
      }
      return;
    }
    await _performFetch(isInitial: true);
  }

  Future<void> refresh({
    bool silent = false,
    bool forceFresh = false,
    int? sessionSeed,
  }) async {
    if (!forceFresh && _inFlightFetch != null) return _inFlightFetch!;
    final future = _performFetch(
      isInitial: false,
      silent: silent,
      forceFresh: forceFresh,
      sessionSeed: sessionSeed,
    );
    _inFlightFetch = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightFetch, future)) {
        _inFlightFetch = null;
      }
    }
  }

  Future<void> _performFetch({
    required bool isInitial,
    bool silent = false,
    bool forceFresh = false,
    int? sessionSeed,
  }) async {
    final int thisGeneration = ++_requestGeneration;
    final auth = ref.read(authProvider);
    final String thisAuthKey = _authKeyOf(auth);

    if (isInitial) {
      state = state.copyWith(isLoading: true, clearError: true);
    } else if (!silent) {
      state = state.copyWith(isRefreshing: true, clearError: true);
    }

    try {
      final previousSlides = state.homeData?['heroSlides'];
      final previousIds = previousSlides is List
          ? previousSlides
              .map((slide) {
                if (slide is! Map || slide['episode'] is! Map) return '';
                return slide['episode']['id']?.toString() ?? '';
              })
              .where((id) => id.isNotEmpty)
              .take(12)
              .join(',')
          : '';
      final renewHero = !isInitial;
      final homeUrl = Uri(path: '/home', queryParameters: {
        'country': 'all',
        'category': state.selectedCategory,
        if (renewHero) 'refreshHero': '1',
        if (forceFresh) 'refresh': '1',
        if (sessionSeed != null) 'seed': '$sessionSeed',
        if (forceFresh) '_t': '${DateTime.now().millisecondsSinceEpoch}',
        if (renewHero && previousIds.isNotEmpty) 'previousHeroIds': previousIds,
      }).toString();

      final homeDataRes = await BkoApi.get(
        homeUrl,
        token: auth.isAuthenticated ? auth.token : null,
        bypassCache: forceFresh,
      );
      final categoriesRes = await BkoApi.get(
        '/categories',
        bypassCache: forceFresh,
      );

      List<dynamic> history = [];
      if (auth.isAuthenticated &&
          auth.token != null &&
          auth.token!.isNotEmpty) {
        try {
          final h = await BkoApi.get(
            '/me/continue-listening',
            token: auth.token,
            bypassCache: forceFresh,
          );
          history = _asList(h);
        } catch (_) {}
      }

      // Vérification stricte d'identité et de génération :
      // Si l'utilisateur ou le token a changé ou qu'une nouvelle requête a été initiée entre-temps,
      // la réponse est obsolète et ne doit JAMAIS écraser l'état courant.
      if (thisGeneration != _requestGeneration ||
          thisAuthKey != _activeAuthKey) {
        return;
      }

      final homeMap =
          homeDataRes is Map ? Map<String, dynamic>.from(homeDataRes) : null;
      final feedMap = homeMap?['feed'] is Map
          ? Map<String, dynamic>.from(homeMap!['feed'] as Map)
          : null;
      var initialFeedItems =
          feedMap != null ? _asList(feedMap['items']) : <dynamic>[];
      if (initialFeedItems.isEmpty) {
        initialFeedItems = _asList(homeMap?['feedEpisodes']);
      }
      var nextCursor = feedMap?['nextCursor']?.toString();
      var hasMore = feedMap?['hasMore'] == true;

      // Filet de sécurité résilient : si le feed personnalisé est vide, utiliser les derniers épisodes de l'accueil
      if (initialFeedItems.isEmpty && homeMap != null) {
        final latest = _asList(homeMap['latestEpisodes']);
        if (latest.isNotEmpty) {
          initialFeedItems = latest;
          hasMore = true;
        }
      }

      state = state.copyWith(
        homeData: homeMap,
        categories: _asList(categoriesRes),
        historyData: history,
        feedItems: initialFeedItems,
        nextCursor: nextCursor,
        clearCursor: nextCursor == null,
        hasMore: hasMore,
        isLoading: false,
        isRefreshing: false,
        lastFetched: DateTime.now(),
        clearError: true,
        clearFeedError: true,
      );
    } catch (e) {
      if (thisGeneration != _requestGeneration ||
          thisAuthKey != _activeAuthKey) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        isRefreshing: false,
        error: isInitial
            ? 'Impossible de charger le contenu d\'accueil.'
            : 'Actualisation impossible. Le contenu précédent reste disponible.',
      );
    }
  }

  /// Change de catégorie et recharge immédiatement les sections adaptées
  Future<void> selectCategory(String category) async {
    final nextCat = category.isEmpty ? 'all' : category;
    if (nextCat == state.selectedCategory) return;

    state = state.copyWith(
      selectedCategory: nextCat,
      isLoading: true,
      feedItems: const [],
      clearCursor: true,
      clearFeedError: true,
      hasMore: false,
      isLoadingMore: false,
    );
    // Une ancienne actualisation ne doit pas absorber la nouvelle catégorie.
    await _performFetch(isInitial: true);
  }

  /// Défilement infini : charge le lot d'épisodes suivant
  Future<void> fetchMoreFeed() async {
    if (state.isLoadingMore || !state.hasMore) return;

    state = state.copyWith(isLoadingMore: true, clearFeedError: true);
    final int thisGeneration = _requestGeneration;
    final auth = ref.read(authProvider);
    final String thisAuthKey = _authKeyOf(auth);

    try {
      final cursorParam =
          state.nextCursor != null ? '&cursor=${state.nextCursor}' : '';
      final feedRes = await BkoApi.get(
        '/home/feed?country=all&category=${state.selectedCategory}$cursorParam&limit=12',
        token: auth.isAuthenticated ? auth.token : null,
      );

      if (thisGeneration != _requestGeneration ||
          thisAuthKey != _activeAuthKey) {
        return;
      }

      if (feedRes is Map) {
        final newItems = _asList(feedRes['items']);
        final nextCursor = feedRes['nextCursor']?.toString();
        final hasMore = feedRes['hasMore'] == true;

        // Déduplication par identifiant d'épisode
        final seenIds = state.feedItems
            .map((e) {
              if (e is Map) {
                return (e['episode']?['id'] ?? e['id'])?.toString();
              }
              return null;
            })
            .where((id) => id != null)
            .toSet();

        final filteredNew = newItems.where((e) {
          if (e is Map) {
            final id = (e['episode']?['id'] ?? e['id'])?.toString();
            return id != null && !seenIds.contains(id);
          }
          return true;
        }).toList();

        state = state.copyWith(
          feedItems: [...state.feedItems, ...filteredNew],
          nextCursor: nextCursor,
          hasMore: hasMore,
          isLoadingMore: false,
          clearFeedError: true,
        );
      } else {
        state = state.copyWith(isLoadingMore: false);
      }
    } catch (_) {
      if (thisGeneration == _requestGeneration &&
          thisAuthKey == _activeAuthKey) {
        state = state.copyWith(
          isLoadingMore: false,
          feedError: 'Impossible de charger la suite du catalogue.',
        );
      }
    }
  }

  void onAuthChanged(AuthState nextAuth) {
    final nextKey = _authKeyOf(nextAuth);
    if (nextKey == _activeAuthKey) return;
    _activeAuthKey = nextKey;
    // Invalide immédiatement toute requête en vol de l'ancien compte ou session
    _requestGeneration++;
    _inFlightFetch = null;

    if (!nextAuth.isAuthenticated) {
      // Déconnexion : efface immédiatement toutes les données personnelles (sections personnalisées, historique)
      state = state.copyWith(
        clearHomeData: true,
        historyData: const [],
        feedItems: const [],
        clearCursor: true,
        hasMore: false,
        isLoading: false,
        isRefreshing: false,
        isLoadingMore: false,
      );
      // Recharge l'accueil invité propre
      refresh(silent: false);
    } else {
      // Connexion / restauration de session / changement de compte : recharge immédiatement avec le token
      state = state.copyWith(
        clearHomeData: true,
        historyData: const [],
        feedItems: const [],
        clearCursor: true,
        hasMore: false,
        isLoading: true,
        isRefreshing: false,
        isLoadingMore: false,
      );
      refresh(silent: true);
    }
  }
}

final homeDataProvider =
    StateNotifierProvider<HomeDataNotifier, HomeDataState>((ref) {
  final notifier = HomeDataNotifier(ref);

  ref.listen<String>(
    authProvider.select(HomeDataNotifier._authKeyOf),
    (previous, next) {
      if (previous != next) {
        notifier.onAuthChanged(ref.read(authProvider));
      }
    },
  );

  return notifier;
});

/// Controls whether the home top header is collapsed (on scroll down) or expanded (on scroll up).
final homeHeaderCollapsedProvider = StateProvider<bool>((ref) => false);
