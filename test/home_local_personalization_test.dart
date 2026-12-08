import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/home_providers.dart';
import 'package:bko_app/features/home/home_screen.dart';
import 'package:bko_app/features/home/recommendation_providers.dart';
import 'package:bko_app/features/home/widgets/episode_actions_sheet.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'home_redesign_test.dart' show FixtureHome, episode;
import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('anonymous home uses local listening without an opening modal',
      (tester) async {
    final local = LocalDiscovery();
    await local.record(episode(1), listened: true);
    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, state) => const HomeScreen())
    ]);
    addTearDown(router.dispose);
    final container = ProviderContainer(overrides: [
      localDiscoveryProvider.overrideWith((ref) => local),
      audioHandlerProvider.overrideWithValue(audio),
      authProvider.overrideWith(
          (ref) => AuthNotifier.withInitialState(const AuthState())),
      homeDataProvider.overrideWith((ref) => FixtureHome(ref)),
      trendingRecommendationsProvider.overrideWith((ref) async => []),
      forYouRecommendationsProvider.overrideWith((ref) async => []),
      recommendationShelvesProvider.overrideWith((ref) async => []),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
            theme: BkoTheme.lightTheme, routerConfig: router)));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text("Qu'est-ce qui t'intéresse ?"), findsOneWidget);
    expect(
        find.text('Parce que tu as écouté Les conversations'), findsOneWidget);
    await local.lessLike(episode(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Pour toi'), findsNothing);
    expect(find.text('Parce que tu as écouté Les conversations'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('episode menu adjusts recommendations without login',
      (tester) async {
    final local = LocalDiscovery();
    await local.ready;
    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);
    final container = ProviderContainer(overrides: [
      localDiscoveryProvider.overrideWith((ref) => local),
      audioHandlerProvider.overrideWithValue(audio),
      authProvider.overrideWith(
          (ref) => AuthNotifier.withInitialState(const AuthState())),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            theme: BkoTheme.lightTheme,
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () =>
                            EpisodeActionsSheet.show(context, episode(1)),
                        child: const Text('Menu')))))));
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Moins de contenus comme ça'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Moins de contenus comme ça'));
    await tester.pumpAndSettle();
    expect(local.allows(episode(2)), isFalse);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
