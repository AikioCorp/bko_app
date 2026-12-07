import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/auth/auth_modal.dart';
import 'package:bko_app/features/auth/auth_screen.dart';
import 'package:bko_app/features/library/widgets/playlist_picker_sheet.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends AuthNotifier {
  _Auth() : super.withInitialState(const AuthState());
  void signIn({bool suspended = false}) {
    state = AuthState(isAuthenticated: true, token: 'test-token',
      user: {'id': 'test', 'onboardingCompleted': true, 'isSuspended': suspended});
  }
}

void main() {
  late _Auth auth;
  late TextEditingController draft;
  late BuildContext origin;
  late int actions;

  Future<void> mount(WidgetTester tester) async {
    auth = _Auth();
    draft = TextEditingController(text: 'Mon commentaire en cours');
    actions = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [authProvider.overrideWith((_) => auth)],
      child: MaterialApp(home: Builder(builder: (context) {
        origin = context;
        return Scaffold(body: Column(children: [
          TextField(controller: draft),
          TextButton(onPressed: () => AuthRequiredModal.show(context,
            actionTitle: 'aimer cet épisode', onAuthenticated: () { actions++; }),
            child: const Text('Aimer')),
        ]));
      })),
    ));
    await tester.tap(find.text('Aimer'));
    await tester.pumpAndSettle();
  }

  tearDown(() => draft.dispose());

  testWidgets('cancel abandons pending action and preserves draft', (tester) async {
    await mount(tester);
    expect(find.text('Connectez-vous pour aimer cet épisode.'), findsOneWidget);
    expect(find.text('Créer un compte'), findsOneWidget);
    await tester.tap(find.text('Plus tard'));
    await tester.pumpAndSettle();
    expect(actions, 0);
    expect(draft.text, 'Mon commentaire en cours');
  });

  testWidgets('successful login returns to original screen and resumes once', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    final screen = tester.widget<AuthScreen>(find.byType(AuthScreen));
    expect(screen.initialTab, AuthTab.login);
    auth.signIn();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accéder à mon espace'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthScreen), findsNothing);
    expect(actions, 1);
    expect(draft.text, 'Mon commentaire en cours');
    expect(origin.mounted, isTrue);
  });

  testWidgets('signup uses same return flow; cancellation cannot replay later', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Créer un compte'));
    await tester.pumpAndSettle();
    final screen = tester.widget<AuthScreen>(find.byType(AuthScreen));
    expect(screen.initialTab, AuthTab.register);
    screen.onCancelled!();
    await tester.pumpAndSettle();
    auth.signIn();
    await tester.pumpAndSettle();
    expect(actions, 0);
    expect(draft.text, 'Mon commentaire en cours');
  });

  testWidgets('system back closes login and preserves origin', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AuthScreen), findsNothing);
    expect(actions, 0);
    expect(origin.mounted, isTrue);
  });

  testWidgets('suspended account never executes pending action', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    final screen = tester.widget<AuthScreen>(find.byType(AuthScreen));
    auth.signIn(suspended: true);
    screen.onAuthenticated!();
    await tester.pumpAndSettle();
    expect(actions, 0);
  });
  testWidgets('duplicate prompts are ignored; completion without a session cannot resume', (tester) async {
    await mount(tester);
    expect(await AuthRequiredModal.show(origin, actionTitle: 'commenter'), isFalse);
    expect(find.byType(AuthRequiredModal), findsOneWidget);
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    tester.widget<AuthScreen>(find.byType(AuthScreen)).onAuthenticated!();
    await tester.pumpAndSettle();
    expect(actions, 0);
  });

  testWidgets('cancelling playlist authentication leaves no loading sheet', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Plus tard'));
    await tester.pumpAndSettle();
    final pending = PlaylistPickerSheet.show(origin, {'id': 'episode'});
    await tester.pumpAndSettle();
    expect(find.text('Connectez-vous pour gérer vos playlists.'), findsOneWidget);
    expect(find.byType(PlaylistPickerSheet), findsNothing);
    await tester.tap(find.text('Plus tard'));
    await tester.pumpAndSettle();
    await pending;
    expect(find.byType(PlaylistPickerSheet), findsNothing);
    expect(origin.mounted, isTrue);
  });

  testWidgets('prompt fits phone size in all three themes', (tester) async {
    // This test has no pending flow or draft to dispose.
    draft = TextEditingController();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final font = FontLoader('packages/iconsax_plus/IconsaxPlusLinear');
      font.addFont(rootBundle.load('packages/iconsax_plus/fonts/IconsaxPlusLinear.ttf'));
      await font.load();
    });
    for (final entry in {
      'light': BkoTheme.lightTheme,
      'dark': BkoTheme.darkTheme,
      'amoled': BkoTheme.amoledTheme,
    }.entries) {
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(theme: entry.value,
        builder: (_, child) => RepaintBoundary(key: key, child: child!),
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter,
          child: Material(color: entry.value.colorScheme.surface,
            child: const AuthRequiredModal(actionTitle: 'aimer cet épisode')))),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Se connecter'), findsOneWidget);
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final picture = await boundary.toImage();
        final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/auth_prompt_${entry.key}.png');
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        picture.dispose();
      });
    }
  });

}
