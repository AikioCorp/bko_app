import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/explore/explore_collection_screen.dart';
import 'package:bko_app/features/explore/explore_favorites_provider.dart';
import 'package:bko_app/features/explore/explore_screen.dart';
import 'package:bko_app/features/explore/explore_tiles_config.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  group('Pages dédiées Explorer (Catégories & Langues)', () {
    testWidgets(
      'clic sur une tuile catégorie ouvre /explore/category/:slug avec sections réelles, favori étoile persisté et sans section vide',
      (tester) async {
        tester.view.physicalSize = const Size(420, 2600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
          if (options.path.contains('/explore')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'categories': [
                  {'id': 'c1', 'slug': 'religion', 'name': 'Religion'},
                  {'id': 'c2', 'slug': 'business', 'name': 'Business'},
                  {'id': 'c3', 'slug': 'sport', 'name': 'Sport'},
                ],
                'languages': [
                  {'id': 'l1', 'code': 'bm', 'name': 'Bamanakan'},
                  {'id': 'l2', 'code': 'fr', 'name': 'Français'},
                ],
              },
            }));
          } else if (options.path.contains('/podcasts') &&
              options.path.contains('category=religion')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'p1',
                  'slug': 'tafsir-du-jour',
                  'name': 'Tafsir du Jour',
                  'description': 'Explication du Coran chaque matin',
                  '_count': {'episodes': 24},
                },
                {
                  'id': 'p2',
                  'slug': 'preche-du-vendredi',
                  'name': 'Prêche du Vendredi',
                  'description': 'Sermons et rappels',
                  '_count': {'episodes': 18},
                },
              ],
            }));
          } else if (options.path.contains('/episodes/catalog') &&
              options.path.contains('category=religion')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'e1',
                  'slug': 'sourate-al-fatiha',
                  'title': 'Sourate Al-Fatiha expliquée',
                  'durationSeconds': 1200,
                  'audioUrl': 'https://example.test/e1.mp3',
                  'podcast': {'id': 'p1', 'slug': 'tafsir-du-jour', 'name': 'Tafsir du Jour'},
                },
                {
                  'id': 'e2',
                  'slug': 'rappel-vendredi',
                  'title': 'Rappel du vendredi en vidéo',
                  'durationSeconds': 900,
                  'audioUrl': 'https://example.test/e2.mp3',
                  'primaryVideoSource': {
                    'type': 'VIDEO',
                    'embedUrl': 'https://example.test/e2.mp4',
                  },
                  'podcast': {'id': 'p2', 'slug': 'preche-du-vendredi', 'name': 'Prêche du Vendredi'},
                },
              ],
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

        final router = GoRouter(
          initialLocation: '/explore',
          routes: [
            GoRoute(
              path: '/explore',
              builder: (_, __) => const ExploreScreen(),
            ),
            GoRoute(
              path: '/explore/category/:slug',
              builder: (context, state) => ExploreCollectionScreen.category(
                slug: state.pathParameters['slug'] ?? '',
                initialTile: state.extra is ExploreTileDescriptor
                    ? state.extra as ExploreTileDescriptor
                    : null,
              ),
            ),
            GoRoute(
              path: '/explore/language/:code',
              builder: (context, state) => ExploreCollectionScreen.language(
                code: state.pathParameters['code'] ?? '',
                initialTile: state.extra is ExploreTileDescriptor
                    ? state.extra as ExploreTileDescriptor
                    : null,
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        final container = ProviderContainer(overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState()),
          ),
        ]);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: BkoTheme.darkTheme,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Cliquer sur la tuile Religion
        final religionTile = find.text('Religion');
        await tester.ensureVisible(religionTile);
        await tester.tap(religionTile);
        await tester.pumpAndSettle();

        // On est bien sur la page dédiée catégorie
        expect(find.byType(ExploreCollectionScreen), findsOneWidget);
        expect(find.text('Classement des séries'), findsOneWidget);
        expect(find.text('Les indispensables'), findsOneWidget);
        expect(find.text('Épisodes populaires'), findsOneWidget);
        expect(find.text('Nouveautés'), findsOneWidget);
        expect(find.text('Vidéos'), findsOneWidget);
        expect(find.text('Coran & Tafsir'), findsOneWidget);
        expect(find.text('Prêches & Sermons'), findsOneWidget);
        // Sous-section sans contenu réel : ne doit PAS apparaître
        expect(find.text('Spiritualité & Douas'), findsNothing);
        expect(find.text('Explorez plus de catégories'), findsOneWidget);

        // Toggle étoile favori -> persisté localement
        final favBtn = find.byKey(const Key('explore_collection_favorite_button'));
        expect(favBtn, findsOneWidget);
        await tester.tap(favBtn);
        await tester.pumpAndSettle();

        expect(
          container.read(exploreFavoritesProvider).contains('category:religion'),
          isTrue,
        );
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getStringList('bko_explore_favorite_collections_v1'),
          contains('category:religion'),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets(
      'page dédiée langue (/explore/language/bm) regroupe les émissions par catégories actives sans section vide',
      (tester) async {
        tester.view.physicalSize = const Size(420, 2600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
          if (options.path.contains('/explore')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'categories': [
                  {'id': 'c1', 'slug': 'culture', 'name': 'Culture'},
                  {'id': 'c2', 'slug': 'business', 'name': 'Business'},
                ],
                'languages': [
                  {'id': 'l1', 'code': 'bm', 'name': 'Bamanakan'},
                  {'id': 'l2', 'code': 'fr', 'name': 'Français'},
                ],
              },
            }));
          } else if (options.path.contains('/podcasts') &&
              options.path.contains('language=bm')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'p-bm-1',
                  'slug': 'baro-du-matin',
                  'name': 'Baro du Matin',
                  'categories': [
                    {'category': {'slug': 'culture', 'name': 'Culture'}},
                  ],
                  '_count': {'episodes': 12},
                },
                {
                  'id': 'p-bm-2',
                  'slug': 'jago-ka-kibaru',
                  'name': 'Jago ka Kibaru',
                  'categories': [
                    {'category': {'slug': 'business', 'name': 'Business'}},
                  ],
                  '_count': {'episodes': 7},
                },
              ],
            }));
          } else if (options.path.contains('/episodes/catalog') &&
              options.path.contains('lang=bm')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'e-bm-1',
                  'slug': 'ep-baro-1',
                  'title': 'Épisode Baro #1',
                  'durationSeconds': 1500,
                  'audioUrl': 'https://example.test/bm1.mp3',
                  'podcast': {'id': 'p-bm-1', 'slug': 'baro-du-matin', 'name': 'Baro du Matin'},
                },
              ],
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

        final router = GoRouter(
          initialLocation: '/explore',
          routes: [
            GoRoute(
              path: '/explore',
              builder: (_, __) => const ExploreScreen(),
            ),
            GoRoute(
              path: '/explore/language/:code',
              builder: (context, state) => ExploreCollectionScreen.language(
                code: state.pathParameters['code'] ?? '',
                initialTile: state.extra is ExploreTileDescriptor
                    ? state.extra as ExploreTileDescriptor
                    : null,
              ),
            ),
            GoRoute(
              path: '/explore/category/:slug',
              builder: (context, state) => ExploreCollectionScreen.category(
                slug: state.pathParameters['slug'] ?? '',
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              audioHandlerProvider.overrideWithValue(audio),
              authProvider.overrideWith(
                (ref) => AuthNotifier.withInitialState(const AuthState()),
              ),
            ],
            child: MaterialApp.router(
              theme: BkoTheme.amoledTheme,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Cliquer sur la tuile Bamanakan
        final bmTile = find.text('Bamanakan');
        await tester.ensureVisible(bmTile);
        await tester.tap(bmTile);
        await tester.pumpAndSettle();

        expect(find.byType(ExploreCollectionScreen), findsOneWidget);
        expect(find.text('Classement des séries'), findsOneWidget);
        expect(find.byKey(const Key('lang_category_group_culture')), findsOneWidget);
        expect(find.byKey(const Key('lang_category_group_business')), findsOneWidget);
        expect(find.text('Épisodes populaires'), findsOneWidget);
        // Aucun épisode vidéo dans ce fixture -> section Vidéos masquée
        expect(find.byKey(const Key('collection_videos_section')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets(
      'clic sur la tuile Classements ouvre /explore/charts avec Hero, Top Émissions, Top Épisodes, Tendances et favori persisté',
      (tester) async {
        tester.view.physicalSize = const Size(420, 2600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
          if (options.path.contains('/explore')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'categories': [
                  {'id': 'c1', 'slug': 'business', 'name': 'Business'},
                  {'id': 'c2', 'slug': 'sport', 'name': 'Sport'},
                ],
                'languages': [
                  {'id': 'l1', 'code': 'bm', 'name': 'Bamanakan'},
                ],
              },
            }));
          } else if (options.path.contains('/podcasts') &&
              options.path.contains('sort=popular')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'p1',
                  'slug': 'le-grand-debat',
                  'name': 'Le Grand Débat',
                  '_count': {'episodes': 42, 'followers': 1200},
                },
                {
                  'id': 'p2',
                  'slug': 'tech-bamako',
                  'name': 'Tech Bamako',
                  '_count': {'episodes': 19, 'followers': 850},
                },
              ],
            }));
          } else if (options.path.contains('/episodes/catalog') &&
              options.path.contains('sort=popular')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'e1',
                  'slug': 'ep-top-1',
                  'title': 'Épisode numéro 1 du classement',
                  'durationSeconds': 1800,
                  'audioUrl': 'https://example.test/top1.mp3',
                  'podcast': {
                    'id': 'p1',
                    'slug': 'le-grand-debat',
                    'name': 'Le Grand Débat',
                  },
                },
              ],
            }));
          } else if (options.path.contains('/trending')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'p3',
                  'slug': 'voix-de-nuit',
                  'name': 'Voix de Nuit',
                  '_count': {'episodes': 15},
                },
              ],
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

        final router = GoRouter(
          initialLocation: '/explore',
          routes: [
            GoRoute(
              path: '/explore',
              builder: (_, __) => const ExploreScreen(),
            ),
            GoRoute(
              path: '/explore/charts',
              builder: (context, state) => ExploreCollectionScreen.charts(
                initialTile: state.extra is ExploreTileDescriptor
                    ? state.extra as ExploreTileDescriptor
                    : null,
              ),
            ),
            GoRoute(
              path: '/explore/category/:slug',
              builder: (context, state) => ExploreCollectionScreen.category(
                slug: state.pathParameters['slug'] ?? '',
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        final container = ProviderContainer(overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState()),
          ),
        ]);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: BkoTheme.darkTheme,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Vérifier que la tuile Classements a son Hero dans la grille Explorer
        final chartsHeroesBefore = tester
            .widgetList<Hero>(find.byType(Hero))
            .where((h) => h.tag == 'explore-hero-charts')
            .length;
        expect(chartsHeroesBefore, 1);

        await tester.tap(find.text('Classements'));
        await tester.pumpAndSettle();

        expect(find.byType(ExploreCollectionScreen), findsOneWidget);
        expect(find.text('Top Émissions'), findsOneWidget);
        expect(find.text('Le Grand Débat'), findsWidgets);
        expect(find.text('Top Épisodes'), findsOneWidget);
        expect(find.text('Épisode numéro 1 du classement'), findsOneWidget);
        expect(find.text('Tendances & les plus suivies'), findsOneWidget);
        expect(find.text('Voix de Nuit'), findsOneWidget);
        expect(find.text('Explorez plus de catégories'), findsOneWidget);

        // Hero présent sur l'en-tête de la page dédiée
        final chartsHeroesOnPage = tester
            .widgetList<Hero>(find.byType(Hero))
            .where((h) => h.tag == 'explore-hero-charts')
            .length;
        expect(chartsHeroesOnPage, 1);

        // Toggle étoile favori -> persisté sous special:charts
        await tester.tap(find.byKey(const Key('explore_collection_favorite_button')));
        await tester.pumpAndSettle();
        expect(
          container.read(exploreFavoritesProvider).contains('special:charts'),
          isTrue,
        );

        // Retour fluide vers Explorer
        router.pop();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('explore_category_tiles_grid')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets(
      'clic sur la tuile Vidéo ouvre /explore/videos en mode clair avec Hero, Top Émissions Vidéo, Vidéos populaires, Nouveautés et catégories vidéo',
      (tester) async {
        tester.view.physicalSize = const Size(420, 2600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
          if (options.path.contains('/explore')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': {
                'categories': [
                  {'id': 'c1', 'slug': 'culture-societe', 'name': 'Culture & Société'},
                  {'id': 'c2', 'slug': 'sport', 'name': 'Sport'},
                ],
                'languages': [
                  {'id': 'l1', 'code': 'fr', 'name': 'Français'},
                ],
              },
            }));
          } else if (options.path.contains('/episodes/catalog') &&
              options.path.contains('hasVideo=true') &&
              options.path.contains('sort=popular')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'ev1',
                  'slug': 'video-pop-1',
                  'title': 'Session Studio Live',
                  'durationSeconds': 1500,
                  'primaryVideoSource': {
                    'type': 'VIDEO',
                    'embedUrl': 'https://example.test/v1.mp4',
                  },
                  'podcast': {
                    'id': 'pv1',
                    'slug': 'studio-live',
                    'name': 'Studio Live',
                  },
                },
                {
                  'id': 'ea1',
                  'slug': 'audio-only',
                  'title': 'Audio uniquement (doit être filtré)',
                  'durationSeconds': 900,
                  'audioUrl': 'https://example.test/a1.mp3',
                  'podcast': {
                    'id': 'pa1',
                    'slug': 'audio-show',
                    'name': 'Audio Show',
                  },
                },
              ],
            }));
          } else if (options.path.contains('/episodes/catalog') &&
              options.path.contains('hasVideo=true') &&
              options.path.contains('sort=recent')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'ev2',
                  'slug': 'video-rec-1',
                  'title': 'Nouvelle Interview Vidéo',
                  'durationSeconds': 1200,
                  'primaryVideoSource': {
                    'type': 'VIDEO',
                    'embedUrl': 'https://example.test/v2.mp4',
                  },
                  'podcast': {
                    'id': 'pv1',
                    'slug': 'studio-live',
                    'name': 'Studio Live',
                  },
                },
              ],
            }));
          } else if (options.path.contains('/podcasts') &&
              options.path.contains('sort=popular')) {
            handler.resolve(Response(requestOptions: options, data: {
              'success': true,
              'data': [
                {
                  'id': 'pv1',
                  'slug': 'studio-live',
                  'name': 'Studio Live',
                  'categories': [
                    {
                      'category': {
                        'slug': 'culture-societe',
                        'name': 'Culture & Société',
                      },
                    },
                  ],
                  '_count': {'episodes': 14},
                },
                {
                  'id': 'p-no-video',
                  'slug': 'show-sans-video',
                  'name': 'Show Sans Vidéo',
                  'categories': [
                    {
                      'category': {'slug': 'sport', 'name': 'Sport'},
                    },
                  ],
                  '_count': {'episodes': 10},
                },
              ],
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

        final router = GoRouter(
          initialLocation: '/explore',
          routes: [
            GoRoute(
              path: '/explore',
              builder: (_, __) => const ExploreScreen(),
            ),
            GoRoute(
              path: '/explore/videos',
              builder: (context, state) => ExploreCollectionScreen.videos(
                initialTile: state.extra is ExploreTileDescriptor
                    ? state.extra as ExploreTileDescriptor
                    : null,
              ),
            ),
            GoRoute(
              path: '/explore/category/:slug',
              builder: (context, state) => ExploreCollectionScreen.category(
                slug: state.pathParameters['slug'] ?? '',
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        final container = ProviderContainer(overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState()),
          ),
        ]);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: BkoTheme.lightTheme,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Vérifier que la tuile Vidéo a son Hero dans la grille Explorer
        final videoHeroesBefore = tester
            .widgetList<Hero>(find.byType(Hero))
            .where((h) => h.tag == 'explore-hero-videos')
            .length;
        expect(videoHeroesBefore, 1);

        await tester.tap(find.text('Vidéo'));
        await tester.pumpAndSettle();

        expect(find.byType(ExploreCollectionScreen), findsOneWidget);
        expect(find.text('Top Émissions Vidéo'), findsOneWidget);
        expect(find.text('Studio Live'), findsWidgets);
        // L'épisode audio-only et l'émission sans vidéo ne doivent pas apparaître
        expect(find.text('Audio uniquement (doit être filtré)'), findsNothing);
        expect(find.text('Show Sans Vidéo'), findsNothing);

        expect(find.text('Épisodes Vidéo populaires'), findsOneWidget);
        expect(find.text('Session Studio Live'), findsOneWidget);
        expect(find.text('Nouveautés Vidéo'), findsOneWidget);
        expect(find.text('Nouvelle Interview Vidéo'), findsOneWidget);

        // Regroupement par catégories ayant des vidéos uniquement (Culture & Société oui, Sport non)
        expect(
          find.byKey(const Key('video_category_group_culture-societe')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('video_category_group_sport')),
          findsNothing,
        );
        expect(find.text('Explorez plus de catégories'), findsOneWidget);

        // Hero présent sur l'en-tête de la page dédiée
        final videoHeroesOnPage = tester
            .widgetList<Hero>(find.byType(Hero))
            .where((h) => h.tag == 'explore-hero-videos')
            .length;
        expect(videoHeroesOnPage, 1);

        // Toggle étoile favori -> persisté sous special:videos
        await tester.tap(find.byKey(const Key('explore_collection_favorite_button')));
        await tester.pumpAndSettle();
        expect(
          container.read(exploreFavoritesProvider).contains('special:videos'),
          isTrue,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });
}
