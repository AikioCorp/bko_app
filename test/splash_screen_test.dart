import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/splash/splash_screen.dart';
import 'package:bko_app/features/splash/widgets/bko_brand_mark_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  GoRouter buildTestRouter() {
    return GoRouter(
      initialLocation: '/splash',
      routes: [
        GoRoute(
          path: '/splash',
          builder: (context, state) =>
              const SplashScreen(preloadHomeData: false),
        ),
        GoRoute(
          path: '/onboarding',
          builder: (context, state) =>
              const Scaffold(body: Text('ONBOARDING_DESTINATION')),
        ),
        GoRoute(
          path: '/',
          builder: (context, state) =>
              const Scaffold(body: Text('HOME_DESTINATION')),
        ),
      ],
    );
  }

  testWidgets(
      'affiche le symbole vectoriel animé puis redirige vers /onboarding si premier lancement',
      (tester) async {
    SharedPreferences.setMockInitialValues({'has_seen_onboarding': false});
    final router = buildTestRouter();

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          theme: BkoTheme.darkTheme,
          routerConfig: router,
        ),
      ),
    );

    // Au démarrage, le symbole CustomPainter et le titre sont présents
    expect(find.byType(BkoBrandMark), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is BkoBrandMarkPainter,
      ),
      findsOneWidget,
    );
    expect(find.text('Bamako Podcast'), findsOneWidget);

    // Mi-parcours (~750ms) : le splash est toujours affiché pendant la vibration & l'arceau
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.byType(SplashScreen), findsOneWidget);

    // Fin de la chorégraphie (~1500ms) -> navigation propre vers /onboarding
    await tester.pump(const Duration(milliseconds: 850));
    await tester.pumpAndSettle();

    expect(find.text('ONBOARDING_DESTINATION'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'redirige vers / après le splash si l’onboarding a déjà été vu',
      (tester) async {
    SharedPreferences.setMockInitialValues({'has_seen_onboarding': true});
    final router = buildTestRouter();

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          theme: BkoTheme.amoledTheme,
          routerConfig: router,
        ),
      ),
    );

    expect(find.byType(BkoBrandMark), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();

    expect(find.text('HOME_DESTINATION'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  final themeCases = <String, ({ThemeData theme, Color expectedBg})>{
    'clair': (
      theme: BkoTheme.lightTheme,
      expectedBg: BkoTheme.lightBgObsidian,
    ),
    'sombre': (
      theme: BkoTheme.darkTheme,
      expectedBg: BkoTheme.darkBgObsidian,
    ),
    'amoled': (
      theme: BkoTheme.amoledTheme,
      expectedBg: const Color(0xFF000000),
    ),
  };

  for (final entry in themeCases.entries) {
    testWidgets('compatible thème ${entry.key} sans erreur ni couleur figée',
        (tester) async {
      var finished = false;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: entry.value.theme,
            home: SplashScreen(
              preloadHomeData: false,
              onFinished: () => finished = true,
            ),
          ),
        ),
      );

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(
        scaffold.backgroundColor,
        entry.value.expectedBg,
        reason: 'Fond inattendu pour le thème ${entry.key}',
      );

      final mark = tester.widget<BkoBrandMark>(find.byType(BkoBrandMark));
      expect(
        mark.goldColor,
        BkoTheme.brandGold,
        reason: 'Le cercle doit garder le vrai or Bamako Podcast en ${entry.key}',
      );
      expect(
        mark.waveColor,
        entry.key == 'clair' ? BkoTheme.onBrand : BkoTheme.onMedia,
        reason: 'L’onde sonore doit rester bien contrastée en ${entry.key}',
      );

      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump();

      expect(
        finished,
        isTrue,
        reason: 'Le splash doit se terminer en thème ${entry.key}',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('respecte MediaQuery.disableAnimations et se termine proprement',
      (tester) async {
    var finished = false;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: BkoTheme.darkTheme,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: SplashScreen(
              preloadHomeData: false,
              onFinished: () => finished = true,
            ),
          ),
        ),
      ),
    );

    // En mode animations désactivées, l'état final du logo est affiché immédiatement
    final mark = tester.widget<BkoBrandMark>(find.byType(BkoBrandMark));
    expect(mark.circleScale, 1.0);
    expect(mark.waveDrawProgress, 1.0);
    expect(mark.waveVibrationProgress, 0.0);
    expect(mark.headbandProgress, 1.0);
    expect(mark.innerEarcupsProgress, 1.0);
    expect(mark.outerEarcupsProgress, 1.0);

    // Puis se termine proprement après le court délai d'accessibilité
    await tester.pump(const Duration(milliseconds: 350));
    expect(finished, isTrue);
    expect(tester.takeException(), isNull);
  });
}
