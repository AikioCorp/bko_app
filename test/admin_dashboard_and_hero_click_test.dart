import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/admin/admin_dashboard_screen.dart';
import 'package:bko_app/features/admin/admin_users_screen.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/widgets/hero_banner_slider.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(AuthState initial) : super() {
    state = initial;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('HeroBannerSlider — navigation fiche vs lecture', () {
    test('resolveDetailRoute renvoie la fiche épisode ou la fiche émission', () {
      expect(
        HeroBannerSlider.resolveDetailRoute({
          'episode': {
            'id': 'ep-1',
            'slug': 'mon-episode',
            'podcast': {'slug': 'mon-emission'},
          }
        }),
        '/podcasts/mon-emission/episodes/mon-episode',
      );
      expect(
        HeroBannerSlider.resolveDetailRoute({
          'podcast': {'id': 'pod-1', 'slug': 'mon-emission', 'name': 'Show'}
        }),
        '/podcasts/mon-emission',
      );
      expect(
        HeroBannerSlider.resolveDetailRoute({
          'episode': {
            'id': 'ep-2',
            'podcast': {'slug': 'mon-emission'},
          }
        }),
        '/podcasts/mon-emission',
      );
    });

    testWidgets(
      'clic sur le titre ou la carte ouvre la fiche épisode ; seul Écouter joue',
      (tester) async {
        final audio = FakeBkoAudioHandler();
        addTearDown(audio.dispose);
        Map<String, dynamic>? played;
        String? visited;

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => Scaffold(
                body: HeroBannerSlider(
                  slides: const [
                    {
                      'episode': {
                        'id': 'ep-42',
                        'slug': 'voix-du-soir',
                        'title': 'Les voix du soir',
                        'durationSeconds': 1200,
                        'cover': '',
                        'podcast': {
                          'id': 'pod-42',
                          'slug': 'emission-soir',
                          'name': 'Émission du Soir',
                        },
                      },
                    },
                  ],
                  onPlay: (ep) => played = ep,
                ),
              ),
            ),
            GoRoute(
              path: '/podcasts/:slug/episodes/:episodeSlug',
              builder: (_, state) {
                visited = state.uri.path;
                return const Scaffold(body: Text('Fiche Épisode'));
              },
            ),
            GoRoute(
              path: '/podcasts/:slug',
              builder: (_, state) {
                visited = state.uri.path;
                return const Scaffold(body: Text('Fiche Émission'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [audioHandlerProvider.overrideWithValue(audio)],
            child: MaterialApp.router(
              theme: BkoTheme.darkTheme,
              routerConfig: router,
            ),
          ),
        );
        await tester.pump();

        // 1. Tap sur le titre -> ouvre la fiche épisode, ne joue pas
        await tester.tap(find.text('Les voix du soir'));
        await tester.pumpAndSettle();
        expect(played, isNull);
        expect(visited, '/podcasts/emission-soir/episodes/voix-du-soir');
        expect(find.text('Fiche Épisode'), findsOneWidget);

        // Retour à l'accueil
        router.pop();
        await tester.pumpAndSettle();
        visited = null;

        // 2. Tap sur le bouton Écouter -> joue sans naviguer
        await tester.tap(find.byKey(const Key('hero_listen_pill_0')));
        await tester.pump();
        expect(played?['id'], 'ep-42');
        expect(visited, isNull);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'clic sur une carte sans épisode ouvre la fiche émission',
      (tester) async {
        final audio = FakeBkoAudioHandler();
        addTearDown(audio.dispose);
        Map<String, dynamic>? played;
        String? visited;

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => Scaffold(
                body: HeroBannerSlider(
                  slides: const [
                    {
                      'podcast': {
                        'id': 'pod-9',
                        'slug': 'tribune-libre',
                        'name': 'Tribune Libre',
                        'cover': '',
                      },
                    },
                  ],
                  onPlay: (ep) => played = ep,
                ),
              ),
            ),
            GoRoute(
              path: '/podcasts/:slug',
              builder: (_, state) {
                visited = state.uri.path;
                return const Scaffold(body: Text('Fiche Émission'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [audioHandlerProvider.overrideWithValue(audio)],
            child: MaterialApp.router(
              theme: BkoTheme.lightTheme,
              routerConfig: router,
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Tribune Libre'));
        await tester.pumpAndSettle();
        expect(played, isNull);
        expect(visited, '/podcasts/tribune-libre');

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('AdminDashboardScreen — KPIs, Émissions, Studio & Modération', () {
    testWidgets('affiche un accès restreint si utilisateur sans droits admin',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (_) => _FakeAuthNotifier(
                const AuthState(isAuthenticated: true, token: 'tok-user'),
              ),
            ),
            adminAccessProvider.overrideWith(
              (ref) async => {
                'isSuperAdmin': false,
                'roles': ['USER'],
                'permissions': <String>[],
              },
            ),
          ],
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const AdminDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Accès réservé à l\'équipe'), findsOneWidget);
    });

    testWidgets(
      'affiche KPIs, bascule sur Émissions/Studio/Demandes et exécute les actions admin',
      (tester) async {
        tester.view.physicalSize = const Size(360, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final calledEndpoints = <String>[];
        String podcastStatus = 'DRAFT';

        final stub = InterceptorsWrapper(
          onRequest: (options, handler) {
            final method = options.method.toUpperCase();
            final path = options.uri.path;
            calledEndpoints.add('$method $path');

            if (path.endsWith('/admin/dashboard')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'overview': {
                      'usersCount': 124,
                      'creatorsCount': 18,
                      'podcastsCount': 32,
                      'episodesCount': 410,
                      'unclaimedPodcastsCount': 5,
                      'pendingClaimsCount': 1,
                      'openReportsCount': 1,
                      'rssErrorsCount': 0,
                      'mediaErrorsCount': 0,
                    },
                    'alerts': [
                      {
                        'level': 'WARNING',
                        'message': '1 revendication en attente.',
                      }
                    ],
                  },
                },
              ));
            }
            if (path.endsWith('/admin/overview')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'kpis': {
                      'activeListeners24h': 58,
                      'episodesPublished': 390,
                      'episodesThisWeek': 14,
                      'plays7d': 1840,
                      'openReports': 1,
                    },
                    'pendingReview': {'episodes': 1, 'podcasts': 0},
                  },
                },
              ));
            }
            if (path.endsWith('/admin/studio/bookings') && method == 'GET') {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'total': 1,
                    'items': [
                      {
                        'id': 'bk-1',
                        'reference': 'BKO-2026-001',
                        'status': 'PENDING',
                        'statusLabel': 'En attente',
                        'contactName': 'Amadou Diallo',
                        'podcastName': 'Parole Libre',
                        'needLabel': 'Enregistrement audio',
                        'preferredDate': '2026-12-10',
                        'timeSlot': '10:00 - 12:00',
                        'phone': '+223 70 00 00 01',
                      }
                    ],
                  },
                },
              ));
            }
            if (path.endsWith('/admin/studio/bookings/bk-1/status') &&
                method == 'PATCH') {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true, 'data': {'id': 'bk-1', 'status': 'CONFIRMED'}},
              ));
            }
            if (path.endsWith('/admin/catalog')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'items': [
                      {
                        'id': 'pod-1',
                        'name': 'Voix Urbaines',
                        'slug': 'voix-urbaines',
                        'status': podcastStatus,
                        'cover': '',
                        'rssFeed': {'id': 'rss-1', 'url': 'https://ex.test/rss'},
                        '_count': {'episodes': 12},
                      }
                    ],
                    'pagination': {'page': 1, 'limit': 30, 'total': 1, 'totalPages': 1},
                  },
                },
              ));
            }
            if (path.endsWith('/admin/youtube/imports')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': [
                    {'id': 'yt-1', 'podcastId': 'pod-1'}
                  ],
                },
              ));
            }
            if (path.endsWith('/admin/podcasts/pod-1') && method == 'PATCH') {
              podcastStatus = (options.data as Map)['status'].toString();
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true, 'data': {'id': 'pod-1', 'status': podcastStatus}},
              ));
            }
            if (path.endsWith('/admin/podcasts/pod-1/rss/sync') ||
                path.endsWith('/admin/podcasts/pod-1/youtube/sync')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true, 'data': {'ok': true}},
              ));
            }
            if (path.endsWith('/admin/reviews')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'podcasts': [],
                    'episodes': [
                      {
                        'id': 'ep-rev-1',
                        'title': 'Épisode pilote',
                        'podcast': {'name': 'Voix Urbaines'},
                      }
                    ],
                  },
                },
              ));
            }
            if (path.endsWith('/admin/claims')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true, 'data': []},
              ));
            }
            if (path.endsWith('/admin/reports') ||
                path.endsWith('/admin/discovery/suggestions')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {'success': true, 'data': {'items': [], 'total': 0}},
              ));
            }
            return handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: {'success': true, 'data': {}},
            ));
          },
        );

        BkoApi.dio.interceptors.add(stub);
        addTearDown(() => BkoApi.dio.interceptors.remove(stub));

        var pushedUsers = false;
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => const AdminDashboardScreen(),
            ),
            GoRoute(
              path: '/admin/users',
              builder: (_, __) {
                pushedUsers = true;
                return const Scaffold(body: Text('Admin Users Page'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (_) => _FakeAuthNotifier(
                  const AuthState(isAuthenticated: true, token: 'tok-admin'),
                ),
              ),
              adminAccessProvider.overrideWith(
                (ref) async => {
                  'isSuperAdmin': true,
                  'roles': ['SUPER_ADMIN'],
                  'permissions': kAdminMobilePermissions,
                },
              ),
            ],
            child: MaterialApp.router(
              theme: BkoTheme.amoledTheme,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Vérifie KPIs sur Aperçu
        expect(find.text('124'), findsOneWidget);
        expect(find.text('32'), findsOneWidget);
        expect(find.text('410'), findsOneWidget);
        expect(find.text('1 revendication en attente.'), findsOneWidget);

        // Bascule sur l'onglet Émissions -> Publier + Synchro RSS + Synchro YT
        await tester.tap(find.byKey(const Key('admin_tab_catalog')));
        await tester.pumpAndSettle();
        expect(find.text('Voix Urbaines'), findsOneWidget);
        expect(find.text('Publier'), findsOneWidget);
        expect(find.text('Synchro RSS'), findsOneWidget);
        expect(find.text('Synchro YT'), findsOneWidget);

        await tester.tap(find.byKey(const Key('admin_podcast_toggle_pod-1')));
        await tester.pumpAndSettle();
        expect(calledEndpoints, contains('PATCH /api/v1/admin/podcasts/pod-1'));
        expect(find.text('Dépublier'), findsOneWidget);

        await tester.tap(find.byKey(const Key('admin_podcast_rss_pod-1')));
        await tester.pumpAndSettle();
        expect(
          calledEndpoints,
          contains('POST /api/v1/admin/podcasts/pod-1/rss/sync'),
        );

        await tester.tap(find.byKey(const Key('admin_podcast_yt_pod-1')));
        await tester.pumpAndSettle();
        expect(
          calledEndpoints,
          contains('POST /api/v1/admin/podcasts/pod-1/youtube/sync'),
        );

        // Bascule sur l'onglet Studio -> Confirmer la réservation
        await tester.tap(find.byKey(const Key('admin_tab_studio')));
        await tester.pumpAndSettle();
        expect(find.text('Amadou Diallo'), findsOneWidget);
        await tester.tap(find.byKey(const Key('admin_booking_confirm_bk-1')));
        await tester.pumpAndSettle();
        expect(
          calledEndpoints,
          contains('PATCH /api/v1/admin/studio/bookings/bk-1/status'),
        );

        // Bascule sur l'onglet Demandes -> voit l'épisode en attente
        final moderationTab = find.byKey(const Key('admin_tab_moderation'));
        await tester.ensureVisible(moderationTab);
        await tester.pumpAndSettle();
        await tester.tap(moderationTab);
        await tester.pumpAndSettle();
        expect(find.text('Épisode pilote'), findsOneWidget);

        // Accès direct à /admin/users via l'AppBar
        await tester.tap(find.byTooltip('Utilisateurs'));
        await tester.pumpAndSettle();
        expect(pushedUsers, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
