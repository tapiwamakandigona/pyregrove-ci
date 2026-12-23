// controls_rebinding_test.dart — P1-11-AK: Controls screen rebinding UI and
// a rebound key driving EmberGame's real keyboard handler.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gamepads/gamepads.dart' show GamepadButton;
import 'package:pyregrove/game/ember_game.dart';
import 'package:pyregrove/game/gamepad_input.dart';
import 'package:pyregrove/game/gamepad_map.dart';
import 'package:pyregrove/game/input_bindings.dart';
import 'package:pyregrove/ui/controls_screen.dart';

void main() {
  Future<(InputBindings, GamepadCore, List<InputBindings>)> pump(
    WidgetTester t,
  ) async {
    final b = InputBindings.defaults();
    final pad = GamepadCore();
    final saves = <InputBindings>[];
    await t.pumpWidget(
      MaterialApp(
        home: ControlsScreen(
          bindings: b,
          pad: pad,
          onSave: (x) async => saves.add(x.copy()),
        ),
      ),
    );
    return (b, pad, saves);
  }

  testWidgets('change a key: captured, shown, saved, conflict swaps', (
    t,
  ) async {
    final (b, _, saves) = await pump(t);
    final btn = find.byKey(const ValueKey('rebind-key-attack'));
    await t.scrollUntilVisible(btn, 200);
    await t.ensureVisible(btn);
    await t.pumpAndSettle();
    await t.tap(btn);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('rebind-capture')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.pumpAndSettle();
    expect(b.keys[KeyVerb.attack], [LogicalKeyboardKey.keyK]);
    expect(b.keys[KeyVerb.throwItem], contains(LogicalKeyboardKey.keyJ));
    expect(saves.last.keys[KeyVerb.attack], [LogicalKeyboardKey.keyK]);
    expect(find.textContaining('moved from Throw'), findsOneWidget);
    final row = controlRows(b).firstWhere((r) => r.verb == 'Attack');
    expect(row.keys, ['K']);
  });

  testWidgets('change a pad button through the live pad; D-pad refused', (
    t,
  ) async {
    final (b, pad, saves) = await pump(t);
    final btn = find.byKey(const ValueKey('rebind-pad-throwItem'));
    await t.scrollUntilVisible(btn, 200);
    await t.ensureVisible(btn);
    await t.pumpAndSettle();
    await t.tap(btn);
    await t.pumpAndSettle();
    GamepadInput.feed(pad, GamepadButton.leftTrigger, null, 1);
    await t.pumpAndSettle();
    expect(b.pad[PadVerb.throwItem], [GamepadButton.leftTrigger]);
    expect(pad.takeEdges(), isEmpty, reason: 'capture never fires a verb');
    GamepadInput.feed(pad, GamepadButton.leftTrigger, null, 0);
    GamepadInput.feed(pad, GamepadButton.leftTrigger, null, 1);
    expect(pad.takeEdges(), {PadVerb.throwItem}, reason: 'live pad updated');
    expect(saves, isNotEmpty);
    await t.tap(btn);
    await t.pumpAndSettle();
    GamepadInput.feed(pad, GamepadButton.dpadUp, null, 1);
    await t.pumpAndSettle();
    expect(b.pad[PadVerb.throwItem], [GamepadButton.leftTrigger]);
    expect(find.textContaining('D-pad'), findsOneWidget);
  });

  testWidgets('restore defaults and accessible targets', (t) async {
    final sem = t.ensureSemantics();
    final (b, _, saves) = await pump(t);
    b.rebindKey(KeyVerb.jump, LogicalKeyboardKey.keyZ);
    final restore = find.byKey(const ValueKey('rebind-restore'));
    await t.scrollUntilVisible(restore, 200);
    await t.ensureVisible(restore);
    await t.pumpAndSettle();
    expect(t.getSize(restore).height, greaterThanOrEqualTo(48));
    await t.tap(restore);
    await t.pumpAndSettle();
    expect(b.isDefault, isTrue);
    expect(saves.last.isDefault, isTrue);
    final jump = find.byKey(const ValueKey('rebind-key-jump'));
    await t.scrollUntilVisible(jump, -200);
    await t.ensureVisible(jump);
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Change Jump'), findsWidgets);
    sem.dispose();
  });

  testWidgets('rebinding rows fit 568x320 and 320x568 at 1.3x text', (t) async {
    for (final size in const [Size(568, 320), Size(320, 568)]) {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: const TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            home: ControlsScreen(
              bindings: InputBindings.defaults(),
              pad: GamepadCore(),
              onSave: (_) async {},
            ),
          ),
        ),
      );
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 30; i++) {
        await t.drag(list, const Offset(0, -150));
        await t.pump();
        expect(t.takeException(), isNull, reason: '$size');
      }
    }
    t.view.reset();
  });

  test('a rebound key fires its intent in EmberGame', () {
    final b = InputBindings.defaults()
      ..rebindKey(KeyVerb.jump, LogicalKeyboardKey.keyZ);
    final g = EmberGame(levelId: 'w1_l1', bindingsOverride: b);
    const z = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyZ,
      logicalKey: LogicalKeyboardKey.keyZ,
      timeStamp: Duration.zero,
    );
    g.onKeyEvent(z, {LogicalKeyboardKey.keyZ});
    expect(g.debugKeyJumpEdge, isTrue);
    final g2 = EmberGame(levelId: 'w1_l1', bindingsOverride: b);
    const sp = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.space,
      logicalKey: LogicalKeyboardKey.space,
      timeStamp: Duration.zero,
    );
    g2.onKeyEvent(sp, {LogicalKeyboardKey.space});
    expect(g2.debugKeyJumpEdge, isFalse, reason: 'old key no longer jumps');
  });
}
