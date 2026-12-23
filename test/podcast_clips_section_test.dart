import 'package:bko_app/features/clips/models/clip_model.dart';
import 'package:bko_app/features/clips/widgets/clips_home_section.dart';
import 'package:bko_app/features/clips/widgets/podcast_clips_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

ClipModel _clip({Map<String, dynamic>? episode}) => ClipModel.fromJson({
      'id': 'c1',
      'title': 'Extrait',
      'sourceType': 'YOUTUBE_SHORT',
      'youtubeVideoId': 'abcdefghijk',
      if (episode != null) 'episode': episode,
    });

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('badge de format', () {
    expect(_clip().formatBadge, 'Vidéo');
    expect(
        _clip(episode: {
          'id': 'e',
          'slug': 's',
          'title': 'T',
          'audioUrl': 'https://x.test/a.mp3'
        }).formatBadge,
        'Audio + Vidéo');
    expect(
        _clip(episode: {
          'id': 'e',
          'slug': 's',
          'title': 'T',
          'hasAudio': true,
          'hasVideo': false
        }).formatBadge,
        'Audio');
    expect(
        _clip(episode: {
          'id': 'e',
          'slug': 's',
          'title': 'T',
          'hasAudio': false,
          'hasVideo': true
        }).formatBadge,
        'Vidéo');
  });

  testWidgets('la section se masque sans clips', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        podcastClipsProvider('p1').overrideWith((ref) async => <ClipModel>[]),
      ],
      child: const MaterialApp(
          home: Scaffold(body: PodcastClipsSection(podcastId: 'p1'))),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('podcast_clips_section')), findsNothing);
  });

  testWidgets('la section affiche vignettes et badge', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        podcastClipsProvider('p1')
            .overrideWith((ref) async => [_clip()]),
      ],
      child: const MaterialApp(
          home: Scaffold(body: PodcastClipsSection(podcastId: 'p1'))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('CLIPS'), findsOneWidget);
    expect(find.byType(ClipThumbCard), findsOneWidget);
    expect(find.text('Vidéo'), findsOneWidget);
  });
}
