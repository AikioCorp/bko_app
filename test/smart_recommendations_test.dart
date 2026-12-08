import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/home_providers.dart';
import 'package:bko_app/features/home/home_screen.dart';
import 'package:bko_app/features/home/recommendation_providers.dart';
import 'package:bko_app/features/home/widgets/episode_actions_sheet.dart';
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
      'les rangées dynamiques (shelves) s\'ajoutent AU-DESSUS du flux infini sans supprimer les sections existantes',
      (tester) async {
    tester.view.physicalSize = const Size(420, 5200);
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
                token: 'jwt-token',
                user: {'id': 'u1'}))),
        homeDataProvider.overrideWith((ref) => FixtureHome(ref)),
        forYouRecommendationsProvider.overrideWith((ref) async => [
              {...episode(90), 'title': 'Reco Pour toi'},
            ]),
        trendingRecommendationsProvider.overrideWith((ref) async => []),
        recommendationShelvesProvider.overrideWith((ref) async => [
              {
                'id': 'because-you-listened',
                'slug': 'because-you-listened',
                'title': 'Parce que tu as écouté Tech Talk',
                'type': 'EPISODE_ROW',
                '_dynamicShelf': true,
                'items': [
                  {...episode(101), 'title': 'Épisode similaire 1'},
                ],
              },
              {
                'id': 'listeners-also-listen',
                'slug': 'listeners-also-listen',
                'title': 'Les auditeurs écoutent aussi',
                'type': 'EPISODE_ROW',
                '_dynamicShelf': true,
                'items': [
                  {...episode(102), 'title': 'Découverte collaborative'},
                ],
              },
              {
                'id': 'time-of-day',
                'slug': 'time-of-day',
                'title': 'Selon le moment',
                'subtitle': 'Idéal pour votre fin de journée',
                'type': 'EPISODE_ROW',
                '_dynamicShelf': true,
                'items': [
                  {...episode(103), 'title': 'Moment détente'},
                ],
              },
            ]),
      ],
      child: MaterialApp.router(
        theme: BkoTheme.darkTheme,
        routerConfig: router,
      ),
    ));
    await tester.pump(const Duration(seconds: 2));

    final feedTop = tester.getTopLeft(find.text('Derniers épisodes')).dy;

    // Toutes les sections existantes sont préservées ET les nouvelles rangées dynamiques sont présentes au-dessus du flux
    for (final title in [
      'Reprendre',
      'Pour toi',
      'Nouveaux épisodes',
      'Tendances',
      'En vidéo',
      'Parce que tu as écouté Tech Talk',
      'Les auditeurs écoutent aussi',
      'Selon le moment',
      'Émissions à découvrir 0',
      'Vous animez un podcast ?',
    ]) {
      final finder = find.text(title);
      expect(finder, findsOneWidget, reason: '$title doit rester visible');
      expect(tester.getTopLeft(finder).dy, lessThan(feedTop),
          reason: '$title doit être au-dessus de Derniers épisodes');
    }

    expect(find.text('Idéal pour votre fin de journée'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  test(
      'invité dès la 1re écoute : topics et podcastIds locaux sont envoyés sur for-you et shelves, puis fusionnés à la connexion',
      () async {
    final local = LocalDiscovery();
    await local.ready;
    await local.record({
      'id': 'ep-first',
      'title': 'Premier épisode',
      'podcast': {'id': 'pod-42', 'slug': 'tech-show', 'name': 'Tech Show'},
      'topics': [
        {
          'topic': {'slug': 'technologie', 'name': 'Technologie'}
        }
      ],
    }, listened: true);
    await local.lessLike({'id': 'ep-hidden', 'title': 'À masquer'});

    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      if (options.path.contains('/recommendations/shelves')) {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {
            'shelves': [
              {
                'id': 'time-of-day',
                'title': 'Selon le moment',
                'type': 'EPISODE_ROW',
                'items': [
                  {'id': 'ep-s1', 'title': 'Épisode du soir'},
                ],
              },
            ],
          },
        }));
      } else if (options.path.contains('/recommendations/for-you')) {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {
            'items': [
              {'id': 'ep-fy1', 'title': 'Suggestion invité'},
            ],
          },
        }));
      } else {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {'processed': 1},
        }));
      }
    });
    BkoApi.dio.interceptors.add(interceptor);
    addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));

    final container = ProviderContainer(overrides: [
      localDiscoveryProvider.overrideWith((ref) => local),
      authProvider.overrideWith(
          (ref) => AuthNotifier.withInitialState(const AuthState())),
    ]);
    addTearDown(container.dispose);

    final forYou = await container.read(forYouRecommendationsProvider.future);
    final shelves = await container.read(recommendationShelvesProvider.future);

    expect(forYou.single['id'], 'ep-fy1');
    expect(shelves.single['title'], 'Selon le moment');

    final forYouReq =
        requests.firstWhere((r) => r.path.contains('/recommendations/for-you'));
    final forYouUri = Uri.parse(forYouReq.path);
    expect(forYouUri.queryParameters['topics'], contains('technologie'));
    expect(forYouUri.queryParameters['podcastIds'], 'pod-42');
    expect(forYouUri.queryParameters['recentEpisodeIds'], contains('ep-first'));
    expect(forYouUri.queryParameters['hiddenEpisodeIds'], 'ep-hidden');
    expect(forYouReq.headers['Authorization'], isNull);

    final shelvesReq =
        requests.firstWhere((r) => r.path.contains('/recommendations/shelves'));
    final shelvesUri = Uri.parse(shelvesReq.path);
    expect(shelvesUri.queryParameters['topics'], contains('technologie'));
    expect(shelvesUri.queryParameters['podcastIds'], 'pod-42');
    expect(shelvesUri.queryParameters['hour'], isNotEmpty);

    // Fusion à la connexion (idempotente)
    requests.clear();
    await local.mergeToAccount(token: 'user-jwt', userId: 'user-77');
    expect(
      requests.any((r) =>
          r.method == 'POST' &&
          r.path.contains('/recommendations/events/listening') &&
          r.headers['Authorization'] == 'Bearer user-jwt'),
      isTrue,
    );
    expect(
      requests.any((r) =>
          r.method == 'POST' &&
          r.path.contains('/recommendations/feedback') &&
          r.headers['Authorization'] == 'Bearer user-jwt'),
      isTrue,
    );

    // Deuxième appel pour le même utilisateur : aucun doublon réseau
    requests.clear();
    await local.mergeToAccount(token: 'user-jwt', userId: 'user-77');
    expect(requests, isEmpty);
  });

  test(
      'auto-play À suivre appelle GET /recommendations/up-next/:episodeId à la fin d\'une lecture et lance l\'épisode suivant',
      () async {
    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    final local = LocalDiscovery();
    await local.ready;

    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      if (options.path.contains('/recommendations/up-next/ep-1')) {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {
            'item': {
              'id': 'ep-next',
              'title': 'Épisode suivant automatique',
              'slug': 'episode-suivant',
              'durationSeconds': 1200,
              'podcast': {
                'id': 'pod-1',
                'name': 'Show 1',
                'slug': 'show-1',
              },
            },
          },
        }));
      } else if (options.path
          .contains('/podcasts/show-1/episodes/episode-suivant')) {
        handler.resolve(Response(requestOptions: options, data: {
          'success': true,
          'data': {
            'id': 'ep-next',
            'title': 'Épisode suivant automatique',
            'slug': 'episode-suivant',
            'audioUrl': 'https://example.test/next.mp3',
            'durationSeconds': 1200,
            'podcast': {
              'id': 'pod-1',
              'name': 'Show 1',
              'slug': 'show-1',
            },
          },
        }));
      } else {
        handler.resolve(Response(
            requestOptions: options, data: {'success': true, 'data': {}}));
      }
    });
    BkoApi.dio.interceptors.add(interceptor);
    addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));

    final container = ProviderContainer(overrides: [
      audioHandlerProvider.overrideWithValue(audio),
      localDiscoveryProvider.overrideWith((ref) => local),
      authProvider.overrideWith(
          (ref) => AuthNotifier.withInitialState(const AuthState())),
    ]);
    addTearDown(container.dispose);

    final notifier = container.read(activeEpisodeProvider.notifier);
    await notifier.playEpisode(
      title: 'Épisode 1',
      showName: 'Show 1',
      duration: '15 min',
      coverUrl: '',
      videoUrl: 'https://example.test/ep1.mp4',
      hasAudio: false,
      hasVideo: true,
      initialMode: 'VIDEO',
      episodeId: 'ep-1',
      podcastId: 'pod-1',
      podcastSlug: 'show-1',
      episodeSlug: 'ep-1',
    );

    notifier.onVideoEnded();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(
      requests.any((r) => r.path.contains('/recommendations/up-next/ep-1')),
      isTrue,
    );
    final active = container.read(activeEpisodeProvider);
    expect(active.episodeId, 'ep-next');
    expect(active.title, 'Épisode suivant automatique');
    expect(active.audioUrl, 'https://example.test/next.mp3');
  });

  testWidgets(
      'action Moins de contenus comme ça appelle POST /recommendations/feedback et masque immédiatement',
      (tester) async {
    final local = LocalDiscovery();
    await local.ready;
    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);

    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      handler.resolve(Response(
          requestOptions: options, data: {'success': true, 'data': {}}));
    });
    BkoApi.dio.interceptors.add(interceptor);
    addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));

    final container = ProviderContainer(overrides: [
      localDiscoveryProvider.overrideWith((ref) => local),
      audioHandlerProvider.overrideWithValue(audio),
      authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
          const AuthState(
              isAuthenticated: true, token: 'auth-token', user: {'id': 'u1'}))),
    ]);
    addTearDown(container.dispose);

    final ep = episode(42);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: BkoTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => EpisodeActionsSheet.show(context, ep),
              child: const Text('Ouvrir'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Moins de contenus comme ça'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Moins de contenus comme ça'));
    await tester.pumpAndSettle();

    expect(local.allows(ep), isFalse);
    final feedbackReq = requests.firstWhere(
      (r) =>
          r.method == 'POST' && r.path.contains('/recommendations/feedback'),
    );
    expect(feedbackReq.headers['Authorization'], 'Bearer auth-token');
    expect(feedbackReq.data, {
      'targetType': 'EPISODE',
      'targetId': 'episode-42',
      'action': 'NOT_INTERESTED',
    });

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  });
}
