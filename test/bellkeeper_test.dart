import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pyregrove/ui/bellkeeper.dart';

void main() {
  testWidgets('Run, rescue Pip, fight, earn Moonweave and replay', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Bellkeeper()));
    Future<void> frames(int count) async {
      for (int i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await frames(5);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    final dynamic player = tester.state(find.byType(Bellkeeper));
    for (int i = 0; i < 300 && player.x < 3090; i++) {
      if (player.x > 1050 && i % 7 == 0) {
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
      }
      if (i == 8) await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      if (i == 16 || i == 49 || i == 62) {
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
      }
      if (i % 4 == 0) await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await frames(7);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    expect(player.rescue, isTrue);
    for (int i = 0; i < 50 && !player.won; i++) {
      final key = player.x < player.bx
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowLeft;
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await frames(6);
      await tester.sendKeyUpEvent(key);
    }
    expect(find.text('Replay · Mara'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getBool('bell.clear'), true);
    await tester.tap(find.text('Echo · jump twice'));
    await frames(2);
    expect(find.textContaining('Jump twice'), findsOneWidget);
  });

  testWidgets('Mara takes the canopy without releasing Pip', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Bellkeeper()));
    final dynamic player = tester.state(find.byType(Bellkeeper));
    Future<void> reach(int target) async {
      for (int i = 0; i < 240 && player.x < target; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(player.x, greaterThanOrEqualTo(target));
    }

    await tester.pump(const Duration(milliseconds: 80));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await reach(138);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    for (final marker in [220, 308, 458, 578]) {
      await reach(marker);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      if (marker == 308) {
        await reach(416);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      }
    }
    await reach(725);
    expect(player.secret, isTrue);
    await reach(1070);
    expect(player.rescue, isFalse);
    expect(player.strength, 3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
  });
}
