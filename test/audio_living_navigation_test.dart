import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/shell/app_shell.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

class FixturePlayback extends ActiveEpisodeNotifier {
  FixturePlayback(super.handler, bool active) {
    state = ActiveEpisodeState(
      hasActiveEpisode: active,
      title: 'Les conversations du quotidien',
      isPlaying: active,
      playbackStatus: active ? PlaybackStatus.playing : PlaybackStatus.idle,
    );
  }
  void clearEpisode() {
    state = const ActiveEpisodeState();
  }

  void setPosition(Duration position) {
    state = state.copyWith(currentPosition: position);
  }

  void setPlaying(bool playing) {
    state = state.copyWith(isPlaying: playing);
  }
}

final _selected = StateProvider<int>((ref) => 0);

class NavigationFixture extends ConsumerWidget {
  final ScrollController controller;
  const NavigationFixture(this.controller, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        extendBody: true,
        body: NotificationListener<ScrollNotification>(
          onNotification: (notification) =>
              handleShellScrollNotification(notification, ref),
          child: ListView.builder(
            controller: controller,
            itemCount: 60,
            itemExtent: 80,
            itemBuilder: (_, index) => ListTile(
              title: Text('Conversation ${index + 1}'),
              subtitle: const Text('Un moment à écouter'),
            ),
          ),
        ),
        bottomNavigationBar: AudioLivingBottomBar(
          selectedIndex: ref.watch(_selected),
          onSelect: (index) => ref.read(_selected.notifier).state = index,
        ),
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(() async {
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

  testWidgets('navigation isolates paints and stops hidden or paused wave',
      (tester) async {
    final audio = FakeBkoAudioHandler();
    final playback = FixturePlayback(audio, true);
    final container = ProviderContainer(overrides: [
      activeEpisodeProvider.overrideWith((ref) => playback),
    ]);
    final controller = ScrollController();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: BkoTheme.darkTheme,
        home: NavigationFixture(controller),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byKey(const ValueKey('audio-nav-repaint')), findsOneWidget);
    var visibilityChanges = 0;
    final subscription = container.listen<bool>(
        shellNavVisibilityProvider, (previous, next) => visibilityChanges++);
    for (final offset in [100.0, 120.0, 140.0]) {
      controller.jumpTo(offset);
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(visibilityChanges, 1);
    expect(find.byKey(const ValueKey('audio-wave-repaint')), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isTrue);
    final navigationBefore = tester.widget<RepaintBoundary>(
        find.byKey(const ValueKey('audio-nav-repaint')));
    playback.setPosition(const Duration(seconds: 3));
    await tester.pump();
    expect(
        identical(
            navigationBefore,
            tester.widget<RepaintBoundary>(
                find.byKey(const ValueKey('audio-nav-repaint')))),
        isTrue,
        reason: 'Playback position must not rebuild the navigation');
    playback.setPlaying(false);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    playback.setPlaying(true);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    container.read(isFullPlayerOpenProvider.notifier).state = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('audio-wave')), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    container.read(isFullPlayerOpenProvider.notifier).state = false;
    await tester.pump(const Duration(milliseconds: 400));
    container.read(shellNavVisibilityProvider.notifier).setVisible(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('audio-wave')), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    subscription.close();
    controller.dispose();
    container.dispose();
    audio.dispose();
  });

  for (final theme in {
    'light': BkoTheme.lightTheme,
    'dark': BkoTheme.darkTheme,
    'amoled': BkoTheme.amoledTheme,
  }.entries) {
    for (final active in [false, true]) {
      testWidgets(
          '${theme.key}, playback $active: scroll, reopen, tabs, player',
          (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final audio = FakeBkoAudioHandler();
        final container = ProviderContainer(overrides: [
          activeEpisodeProvider
              .overrideWith((ref) => FixturePlayback(audio, active)),
        ]);
        final controller = ScrollController();
        final boundary = GlobalKey();
        await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: theme.value,
            home: RepaintBoundary(
              key: boundary,
              child: NavigationFixture(controller),
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.runAsync(() => GoogleFonts.pendingFonts());
        await tester.pump(const Duration(milliseconds: 400));

        Future<void> capture(String state) async {
          if (!const bool.fromEnvironment('CAPTURE_AUDIO_NAV')) return;
          await tester.pump(const Duration(milliseconds: 400));
          await tester.runAsync(() async {
            final render = boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
            final image = await render.toImage();
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            final directory = Directory('docs/audio-living-previews');
            await directory.create(recursive: true);
            await File(
                    '${directory.path}/${theme.key}-${active ? 'player' : 'idle'}-$state.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        expect(
            find.byKey(const ValueKey('audio-nav-expanded')), findsOneWidget);
        await capture('expanded');
        // Horizontal shelves and nested scrolls cannot control the shell.
        final scrollContext = tester.element(find.byType(ListView));
        ScrollUpdateNotification(
          metrics: FixedScrollMetrics(
            minScrollExtent: 0,
            maxScrollExtent: 1000,
            pixels: 200,
            viewportDimension: 360,
            axisDirection: AxisDirection.right,
            devicePixelRatio: 1,
          ),
          context: scrollContext,
          scrollDelta: 100,
        ).dispatch(scrollContext);
        await tester.pump();
        expect(container.read(shellNavVisibilityProvider), isTrue);

        controller.jumpTo(48);
        await tester.pump();
        expect(container.read(shellNavVisibilityProvider), isTrue);
        controller.jumpTo(300);
        await tester.pump(const Duration(milliseconds: 400));
        if (active) {
          expect(
              find.byKey(const ValueKey('audio-nav-compact')), findsOneWidget);
          await capture('compact');
        } else {
          expect(
              find.byKey(const ValueKey('audio-nav-expanded')), findsOneWidget);
          expect(find.byKey(const ValueKey('audio-nav-compact')), findsNothing);
          expect(container.read(shellNavVisibilityProvider), isTrue);
        }

        await tester.drag(find.byType(ListView), const Offset(0, 40));
        await tester.pump(const Duration(milliseconds: 400));
        expect(controller.offset, greaterThan(24));
        expect(container.read(shellNavVisibilityProvider), !active);
        controller.jumpTo(25);
        await tester.pump();
        expect(container.read(shellNavVisibilityProvider), !active);
        controller.jumpTo(24);
        await tester.pump(const Duration(milliseconds: 400));
        expect(
            find.byKey(const ValueKey('audio-nav-expanded')), findsOneWidget);

        controller.jumpTo(250);
        await tester.pump(const Duration(milliseconds: 400));
        if (active) {
          await tester.tap(find.byKey(const ValueKey('audio-nav-expand')));
        }
        // Check frames during the width transition as well as its final state.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 400));
        expect(
            find.byKey(const ValueKey('audio-nav-expanded')), findsOneWidget);
        expect(controller.offset, 250);

        // Vérifie les 5 onglets (Accueil · Explorer · Clips · Bibliothèque · Profil)
        await tester.tap(find.byKey(const ValueKey('audio-tab-2')));
        await tester.pump();
        final clipsIndicator = tester.widget<AnimatedAlign>(
            find.byKey(const ValueKey('audio-nav-indicator')));
        expect((clipsIndicator.alignment as AlignmentDirectional).start,
            closeTo(0.0, 0.001));
        expect(container.read(_selected), 2);

        await tester.tap(find.byKey(const ValueKey('audio-tab-3')));
        await tester.pump();
        final indicator = tester.widget<AnimatedAlign>(
            find.byKey(const ValueKey('audio-nav-indicator')));
        expect((indicator.alignment as AlignmentDirectional).start,
            closeTo(0.5, 0.001));
        expect(container.read(_selected), 3);
        controller.jumpTo(350);
        await tester.pump(const Duration(milliseconds: 400));
        if (active) {
          expect(find.byTooltip('Déployer le menu : Bibliothèque'),
              findsOneWidget);
          expect(find.byKey(const ValueKey('audio-wave')), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('audio-compact-play')));
          await tester.pump(const Duration(milliseconds: 50));
          expect(container.read(activeEpisodeProvider).isPlaying, isFalse);
          expect(find.byTooltip('Reprendre la lecture'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('audio-compact-play')));
          await tester.pump(const Duration(milliseconds: 50));
          expect(container.read(activeEpisodeProvider).isPlaying, isTrue);
        }
        if (active) {
          (container.read(activeEpisodeProvider.notifier) as FixturePlayback)
              .clearEpisode();
          await tester.pump(const Duration(milliseconds: 400));
          expect(
              find.byKey(const ValueKey('audio-nav-expanded')), findsOneWidget);
          expect(find.byKey(const ValueKey('audio-nav-compact')), findsNothing);
          controller.jumpTo(450);
          await tester.pump(const Duration(milliseconds: 400));
          expect(
              find.byKey(const ValueKey('audio-nav-expanded')), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        container.dispose();
        audio.dispose();
      });
    }
  }
}
