import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/home/widgets/bko_drawer.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/core/widgets/bko_download_toast.dart';
import 'package:bko_app/features/shell/app_shell.dart';
import 'package:bko_app/features/shell/shell_providers.dart';

import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final light = l1 > l2 ? l1 : l2;
  final dark = l1 > l2 ? l2 : l1;
  return (light + 0.05) / (dark + 0.05);
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('BkoDownloadToast is fully clickable and renders action',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                BkoDownloadToast.show(
                  context,
                  title: 'Épisode 12 - Les contes du Mandé',
                  podcastName: 'Bamako Culture',
                );
              },
              child: const Text('Tester Download Toast'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Tester Download Toast'));
    await tester.pumpAndSettle();

    expect(find.text('Téléchargement lancé'), findsOneWidget);
    expect(find.text('Épisode 12 - Les contes du Mandé'), findsOneWidget);
    expect(find.text('Voir'), findsOneWidget);

    await tester.tap(find.text('Voir'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'BkoDrawer (authenticated) renders all entries and logout confirmation dialog',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => _MockAuthNotifier()),
        ],
        child: MaterialApp(
          theme: BkoTheme.lightTheme,
          home: const Scaffold(
            drawer: BkoDrawer(),
            body: Center(child: Text('App Content')),
          ),
        ),
      ),
    );

    final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold));
    scaffoldState.openDrawer();
    await tester.pumpAndSettle();

    expect(find.text('Mamadou Diarra'), findsOneWidget);
    expect(find.text('Voir mon profil'), findsOneWidget);
    expect(find.text('Mon compte'), findsOneWidget);
    expect(find.text("Préférences d'écoute"), findsOneWidget);
    expect(find.text('Apparence'), findsOneWidget);
    expect(find.text('Téléchargements et stockage'), findsOneWidget);
    expect(find.text('Préférences de notifications'), findsOneWidget);
    expect(find.text('Sécurité et appareils'), findsOneWidget);
    expect(find.text('Confidentialité et données'), findsOneWidget);
    expect(find.text('Aide et assistance'), findsOneWidget);
    expect(find.text('À propos'), findsOneWidget);
    expect(find.text('Devenir créateur'), findsOneWidget);
    expect(find.text('Se déconnecter'), findsOneWidget);

    // Light-mode contrast check on "Devenir créateur" (>= 4.5:1 WCAG AA)
    final creatorText = tester.widget<Text>(find.text('Devenir créateur'));
    final creatorColor = creatorText.style!.color!;
    expect(
      _contrastRatio(creatorColor, BkoTheme.lightBgObsidian),
      greaterThanOrEqualTo(4.5),
    );

    await tester.tap(find.text('Se déconnecter'));
    await tester.pumpAndSettle();

    expect(find.text('Déconnexion'), findsOneWidget);
    expect(find.textContaining('vouloir vous déconnecter'), findsOneWidget);
    expect(find.text('Annuler'), findsOneWidget);

    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(find.text('Déconnexion'), findsNothing);
  });

  testWidgets(
      'BkoDrawer (guest) hides logout and account-only items and shows sign-in CTA',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState()),
          ),
        ],
        child: MaterialApp(
          theme: BkoTheme.darkTheme,
          home: const Scaffold(
            drawer: BkoDrawer(),
            body: Center(child: Text('App Content')),
          ),
        ),
      ),
    );

    final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold));
    scaffoldState.openDrawer();
    await tester.pumpAndSettle();

    // Must not show logout or account-only screens to guests
    expect(find.text('Se déconnecter'), findsNothing);
    expect(find.text('Voir mon profil'), findsNothing);
    expect(find.text('Mon compte'), findsNothing);
    expect(find.text('Préférences de notifications'), findsNothing);
    expect(find.text('Sécurité et appareils'), findsNothing);
    expect(find.text('Confidentialité et données'), findsNothing);

    // Shows guest sign-in CTA + public settings + Devenir créateur (in bright gold in dark mode)
    expect(find.text('Invité'), findsOneWidget);
    expect(find.text('Se connecter / Créer un compte'), findsNWidgets(2));
    expect(find.text("Préférences d'écoute"), findsOneWidget);
    expect(find.text('Apparence'), findsOneWidget);
    expect(find.text('Téléchargements et stockage'), findsOneWidget);
    expect(find.text('Aide et assistance'), findsOneWidget);
    expect(find.text('À propos'), findsOneWidget);
    expect(find.text('Devenir créateur'), findsOneWidget);

    final creatorText = tester.widget<Text>(find.text('Devenir créateur'));
    expect(creatorText.style!.color, equals(BkoTheme.goldAccent));
  });

  testWidgets(
      'AppShell disables edge-swipe drawer drag on iOS but allows programmatic openDrawer',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS), (tester) async {
    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);

    final router = GoRouter(
      routes: [
        ShellRoute(
          builder: (context, state, child) => AppShell(child: child),
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => AppShell.openDrawer(context),
                    child: const Text('Ouvrir menu'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
          authProvider.overrideWith((ref) => _MockAuthNotifier()),
        ],
        child: MaterialApp.router(
          theme: BkoTheme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final shellScaffold = tester
        .widgetList<Scaffold>(find.byType(Scaffold))
        .firstWhere((s) => s.drawer != null);
    expect(shellScaffold.drawerEnableOpenDragGesture, isFalse);

    // Opening programmatically via avatar/button still opens AppShell's drawer
    await tester.tap(find.text('Ouvrir menu'));
    await tester.pumpAndSettle();
    expect(find.byType(BkoDrawer), findsOneWidget);
    expect(find.text('Mamadou Diarra'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}

class _MockAuthNotifier extends AuthNotifier {
  _MockAuthNotifier()
      : super.withInitialState(
          const AuthState(
            isAuthenticated: true,
            token: 'fake_test_token',
            user: {
              'id': 'user_1',
              'fullName': 'Mamadou Diarra',
              'email': 'mamadou@test.com',
              'roles': ['AUDITOR'],
            },
          ),
        );
}
