import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/routing/app_router.dart';
import 'package:bko_app/core/routing/deep_link_config.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/clips/models/clip_model.dart';
import 'package:bko_app/features/clips/providers/clips_providers.dart';
import 'package:bko_app/features/clips/screens/clips_feed_screen.dart';
import 'package:bko_app/features/clips/services/clips_service.dart';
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

    test('copyWith met à jour uniquement liked, likesCount et viewsCount', () {
      final original = ClipModel.fromJson(_youtubeClipJson());
      final updated = original.copyWith(
        liked: true,
        likesCount: 13,
        viewsCount: 151,
      );

      expect(updated.id, original.id);
      expect(updated.liked, isTrue);
      expect(updated.likesCount, 13);
      expect(updated.viewsCount, 151);
      expect(original.liked, isFalse);
    });
  });

  group('ClipsService', () {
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
        token: 'jwt-token',
      );

      expect(
        capturedPath,
        '/clips?limit=12&cursor=cursor-1&podcastId=pod-1',
      );
      expect(capturedToken, 'jwt-token');
      expect(page.items.length, 2);
      expect(page.nextCursor, 'cursor-2');
      expect(page.hasMore, isTrue);
      expect(page.total, 42);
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
    test('markViewed envoie POST /view une seule fois par clip', () async {
      var viewCalls = 0;
      final service = ClipsService(
        getFn: (path, {token, bypassCache = false}) async => {
          'items': [_youtubeClipJson()],
          'nextCursor': null,
          'total': 1,
        },
        postFn: (path, body, {token}) async {
          if (path.endsWith('/view')) {
            viewCalls++;
            return {'viewsCount': 151};
          }
          return {};
        },
      );

      final notifier = ClipsFeedNotifier(
        service: service,
        tokenReader: () => 'jwt-token',
      );
      await notifier.loadInitial();
      await notifier.markViewed('clip-1');
      await notifier.markViewed('clip-1');

      expect(viewCalls, 1);
      expect(notifier.state.items.first.viewsCount, 151);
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
            homeClipsProvider.overrideWith((ref) async => const <ClipModel>[]),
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

    testWidgets('affiche la rangée Clips 9:16 avec titre, émission et durée',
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
            homeClipsProvider.overrideWith((ref) async => [clip]),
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
      expect(find.text('Voir tout'), findsOneWidget);
      expect(find.text('Extrait & moment fort'), findsOneWidget);
      expect(find.text('Le Débat du Soir'), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);

      await tester.tap(find.text('Voir tout'));
      await tester.pumpAndSettle();
      expect(find.text('Clips:'), findsOneWidget);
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
  });
}
