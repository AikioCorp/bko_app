import 'package:bko_app/core/services/app_review_service.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/home/widgets/bko_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAppReviewClient implements AppReviewClient {
  bool available = true;
  bool throwOnIsAvailable = false;
  bool throwOnRequestReview = false;
  bool throwOnOpenStoreListing = false;

  int requestReviewCalls = 0;
  int openStoreListingCalls = 0;
  String? lastAppStoreId;

  @override
  Future<bool> isAvailable() async {
    if (throwOnIsAvailable) {
      throw Exception('in_app_review unavailable');
    }
    return available;
  }

  @override
  Future<void> requestReview() async {
    if (throwOnRequestReview) {
      throw Exception('requestReview failed');
    }
    requestReviewCalls++;
  }

  @override
  Future<void> openStoreListing({String? appStoreId}) async {
    if (throwOnOpenStoreListing) {
      throw Exception('openStoreListing failed');
    }
    openStoreListingCalls++;
    lastAppStoreId = appStoreId;
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppReviewService', () {
    test('déclenche requestReview exactement à la 3e écoute terminée', () async {
      final client = _FakeAppReviewClient();
      final service = AppReviewService(
        client: client,
        clock: () => DateTime(2026, 6, 1),
      );

      expect(await service.recordCompletedListen(), isFalse);
      expect(await service.recordCompletedListen(), isFalse);
      expect(client.requestReviewCalls, 0);

      expect(await service.recordCompletedListen(), isTrue);
      expect(client.requestReviewCalls, 1);
    });

    test('déclenche requestReview exactement au 2e abonnement émission', () async {
      final client = _FakeAppReviewClient();
      final service = AppReviewService(
        client: client,
        clock: () => DateTime(2026, 6, 1),
      );

      expect(await service.recordShowFollowed(), isFalse);
      expect(client.requestReviewCalls, 0);

      expect(await service.recordShowFollowed(), isTrue);
      expect(client.requestReviewCalls, 1);
    });

    test('bloque la demande pendant une lecture active puis déclenche une fois à l’arrêt',
        () async {
      final client = _FakeAppReviewClient();
      final service = AppReviewService(
        client: client,
        clock: () => DateTime(2026, 6, 1),
      );

      // 3 écoutes ou 2 abonnements pendant la lecture : jamais déclenché pendant la lecture
      expect(
        await service.recordShowFollowed(isPlaybackActive: true),
        isFalse,
      );
      expect(
        await service.recordShowFollowed(isPlaybackActive: true),
        isFalse,
      );
      expect(client.requestReviewCalls, 0);

      // Dès que la lecture n'est plus active, le seuil déjà persisté déclenche
      expect(
        await service.maybeRequestReview(isPlaybackActive: false),
        isTrue,
      );
      expect(client.requestReviewCalls, 1);
    });

    test('respecte strictement le cooldown de 90 jours entre deux demandes',
        () async {
      final client = _FakeAppReviewClient();
      var now = DateTime(2026, 1, 1, 12);
      final service = AppReviewService(
        client: client,
        clock: () => now,
      );

      await service.recordCompletedListen();
      await service.recordCompletedListen();
      expect(await service.recordCompletedListen(), isTrue);
      expect(client.requestReviewCalls, 1);

      // J+89 : toujours bloqué
      now = now.add(const Duration(days: 89, hours: 23));
      expect(await service.recordCompletedListen(), isFalse);
      expect(client.requestReviewCalls, 1);

      // J+90 : autorisé à nouveau
      now = now.add(const Duration(hours: 1));
      expect(await service.recordCompletedListen(), isTrue);
      expect(client.requestReviewCalls, 2);
    });

    test('capture silencieusement les erreurs natives sans jamais crasher',
        () async {
      final client = _FakeAppReviewClient()
        ..throwOnIsAvailable = true
        ..throwOnRequestReview = true
        ..throwOnOpenStoreListing = true;
      final service = AppReviewService(
        client: client,
        clock: () => DateTime(2026, 6, 1),
        platformOverride: TargetPlatform.android,
      );

      expect(await service.recordCompletedListen(), isFalse);
      expect(await service.recordCompletedListen(), isFalse);
      expect(await service.recordCompletedListen(), isFalse);
      expect(await service.openStoreListingOrReview(), isFalse);
    });

    test(
        'utilise l’Apple App ID et l’URL App Store officiels par défaut sur iOS',
        () async {
      expect(AppReviewService.officialAppStoreId, '6836292011');
      expect(AppReviewService.defaultAppStoreId, '6836292011');
      expect(
        AppReviewService.officialAppStoreUrl,
        'https://apps.apple.com/app/bamako-podcast/id6836292011',
      );

      final iosDefaultClient = _FakeAppReviewClient();
      final iosDefaultService = AppReviewService(
        client: iosDefaultClient,
        platformOverride: TargetPlatform.iOS,
      );
      expect(await iosDefaultService.openStoreListingOrReview(), isTrue);
      expect(iosDefaultClient.openStoreListingCalls, 1);
      expect(iosDefaultClient.lastAppStoreId, '6836292011');
      expect(iosDefaultClient.requestReviewCalls, 0);
    });

    test(
        'openStoreListingOrReview ouvre la fiche store sur Android et iOS (avec appStoreId), sinon bascule sur requestReview',
        () async {
      final androidClient = _FakeAppReviewClient();
      final androidService = AppReviewService(
        client: androidClient,
        platformOverride: TargetPlatform.android,
      );
      expect(await androidService.openStoreListingOrReview(), isTrue);
      expect(androidClient.openStoreListingCalls, 1);
      expect(androidClient.requestReviewCalls, 0);

      final iosWithIdClient = _FakeAppReviewClient();
      final iosWithIdService = AppReviewService(
        client: iosWithIdClient,
        appStoreId: '6836292011',
        platformOverride: TargetPlatform.iOS,
      );
      expect(await iosWithIdService.openStoreListingOrReview(), isTrue);
      expect(iosWithIdClient.openStoreListingCalls, 1);
      expect(iosWithIdClient.lastAppStoreId, '6836292011');

      final iosNoIdClient = _FakeAppReviewClient();
      final iosNoIdService = AppReviewService(
        client: iosNoIdClient,
        appStoreId: '',
        platformOverride: TargetPlatform.iOS,
      );
      expect(await iosNoIdService.openStoreListingOrReview(), isTrue);
      expect(iosNoIdClient.openStoreListingCalls, 0);
      expect(iosNoIdClient.requestReviewCalls, 1);
    });
  });

  group('Bouton manuel Noter Bamako Podcast dans BkoDrawer', () {
    testWidgets('affiche le bouton étoile et déclenche openStoreListingOrReview',
        (tester) async {
      final fakeClient = _FakeAppReviewClient();
      final service = AppReviewService(
        client: fakeClient,
        platformOverride: TargetPlatform.android,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appReviewServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            theme: BkoTheme.amoledTheme,
            home: const Scaffold(
              drawer: BkoDrawer(),
              body: SizedBox.shrink(),
            ),
          ),
        ),
      );

      final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold));
      scaffoldState.openDrawer();
      await tester.pumpAndSettle();

      expect(find.text('Noter Bamako Podcast'), findsOneWidget);
      expect(find.byIcon(IconsaxPlusLinear.star_1), findsOneWidget);

      await tester.tap(find.text('Noter Bamako Podcast'));
      await tester.pumpAndSettle();

      expect(fakeClient.openStoreListingCalls, 1);
    });
  });
}
