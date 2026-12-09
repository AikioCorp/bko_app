import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/onboarding/onboarding_screen.dart';
import 'package:bko_app/features/studio/studio_tarifs_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets(
      'StudioOfferCard masque les détails par défaut et les affiche au clic',
      (tester) async {
    var reserved = false;
    final offer = <String, dynamic>{
      'name': 'Pack Studio Pro',
      'price': '50 000',
      'unit': 'FCFA',
      'isPopular': true,
      'description': 'Session complète avec ingénieur du son dédié.',
      'features': [
        '4 micros Shure SM7B',
        '3 caméras 4K Sony',
        'Mixage et mastering inclus',
      ],
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: BkoTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: StudioOfferCard(
              offer: offer,
              onReserve: () => reserved = true,
            ),
          ),
        ),
      ),
    );

    // Titre, prix, bouton réserver et déclencheur accordéon visibles
    expect(find.text('Pack Studio Pro'), findsOneWidget);
    expect(find.text('50 000 FCFA'), findsOneWidget);
    expect(find.text('Réserver cette formule'), findsOneWidget);
    expect(find.text('Voir les détails'), findsOneWidget);
    expect(find.text('Masquer les détails'), findsNothing);

    // Accordéon fermé par défaut
    final crossFadeClosed = tester.widget<AnimatedCrossFade>(
      find.byType(AnimatedCrossFade),
    );
    expect(crossFadeClosed.crossFadeState, CrossFadeState.showFirst);

    // Clic sur "Voir les détails" -> accordéon ouvert
    await tester.tap(find.text('Voir les détails'));
    await tester.pumpAndSettle();

    expect(find.text('Masquer les détails'), findsOneWidget);
    final crossFadeOpen = tester.widget<AnimatedCrossFade>(
      find.byType(AnimatedCrossFade),
    );
    expect(crossFadeOpen.crossFadeState, CrossFadeState.showSecond);
    expect(
      find.text('Session complète avec ingénieur du son dédié.'),
      findsOneWidget,
    );
    expect(find.text('4 micros Shure SM7B'), findsOneWidget);
    expect(find.text('Mixage et mastering inclus'), findsOneWidget);

    // Clic sur "Masquer les détails" -> referme
    await tester.tap(find.text('Masquer les détails'));
    await tester.pumpAndSettle();
    final crossFadeReclosed = tester.widget<AnimatedCrossFade>(
      find.byType(AnimatedCrossFade),
    );
    expect(crossFadeReclosed.crossFadeState, CrossFadeState.showFirst);

    // Action principale toujours accessible
    await tester.tap(find.text('Réserver cette formule'));
    await tester.pump();
    expect(reserved, isTrue);
  });

  testWidgets(
      'Onboarding en mode clair utilise le vrai or Bamako Podcast sans marron terne',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BkoTheme.lightTheme,
        home: const OnboardingScreen(),
      ),
    );
    await tester.pump();

    // Badge DÉCOUVRIR : texte noir #0B0B0B sur fond or lumineux #FFBF00
    final badgeText = tester.widget<Text>(find.text('DÉCOUVRIR'));
    expect(badgeText.style?.color, BkoTheme.onBrand);

    // Vérifier qu'aucun Text ni Icon n'utilise le vieux marron terne #805B00
    const dullBrown = Color(0xFF805B00);
    for (final textWidget in tester.widgetList<Text>(find.byType(Text))) {
      expect(textWidget.style?.color, isNot(dullBrown));
    }
    for (final iconWidget in tester.widgetList<Icon>(find.byType(Icon))) {
      expect(iconWidget.color, isNot(dullBrown));
    }
  });
}
