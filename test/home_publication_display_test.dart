import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/home_providers.dart';
import 'package:bko_app/features/home/home_screen.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'home_redesign_test.dart' show FixtureHome;
import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

class PublicationHome extends FixtureHome {
  PublicationHome(super.ref) {
    void stamp(dynamic node) {
      if (node is Map) {
        if (node.containsKey('durationSeconds')) {
          node['publishedAt'] = '2025-12-04T14:30:00';
        }
        for (final value in node.values) {
          stamp(value);
        }
      } else if (node is List) {
        for (final value in node) {
          stamp(value);
        }
      }
    }

    stamp(state.homeData);
    stamp(state.historyData);
    stamp(state.feedItems);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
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
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
  for (final theme in {
    'light': BkoTheme.lightTheme,
    'dark': BkoTheme.darkTheme,
    'amoled': BkoTheme.amoledTheme,
  }.entries) {
    testWidgets('publication accueil 360px, texte agrandi, ${theme.key}',
        (tester) async {
      tester.view.physicalSize = const Size(360, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = FakeBkoAudioHandler();
      addTearDown(audio.dispose);
      final key = GlobalKey();
      final router = GoRouter(routes: [
        GoRoute(
            path: '/',
            builder: (_, state) =>
                RepaintBoundary(key: key, child: const HomeScreen()))
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith(
              (ref) => AuthNotifier.withInitialState(const AuthState())),
          homeDataProvider.overrideWith((ref) => PublicationHome(ref)),
        ],
        child: MaterialApp.router(
            theme: theme.value,
            routerConfig: router,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler:
                        TextScaler.linear(theme.key == 'light' ? 1 : 1.6)),
                child: child!)),
      ));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('4 déc. 2025 · 14h30'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final picture = await boundary.toImage();
        final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
        final file = File('docs/design/publication-${theme.key}.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        picture.dispose();
      });
      await tester.drag(
          find
              .byWidgetPredicate((w) =>
                  w is SingleChildScrollView &&
                  w.scrollDirection == Axis.vertical)
              .first,
          const Offset(0, -650));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  }
}
