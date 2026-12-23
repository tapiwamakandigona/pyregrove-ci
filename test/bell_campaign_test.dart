import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/ui/app_state.dart';
import 'package:pyregrove/ui/bellkeeper.dart';
import 'package:pyregrove/ui/bell_routes.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> playChapter(WidgetTester tester, int index) async {
  Future<void> step() async => tester.pump(const Duration(milliseconds: 40));
  final dynamic g = tester.state(find.byType(Bellkeeper));
  const right = LogicalKeyboardKey.arrowRight,
      left = LogicalKeyboardKey.arrowLeft;
  await tester.sendKeyDownEvent(right);
  final jumps = <int, List<int>>{
    0: [280, 742, 914],
    1: [138, 257, 475, 624, 960, 1082, 1243],
    2: [60, 210, 436, 560, 799],
    3: [145, 370, 522, 660, 803, 963, 1147, 1283],
    4: [74, 195, 358, 546, 681, 862],
  }[index]!;
  final end = g.fight ? 3040 : 3201;
  int jump = 0;
  for (int i = 0; i < 990 && g.x < end && !g.won; i++) {
    if (index == 0 && i == 19) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    }
    if (jump < jumps.length && g.x >= jumps[jump]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      jump++;
    }
    if (g.beyond && i % 21 == 0) {
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
    }
    if (i % 9 == 0) await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await step();
  }
  await tester.sendKeyUpEvent(right);
  expect(g.gatesOpen, true, reason: 'x=${g.x}, lit=${g.lit}, hp=${g.hp}');
  for (int i = 0; i < 110 && !g.won && !g.dawn; i++) {
    final dir = g.x < g.bx ? right : left;
    await tester.sendKeyDownEvent(dir);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    if (i % 5 == 0) await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await step();
    await step();
    await step();
    await tester.sendKeyUpEvent(dir);
  }
  if (index == 4) {
    expect(g.dawn, true);
    await tester.sendKeyDownEvent(left);
    for (int i = 0; i < 620 && !g.won; i++) {
      if (i % 8 == 0) await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await step();
    }
    await tester.sendKeyUpEvent(left);
    expect(g.calls, 2);
  }
  expect(g.won, true, reason: 'x=${g.x} boss=${g.boss} hp=${g.hp}');
}

void main() {
  testWidgets('One fresh Story save to dawn using Continue', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppState.diskWrites = false;
    final save = SaveData();
    AppState.init(store: SaveStore(), save: save);
    await tester.pumpWidget(const MaterialApp(home: Bellkeeper()));
    await tester.pump(const Duration(milliseconds: 80));
    for (int index = 0; index < 5; index++) {
      if (index > 0) {
        await tester.tap(find.text('Continue →'));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await playChapter(tester, index);
      expect(save.bellChapters, index + 1);
    }
    expect(save.coins, 260);
    await tester.tap(find.text('Chapters'));
    await tester.pump();
    expect(find.textContaining('Replay  '), findsNWidgets(5));
  });

  for (final level in [1, 2, 3, 4, 5]) {
    final index = level == 5 ? 1 : level;
    testWidgets('Playable route $level and wallet round trip', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final save = SaveData(bellChapters: level, bellPip: true, coins: 123);
      AppState.diskWrites = false;
      AppState.init(store: SaveStore(), save: save);
      await tester.pumpWidget(const MaterialApp(home: Bellkeeper()));
      Future<void> step() async =>
          tester.pump(const Duration(milliseconds: 40));
      await step();
      await step();
      await tester.tap(find.text(routes[index].name));
      await step();
      await playChapter(tester, index);
      final dynamic g = tester.state(find.byType(Bellkeeper));
      final restored = SaveData.fromJson(save.toJson());
      expect(restored.bellChapters, level == 5 ? 5 : index + 1);
      expect(
        restored.coins,
        level == 5
            ? 123
            : index == 4
            ? 223
            : 163,
      );
      expect(restored.bellPip, true);
      expect(restored.bellSparks[index], g.crests.length);
    });
  }
}
