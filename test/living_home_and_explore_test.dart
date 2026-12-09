import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/explore/explore_screen.dart';
import 'package:bko_app/features/home/home_providers.dart';
import 'package:bko_app/features/home/home_screen.dart';
import 'package:bko_app/features/home/recommendation_providers.dart';
import 'package:bko_app/features/home/widgets/hero_banner_slider.dart';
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
    //    et exclut l'émission déjà affichée dans Reprendre (« Les conversations »).
    final quickGridFinder = find.byType(QuickShowsGrid);
    expect(quickGridFinder, findsOneWidget);
    final quickGridTop = tester.getTopLeft(quickGridFinder).dy;
    final resumeTop = tester.getTopLeft(find.text('Reprendre')).dy;
    expect(quickGridTop, lessThan(resumeTop));
    expect(
      find.descendant(
        of: quickGridFinder,
        matching: find.text('Les conversations'),
      ),
      findsNothing,
      reason: 'Une émission déjà dans Reprendre ne doit pas être dupliquée en haut',
    );

    // 2. Section Tendances utilise le carrousel empilé de 3 épisodes par colonne
    final stackedFinder = find.byType(StackedEpisodesCarousel);
    expect(stackedFinder, findsOneWidget);
    expect(find.text('Tendance populaire 1'), findsOneWidget);
    expect(find.text('Tendance populaire 2'), findsOneWidget);
    expect(find.text('Tendance populaire 3'), findsOneWidget);
    expect(find.byTooltip('Plus d\'options'), findsWidgets);

    // 3. Tap sur une carte rapide (hors Reprendre) ouvre l'émission en 1 tap
    final firstQuickShowText = tester
        .widgetList<Text>(
          find.descendant(of: quickGridFinder, matching: find.byType(Text)),
        )
        .first
        .data!;
    final expectedSlug = 'show-${firstQuickShowText.split(' ').last}';
    await tester.tap(find.descendant(
      of: quickGridFinder,
      matching: find.text(firstQuickShowText),
    ));
    await tester.pumpAndSettle();
    expect(pushedRoute, '/podcasts/$expectedSlug');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'QuickShowsGrid tourne selon la graine de visite et la barre des thèmes respire sans couper le texte',
      (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const HomeScreen()),
    ]);
    addTearDown(router.dispose);

    final container = ProviderContainer(overrides: [
      audioHandlerProvider.overrideWithValue(audio),
      authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
          const AuthState(
              isAuthenticated: true,
              token: 'jwt-token',
              user: {'id': 'u1'}))),
      recommendationSessionSeedProvider.overrideWith((ref) => 0),
      homeDataProvider.overrideWith((ref) {
        final home = FixtureHome(ref);
        home.state = home.state.copyWith(
          categories: const [
            {'id': 'c1', 'slug': 'actualite-medias', 'name': 'Actualité & Médias'},
            {'id': 'c2', 'slug': 'diaspora-immersion', 'name': 'Diaspora & Immersion'},
          ],
        );
        return home;
      }),
      forYouRecommendationsProvider.overrideWith((ref) async => [
            {
              ...episode(90),
              'title': 'Épisode recommandé à la une',
              'category': {'name': 'Actualité & Médias'},
            },
            {
              ...episode(91),
              'title': 'Deuxième suggestion du carrousel',
              'category': {'name': 'Diaspora & Immersion'},
            },
          ]),
      trendingRecommendationsProvider.overrideWith((ref) async => const []),
      recommendationShelvesProvider.overrideWith((ref) async => const []),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: BkoTheme.darkTheme,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);

    // Barre des thèmes : hauteur généreuse et texte entièrement à l'intérieur du conteneur
    final barFinder = find.byKey(const Key('home_categories_bar'));
    expect(barFinder, findsOneWidget);
    final barRect = tester.getRect(barFinder);
    final allThemesRect = tester.getRect(find.text('Tous les thèmes'));
    expect(allThemesRect.top, greaterThanOrEqualTo(barRect.top + 8));
    expect(allThemesRect.bottom, lessThanOrEqualTo(barRect.bottom - 8));
    expect(
      find.descendant(
        of: barFinder,
        matching: find.text('Actualité & Médias'),
      ),
      findsOneWidget,
    );

    // Rotation par visite sur QuickShowsGrid (graine 0 -> 1) sans jamais afficher Les conversations
    final gridFinder = find.byType(QuickShowsGrid);
    List<String> gridTitles() => tester
        .widgetList<Text>(
            find.descendant(of: gridFinder, matching: find.byType(Text)))
        .map((t) => t.data ?? '')
        .toList();

    final firstVisitTitles = gridTitles();
    expect(firstVisitTitles, isNot(contains('Les conversations')));
    expect(firstVisitTitles.length, 2);

    container.read(recommendationSessionSeedProvider.notifier).state = 1;
    await tester.pump();
    final secondVisitTitles = gridTitles();
    expect(secondVisitTitles, isNot(contains('Les conversations')));
    expect(secondVisitTitles, isNot(equals(firstVisitTitles)));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'slider Pour toi affiche badge catégorie, titre, émission + durée, bouton pilule Écouter et carte suivante visible à droite',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    Map<String, dynamic>? played;

    await tester.pumpWidget(ProviderScope(
      overrides: [audioHandlerProvider.overrideWithValue(audio)],
      child: MaterialApp(
        theme: BkoTheme.darkTheme,
        home: Scaffold(
          body: HeroBannerSlider(
            slides: [
              {
                'episode': {
                  ...episode(10),
                  'title': 'Comprendre l\'économie numérique au quotidien',
                  'category': const {'name': 'Business'},
                },
              },
              {
                'episode': {
                  ...episode(11),
                  'title': 'Les nouvelles voix de la scène culturelle',
                  'category': const {'name': 'Culture'},
                },
              },
            ],
            onPlay: (ep) => played = ep,
          ),
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Business'), findsOneWidget);
    expect(find.text('Les conversations · 30 min'), findsWidgets);
    expect(find.text('Écouter'), findsWidgets);

    // Vérifie le viewportFraction (~0.87) : la carte suivante dépasse à droite
    final pageView = tester
        .widget<PageView>(find.byKey(const Key('hero_banner_page_view')));
    expect(pageView.controller?.viewportFraction, closeTo(0.87, 0.02));
    final firstCardRect =
        tester.getRect(find.byKey(const Key('hero_slide_card_0')));
    final secondCardRect =
        tester.getRect(find.byKey(const Key('hero_slide_card_1')));
    expect(secondCardRect.left, lessThan(390));
    expect(firstCardRect.right, lessThan(secondCardRect.left));

    // Vérifie zéro ombre portée et présence du dégradé sur la carte
    final firstCardContainer =
        tester.widget<Container>(find.byKey(const Key('hero_slide_card_0')));
    final decoration = firstCardContainer.decoration as BoxDecoration;
    expect(decoration.gradient, isA<LinearGradient>());
    expect(decoration.boxShadow, isNull);

    // Tap sur le bouton pilule Écouter démarre la lecture
    await tester.tap(find.byKey(const Key('hero_listen_pill_0')));
    await tester.pump();
    expect(played?['id'], 'episode-10');
    expect(tester.takeException(), isNull);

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
    String? pushedRoute;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const ExploreScreen()),
      GoRoute(
        path: '/explore/category/:slug',
        builder: (_, state) {
          pushedRoute = '/explore/category/${state.pathParameters['slug']}';
          return Scaffold(body: Text('Catégorie ${state.pathParameters['slug']}'));
        },
      ),
      GoRoute(
        path: '/explore/charts',
        builder: (_, state) {
          pushedRoute = '/explore/charts';
          return const Scaffold(body: Text('Page Classements'));
        },
      ),
      GoRoute(
        path: '/explore/videos',
        builder: (_, state) {
          pushedRoute = '/explore/videos';
          return const Scaffold(body: Text('Page Vidéo'));
        },
      ),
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

    // Tap sur une tuile catégorie ouvre la page dédiée /explore/category/:slug
    await tester.tap(find.text('Business'));
    await tester.pumpAndSettle();
    expect(pushedRoute, '/explore/category/business');
    expect(find.text('Catégorie business'), findsOneWidget);

    // Retour vers Explorer -> grille colorée toujours présente
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore_category_tiles_grid')), findsOneWidget);

    // Tap sur Classements ouvre la page dédiée /explore/charts
    await tester.tap(find.text('Classements'));
    await tester.pumpAndSettle();
    expect(pushedRoute, '/explore/charts');
    expect(find.text('Page Classements'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();

    // Tap sur Vidéo ouvre la page dédiée /explore/videos
    await tester.tap(find.text('Vidéo'));
    await tester.pumpAndSettle();
    expect(pushedRoute, '/explore/videos');
    expect(find.text('Page Vidéo'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore_category_tiles_grid')), findsOneWidget);

    // Recherche texte bascule en résultats et Tout effacer ramène la grille
    await tester.enterText(find.byType(TextField), 'Business');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore_category_tiles_grid')), findsNothing);
    expect(find.text('Épisode Business Bamako'), findsOneWidget);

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
