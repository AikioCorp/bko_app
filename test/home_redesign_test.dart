import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/home_providers.dart';
import 'package:bko_app/features/home/home_screen.dart';
import 'package:bko_app/features/home/widgets/hero_banner_slider.dart';
import 'package:bko_app/features/home/widgets/episode_list_item.dart';

Map<String, dynamic> episode(int index, {bool video = false}) => {
      'id': 'episode-$index',
      'title': 'Les idées qui changent notre quotidien $index',
      'durationSeconds': 1800,
      'cover': '',
      if (video) 'videoUrl': 'https://example.test/episode.mp4',
      'podcast': {'name': 'Les conversations', 'slug': 'conversations'},
    };

class FixtureHome extends HomeDataNotifier {
  FixtureHome(super.ref) {
    state = HomeDataState(
      homeData: {
        'heroSlides': [
          {'episode': episode(1)}
        ],
        'sections': [
          for (var i = 0; i < 3; i++)
            {
              'id': 'extra-show-$i',
              'title': 'Émissions à découvrir $i',
              'type': 'PODCAST_ROW',
              'items': [
                {
                  'podcast': {
                    'id': 'show-$i',
                    'name': 'émission $i',
                    'slug': 'show-$i'
                  }
                }
              ],
            },
          {
            'id': 'new',
            'title': 'Nouveaux épisodes',
            'type': 'EPISODE_ROW',
            'items': [
              for (var i = 1; i <= 4; i++)
                {'episode': episode(i, video: i == 2)}
            ]
          },
          {
            'id': 'trending',
            'title': 'Tendances',
            'type': 'EPISODE_ROW',
            'items': [episode(7)],
          },
          {
            'id': 'videos',
            'title': 'En vidéo',
            'type': 'VIDEO_ROW',
            'items': [
              {'episode': episode(8, video: true)}
            ],
          },
          {
            'id': 'shows',
            'title': 'Les émissions',
            'type': 'PODCAST_ROW',
            'items': [
              {
                'podcast': {
                  'id': 'show',
                  'name': 'Les conversations',
                  'slug': 'conversations',
                  'cover': ''
                }
              }
            ]
          },
        ],
      },
      historyData: [
        for (var i = 1; i <= 4; i++)
          {'episode': episode(i), 'positionSeconds': 450}
      ],
      feedItems: [episode(5), episode(6, video: true)],
    );
  }
  @override
  Future<void> fetchInitial() async {}
  @override
  Future<void> fetchMoreFeed() async {}
}

