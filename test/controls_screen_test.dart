// controls_screen_test.dart — P1-10-AK: Pause -> Controls lists every verb
// for touch, keyboard and pad, and passes the overflow sweep at 1.3x text.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:gamepads/gamepads.dart' show GamepadButton;
import 'package:pyregrove/game/gamepad_map.dart';
import 'package:pyregrove/game/keyboard_map.dart';
import 'package:pyregrove/ui/controls_screen.dart';
import 'package:pyregrove/ui/game_screen.dart';

const _verbs = [
  'Move',
  'Jump',
  'Dash',
  'Aim dash',
  'Duck / slide / drop',
  'Attack',
  'Throw',
  'Spell',
  'Pause',
];

Widget _pauseHost() => MaterialApp(
  home: Builder(
    builder: (context) => PauseOverlay(
      onResume: () {},
      onLeave: () {},
      onRestart: () {},
      onControls: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ControlsScreen())),
    ),
  ),
);

void main() {
  test('every verb has a touch, keyboard and pad binding', () {
    final rows = controlRows();
    expect(rows.map((r) => r.verb).toList(), _verbs);
    for (final r in rows) {
      expect(r.touch, isNotEmpty, reason: r.verb);
      expect(r.keys, isNotEmpty, reason: r.verb);
      expect(r.pad, isNotEmpty, reason: r.verb);
    }
  });

  test('keyboard and pad glyphs match the default maps', () {
    final row = {for (final r in controlRows()) r.verb: r};
    for (final k in kJumpKeys) {
      expect(row['Jump']!.keys, contains(keyGlyph(k)));
    }
    for (final k in kDashKeys) {
      expect(row['Dash']!.keys, contains(keyGlyph(k)));
    }
    expect(row['Jump']!.pad, [
      for (final b in kDefaultPadBindings[PadVerb.jump]!) padGlyph(b),
    ]);
    expect(row['Attack']!.pad, contains(padGlyph(GamepadButton.rightTrigger)));
    expect(row['Pause']!.keys, [keyGlyph(LogicalKeyboardKey.escape)]);
    // Up never jumps on a pad (owner decision 6).
    expect(row['Jump']!.pad, isNot(contains('D↑')));
  });

  testWidgets('Controls opens from pause and lists every verb', (tester) async {
    await tester.pumpWidget(_pauseHost());
    await tester.pump(const Duration(milliseconds: 600));
    double y(String t) => tester.getCenter(find.text(t)).dy;
    expect(y('Restart level'), lessThan(y('Controls')));
    expect(y('Controls'), lessThan(y('Leave level')));
    await tester.tap(find.text('Controls'));
    await tester.pumpAndSettle();
    expect(find.byType(ControlsScreen), findsOneWidget);
    for (final v in _verbs) {
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('controls-row-$v')),
        80,
      );
      expect(find.text(v), findsOneWidget);
    }
    expect(find.byType(ControlGlyph), findsWidgets);
  });

  testWidgets('pause without onControls hides the button', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PauseOverlay(onResume: () {}, onLeave: () {}),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Controls'), findsNothing);
  });

  for (final size in const [Size(320, 568), Size(568, 320)]) {
    testWidgets(
      'overflow sweep ${size.width.toInt()}x${size.height.toInt()} at 1.3x',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const ControlsScreen(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.fling(find.byType(ListView), const Offset(0, -2000), 3000);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
