import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/home_providers.dart';
import 'package:bko_app/features/home/home_screen.dart';
import 'package:bko_app/features/home/recommendation_providers.dart';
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

class _MutableAuthNotifier extends AuthNotifier {
  _MutableAuthNotifier(super.initialState) : super.withInitialState();

  void setAuth(AuthState next) {
    state = next;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'toutes les sections éditoriales et Studio sont placées AU-DESSUS du flux infini Derniers épisodes',
      (tester) async {
    tester.view.physicalSize = const Size(420, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const HomeScreen()),
    ]);
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audio),
        authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
            const AuthState(
                isAuthenticated: true,
                token: 'user-token',
                user: {'id': 'u1'}))),
        homeDataProvider.overrideWith((ref) => FixtureHome(ref)),
        forYouRecommendationsProvider.overrideWith((ref) async => [
              {
                ...episode(99),
                'title': 'Reco personnalisée utilisateur',
              }
            ]),
        trendingRecommendationsProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp.router(
        theme: BkoTheme.darkTheme,
        routerConfig: router,
      ),
    ));
    await tester.pump(const Duration(seconds: 2));

    final feedTop = tester.getTopLeft(find.text('Derniers épisodes')).dy;
    for (final sectionTitle in [
      'Reprendre',
      'Pour toi',
      'Nouveaux épisodes',
      'Tendances',
      'En vidéo',
      'Émissions à découvrir 0',
      'Vous animez un podcast ?',
    ]) {
      final finder = find.text(sectionTitle);
      expect(finder, findsOneWidget, reason: '$sectionTitle doit être visible');
      final sectionTop = tester.getTopLeft(finder).dy;
      expect(sectionTop, lessThan(feedTop),
          reason:
              '$sectionTitle ($sectionTop) doit être AU-DESSUS de Derniers épisodes ($feedTop)');
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'accueil invité (sans compte, sans historique) vs utilisateur connecté avec historique',
      (tester) async {
    tester.view.physicalSize = const Size(420, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const HomeScreen()),
    ]);
    addTearDown(router.dispose);

    // 1. Invité neuf (sans compte, sans historique local)
    await tester.pumpWidget(ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audio),
        authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState())),
        homeDataProvider.overrideWith((ref) => FixtureHome(ref)),
        forYouRecommendationsProvider.overrideWith((ref) async => []),
        trendingRecommendationsProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp.router(
        theme: BkoTheme.darkTheme,
        routerConfig: router,
      ),
    ));
    await tester.pump(const Duration(seconds: 2));

    // Invité : pas de Reprendre, pas de faux "Pour toi", Nouveaux ajouts / Nouveaux épisodes remontés en haut avant À la une et Tendances
    expect(find.text('Reprendre'), findsNothing);
    expect(find.text('Pour toi'), findsNothing);
    expect(find.text('À la une'), findsOneWidget);
    expect(find.text("Qu'est-ce qui t'intéresse ?"), findsOneWidget);
    final latestShelfTop = tester.getTopLeft(find.text('Nouveaux épisodes')).dy;
    final featuredTop = tester.getTopLeft(find.text('À la une')).dy;
    final trendingTop = tester.getTopLeft(find.text('Tendances')).dy;
    final videoTop = tester.getTopLeft(find.text('En vidéo')).dy;
    expect(latestShelfTop, lessThan(featuredTop),
        reason: 'Nouveaux épisodes doit être remonté en haut de l\'accueil');
    expect(trendingTop, lessThan(videoTop),
        reason: 'Tendances reste prioritaire parmi les sections éditoriales pour un invité');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));

    // 2. Utilisateur connecté avec historique d'écoute
    final routerAuth = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const HomeScreen()),
    ]);
    addTearDown(routerAuth.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audio),
        authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
            const AuthState(
                isAuthenticated: true,
                token: 'real-jwt',
                user: {'id': 'user-42'}))),
        homeDataProvider.overrideWith((ref) => FixtureHome(ref)),
        forYouRecommendationsProvider.overrideWith((ref) async => [
              {
                ...episode(50),
                'title': 'Épisode recommandé pour Salika',
              }
            ]),
        trendingRecommendationsProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp.router(
        theme: BkoTheme.darkTheme,
        routerConfig: routerAuth,
      ),
    ));
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Reprendre'), findsOneWidget);
    expect(find.text('Pour toi'), findsOneWidget);
    expect(find.text('À la une'), findsNothing);
    expect(find.text("Qu'est-ce qui t'intéresse ?"), findsNothing);
    expect(find.text('Épisode recommandé pour Salika'), findsOneWidget);
    expect(
        find.text('Parce que tu as écouté Les conversations'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  test(
      'forYouRecommendationsProvider n\'appelle pas /recommendations/for-you pour un invité neuf et envoie le token après connexion',
      () async {
    final local = LocalDiscovery();
    await local.ready;
    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      handler.resolve(Response(requestOptions: options, data: {
        'success': true,
        'data': {
          'items': [
            {'id': 'rec-1', 'title': 'Épisode personnalisé'},
          ],
        },
      }));
    });
    BkoApi.dio.interceptors.add(interceptor);
    addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));

    final authNotifier = _MutableAuthNotifier(const AuthState());
    final container = ProviderContainer(overrides: [
      localDiscoveryProvider.overrideWith((ref) => local),
      authProvider.overrideWith((ref) => authNotifier),
    ]);
    addTearDown(container.dispose);

    // Invité neuf : aucun appel réseau pour /recommendations/for-you
    final guestItems = await container.read(forYouRecommendationsProvider.future);
    expect(guestItems, isEmpty);
    expect(requests, isEmpty);

    // Connexion : envoie bien Authorization: Bearer <token>
    authNotifier.setAuth(const AuthState(
      isAuthenticated: true,
      token: 'fresh-user-token',
      user: {'id': 'user-99'},
    ));
    final authItems = await container.read(forYouRecommendationsProvider.future);
    expect(authItems.length, 1);
    expect(authItems.single['id'], 'rec-1');
    expect(requests.length, 1);
    expect(requests.single.path, contains('/recommendations/for-you'));
    expect(requests.single.headers['Authorization'], 'Bearer fresh-user-token');
  });
}
