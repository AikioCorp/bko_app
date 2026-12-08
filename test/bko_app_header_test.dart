import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/widgets/bko_app_header.dart';
import 'package:bko_app/features/notifications/notification_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _TestUnreadNotifier extends UnreadNotificationsNotifier {
  _TestUnreadNotifier(super.ref) {
    state = 2;
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final themeBuilders = <String, ThemeData Function()>{
    'light': () => BkoTheme.lightTheme,
    'dark': () => BkoTheme.darkTheme,
    'amoled': () => BkoTheme.amoledTheme,
  };

  for (final entry in themeBuilders.entries) {
    testWidgets(
        'BkoAppHeader renders option 1 cleanly in ${entry.key} mode without overflow',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => AuthNotifier.withInitialState(
                const AuthState(
                  isAuthenticated: true,
                  user: {'fullName': 'Salika'},
                ),
              ),
            ),
            unreadNotificationsProvider
                .overrideWith((ref) => _TestUnreadNotifier(ref)),
          ],
          child: MaterialApp(
            theme: entry.value(),
            home: const Scaffold(
              appBar: BkoAppHeader(),
              body: SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('S'), findsOneWidget);
      expect(find.byKey(const Key('bko_header_avatar')), findsOneWidget);
      expect(find.byKey(const Key('bko_header_logo')), findsOneWidget);
      expect(find.text('Bamako Podcast'), findsOneWidget);
      expect(find.byTooltip('Rechercher'), findsOneWidget);
      expect(find.byTooltip('Téléchargements'), findsOneWidget);
      expect(find.byTooltip('Notifications, 2 non lues'), findsOneWidget);

      final avatarRect =
          tester.getRect(find.byKey(const Key('bko_header_avatar')));
      final logoRect = tester.getRect(find.byKey(const Key('bko_header_logo')));
      final titleRect = tester.getRect(find.text('Bamako Podcast'));
      final searchRect = tester.getRect(find.byTooltip('Rechercher'));
      final downloadsRect = tester.getRect(find.byTooltip('Téléchargements'));
      final notifRect =
          tester.getRect(find.byTooltip('Notifications, 2 non lues'));

      // Left-to-right ordering: avatar -> logo -> title -> search -> downloads -> notifications
      expect(avatarRect.right, lessThan(logoRect.left));
      expect(logoRect.right, lessThan(titleRect.left));
      expect(titleRect.right, lessThanOrEqualTo(searchRect.left));
      expect(searchRect.right, lessThanOrEqualTo(downloadsRect.left));
      expect(downloadsRect.right, lessThanOrEqualTo(notifRect.left));
      expect(notifRect.right, lessThanOrEqualTo(360));

      // Light mode avatar contrast check: crisp dark obsidian surface against light header
      if (entry.key == 'light') {
        final avatarContainer = tester.widget<Container>(
          find.byKey(const Key('bko_header_avatar')),
        );
        final decoration = avatarContainer.decoration! as BoxDecoration;
        expect(decoration.color, BkoTheme.lightTextPrimary);
        expect(decoration.border, isNotNull);
      }
    });
  }

  testWidgets(
      'BkoAppHeader does not overflow on narrow 320px screen with large text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(
              const AuthState(
                isAuthenticated: true,
                user: {'fullName': 'Salika'},
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: BkoTheme.lightTheme,
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 200),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Scaffold(
              appBar: BkoAppHeader(),
              body: SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Bamako Podcast'), findsOneWidget);
    expect(find.byTooltip('Rechercher'), findsOneWidget);
    expect(find.byTooltip('Téléchargements'), findsOneWidget);
    expect(find.byTooltip('Notifications'), findsOneWidget);
  });
}
