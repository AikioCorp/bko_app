import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bko_app/core/widgets/phone_number_formatter.dart';
import 'package:bko_app/features/discovery/suggest_show_sheet.dart';

void main() {
  group('PhoneNumberTextInputFormatter Mali (+223)', () {
    test('tronque strictement à 8 chiffres et formate XX XX XX XX', () {
      const formatter = PhoneNumberTextInputFormatter('ML');
      final res = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '70009007000'),
      );
      expect(res.text, '70 00 90 07');
    });

    test('retire le préfixe +223 collé et garde les 8 chiffres nationaux', () {
      const formatter = PhoneNumberTextInputFormatter('ML');
      final res = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '+223 70009007'),
      );
      expect(res.text, '70 00 90 07');
      expect(PhoneNumberTextInputFormatter.extractMaliDigits('+223 70 00 90 07'), '70009007');
      expect(PhoneNumberTextInputFormatter.toMaliE164('70 00 90 07'), '+22370009007');
      expect(PhoneNumberTextInputFormatter.toMaliE164('7000'), isNull);
    });
  });

  group('Bottom sheet Proposer une émission', () {
    testWidgets('s’ouvre au-dessus de la navigation et affiche le formulaire',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showSuggestShowSheet(context),
                  child: const Text('Ouvrir'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();

      expect(find.text('Proposer une émission'), findsOneWidget);
      expect(find.text('Envoyer ma suggestion'), findsOneWidget);
    });
  });
}
