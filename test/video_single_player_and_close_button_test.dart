import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/episode_details_screen.dart';
import 'package:bko_app/features/player/video_player_host.dart';
import 'package:bko_app/features/player/youtube_player_widget.dart';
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

  testWidgets(
    'Un seul lecteur vidéo sur la fiche épisode, mini-lecteur PiP en quittant et bouton X en haut à droite',
    (tester) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
        if (options.path.contains('/episodes/ep-video-1')) {
          handler.resolve(Response(requestOptions: options, data: {
            'success': true,
            'data': {
              'id': 'ep-vid-1',
              'slug': 'ep-video-1',
              'title': 'Débat Vidéo du Soir',
              'description': 'Épisode avec piste vidéo.',
              'durationSeconds': 1800,
              'primaryVideoSource': {
                'type': 'VIDEO',
                'embedUrl': 'https://storage.example.test/video.mp4',
              },
              'mediaSources': [
                {
                  'type': 'VIDEO',
                  'embedUrl': 'https://storage.example.test/video.mp4',
                },
              ],
              'podcast': {
                'id': 'pod-vid-1',
                'slug': 'show-video',
                'name': 'Show Vidéo',
              },
            },
          }));
        } else if (options.path.contains('/chapters')) {
          handler.resolve(Response(requestOptions: options, data: {
            'success': true,
            'data': [],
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
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => const Scaffold(
              body: Center(child: Text('Accueil Test')),
            ),
          ),
          GoRoute(
            path: '/podcasts/:slug/episodes/:episodeSlug',
            builder: (context, state) => EpisodeDetailsScreen(
              podcastSlug: state.pathParameters['slug'] ?? '',
              episodeSlug: state.pathParameters['episodeSlug'] ?? '',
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
            builder: (context, child) =>
                VideoPlayerHost(child: child ?? const SizedBox.shrink()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Ouvrir la fiche épisode
      router.push('/podcasts/show-video/episodes/ep-video-1');
      await tester.pumpAndSettle();
      expect(find.text('Débat Vidéo du Soir'), findsOneWidget);
      expect(find.text('REGARDER EN VIDÉO'), findsOneWidget);

      // 2. Lancer la lecture vidéo depuis la fiche épisode
      await tester.tap(find.text('REGARDER EN VIDÉO'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Un SEUL lecteur vidéo monté (celui de la fiche), aucun mini-lecteur flottant
      expect(
        find.byType(BkoYoutubePlayerWidget),
        findsOneWidget,
        reason: 'Aucun second lecteur vidéo ne doit être instancié',
      );
      expect(
        find.byKey(const Key('video_player_host_surface')),
        findsNothing,
        reason: 'Le mini-lecteur flottant doit être masqué sur la fiche épisode',
      );
      expect(
        container.read(inlineVideoEpisodeIdProvider),
        equals('ep-vid-1'),
      );

      // 3. Quitter la fiche épisode -> le mini-lecteur flottant PiP apparaît
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();

      expect(find.byType(EpisodeDetailsScreen), findsNothing);
      expect(
        find.byKey(const Key('video_player_host_surface')),
        findsOneWidget,
        reason: 'Le mini-lecteur flottant doit apparaître en quittant la fiche',
      );
      expect(
        find.byType(BkoYoutubePlayerWidget),
        findsOneWidget,
        reason: 'Toujours un seul lecteur vidéo actif en PiP',
      );

      // 4. Vérifier que le bouton X est en haut à droite du mini-lecteur
      final miniRect =
          tester.getRect(find.byKey(const Key('video_player_host_surface')));
      final closeFinder = find.byKey(const Key('floating_video_close_button'));
      expect(closeFinder, findsOneWidget);
      final closeRect = tester.getRect(closeFinder);

      expect(
        closeRect.center.dy,
        lessThan(miniRect.center.dy),
        reason: 'Le bouton X doit être en haut du mini-lecteur',
      );
      expect(
        closeRect.center.dx,
        greaterThan(miniRect.center.dx),
        reason: 'Le bouton X doit être à droite du mini-lecteur',
      );

      // Contrôles essentiels en bas : Play/Pause et Agrandir présents, un seul bouton Fermer
      expect(find.byTooltip('Fermer'), findsOneWidget);
      expect(find.byTooltip('Agrandir'), findsOneWidget);

      // 5. Cliquer sur X ferme proprement le mini-lecteur vidéo
      await tester.tap(closeFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('video_player_host_surface')), findsNothing);
      expect(find.byType(BkoYoutubePlayerWidget), findsNothing);
      expect(container.read(activeEpisodeProvider).hasActiveEpisode, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
