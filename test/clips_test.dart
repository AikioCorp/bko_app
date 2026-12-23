import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/routing/app_router.dart';
import 'package:bko_app/core/routing/deep_link_config.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/clips/models/clip_comment_model.dart';
import 'package:bko_app/features/clips/models/clip_model.dart';
import 'package:bko_app/features/clips/providers/clips_providers.dart';
import 'package:bko_app/features/clips/screens/clips_feed_screen.dart';
import 'package:bko_app/features/clips/services/clips_service.dart';
import 'package:bko_app/features/clips/widgets/clip_comments_sheet.dart';
import 'package:bko_app/features/clips/widgets/clips_home_section.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

Map<String, dynamic> _youtubeClipJson({
  String id = 'clip-1',
  String title = 'Extrait &amp; moment fort',
  bool liked = false,
  int likesCount = 12,
  int viewsCount = 150,
  int commentsCount = 4,
}) =>
    {
      'id': id,
      'title': title,
      'description': 'Une discussion passionnante',
      'sourceType': 'YOUTUBE_SHORT',
      'youtubeVideoId': 'dQw4w9WgXcQ',
      'videoUrl': 'https://youtube.com/shorts/dQw4w9WgXcQ',
      'thumbnailUrl': null,
      'durationSeconds': 45,
      'viewsCount': viewsCount,
      'likesCount': likesCount,
      'commentsCount': commentsCount,
      'liked': liked,
      'isFeatured': true,
      'publishedAt': '2026-12-20T12:00:00.000Z',
      'podcast': {
        'id': 'pod-1',
        'slug': 'le-debat-du-soir',
        'name': 'Le Débat du Soir',
        'cover': 'https://cdn.example.com/pod.jpg',
      },
      'episode': {
        'id': 'ep-1',
        'slug': 'episode-42',
        'title': 'Épisode 42',
        'durationSeconds': 2400,
        'audioUrl': 'https://cdn.example.com/ep42.mp3',
        'cover': 'https://cdn.example.com/ep42.jpg',
      },
    };

