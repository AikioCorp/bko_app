import 'dart:convert';
import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/features/home/widgets/interest_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> ep(String id, String show, String topic) => {
      'id': id,
      'title': 'Episode $id',
      'podcast': {
        'slug': show,
        'name': show,
        'category': {'slug': topic}
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final family in manifest) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts']) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('anonymous choices persist and rank nested recommendations', () async {
    final local = LocalDiscovery();
    await local.choose(['culture']);
    final ranked = local.rank([
      {'episode': ep('1', 'one', 'sport')},
      {'episode': ep('2', 'two', 'culture')},
      {'episode': ep('2', 'two', 'culture')},
    ]);
    expect(LocalDiscovery.episode(ranked.first)['id'], '2');
    expect(ranked.length, 2);
    final restored = LocalDiscovery();
    await restored.ready;
    expect(restored.dismissed, isTrue);
    expect(restored.interests, contains('culture'));
    local.dispose();
    restored.dispose();
  });

  test('listening retains topics from clicks and produces related episodes',
      () async {
    final local = LocalDiscovery();
    await local.record(ep('1', 'one', 'culture'));
    await local.record({
      'id': '1',
      'podcast': {'slug': 'one', 'name': 'one'}
    }, listened: true);
    expect(LocalDiscovery.topics(local.lastListened!), contains('culture'));
    final related = local.because([
      ep('1', 'one', 'culture'),
      ep('2', 'one', 'sport'),
      ep('3', 'three', 'culture'),
      ep('4', 'four', 'sport'),
    ], local.lastListened!);
    expect(related.map((e) => e['id']), containsAll(['2', '3']));
    expect(related.map((e) => e['id']), isNot(contains('1')));
    expect(related.map((e) => e['id']), isNot(contains('4')));
    final restored = LocalDiscovery();
    await restored.ready;
    expect(restored.lastListened?['id'], '1');
    local.dispose();
    restored.dispose();
  });

  test(
      'less of this genre works anonymously, persists and lowers similar topics',
      () async {
    final local = LocalDiscovery();
    await local.lessLike(ep('1', 'one', 'culture'));
    final ranked = local.rank([
      ep('2', 'two', 'culture'),
      ep('3', 'three', 'sport'),
      ep('4', 'one', 'sport'),
    ]);
    expect(ranked.map((e) => e['id']).toList(), ['3', '2']);
    final restored = LocalDiscovery();
    await restored.ready;
    expect(restored.allows(ep('5', 'one', 'sport')), isFalse);
    expect(restored.allows(ep('1', 'other', 'sport')), isFalse);
    local.dispose();
    restored.dispose();
  });

  test('concurrent first visit actions are not lost and history is bounded',
      () async {
    final local = LocalDiscovery();
    await Future.wait([
      local.choose(['culture']),
      local.record(ep('1', 'one', 'culture'), listened: true),
      local.lessLike(ep('2', 'two', 'sport'))
    ]);
    for (var i = 3; i < 50; i++) {
      await local.record(ep('$i', 'show', 'culture'));
    }
    final restored = LocalDiscovery();
    await restored.ready;
    expect(restored.dismissed, isTrue);
    expect(restored.interests, contains('culture'));
    expect(restored.lastListened?['id'], '1');
    expect(restored.allows(ep('2', 'two', 'sport')), isFalse);
    expect(restored.recent.length, 40);
    local.dispose();
    restored.dispose();
  });

  test('corrupt stored data does not prevent discovery', () async {
    SharedPreferences.setMockInitialValues({LocalDiscovery.storageKey: '{'});
    final local = LocalDiscovery();
    await local.ready;
    await local.choose(['sport']);
    expect(local.loaded, isTrue);
    expect(local.interests, contains('sport'));
    local.dispose();
  });

  for (final dark in [false, true]) {
    for (final scale in [1.0, 1.6]) {
      testWidgets('interest card ${dark ? 'dark' : 'light'} scale $scale',
          (tester) async {
        GoogleFonts.config.allowRuntimeFetching = false;
        final local = LocalDiscovery();
        await local.ready;
        final boundaryKey = GlobalKey();
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(ProviderScope(
            overrides: [
              localDiscoveryProvider.overrideWith((ref) => local),
            ],
            child: MaterialApp(
                theme: dark ? BkoTheme.darkTheme : BkoTheme.lightTheme,
                home: MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                    child: Scaffold(
                        body: RepaintBoundary(
                            key: boundaryKey,
                            child: const InterestPrompt(categories: [
                              {'name': 'Culture', 'slug': 'culture'},
                              {'name': 'Sport', 'slug': 'sport'},
                              {'name': 'Société', 'slug': 'societe'},
                              {'name': 'Sciences', 'slug': 'sciences'},
                              {'name': 'Histoires', 'slug': 'histoires'},
                              {'name': 'Musique', 'slug': 'musique'},
                            ])))))));
        await tester.pumpAndSettle();
        expect(find.text("Qu'est-ce qui t'intéresse ?"), findsOneWidget);
        expect(find.byType(ActionChip), findsNWidgets(6));
        expect(tester.takeException(), isNull);
        if (scale == 1) {
          await tester.runAsync(() async {
            final boundary = boundaryKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
            final picture = await boundary.toImage(pixelRatio: 2);
            final bytes =
                await picture.toByteData(format: ui.ImageByteFormat.png);
            await Directory('docs/design').create(recursive: true);
            await File(
                    'docs/design/local-interests-${dark ? 'dark' : 'light'}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            picture.dispose();
          });
        }
        await tester.tap(find.text('Culture'));
        await tester.pumpAndSettle();
        expect(find.byType(ActionChip), findsNothing);
        expect(local.interests, contains('culture'));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('close dismisses card without choosing an interest',
      (tester) async {
    final local = LocalDiscovery();
    await local.ready;
    await tester.pumpWidget(ProviderScope(
        overrides: [localDiscoveryProvider.overrideWith((ref) => local)],
        child: const MaterialApp(
            home: Scaffold(
                body: InterestPrompt(categories: [
          {'name': 'Sport', 'slug': 'sport'}
        ])))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Masquer les thèmes'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionChip), findsNothing);
    expect(local.interests, isEmpty);
    final restored = LocalDiscovery();
    await restored.ready;
    expect(restored.dismissed, isTrue);
    restored.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
