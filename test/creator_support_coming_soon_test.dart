import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/core/widgets/creator_support_coming_soon.dart';
import 'package:bko_app/features/home/widgets/episode_actions_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'CreatorSupportBanner affiche Bientôt et ouvre le panneau Bientôt disponible',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BkoTheme.darkTheme,
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: CreatorSupportBanner(showName: 'Voix de Bamako'),
          ),
        ),
      ),
    );

    expect(find.text('Soutenir le créateur'), findsOneWidget);
    expect(find.text('Bientôt'), findsOneWidget);

    await tester.tap(find.text('Soutenir le créateur'));
    await tester.pumpAndSettle();

    expect(find.text('BIENTÔT DISPONIBLE'), findsOneWidget);
    expect(find.text('Soutenir « Voix de Bamako »'), findsOneWidget);
    expect(
      find.textContaining('Le soutien direct aux créateurs arrive bientôt'),
      findsOneWidget,
    );
    expect(find.text('J’ai compris'), findsOneWidget);

    await tester.tap(find.text('J’ai compris'));
    await tester.pumpAndSettle();

    expect(find.text('BIENTÔT DISPONIBLE'), findsNothing);
  });

  testWidgets(
      'CreatorSupportBanner fonctionne aussi en thème clair sans erreur',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BkoTheme.lightTheme,
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: CreatorSupportBanner(),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Soutenir le créateur'));
    await tester.pumpAndSettle();

    expect(find.text('Soutenir un créateur'), findsOneWidget);
    expect(find.text('BIENTÔT DISPONIBLE'), findsOneWidget);
  });

  testWidgets(
      'EpisodeActionsSheet expose Soutenir le créateur avec badge Bientôt',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: BkoTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    EpisodeActionsSheet.show(
                      context,
                      {
                        'id': 'ep-1',
                        'title': 'Épisode test',
                        'slug': 'episode-test',
                        'podcast': {
                          'id': 'pod-1',
                          'name': 'Culture Live',
                          'slug': 'culture-live',
                        },
                      },
                    );
                  },
                  child: const Text('Ouvrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();

    final supportFinder = find.text('Soutenir le créateur');
    await tester.ensureVisible(supportFinder);
    expect(supportFinder, findsOneWidget);
    expect(find.text('Bientôt'), findsOneWidget);

    await tester.tap(supportFinder);
    await tester.pumpAndSettle();

    expect(find.text('BIENTÔT DISPONIBLE'), findsOneWidget);
    expect(find.text('Soutenir « Culture Live »'), findsOneWidget);
  });
}
