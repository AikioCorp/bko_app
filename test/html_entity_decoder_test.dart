import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/core/utils/html_entity_decoder.dart';
import 'package:bko_app/features/home/widgets/episode_list_item.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('decodeHtmlEntities', () {
    test('decodes common named HTML entities including &apos; and &amp;', () {
      expect(
        decodeHtmlEntities('L&apos;After Afrique'),
        "L'After Afrique",
      );
      expect(
        decodeHtmlEntities('Culture &amp; Soci&eacute;t&eacute;'),
        'Culture & Société',
      );
      expect(
        decodeHtmlEntities('&quot;Direct&quot; &lt;Live&gt; &nbsp;Bamako'),
        '"Direct" <Live>  Bamako',
      );
    });

    test('decodes decimal and hexadecimal numeric entities', () {
      expect(
        decodeHtmlEntities('L&#39;actu du jour &#x27;2026&#x27;'),
        "L'actu du jour '2026'",
      );
      expect(
        decodeHtmlEntities('L&#8217;invit&#233;&#160;sp&#xE9;cial'),
        'L’invité spécial',
      );
    });

    test('handles null, empty, unknown and out-of-range entities safely', () {
      expect(decodeHtmlEntities(null, fallback: 'Épisode'), 'Épisode');
      expect(decodeHtmlEntities('', fallback: 'Émission'), 'Émission');
      expect(decodeHtmlEntities('Sans entité'), 'Sans entité');
      expect(decodeHtmlEntities('Test &unknownEntity; ok'),
          'Test &unknownEntity; ok');
      expect(decodeHtmlEntities('Bad &#99999999; &#xD800;'),
          'Bad &#99999999; &#xD800;');
    });
  });

  testWidgets('EpisodeListItem displays decoded episode title and podcast name',
      (tester) async {
    final audio = FakeBkoAudioHandler();
    addTearDown(audio.dispose);

    final episode = <String, dynamic>{
      'id': 'ep-html-1',
      'title': 'L&apos;invit&eacute; &amp; le d&eacute;bat',
      'durationSeconds': 1200,
      'podcast': {
        'id': 'pod-1',
        'slug': 'after-afrique',
        'name': 'L&apos;After Afrique',
      },
    };

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioHandlerProvider.overrideWithValue(audio),
        ],
        child: MaterialApp(
          theme: BkoTheme.lightTheme,
          home: Scaffold(
            body: EpisodeListItem(
              episode: episode,
              onPlay: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text("L'invité & le débat"), findsOneWidget);
    expect(find.text("L'After Afrique"), findsOneWidget);
    expect(find.textContaining('&apos;'), findsNothing);
    expect(find.textContaining('&amp;'), findsNothing);
  });
}