Map<String, dynamic> _uploadedClipJson({
  String id = 'clip-2',
  String title = 'Coulisses du studio',
}) =>
    {
      'id': id,
      'title': title,
      'description': null,
      'sourceType': 'UPLOADED_VIDEO',
      'youtubeVideoId': null,
      'videoUrl': 'https://cdn.example.com/clip-2.mp4',
      'thumbnailUrl': 'https://cdn.example.com/clip-2.jpg',
      'durationSeconds': 65,
      'viewsCount': 80,
      'likesCount': 5,
      'liked': false,
      'isFeatured': false,
      'publishedAt': '2026-12-21T08:30:00.000Z',
      'podcast': {
        'id': 'pod-2',
        'slug': 'studio-live',
        'name': 'Studio Live',
        'cover': null,
      },
      'episode': null,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('ClipModel', () {
    test('parse YOUTUBE_SHORT avec fallback miniature YouTube et durée formatée',
        () {
      final clip = ClipModel.fromJson(_youtubeClipJson());

      expect(clip.id, 'clip-1');
      expect(clip.title, 'Extrait & moment fort');
      expect(clip.isYoutubeShort, isTrue);
      expect(clip.isUploadedVideo, isFalse);
      expect(clip.resolvedYoutubeVideoId, 'dQw4w9WgXcQ');
      expect(
        clip.effectiveThumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      expect(clip.formattedDuration, '0:45');
      expect(clip.podcast?.slug, 'le-debat-du-soir');
      expect(clip.episode?.slug, 'episode-42');
      expect(clip.viewsCount, 150);
      expect(clip.likesCount, 12);
      expect(clip.commentsCount, 4);
      expect(clip.liked, isFalse);
    });

    test('parse UPLOADED_VIDEO avec vidéo directe et durée > 1 min', () {
      final clip = ClipModel.fromJson(_uploadedClipJson());

      expect(clip.id, 'clip-2');
      expect(clip.isUploadedVideo, isTrue);
      expect(clip.videoUrl, 'https://cdn.example.com/clip-2.mp4');
      expect(clip.effectiveThumbnailUrl, 'https://cdn.example.com/clip-2.jpg');
      expect(clip.formattedDuration, '1:05');
      expect(clip.episode, isNull);
      expect(clip.podcast?.name, 'Studio Live');
    });

    test('copyWith met à jour uniquement liked, likesCount, commentsCount et viewsCount', () {
      final original = ClipModel.fromJson(_youtubeClipJson());
      final updated = original.copyWith(
        liked: true,
        likesCount: 13,
        commentsCount: 7,
        viewsCount: 151,
      );

      expect(updated.id, original.id);
      expect(updated.liked, isTrue);
      expect(updated.likesCount, 13);
      expect(updated.commentsCount, 7);
      expect(updated.viewsCount, 151);
      expect(original.liked, isFalse);
      expect(original.commentsCount, 4);
    });

    test('cleanDisplayTitle retire #shorts et sérialise/désérialise via toJson',
        () {
      final clip = ClipModel.fromJson(
        _youtubeClipJson(
          title: 'Sankara et Compaoré : amis ou rivaux dès 1983 ? #shorts',
        ),
      );
      expect(
        clip.cleanDisplayTitle,
        'Sankara et Compaoré : amis ou rivaux dès 1983 ?',
      );

      final roundTrip = ClipModel.fromJson(clip.toJson());
      expect(roundTrip.id, clip.id);
      expect(roundTrip.title, clip.title);
      expect(roundTrip.podcast?.id, clip.podcast?.id);
      expect(roundTrip.episode?.slug, clip.episode?.slug);
    });
  });

  group('ClipsService', () {
    test('interleaveByPodcast alterne les émissions en round-robin', () {
      ClipModel makeClip(String id, String podId, String podName) =>
          ClipModel.fromJson({
            ..._uploadedClipJson(id: id, title: 'Clip $id'),
            'podcast': {
              'id': podId,
              'slug': podId,
              'name': podName,
              'cover': null,
            },
          });

      final input = [
        makeClip('a1', 'pod-a', 'Argenlivre'),
        makeClip('a2', 'pod-a', 'Argenlivre'),
        makeClip('a3', 'pod-a', 'Argenlivre'),
        makeClip('b1', 'pod-b', 'Studio Live'),
        makeClip('b2', 'pod-b', 'Studio Live'),
        makeClip('c1', 'pod-c', 'Débat'),
      ];

      final interleaved = ClipsService.interleaveByPodcast(input);
      expect(
        interleaved.map((c) => c.id).toList(),
        ['a1', 'b1', 'c1', 'a2', 'b2', 'a3'],
      );
    });

    test('saveCachedClipsPage et seedFromCache affichent les clips hors-ligne',
        () async {
      SharedPreferences.setMockInitialValues({});
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          throw const ApiException('Hors ligne', statusCode: 0);
        },
      );

      final page = ClipsPage(
        items: [
          ClipModel.fromJson(_youtubeClipJson(id: 'cached-1')),
          ClipModel.fromJson(_uploadedClipJson(id: 'cached-2')),
        ],
        nextCursor: 'cursor-cached',
        total: 2,
      );
      await service.saveCachedClipsPage(page);

      final restored = await service.getCachedClipsPage();
      expect(restored, isNotNull);
      expect(restored!.items.length, 2);

      final notifier = ClipsFeedNotifier(
        service: service,
        tokenReader: () => null,
      );
      final idx = await notifier.seedFromCache(initialClipId: 'cached-2');
      expect(idx, 1);
      expect(notifier.state.items.length, 2);

      // Un appel réseau qui échoue conserve les clips en cache
      await notifier.loadInitial();
      expect(notifier.state.items.length, 2);
      notifier.dispose();
    });
    test('fetchClips transmet les paramètres et parse la page', () async {
      String? capturedPath;
      String? capturedToken;

      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          capturedPath = path;
          capturedToken = token;
          return {
            'items': [_youtubeClipJson(), _uploadedClipJson()],
            'nextCursor': 'cursor-2',
            'total': 42,
          };
        },
      );

      final page = await service.fetchClips(
        limit: 12,
        cursor: 'cursor-1',
        podcastId: 'pod-1',
        excludeSeen: true,
        excludeIds: const ['clip-a', 'clip-b'],
        token: 'jwt-token',
      );

      expect(
        capturedPath,
        '/clips?limit=12&cursor=cursor-1&podcastId=pod-1&excludeSeen=true&excludeIds=clip-a%2Cclip-b',
      );
      expect(capturedToken, 'jwt-token');
      expect(page.items.length, 2);
      expect(page.nextCursor, 'cursor-2');
      expect(page.hasMore, isTrue);
      expect(page.total, 42);
      expect(page.totalAvailable, 42);
      expect(page.unseenTotal, 42);
    });

    test('parse totalAvailable et unseenTotal quand renvoyés par le serveur',
        () async {
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async => {
          'items': [_youtubeClipJson()],
          'nextCursor': 'cursor-next',
          'total': 134,
          'totalAvailable': 150,
          'unseenTotal': 134,
        },
      );

      final page = await service.fetchClips();
      expect(page.total, 134);
      expect(page.totalAvailable, 150);
      expect(page.unseenTotal, 134);
    });

    test('mémorise les clips vus dans SharedPreferences (plafond 500) et vide via clearSeenClips',
        () async {
      SharedPreferences.setMockInitialValues({});
      String? deletedPath;
      String? deletedToken;

      final service = ClipsService(
        deleteFn: (path, {body, token}) async {
          deletedPath = path;
          deletedToken = token;
          return {'cleared': 12};
        },
      );

      for (var i = 0; i < 505; i++) {
        await service.markLocalSeen('clip-$i');
      }
      final stored = await service.getLocalSeenIds();
      expect(stored.length, 500);
      expect(stored.first, 'clip-5');
      expect(stored.last, 'clip-504');

      final cleared = await service.clearSeenClips(token: 'jwt-token');
      expect(deletedPath, '/clips/seen');
      expect(deletedToken, 'jwt-token');
      expect(cleared, 12);
      expect(await service.getLocalSeenIds(), isEmpty);
    });

    test('fetchClips est résilient sur 404 et retourne une page vide', () async {
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          throw const ApiException('Not found', statusCode: 404);
        },
      );

      final page = await service.fetchClips();

      expect(page.items, isEmpty);
      expect(page.nextCursor, isNull);
      expect(page.hasMore, isFalse);
    });

    test('fetchClipById retourne le clip ou null sur 404', () async {
      final serviceOk = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          expect(path, '/clips/clip-1');
          return {'clip': _youtubeClipJson()};
        },
      );
      final clip = await serviceOk.fetchClipById('clip-1');
      expect(clip?.id, 'clip-1');

      final service404 = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          throw const ApiException('Not found', statusCode: 404);
        },
      );
      expect(await service404.fetchClipById('unknown'), isNull);
    });

    test('recordView et toggleLike appellent les endpoints dédiés', () async {
      final calls = <String>[];
      final service = ClipsService(
        postFn: (path, body, {token}) async {
          calls.add(path);
          if (path.endsWith('/view')) {
            return {'viewsCount': 151};
          }
          if (path.endsWith('/like')) {
            expect(token, 'jwt-token');
            return {'liked': true, 'likesCount': 13};
          }
          return {};
        },
      );

      final views = await service.recordView('clip-1');
      final likeResult = await service.toggleLike('clip-1', token: 'jwt-token');

      expect(calls, ['/clips/clip-1/view', '/clips/clip-1/like']);
      expect(views, 151);
      expect(likeResult.liked, isTrue);
      expect(likeResult.likesCount, 13);
    });
  });

  group('ClipsFeedNotifier', () {
    test('markViewed envoie POST /view une seule fois par clip et sauvegarde localement', () async {
      SharedPreferences.setMockInitialValues({});
      var viewCalls = 0;
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async => {
          'items': [_youtubeClipJson()],
          'nextCursor': null,
          'total': 134,
          'totalAvailable': 150,
          'unseenTotal': 134,
        },
        postFn: (path, body, {token}) async {
          if (path.endsWith('/view')) {
            viewCalls++;
            return {'viewsCount': 151, 'seen': true};
          }
          return {};
        },
      );

      final notifier = ClipsFeedNotifier(
        service: service,
        tokenReader: () => 'jwt-token',
      );
      await notifier.loadInitial();
      expect(notifier.state.displayTotal, 134);

      await notifier.markViewed('clip-1');
      await notifier.markViewed('clip-1');

      expect(viewCalls, 1);
      expect(notifier.state.items.length, 1);
      expect(notifier.state.items.first.viewsCount, 151);
      expect(await service.getLocalSeenIds(), contains('clip-1'));
      notifier.dispose();
    });

    test('allSeen est vrai quand items est vide et totalAvailable > 0, puis resetSeenAndReload recharge',
        () async {
      SharedPreferences.setMockInitialValues({
        ClipsService.seenStorageKey: ['clip-1'],
      });
      var resetDone = false;
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          if (!resetDone) {
            return {
              'items': <dynamic>[],
              'nextCursor': null,
              'total': 0,
              'totalAvailable': 134,
              'unseenTotal': 0,
            };
          }
          return {
            'items': [_youtubeClipJson()],
            'nextCursor': null,
            'total': 134,
            'totalAvailable': 134,
            'unseenTotal': 134,
          };
        },
        deleteFn: (path, {body, token}) async {
          resetDone = true;
          return {'cleared': 134};
        },
      );

      final notifier = ClipsFeedNotifier(
        service: service,
        tokenReader: () => 'jwt-token',
      );
      await notifier.loadInitial();
      expect(notifier.state.allSeen, isTrue);

      await notifier.resetSeenAndReload();
      expect(notifier.state.allSeen, isFalse);
      expect(notifier.state.items.length, 1);
      expect(notifier.state.displayTotal, 134);
      expect(await service.getLocalSeenIds(), isEmpty);
      notifier.dispose();
    });

    test('toggleLike fait un rollback en cas d’échec réseau', () async {
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async => {
          'items': [_youtubeClipJson(liked: false, likesCount: 12)],
          'nextCursor': null,
          'total': 1,
        },
        postFn: (path, body, {token}) async {
          throw const ApiException('Erreur serveur', statusCode: 500);
        },
      );

      final notifier = ClipsFeedNotifier(
        service: service,
        tokenReader: () => 'jwt-token',
      );
      await notifier.loadInitial();

      await expectLater(
        () => notifier.toggleLike('clip-1'),
        throwsA(isA<ApiException>()),
      );
      expect(notifier.state.items.first.liked, isFalse);
      expect(notifier.state.items.first.likesCount, 12);
      notifier.dispose();
    });

    test('loadInitial préfixe initialClipId si absent de la première page',
        () async {
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          if (path == '/clips/clip-special') {
            return {'clip': _uploadedClipJson(id: 'clip-special')};
          }
          return {
            'items': [_youtubeClipJson(id: 'clip-1')],
            'nextCursor': null,
            'total': 1,
          };
        },
      );

      final notifier = ClipsFeedNotifier(
        service: service,
        tokenReader: () => null,
      );
      final startIdx =
          await notifier.loadInitial(initialClipId: 'clip-special');

      expect(startIdx, 0);
      expect(notifier.state.items.first.id, 'clip-special');
      expect(notifier.state.items.length, 2);
      notifier.dispose();
    });
  });

  group('Deep links Clips', () {
    test('clipShareUrl et resolveInternalRoute conservent ?start=<id>', () {
      final shareUrl = BkoDeepLinks.clipShareUrl('clip-42');
      expect(shareUrl, 'https://bamakopodcast.studio/clips?start=clip-42');
      expect(
        BkoDeepLinks.resolveInternalRoute(Uri.parse(shareUrl)),
        '/clips?start=clip-42',
      );
    });
  });

  group('ClipsHomeSection widget', () {
    testWidgets('se masque proprement quand aucun clip n’est disponible',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            homeClipsPageProvider.overrideWith((ref) async => ClipsPage.empty),
          ],
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const Scaffold(body: ClipsHomeSection()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_clips_section')), findsNothing);
      expect(find.text('Clips'), findsNothing);
    });

    testWidgets(
        'affiche la rangée Clips 9:16 sans badge compteur, avec titre, émission et durée',
        (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => const Scaffold(body: ClipsHomeSection()),
          ),
          GoRoute(
            path: '/clips',
            builder: (_, state) => Scaffold(
              body: Text('Clips:${state.uri.queryParameters['start'] ?? ''}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      final clip = ClipModel.fromJson(_youtubeClipJson());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            homeClipsPageProvider.overrideWith(
              (ref) async => ClipsPage(
                items: [clip],
                total: 134,
                totalAvailable: 134,
                unseenTotal: 134,
              ),
            ),
          ],
          child: MaterialApp.router(
            theme: BkoTheme.darkTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_clips_section')), findsOneWidget);
      expect(find.text('Clips'), findsOneWidget);
      expect(find.byKey(const Key('home_clips_count_badge')), findsNothing);
      expect(find.text('134 clips'), findsNothing);
      expect(find.text('Voir tout'), findsOneWidget);
      expect(find.text('Extrait & moment fort'), findsOneWidget);
      expect(find.text('Le Débat du Soir'), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);

      await tester.tap(find.text('Voir tout'));
      await tester.pumpAndSettle();
      expect(find.text('Clips:'), findsOneWidget);
    });

    testWidgets(
        'n’affiche pas de badge compteur même quand unseenTotal < totalAvailable',
        (tester) async {
      final clip = ClipModel.fromJson(_youtubeClipJson());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            homeClipsPageProvider.overrideWith(
              (ref) async => ClipsPage(
                items: [clip],
                total: 12,
                totalAvailable: 134,
                unseenTotal: 12,
              ),
            ),
          ],
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const Scaffold(body: ClipsHomeSection()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_clips_count_badge')), findsNothing);
      expect(find.text('12 nouveaux'), findsNothing);
      expect(find.text('134 clips'), findsNothing);
    });
  });

  group('ClipsFeedScreen & route /clips', () {
    test('la route /clips et /clips?start=... matche dans appRouter', () {
      final matchBase = appRouter.configuration.findMatch(Uri.parse('/clips'));
      expect(matchBase.isError, isFalse);
      expect(matchBase.matches, isNotEmpty);

      final matchStart =
          appRouter.configuration.findMatch(Uri.parse('/clips?start=clip-1'));
      expect(matchStart.isError, isFalse);
      expect(matchStart.matches, isNotEmpty);
    });

    testWidgets(
        'met automatiquement en pause la lecture audio podcast à l’ouverture',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});

      final audio = FakeBkoAudioHandler();
      addTearDown(audio.dispose);

      final emptyService = ClipsService(
        getFn: (path, {token, bypassCache = false}) async => {
          'items': <dynamic>[],
          'nextCursor': null,
          'total': 0,
        },
      );

      final container = ProviderContainer(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState()),
          ),
          clipsServiceProvider.overrideWithValue(emptyService),
        ],
      );
      addTearDown(container.dispose);

      // Simule un épisode audio actif en cours de lecture
      container.read(activeEpisodeProvider.notifier).state =
          const ActiveEpisodeState(
        hasActiveEpisode: true,
        isPlaying: true,
        playbackStatus: PlaybackStatus.playing,
        episodeId: 'ep-1',
        title: 'Épisode en cours',
        mode: 'AUDIO',
      );
      expect(container.read(activeEpisodeProvider).isPlaying, isTrue);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const ClipsFeedScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(activeEpisodeProvider).isPlaying, isFalse);
      expect(
        find.text('Aucun clip disponible pour le moment'),
        findsOneWidget,
      );
    });

    testWidgets(
        'affiche l’écran "Tu as tout vu !" avec "Revoir les clips" qui vide et recharge',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({
        ClipsService.onboardingSeenStorageKey: true,
      });

      final audio = FakeBkoAudioHandler();
      addTearDown(audio.dispose);

      var cleared = false;
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          if (!cleared) {
            return {
              'items': <dynamic>[],
              'nextCursor': null,
              'total': 0,
              'totalAvailable': 134,
              'unseenTotal': 0,
            };
          }
          return {
            'items': [_uploadedClipJson()],
            'nextCursor': null,
            'total': 134,
            'totalAvailable': 134,
            'unseenTotal': 134,
          };
        },
        deleteFn: (path, {body, token}) async {
          cleared = true;
          return {'cleared': 134};
        },
      );

      final container = ProviderContainer(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(
              const AuthState(token: 'jwt-token', isAuthenticated: true),
            ),
          ),
          clipsServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const ClipsFeedScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('clips_all_seen_view')), findsOneWidget);
      expect(find.text('Tu as tout vu !'), findsOneWidget);
      expect(
        find.text('Tu as déjà parcouru tous les clips disponibles.'),
        findsOneWidget,
      );
      expect(find.textContaining('134'), findsNothing);
      expect(find.text('Revoir les clips'), findsOneWidget);

      await tester.tap(find.byKey(const Key('clips_replay_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(cleared, isTrue);
      expect(find.byKey(const Key('clips_vertical_pager')), findsOneWidget);
      expect(find.byKey(const Key('clips_counter_badge')), findsNothing);
      expect(find.text('1 / 134'), findsNothing);
      expect(find.byKey(const Key('clips_mute_button')), findsOneWidget);
      expect(find.text('Son'), findsOneWidget);

      await tester.tap(find.byKey(const Key('clips_mute_button')));
      await tester.pump();
      expect(find.text('Muet'), findsOneWidget);

      // Démonte avant les 3s pour vérifier qu'aucun timer ne reste pendant
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'en mode onglet inactif (Accueil), ne charge ni le flux ni la WebView YouTube',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});

      final audio = FakeBkoAudioHandler();
      addTearDown(audio.dispose);

      var fetchCount = 0;
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          fetchCount++;
          return {
            'items': [_youtubeClipJson()],
            'nextCursor': null,
            'total': 1,
          };
        },
      );

      final container = ProviderContainer(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState()),
          ),
          clipsServiceProvider.overrideWithValue(service),
          activeShellTabIndexProvider.overrideWith((ref) => 0),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const ClipsFeedScreen(isShellTab: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(fetchCount, 0);
      expect(
        find.byKey(const ValueKey('shared_clips_youtube_player')),
        findsNothing,
      );
    });

    test('seedFromHomePage pré-remplit le flux sans appel réseau', () {
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async => {
          'items': <dynamic>[],
        },
      );
      final notifier = ClipsFeedNotifier(
        service: service,
        tokenReader: () => null,
      );
      final homePage = ClipsPage(
        items: [
          ClipModel.fromJson(_youtubeClipJson(id: 'clip-a')),
          ClipModel.fromJson(_uploadedClipJson(id: 'clip-b')),
        ],
        nextCursor: 'cursor-1',
        total: 10,
        totalAvailable: 10,
        unseenTotal: 10,
      );

      final idx = notifier.seedFromHomePage(homePage, initialClipId: 'clip-b');
      expect(idx, 1);
      expect(notifier.state.items.length, 2);
      expect(notifier.state.items.first.id, 'clip-a');
      expect(notifier.state.hasMore, isTrue);
      notifier.dispose();
    });

    test('likeOnly aime un clip non aimé et ne retire jamais un J’aime déjà actif',
        () async {
      var likeCalls = 0;
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async => {
          'items': [_youtubeClipJson(liked: false, likesCount: 12)],
          'nextCursor': null,
          'total': 1,
        },
        postFn: (path, body, {token}) async {
          if (path.endsWith('/like')) {
            likeCalls++;
            return {'liked': true, 'likesCount': 13};
          }
          return {};
        },
      );

      final notifier = ClipsFeedNotifier(
        service: service,
        tokenReader: () => 'jwt-token',
      );
      await notifier.loadInitial();

      // Premier double-tap : aime le clip
      await notifier.likeOnly('clip-1');
      expect(likeCalls, 1);
      expect(notifier.state.items.first.liked, isTrue);
      expect(notifier.state.items.first.likesCount, 13);

      // Second double-tap : ne retire JAMAIS le like
      await notifier.likeOnly('clip-1');
      expect(likeCalls, 1);
      expect(notifier.state.items.first.liked, isTrue);
      expect(notifier.state.items.first.likesCount, 13);

      // Mise à jour immédiate de commentsCount
      notifier.setCommentsCount('clip-1', 9);
      expect(notifier.state.items.first.commentsCount, 9);

      notifier.dispose();
    });

    testWidgets(
        'tuto animé 1ère visite : s’affiche une seule fois et disparaît au tap sur Compris',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});

      final audio = FakeBkoAudioHandler();
      addTearDown(audio.dispose);

      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          if (path == '/me/following') return <dynamic>[];
          return {
            'items': [_uploadedClipJson()],
            'nextCursor': null,
            'total': 1,
          };
        },
      );

      final container = ProviderContainer(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState()),
          ),
          clipsServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const ClipsFeedScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('clips_onboarding_overlay')), findsOneWidget);
      expect(
        find.text('Glisse vers le haut pour le clip suivant'),
        findsOneWidget,
      );
      expect(find.text('Double-tape pour aimer'), findsOneWidget);

      await tester.tap(find.byKey(const Key('clips_onboarding_dismiss_button')));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('clips_onboarding_overlay')), findsNothing);
      expect(await service.hasSeenClipsOnboarding(), isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'gestes TikTok : double-tap aime sans retirer, tap simple pause/lecture, bouton + Suivre',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({
        ClipsService.onboardingSeenStorageKey: true,
      });

      final audio = FakeBkoAudioHandler();
      addTearDown(audio.dispose);

      var likeCalls = 0;
      var followCalls = 0;
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          if (path == '/me/following') return <dynamic>[];
          return {
            'items': [_uploadedClipJson(id: 'clip-2')],
            'nextCursor': null,
            'total': 1,
          };
        },
        postFn: (path, body, {token}) async {
          if (path == '/clips/clip-2/like') {
            likeCalls++;
            return {'liked': true, 'likesCount': 6};
          }
          if (path == '/podcasts/pod-2/follow') {
            followCalls++;
            return {'following': true};
          }
          return {};
        },
      );

      final container = ProviderContainer(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(
              const AuthState(token: 'jwt-token', isAuthenticated: true),
            ),
          ),
          clipsServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const ClipsFeedScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Aucune icône Play au chargement
      expect(find.byKey(const Key('clips_center_play_icon')), findsNothing);
      // Overlay minimaliste : bouton pill compact présent
      expect(find.byKey(const Key('clips_primary_cta')), findsOneWidget);

      // Tap simple -> Pause avec icône Play centrale
      final surface = find.byKey(const Key('clip_gesture_surface_clip-2'));
      await tester.tap(surface);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('clips_center_play_icon')), findsOneWidget);

      // Tap simple -> Lecture (icône Play disparaît)
      await tester.tap(surface);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('clips_center_play_icon')), findsNothing);

      // Double-tap -> aime le clip
      await tester.tap(surface);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(surface);
      await tester.pump(const Duration(milliseconds: 150));
      expect(likeCalls, 1);
      expect(container.read(clipsFeedProvider).items.first.liked, isTrue);

      // Second double-tap -> ne retire PAS le like
      await tester.tap(surface);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(surface);
      await tester.pump(const Duration(milliseconds: 800));
      expect(likeCalls, 1);
      expect(container.read(clipsFeedProvider).items.first.liked, isTrue);

      // Bouton + Suivre sur avatar émission
      await tester.tap(find.byKey(const Key('clips_follow_badge_pod-2')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(followCalls, 1);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Commentaires Clips (modèle, service & ClipCommentsSheet)', () {
    Map<String, dynamic> commentJson({
      String id = 'com-1',
      String? parentId,
      String content = 'Super extrait !',
      int likesCount = 3,
      bool liked = false,
      bool canDelete = true,
      List<Map<String, dynamic>> replies = const [],
    }) =>
        {
          'id': id,
          'clipId': 'clip-1',
          'parentId': parentId,
          'content': content,
          'likesCount': likesCount,
          'liked': liked,
          'repliesCount': replies.length,
          'replies': replies,
          'canDelete': canDelete,
          'createdAt': DateTime.now()
              .subtract(const Duration(minutes: 5))
              .toIso8601String(),
          'author': {
            'id': 'u-1',
            'name': 'Moussa',
            'avatar': null,
          },
        };

    test('ClipCommentModel parse auteur, réponses et copyWith', () {
      final raw = commentJson(
        replies: [
          commentJson(
            id: 'rep-1',
            parentId: 'com-1',
            content: 'Tout à fait !',
          ),
        ],
      );
      final model = ClipCommentModel.fromJson(raw);

      expect(model.id, 'com-1');
      expect(model.author.name, 'Moussa');
      expect(model.repliesCount, 1);
      expect(model.replies.length, 1);
      expect(model.replies.first.parentId, 'com-1');
      expect(model.canDelete, isTrue);

      final liked = model.copyWith(liked: true, likesCount: 4);
      expect(liked.liked, isTrue);
      expect(liked.likesCount, 4);
    });

    test('ClipsService appelle fetchComments, addComment, toggleCommentLike et deleteComment',
        () async {
      final calls = <String>[];
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          calls.add('GET $path');
          return {
            'items': [commentJson()],
            'nextCursor': 'next-1',
            'total': 1,
          };
        },
        postFn: (path, body, {token}) async {
          calls.add('POST $path');
          if (path.endsWith('/comments')) {
            expect(body['content'], 'Bravo !');
            expect(body['parentId'], 'com-1');
            return {
              'comment': commentJson(
                id: 'rep-2',
                parentId: 'com-1',
                content: 'Bravo !',
              ),
              'commentsCount': 2,
            };
          }
          return {'liked': true, 'likesCount': 4};
        },
        deleteFn: (path, {body, token}) async {
          calls.add('DELETE $path');
          return {'deleted': true, 'commentsCount': 1};
        },
      );

      final page = await service.fetchComments('clip-1', limit: 20);
      expect(page.items.length, 1);
      expect(page.nextCursor, 'next-1');
      expect(page.total, 1);

      final added = await service.addComment(
        'clip-1',
        content: 'Bravo !',
        parentId: 'com-1',
        token: 'jwt',
      );
      expect(added.comment.id, 'rep-2');
      expect(added.commentsCount, 2);

      final likeRes = await service.toggleCommentLike(
        'clip-1',
        'com-1',
        token: 'jwt',
      );
      expect(likeRes.liked, isTrue);
      expect(likeRes.likesCount, 4);

      final delRes = await service.deleteComment(
        'clip-1',
        'rep-2',
        token: 'jwt',
      );
      expect(delRes.deleted, isTrue);
      expect(delRes.commentsCount, 1);

      expect(calls, [
        'GET /clips/clip-1/comments?limit=20',
        'POST /clips/clip-1/comments',
        'POST /clips/clip-1/comments/com-1/like',
        'DELETE /clips/clip-1/comments/rep-2',
      ]);
    });

    testWidgets(
        'ClipCommentsSheet affiche les commentaires, réponses, émoji rapide, ajout et suppression',
        (tester) async {
      final clip = ClipModel.fromJson(_youtubeClipJson(commentsCount: 2));
      int? reportedCount;

      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async {
          return {
            'items': [
              commentJson(
                id: 'com-1',
                content: 'Incroyable discussion',
                replies: [
                  commentJson(
                    id: 'rep-1',
                    parentId: 'com-1',
                    content: 'Je confirme !',
                  ),
                ],
              ),
            ],
            'nextCursor': null,
            'total': 2,
          };
        },
        postFn: (path, body, {token}) async {
          if (path.endsWith('/comments')) {
            return {
              'comment': commentJson(
                id: 'com-new',
                content: body['content'] as String,
              ),
              'commentsCount': 3,
            };
          }
          return {'liked': true, 'likesCount': 4};
        },
        deleteFn: (path, {body, token}) async {
          return {'deleted': true, 'commentsCount': 2};
        },
      );

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(
              const AuthState(token: 'jwt-token', isAuthenticated: true),
            ),
          ),
          clipsServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: Scaffold(
              body: ClipCommentsSheet(
                clip: clip,
                onCommentsCountChanged: (c) => reportedCount = c,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 commentaires'), findsOneWidget);
      expect(find.text('Incroyable discussion'), findsOneWidget);
      expect(find.text('Voir 1 réponse'), findsOneWidget);

      // Déplier les réponses
      await tester.tap(find.byKey(const Key('clip_expand_replies_com-1')));
      await tester.pumpAndSettle();
      expect(find.text('Je confirme !'), findsOneWidget);

      // Like sur commentaire
      await tester.tap(find.byKey(const Key('clip_comment_like_com-1')));
      await tester.pumpAndSettle();
      expect(find.text('4'), findsOneWidget);

      // Insertion émoji rapide + envoi
      await tester.tap(find.byKey(const Key('clip_quick_emoji_🔥')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('clip_comment_send_button')));
      await tester.pumpAndSettle();

      expect(find.text('3 commentaires'), findsOneWidget);
      expect(reportedCount, 3);

      // Suppression du commentaire créé
      await tester.tap(find.byKey(const Key('clip_comment_delete_com-new')));
      await tester.pumpAndSettle();
      expect(find.text('2 commentaires'), findsOneWidget);
      expect(reportedCount, 2);
    });
  });
}
