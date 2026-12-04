import 'package:bko_app/core/utils/episode_publication_formatter.dart';
import 'package:bko_app/core/widgets/episode_publication_label.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  final now = DateTime(2026, 12, 4, 20);
  String format(Object? date, {DateTime? clock}) =>
      formatEpisodePublication({'publishedAt': date}, now: clock ?? now);

  test('jour, mois français, année et minutes', () {
    expect(format(DateTime(2026, 12, 4, 14, 30)), "Aujourd'hui · 14h30");
    expect(format(DateTime(2026, 12, 3, 18, 15)), 'Hier · 18h15');
    expect(format(DateTime(2026, 12, 2, 9, 5)), '2 déc. · 9h05');
    expect(format(DateTime(2025, 12, 4, 0)), '4 déc. 2025 · 0h00');
    expect(format(DateTime(2026, 2, 4, 14)), '4 févr. · 14h00');
  });

  test('hier suit le calendrier, même au changement d’année', () {
    expect(
        format(DateTime(2025, 12, 31, 23, 59),
            clock: DateTime(2026, 1, 1, 0, 1)),
        'Hier · 23h59');
    expect(format(DateTime(2026, 12, 3, 0, 1)), 'Hier · 0h01');
  });

  test('convertit un décalage explicite vers le fuseau de l’appareil', () {
    const input = '2026-12-04T00:30:00+05:00';
    final local = DateTime.parse(input).toLocal();
    expect(format(input, clock: local),
        "Aujourd'hui · ${local.hour}h${local.minute.toString().padLeft(2, '0')}");
    final utc = local.toUtc().toIso8601String();
    expect(format(utc, clock: local), format(input, clock: local));
  });

  test('repli création uniquement en absence de publication', () {
    expect(
        formatEpisodePublication({
          'createdAt': DateTime(2026, 12, 4, 14, 30),
        }, now: now),
        "Aujourd'hui · 14h30");
    expect(
        formatEpisodePublication({
          'publishedAt': DateTime(2026, 12, 3, 18, 15),
          'createdAt': DateTime(2026, 12, 4),
        }, now: now),
        'Hier · 18h15');
    for (final invalid in [
      null,
      '',
      'null',
      'invalide',
      123,
      {},
      '2026-02-30T14:30:00Z',
      '2026-12-04T25:30:00Z'
    ]) {
      expect(format(invalid), isEmpty);
    }
    expect(
        formatEpisodePublication({
          'publishedAt': 'invalide',
          'createdAt': now,
        }),
        isEmpty);
  });

  testWidgets('label lisible à 144px avec grand texte, dans les trois thèmes',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    for (final theme in [
      BkoTheme.lightTheme,
      BkoTheme.darkTheme,
      BkoTheme.amoledTheme
    ]) {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: Scaffold(
              body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
                width: 144,
                child: EpisodePublicationLabel(
                  episode: {'publishedAt': '2025-12-04T14:30:00'},
                )),
          )),
        ),
      ));
      expect(find.text('4 déc. 2025 · 14h30'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const MaterialApp(
        home: EpisodePublicationLabel(
      episode: {'publishedAt': 'invalide'},
    )));
    expect(find.byType(Text), findsNothing);
  });
}
