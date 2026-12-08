import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/core/widgets/netflix_detail_sheet.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/episode_details_screen.dart';
import 'package:bko_app/features/home/home_providers.dart';
import 'package:bko_app/features/home/home_screen.dart';
import 'package:bko_app/features/home/podcast_details_screen.dart';
import 'package:bko_app/features/home/recommendation_providers.dart';
import 'package:bko_app/features/home/widgets/quick_shows_grid.dart';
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

  group('Animation Netflix sur fiches émission et épisode', () {
    testWidgets(
      'ouverture fluide, bouton X discret, swipe-to-dismiss sur fond flouté et conservation du scroll de l\'accueil',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
          if (options.path.contains('/episodes/ep-1')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'id': 'ep-1',
                'slug': 'ep-1',
                'title': 'Épisode d\'ouverture Netflix',
                'description': 'Description complète de l\'épisode.',
                'durationSeconds': 1800,
                'audioUrl': 'https://example.test/audio.mp3',
                'podcast': {
                  'id': 'pod-1',
                  'slug': 'mon-show',
                  'name': 'Mon Show',
                },
              },
            }));
          } else if (options.path.contains('/chapters')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [],
            }));
          } else if (options.path.contains('/podcasts/mon-show')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'id': 'pod-1',
                'slug': 'mon-show',
                'name': 'Mon Show',
                'description': 'Une émission phare.',
                'episodes': [],
                'similarPodcasts': [],
              },
            }));
          } else {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [],
            }));
          }
        });
        BkoApi.dio.interceptors.add(interceptor);
        addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));

        final audio = FakeBkoAudioHandler();
        addTearDown(audio.dispose);
        final homeScroll = ScrollController();
        addTearDown(homeScroll.dispose);

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: ListView.builder(
                  controller: homeScroll,
                  itemCount: 40,
                  itemExtent: 80,
                  itemBuilder: (context, index) => ListTile(
                    title: Text('Ligne Accueil $index'),
                    onTap: () {
                      if (index == 5) {
                        context.push('/podcasts/mon-show');
                      } else {
                        context.push('/podcasts/mon-show/episodes/ep-1');
                      }
                    },
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/podcasts/:slug',
              pageBuilder: (context, state) => buildNetflixDetailPage(
                key: state.pageKey,
                child: PodcastDetailsScreen(
                  slug: state.pathParameters['slug'] ?? '',
                ),
              ),
            ),
            GoRoute(
              path: '/podcasts/:slug/episodes/:episodeSlug',
              pageBuilder: (context, state) => buildNetflixDetailPage(
                key: state.pageKey,
                child: EpisodeDetailsScreen(
                  podcastSlug: state.pathParameters['slug'] ?? '',
                  episodeSlug: state.pathParameters['episodeSlug'] ?? '',
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(ProviderScope(
          overrides: [
            audioHandlerProvider.overrideWithValue(audio),
            authProvider.overrideWith(
              (ref) => AuthNotifier.withInitialState(const AuthState()),
            ),
          ],
          child: MaterialApp.router(
            theme: BkoTheme.darkTheme,
            routerConfig: router,
          ),
        ));
        await tester.pumpAndSettle();

        // Scroller l'accueil avant d'ouvrir la fiche émission
        homeScroll.jumpTo(320.0);
        await tester.pump();
        expect(homeScroll.offset, 320.0);

        // 1. Ouvrir la fiche émission : vérifier le BackdropFilter + carte arrondie pendant l'ouverture
        router.push('/podcasts/mon-show');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        expect(find.byKey(const Key('netflix_route_backdrop')), findsOneWidget);
        expect(find.byKey(const Key('netflix_route_card_clip')), findsOneWidget);

        await tester.pumpAndSettle();
        expect(find.text('Mon Show'), findsWidgets);
        expect(
          find.byKey(const Key('netflix_sheet_close_button')),
          findsOneWidget,
        );

        // 2. Fermer via le bouton X discret en haut à droite -> vérifie l'animation inverse et le scroll conservé
        await tester.tap(find.byKey(const Key('netflix_sheet_close_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('netflix_route_backdrop')), findsOneWidget);
        await tester.pumpAndSettle();

        expect(find.byType(PodcastDetailsScreen), findsNothing);
        expect(homeScroll.offset, 320.0,
            reason: 'La position de scroll de l\'accueil doit rester intacte');

        // 3. Ouvrir la fiche épisode puis fermer par swipe-to-dismiss vers le bas
        router.push('/podcasts/mon-show/episodes/ep-1');
        await tester.pumpAndSettle();
        expect(find.text('Épisode d\'ouverture Netflix'), findsOneWidget);
        expect(
          find.byKey(const Key('netflix_sheet_close_button')),
          findsOneWidget,
        );

        // Petit glissement insuffisant : la fiche reste ouverte et revient en place
        await tester.dragFrom(const Offset(195, 220), const Offset(0, 42));
        await tester.pumpAndSettle();
        expect(find.byType(EpisodeDetailsScreen), findsOneWidget);

        // Glissement franc vers le bas : affiche le fond flouté + coins arrondis puis ferme la fiche
        final gesture = await tester.startGesture(const Offset(195, 200));
        await gesture.moveBy(const Offset(0, 140));
        await tester.pump();

        expect(find.byKey(const Key('netflix_dismiss_backdrop')), findsOneWidget);
        final clip = tester.widget<ClipRRect>(
          find.byKey(const Key('netflix_dismiss_card_clip')),
        );
        expect(
          (clip.borderRadius as BorderRadius).topLeft.x,
          greaterThan(0),
          reason: 'La fiche doit s\'arrondir en carte pendant le swipe vers le bas',
        );

        await gesture.up();
        await tester.pumpAndSettle();

        expect(find.byType(EpisodeDetailsScreen), findsNothing);
        expect(homeScroll.offset, 320.0,
            reason: 'Le scroll de l\'accueil reste intact après swipe-to-dismiss');
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });

  group('Pull-to-refresh vivant (nouveau seed + bypass cache)', () {
    test('nextRecommendationSessionSeed génère toujours une graine différente', () {
      var seed = 123456;
      for (var i = 0; i < 200; i++) {
        final next = nextRecommendationSessionSeed(seed);
        expect(next, isNot(equals(seed)));
        expect(next, inInclusiveRange(100000, 999999));
        seed = next;
      }
    });

    testWidgets(
      'tirer vers le bas régénère le seed, contourne le cache HTTP sur tous les endpoints et renouvelle les suggestions',
      (tester) async {
        tester.view.physicalSize = const Size(420, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final local = LocalDiscovery();
        await local.ready;
        await local.choose(['business']);

        final requests = <RequestOptions>[];
        final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
          requests.add(options);
          if (options.path.contains('/categories')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {'id': 'c1', 'slug': 'business', 'name': 'Business'},
              ],
            }));
          } else if (options.path.contains('/recommendations/trending')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'items': [
                  {...episode(201), 'title': 'Tendance A'},
                  {...episode(202), 'title': 'Tendance B'},
                  {...episode(203), 'title': 'Tendance C'},
                ],
              },
            }));
          } else if (options.path.contains('/recommendations/for-you')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'items': [
                  {...episode(301), 'title': 'Suggestion Alpha'},
                  {...episode(302), 'title': 'Suggestion Beta'},
                  {...episode(303), 'title': 'Suggestion Gamma'},
                ],
              },
            }));
          } else if (options.path.contains('/recommendations/shelves')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {'shelves': []},
            }));
          } else if (options.path.contains('/me/continue-listening')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [],
            }));
          } else {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'heroSlides': [
                  {'episode': {...episode(1), 'title': 'Hero 1'}},
                  {'episode': {...episode(2), 'title': 'Hero 2'}},
                ],
                'latestEpisodes': [
                  {...episode(10), 'title': 'Tout dernier épisode'},
                ],
                'sections': [
                  {
                    'id': 'shows-1',
                    'title': 'Émissions à découvrir',
                    'type': 'PODCAST_ROW',
                    'items': [
                      for (var i = 0; i < 6; i++)
                        {
                          'podcast': {
                            'id': 'pod-$i',
                            'slug': 'pod-$i',
                            'name': 'Émission $i',
                          },
                        },
                    ],
                  },
                ],
                'feed': {
                  'items': [episode(10)],
                  'hasMore': false,
                },
              },
            }));
          }
        });
        BkoApi.dio.interceptors.add(interceptor);
        addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));

        final audio = FakeBkoAudioHandler();
        addTearDown(audio.dispose);
        final router = GoRouter(routes: [
          GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
        ]);
        addTearDown(router.dispose);

        final container = ProviderContainer(overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          localDiscoveryProvider.overrideWith((ref) => local),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(
              const AuthState(
                isAuthenticated: true,
                token: 'jwt-refresh',
                user: {'id': 'u-refresh'},
              ),
            ),
          ),
        ]);
        addTearDown(container.dispose);

        await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: BkoTheme.darkTheme,
            routerConfig: router,
          ),
        ));
        await tester.pumpAndSettle();

        final initialSeed = container.read(recommendationSessionSeedProvider);
        expect(container.read(homeRefreshNonceProvider), 0);

        String currentHeroTitle() {
          final firstCard = find.byKey(const Key('hero_slide_card_0'));
          final texts = tester
              .widgetList<Text>(
                find.descendant(of: firstCard, matching: find.byType(Text)),
              )
              .map((t) => t.data ?? '')
              .toList();
          return texts.firstWhere((t) => t.startsWith('Suggestion '), orElse: () => '');
        }

        final heroBefore = currentHeroTitle();
        expect(heroBefore, 'Suggestion Alpha');

        // Déclencher un vrai pull-to-refresh via le RefreshIndicator
        requests.clear();
        await tester.drag(
          find.byKey(const Key('home_scroll_view')),
          const Offset(0, 320),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();

        final nextSeed = container.read(recommendationSessionSeedProvider);
        expect(nextSeed, isNot(equals(initialSeed)),
            reason: 'Le pull-to-refresh doit générer une nouvelle graine');
        expect(container.read(homeRefreshNonceProvider), 1);

        // Vérifier que /home, /trending, /for-you et /shelves ont tous contourné le cache
        final homeReq = requests.firstWhere((r) => r.path.contains('/home'));
        final homeUri = Uri.parse(homeReq.path);
        expect(homeUri.queryParameters['refresh'], '1');
        expect(homeUri.queryParameters['refreshHero'], '1');
        expect(homeUri.queryParameters['seed'], '$nextSeed');
        expect(homeUri.queryParameters['_t'], isNotEmpty);
        expect(homeReq.headers['Cache-Control'], contains('no-cache'));
        expect(homeReq.headers['Pragma'], 'no-cache');

        for (final endpoint in [
          '/recommendations/trending',
          '/recommendations/for-you',
          '/recommendations/shelves',
        ]) {
          final req = requests.firstWhere((r) => r.path.contains(endpoint));
          final uri = Uri.parse(req.path);
          expect(uri.queryParameters['seed'], '$nextSeed', reason: endpoint);
          expect(uri.queryParameters['refresh'], '1', reason: endpoint);
          expect(req.headers['Cache-Control'], contains('no-cache'),
              reason: endpoint);
        }

        // Vérifier que la première carte affichée dans Pour toi s'est renouvelée
        final heroAfter = currentHeroTitle();
        expect(heroAfter, isNot(equals(heroBefore)),
            reason: 'La première suggestion visible doit changer après pull-to-refresh');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });

  group('Section Nouveaux ajouts remontée en haut de l\'accueil', () {
    testWidgets(
      'Nouveaux ajouts (émissions et épisodes) apparaît juste après QuickShowsGrid et Reprendre, au-dessus de Pour toi et Tendances',
      (tester) async {
        tester.view.physicalSize = const Size(420, 4200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final audio = FakeBkoAudioHandler();
        addTearDown(audio.dispose);
        final router = GoRouter(routes: [
          GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
        ]);
        addTearDown(router.dispose);

        await tester.pumpWidget(ProviderScope(
          overrides: [
            audioHandlerProvider.overrideWithValue(audio),
            authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
                  const AuthState(
                    isAuthenticated: true,
                    token: 'jwt-top',
                    user: {'id': 'u-top'},
                  ),
                )),
            homeDataProvider.overrideWith((ref) {
              final home = FixtureHome(ref);
              final existingSections =
                  List<dynamic>.from(home.state.homeData!['sections'] as List);
              // Ajouter une section Nouveaux ajouts tout à la fin côté API
              // pour vérifier que l'écran la remonte bien en haut sans la tronquer.
              existingSections.add({
                'id': 'new-additions',
                'slug': 'nouveaux-ajouts',
                'title': 'Nouveaux ajouts',
                'type': 'PODCAST_ROW',
                'items': [
                  {
                    'podcast': {
                      'id': 'brand-new-show',
                      'slug': 'brand-new-show',
                      'name': 'Voix Fraîches du Jour',
                    },
                  },
                ],
              });
              home.state = home.state.copyWith(
                homeData: {
                  ...home.state.homeData!,
                  'sections': existingSections,
                },
              );
              return home;
            }),
            forYouRecommendationsProvider.overrideWith((ref) async => [
                  {...episode(99), 'title': 'Reco Pour toi'},
                ]),
            trendingRecommendationsProvider.overrideWith((ref) async => []),
            recommendationShelvesProvider.overrideWith((ref) async => const []),
          ],
          child: MaterialApp.router(
            theme: BkoTheme.darkTheme,
            routerConfig: router,
          ),
        ));
        await tester.pump(const Duration(seconds: 2));

        final quickGridTop =
            tester.getTopLeft(find.byType(QuickShowsGrid)).dy;
        final resumeTop = tester.getTopLeft(find.text('Reprendre')).dy;
        final newAdditionsSectionTop = tester
            .getTopLeft(find.byKey(const Key('home_new_additions_section')))
            .dy;
        final newShowsTitleTop =
            tester.getTopLeft(find.text('Nouveaux ajouts')).dy;
        final newEpisodesTitleTop =
            tester.getTopLeft(find.text('Nouveaux épisodes')).dy;
        final forYouTop = tester.getTopLeft(find.text('Pour toi')).dy;
        final trendingTop = tester.getTopLeft(find.text('Tendances')).dy;
        final feedTop = tester.getTopLeft(find.text('Derniers épisodes')).dy;

        expect(
          find.descendant(
            of: find.byKey(const Key('home_new_additions_section')),
            matching: find.text('Voix Fraîches du Jour'),
          ),
          findsOneWidget,
        );
        expect(quickGridTop, lessThan(resumeTop));
        expect(resumeTop, lessThan(newAdditionsSectionTop));
        expect(newShowsTitleTop, lessThan(forYouTop),
            reason: 'Nouveaux ajouts doit être visible en haut avant Pour toi');
        expect(newEpisodesTitleTop, lessThan(forYouTop),
            reason: 'Nouveaux épisodes doit être visible en haut avant Pour toi');
        expect(forYouTop, lessThan(trendingTop));
        expect(trendingTop, lessThan(feedTop));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });
}
