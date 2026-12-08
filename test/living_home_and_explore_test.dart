import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/explore/explore_screen.dart';
import 'package:bko_app/features/home/home_providers.dart';
import 'package:bko_app/features/home/home_screen.dart';
import 'package:bko_app/features/home/recommendation_providers.dart';
import 'package:bko_app/features/home/widgets/quick_shows_grid.dart';
import 'package:bko_app/features/home/widgets/stacked_episodes_carousel.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'home_redesign_test.dart' show FixtureHome, episode;
import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'accueil affiche la grille rapide 2 colonnes en haut et le carrousel empilé 3 lignes sur Tendances',
      (tester) async {
    tester.view.physicalSize = const Size(420, 4200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    String? pushedRoute;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const HomeScreen()),
      GoRoute(
        path: '/podcasts/:slug',
        builder: (_, state) {
          pushedRoute = '/podcasts/${state.pathParameters['slug']}';
          return Scaffold(body: Text('Podcast ${state.pathParameters['slug']}'));
        },
      ),
    ]);
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audio),
        authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
            const AuthState(
                isAuthenticated: true,
                token: 'jwt-token',
                user: {'id': 'u1'}))),
        homeDataProvider.overrideWith((ref) => FixtureHome(ref)),
        forYouRecommendationsProvider.overrideWith((ref) async => [
              {...episode(90), 'title': 'Reco Pour toi'},
            ]),
        trendingRecommendationsProvider.overrideWith((ref) async => [
              for (var i = 1; i <= 6; i++)
                {
                  ...episode(200 + i),
                  'title': 'Tendance populaire $i',
                  'publishedAt': '2026-12-08T10:00:00Z',
                },
            ]),
        recommendationShelvesProvider.overrideWith((ref) async => const []),
      ],
      child: MaterialApp.router(
        theme: BkoTheme.darkTheme,
        routerConfig: router,
      ),
    ));
    await tester.pump(const Duration(seconds: 2));

    // 1. Grille rapide présente tout en haut (au-dessus de Reprendre et Pour toi)
    final quickGridFinder = find.byType(QuickShowsGrid);
    expect(quickGridFinder, findsOneWidget);
    final quickGridTop = tester.getTopLeft(quickGridFinder).dy;
    final resumeTop = tester.getTopLeft(find.text('Reprendre')).dy;
    expect(quickGridTop, lessThan(resumeTop));

    // 2. Section Tendances utilise le carrousel empilé de 3 épisodes par colonne
    final stackedFinder = find.byType(StackedEpisodesCarousel);
    expect(stackedFinder, findsOneWidget);
    expect(find.text('Tendance populaire 1'), findsOneWidget);
    expect(find.text('Tendance populaire 2'), findsOneWidget);
    expect(find.text('Tendance populaire 3'), findsOneWidget);
    expect(find.byTooltip('Plus d\'options'), findsWidgets);

    // 3. Tap sur une carte rapide ouvre l'émission en 1 tap
    await tester.tap(find.descendant(
      of: quickGridFinder,
      matching: find.text('Les conversations'),
    ));
    await tester.pumpAndSettle();
    expect(pushedRoute, '/podcasts/conversations');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'Explorer affiche la grille 2 colonnes de tuiles colorées avant la recherche puis bascule en résultats',
      (tester) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      if (options.path.contains('/explore')) {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {
            'categories': [
              {'slug': 'business', 'name': 'Business'},
              {'slug': 'sport', 'name': 'Sport'},
            ],
            'languages': [
              {'code': 'bm', 'name': 'Bamanakan'},
              {'code': 'fr', 'name': 'Français'},
            ],
          },
        }));
      } else {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {
            'data': [
              {
                ...episode(301),
                'title': 'Épisode Business Bamako',
              },
            ],
            'meta': {'hasMore': false},
          },
        }));
      }
    });
    BkoApi.dio.interceptors.add(interceptor);
    addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));

    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const ExploreScreen()),
    ]);
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audio),
        authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState())),
      ],
      child: MaterialApp.router(
        theme: BkoTheme.darkTheme,
        routerConfig: router,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('explore_category_tiles_grid')), findsOneWidget);
    for (final label in [
      'Classements',
      'Vidéo',
      'Actualité & Médias',
      'Business',
      'Culture & Société',
      'Éducation',
      'Sport',
      'Bamanakan',
      'Français',
      'English',
    ]) {
      expect(find.text(label), findsOneWidget);
    }

    // Tap sur une tuile colorée filtre le catalogue et affiche les résultats
    await tester.tap(find.text('Business'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore_category_tiles_grid')), findsNothing);
    expect(find.text('Épisode Business Bamako'), findsOneWidget);

    // Effacer les filtres ramène la grille colorée
    await tester.tap(find.text('Tout effacer'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore_category_tiles_grid')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  test(
      'sessionSeed est envoyé en query ?seed= sur /recommendations/for-you et /recommendations/shelves et change après incrément',
      () async {
    final local = LocalDiscovery();
    await local.ready;
    await local.choose(['business']);

    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      if (options.path.contains('/recommendations/shelves')) {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {'shelves': []},
        }));
      } else {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {'items': []},
        }));
      }
    });
    BkoApi.dio.interceptors.add(interceptor);
    addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));

    final container = ProviderContainer(overrides: [
      localDiscoveryProvider.overrideWith((ref) => local),
      authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
          const AuthState(isAuthenticated: true, token: 'tok'))),
    ]);
    addTearDown(container.dispose);

    final initialSeed = container.read(recommendationSessionSeedProvider);
    await container.read(forYouRecommendationsProvider.future);
    await container.read(recommendationShelvesProvider.future);

    final forYouUri1 = Uri.parse(requests
        .firstWhere((r) => r.path.contains('/recommendations/for-you'))
        .path);
    final shelvesUri1 = Uri.parse(requests
        .firstWhere((r) => r.path.contains('/recommendations/shelves'))
        .path);
    expect(forYouUri1.queryParameters['seed'], '$initialSeed');
    expect(shelvesUri1.queryParameters['seed'], '$initialSeed');

    // Pull-to-refresh incrémente la graine
    requests.clear();
    container.read(recommendationSessionSeedProvider.notifier).state++;
    final nextSeed = container.read(recommendationSessionSeedProvider);
    expect(nextSeed, initialSeed + 1);

    await container.read(forYouRecommendationsProvider.future);
    await container.read(recommendationShelvesProvider.future);

    final forYouUri2 = Uri.parse(requests
        .firstWhere((r) => r.path.contains('/recommendations/for-you'))
        .path);
    final shelvesUri2 = Uri.parse(requests
        .firstWhere((r) => r.path.contains('/recommendations/shelves'))
        .path);
    expect(forYouUri2.queryParameters['seed'], '$nextSeed');
    expect(shelvesUri2.queryParameters['seed'], '$nextSeed');
  });
}
