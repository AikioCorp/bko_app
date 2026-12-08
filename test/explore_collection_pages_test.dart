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
  });
}