class ServerOnlyHome extends FixtureHome {
  ServerOnlyHome(super.ref) {
    state = HomeDataState(homeData: {
      'feedEpisodes': [episode(20), episode(21, video: true)],
      'continueListening': [
        {'episode': episode(22), 'positionSeconds': 300},
      ],
      'sections': [
        {
          'id': 'shows-only',
          'title': 'Émissions à découvrir',
          'type': 'PODCAST_ROW',
          'items': [
            {
              'podcast': {'name': 'Une émission', 'slug': 'show'}
            }
          ],
        },
      ],
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
  setUpAll(() async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final family in manifest) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts']) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });
  for (final authenticated in [false, true]) {
    testWidgets(
        'home actions navigate correctly, authenticated: $authenticated',
        (tester) async {
      final audio = FakeBkoAudioHandler();
      addTearDown(audio.dispose);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, state) => const HomeScreen()),
        for (final path in [
          '/explore',
          '/downloads',
          '/notifications',
          '/login'
        ])
          GoRoute(
              path: path, builder: (_, state) => Scaffold(body: Text(path))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
              AuthState(isAuthenticated: authenticated))),
          homeDataProvider.overrideWith((ref) => FixtureHome(ref)),
        ],
        child: MaterialApp.router(
            theme: BkoTheme.lightTheme, routerConfig: router),
      ));
      for (final action in {
        'Rechercher': '/explore',
        'Téléchargements': '/downloads',
        'Notifications': authenticated ? '/notifications' : '/login',
      }.entries) {
        router.go('/');
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(action.key));
        await tester.pumpAndSettle();
        expect(find.text(action.value), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  }
  testWidgets('server feed and continueListening appear without latest or hero',
      (tester) async {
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
              const AuthState(isAuthenticated: true, token: 'test-token'))),
          homeDataProvider.overrideWith((ref) => ServerOnlyHome(ref)),
        ],
        child: MaterialApp.router(
            theme: BkoTheme.lightTheme, routerConfig: router)));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Reprendre'), findsOneWidget);
    expect(find.text('Pour toi'), findsOneWidget);
    expect(find.byType(EpisodeListItem), findsNWidgets(2));
    for (final mode in ['Audio', 'Vidéo']) {
      await tester.tap(find.byTooltip(mode));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(EpisodeListItem), findsOneWidget);
      expect(find.text('Pour toi'), findsOneWidget);
      expect(find.text('Émissions à découvrir'), findsNothing);
      final item = tester.widget<EpisodeListItem>(find.byType(EpisodeListItem));
      expect(item.episode['id'], mode == 'Audio' ? 'episode-20' : 'episode-21');
      expect(item.onPlay, isNotNull);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
  testWidgets(
      'recommended episode cover opens details while listen pill starts playback',
      (tester) async {
    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    Map<String, dynamic>? played;
    String? openedPath;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: HeroBannerSlider(
              slides: [
                {
                  'episode': {
                    ...episode(30),
                    'slug': 'ep-30',
                  }
                }
              ],
              onPlay: (ep) => played = ep,
            ),
          ),
        ),
        GoRoute(
          path: '/podcasts/:slug/episodes/:episodeSlug',
          builder: (context, state) {
            openedPath = state.uri.path;
            return const Scaffold(body: Text('Episode Details'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audio),
      ],
      child: MaterialApp.router(
        theme: BkoTheme.lightTheme,
        routerConfig: router,
      ),
    ));
    await tester.pump();

    // Cliquer sur le bouton Écouter démarre la lecture sans naviguer
    await tester.tap(find.byKey(const Key('hero_listen_pill_0')));
    await tester.pump();
    expect(played?['id'], 'episode-30');
    expect(openedPath, isNull);

    // Cliquer sur la pochette ouvre la fiche de l'épisode et ne relance pas la lecture
    played = null;
    await tester.tap(find.byType(ClipRRect).first);
    await tester.pumpAndSettle();
    expect(played, isNull);
    expect(openedPath, '/podcasts/conversations/episodes/ep-30');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final theme in {
    'light': BkoTheme.lightTheme,
    'dark': BkoTheme.darkTheme,
    'amoled': BkoTheme.amoledTheme
  }.entries) {
    for (final textScale in [1.0, 1.6]) {
      testWidgets(
          '${theme.key}, text $textScale: home fits 360px and filters all shelves',
          (tester) async {
        tester.view.physicalSize = const Size(360, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final key = GlobalKey();
        final audio = FakeBkoAudioHandler();
        addTearDown(audio.dispose);
        final router = GoRouter(routes: [
          GoRoute(
              path: '/',
              builder: (context, state) =>
                  RepaintBoundary(key: key, child: const HomeScreen()))
        ]);
        addTearDown(router.dispose);
        await tester.pumpWidget(ProviderScope(
            overrides: [
              audioHandlerProvider.overrideWithValue(audio),
              authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
                  const AuthState(isAuthenticated: true, token: 'test-token'))),
              homeDataProvider.overrideWith((ref) => FixtureHome(ref)),
            ],
            child: MaterialApp.router(
              theme: theme.value,
              routerConfig: router,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
            )));
        await tester.pump(const Duration(seconds: 2));
        await tester.runAsync(() => GoogleFonts.pendingFonts());
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        expect(find.text('Reprendre'), findsOneWidget);
        expect(find.text('Pour toi'), findsOneWidget);
        expect(find.text('Tout voir'), findsNothing);
        expect(find.text('Émissions à découvrir 1'), findsNothing);
        expect(find.text('Émissions à découvrir 2'), findsNothing);
        expect(find.text('Les émissions'), findsNothing);
        expect(find.text(episode(7)['title']), findsOneWidget,
            reason: 'Un épisode brut avec podcast reste un épisode');
        expect(find.byTooltip('Lire cet épisode').evaluate().length,
            greaterThan(find.text('émission 0').evaluate().length),
            reason: 'Les cartes épisodes doivent dominer les émissions');
        expect(find.byType(HeroBannerSlider), findsOneWidget);
        if (textScale == 1) {
          expect(tester.getCenter(find.byTooltip('Tout')).dy,
              tester.getCenter(find.byTooltip('Émissions')).dy);
        }
        for (final label in [
          'Tout',
          'Audio',
          'Vidéo',
          'Émissions',
          'Rechercher',
          'Téléchargements',
          'Notifications'
        ]) {
          final button = find.byTooltip(label);
          expect(button, findsOneWidget);
          final rect = tester.getRect(button);
          expect(rect.left, greaterThanOrEqualTo(0), reason: label);
          expect(rect.right, lessThanOrEqualTo(360), reason: label);
          final filterRow = tester.getRect(find.byTooltip('Tout'));
          final isFilter =
              ['Tout', 'Audio', 'Vidéo', 'Émissions'].contains(label);
          if (isFilter) {
            expect(find.text(label), findsOneWidget);
            expect(rect.center.dy, filterRow.center.dy, reason: label);
            expect(rect.height, greaterThanOrEqualTo(48), reason: label);
          } else {
            expect(rect.bottom, lessThan(filterRow.top), reason: label);
            expect(rect.center.dy,
                tester.getCenter(find.byTooltip('Rechercher')).dy,
                reason: label);
          }
        }
        expect(find.byTooltip('Raccourcis'), findsNothing);
        if (textScale == 1) {
          await tester.runAsync(() async {
            final boundary =
                key.currentContext!.findRenderObject() as RenderRepaintBoundary;
            final picture = await boundary.toImage(pixelRatio: 1);
            final bytes =
                await picture.toByteData(format: ui.ImageByteFormat.png);
            final file = File('docs/design/home-header-${theme.key}.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            picture.dispose();
          });
        }
        for (final title in [
          'Tendances',
          'En vidéo',
          'Derniers épisodes',
          'Émissions à découvrir 0'
        ]) {
          await tester.ensureVisible(find.text(title));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: title);
        }
        if (textScale == 1) {
          await tester.runAsync(() async {
            final boundary =
                key.currentContext!.findRenderObject() as RenderRepaintBoundary;
            final picture = await boundary.toImage(pixelRatio: 1);
            final bytes =
                await picture.toByteData(format: ui.ImageByteFormat.png);
            await File('docs/design/home-header-${theme.key}-details.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            picture.dispose();
          });
        }
        await tester.ensureVisible(find.byTooltip('Émissions'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Émissions'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(HeroBannerSlider), findsNothing);
        expect(find.text('Reprendre'), findsNothing);
        expect(find.text('Nouveaux épisodes'), findsNothing);
        expect(find.text('Les émissions'), findsOneWidget);
        expect(find.text('Émissions à découvrir 2'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byTooltip('Tout'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Tout'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Reprendre'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byTooltip('Vidéo'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Vidéo'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(HeroBannerSlider), findsOneWidget);
        expect(find.text('Reprendre'), findsNothing);
        expect(find.text('Les émissions'), findsNothing);
        expect(find.text('Nouveaux épisodes'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byTooltip('Audio'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Audio'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(HeroBannerSlider), findsOneWidget);
        expect(find.text('Reprendre'), findsOneWidget);
        expect(find.text('Les émissions'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
      });
    }
  }
}
