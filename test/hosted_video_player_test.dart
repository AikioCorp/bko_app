import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:dio/dio.dart';
import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/player/video_platform_bridge.dart';
import 'package:bko_app/features/player/video_player_host.dart';
import 'package:bko_app/features/player/youtube_player_widget.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

class _VideoPlatform extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>.broadcast();
  int created = 0;
  int disposed = 0;
  bool playing = false;

  @override
  Future<void> init() async {}
  @override
  Future<int> createWithOptions(VideoCreationOptions options) async =>
      ++created;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    scheduleMicrotask(() => events.add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(minutes: 5),
        size: const Size(1280, 720))));
    return events.stream;
  }

  @override
  Future<void> dispose(int playerId) async {
    disposed++;
  }

  @override
  Future<void> play(int playerId) async {
    playing = true;
  }

  @override
  Future<void> pause(int playerId) async {
    playing = false;
  }

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox(key: ValueKey('native-video'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _VideoPlatform platform;
  late VideoPlayerPlatform original;
  final apiStub = InterceptorsWrapper(onRequest: (request, handler) {
    handler.resolve(
        Response<dynamic>(requestOptions: request, data: <String, dynamic>{}));
  });
  setUpAll(() async {
    BkoApi.dio.interceptors.add(apiStub);
    GoogleFonts.config.allowRuntimeFetching = false;
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json'))
            as List<dynamic>;
    for (final family in manifest) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts']) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });
  tearDownAll(() => BkoApi.dio.interceptors.remove(apiStub));
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = VideoPlayerPlatform.instance;
    platform = _VideoPlatform();
    VideoPlayerPlatform.instance = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            VideoPlatformBridge.channel, (_) async => null);
  });
  tearDown(() async {
    VideoPlayerPlatform.instance = original;
    await platform.events.close();
  });

  testWidgets('hosted playback survives background and disposes on removal',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 320,
                height: 180,
                child: BkoYoutubePlayerWidget(
                    coverUrl: '',
                    videoUrl: 'https://cdn.example.com/episode.m3u8',
                    isPlaying: true)))));
    await tester.pump();
    await tester.pump();
    expect(platform.created, 1);
    expect(platform.playing, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(platform.playing, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
    expect(platform.disposed, 1);
  });

  testWidgets('invalid YouTube URL never creates a native player',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: BkoYoutubePlayerWidget(
                coverUrl: '',
                videoUrl: 'https://youtube.com/watch',
                isPlaying: true))));
    await tester.pump();
    expect(platform.created, 0);
    expect(find.text('Lecture vidéo indisponible'), findsOneWidget);
  });

  for (final variant in [
    ('light', BkoTheme.lightTheme),
    ('dark', BkoTheme.darkTheme),
    ('amoled', BkoTheme.amoledTheme)
  ]) {
    testWidgets(
        '${variant.$1}: same player survives minimize, navigation, PiP and restores; controls close it',
        (tester) async {
      final audio = FakeBkoAudioHandler();
      final container = ProviderContainer(
          overrides: [audioHandlerProvider.overrideWithValue(audio)]);
      addTearDown(() {
        container.dispose();
        audio.dispose();
      });
      await container.read(activeEpisodeProvider.notifier).playEpisode(
          title: 'Test',
          showName: 'Studio',
          duration: '05:00',
          coverUrl: '',
          videoUrl: 'https://cdn.example.com/video.mp4',
          hasVideo: true,
          initialMode: 'VIDEO',
          episodeId: 'test-video');
      container.read(isFullPlayerOpenProvider.notifier).state = true;
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
              theme: variant.$2,
              builder: (_, child) => VideoPlayerHost(child: child!),
              home: Scaffold(
                  body: Column(children: [
                const VideoPlayerSlot(),
                Builder(
                    builder: (context) => TextButton(
                        onPressed: () {
                          Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) =>
                                  const Scaffold(body: Text('Autre page'))));
                        },
                        child: const Text('Naviguer'))),
              ])))));
      await tester.pump();
      await tester.pump();
      final state = tester.state(find.byType(BkoYoutubePlayerWidget));
      expect(platform.playing, isTrue);
      container.read(isFullPlayerOpenProvider.notifier).state = false;
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(BkoYoutubePlayerWidget)), same(state));
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('video-player-repaint')));
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file =
            File('docs/video-player-previews/${variant.$1}-floating.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await tester.tap(find.text('Naviguer'));
      await tester.pumpAndSettle();
      expect(find.text('Autre page'), findsOneWidget);
      expect(tester.state(find.byType(BkoYoutubePlayerWidget)), same(state));
      container.read(nativeVideoPipProvider.notifier).state = true;
      await tester.pump();
      expect(tester.state(find.byType(BkoYoutubePlayerWidget)), same(state));
      container.read(nativeVideoPipProvider.notifier).state = false;
      await tester.pumpAndSettle();
      expect(container.read(isFullPlayerOpenProvider), isFalse);
      expect(container.read(activeEpisodeProvider).isPlaying, isTrue);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      expect(platform.playing, isFalse);
      await tester.tap(find.byTooltip('Lire'));
      await tester.pump();
      expect(platform.playing, isTrue);
      await tester.tap(find.byTooltip('Fermer'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(BkoYoutubePlayerWidget), findsNothing);
      expect(platform.created, 1);
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump();
      expect(platform.disposed, 1);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
