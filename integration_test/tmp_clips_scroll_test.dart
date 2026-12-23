import 'package:bko_app/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> wait(WidgetTester t, int ms) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('scroll clips', (t) async {
    app.main();
    await wait(t, 8000);
    if (find.text('Passer').evaluate().isNotEmpty) {
      await t.tap(find.text('Passer').first);
      await wait(t, 3000);
    }
    for (var i = 0; i < 60 && find.byKey(const ValueKey('audio-tab-2')).evaluate().isEmpty; i++) {
      await wait(t, 1000);
    }
    await t.tap(find.byKey(const ValueKey('audio-tab-2')));
    await wait(t, 9000);
    final pager = find.byKey(const Key('clips_vertical_pager'));
    // 3 défilements rapides (2,5 s), puis attente longue, puis 3 autres
    for (final pause in [2500, 2500, 2500, 9000, 2500, 2500]) {
      debugPrint('TMPDBG ${DateTime.now().toIso8601String().substring(14,23)} DRAG');
      await t.drag(pager, const Offset(0, -500));
      await wait(t, pause);
    }
    // laisse tourner pour voir la boucle
    await wait(t, 22000);
    // aller dans le fond puis retour
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await wait(t, 3000);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await wait(t, 12000);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
