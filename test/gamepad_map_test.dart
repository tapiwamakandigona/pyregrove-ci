// P1-06-AK gamepad mapping (owner decision 6). Headless: pad events go into
// GamepadCore and come out as the same intents the keyboard gives. The
// plugin itself can't run headless; on-device behaviour is ASSUMED.
//
// Pinned mapping: left stick and D-pad move and aim (8-way dash aim); A
// jumps, X / RT attack, B / RB dash, Y throws, LB casts the spell, Start
// pauses. Up never jumps on a pad (stick or D-pad); on the keyboard Up and W
// stay jump keys.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gamepads/gamepads.dart';
import 'package:pyregrove/game/gamepad_input.dart';
import 'package:pyregrove/game/gamepad_map.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/keyboard_map.dart';

/// Feed events, then read one frame into a fresh InputIntent.
InputIntent intentOf(GamepadCore pad) {
  final i = InputIntent();
  pad.frame(pad.takeEdges()).applyTo(i);
  return i;
}

/// The keyboard's intent for [held] keys with [pressed] keys going down
/// this frame (mirrors EmberGame.onKeyEvent/update, from keyboard_map).
InputIntent keyboardIntent(
  Set<LogicalKeyboardKey> held, [
  Set<LogicalKeyboardKey> pressed = const {},
]) {
  final right = held.contains(LogicalKeyboardKey.keyD) ||
      held.contains(LogicalKeyboardKey.arrowRight);
  final left = held.contains(LogicalKeyboardKey.keyA) ||
      held.contains(LogicalKeyboardKey.arrowLeft);
  return InputIntent()
    ..dirX = (right ? 1.0 : 0.0) - (left ? 1.0 : 0.0)
    ..down = held.any(kDownKeys.contains)
    ..aimY = keyboardAimY(held)
    ..jumpHeld = held.any(kJumpKeys.contains)
    ..jumpPressed = pressed.any(isJumpKey)
    ..attackPressed = pressed.contains(LogicalKeyboardKey.keyJ)
    ..throwPressed = pressed.contains(LogicalKeyboardKey.keyK)
    ..throwHeld = held.contains(LogicalKeyboardKey.keyK)
    ..rollPressed = pressed.any(isDashKey);
}

Map<String, Object> view(InputIntent i) => {
      'dirX': i.dirX,
      'down': i.down,
      'aimY': i.aimY,
      'jumpHeld': i.jumpHeld,
      'jumpPressed': i.jumpPressed,
      'attackPressed': i.attackPressed,
      'throwPressed': i.throwPressed,
      'throwHeld': i.throwHeld,
      'rollPressed': i.rollPressed,
    };

void main() {
  const k = LogicalKeyboardKey.keyD;
  group('same intents as the keyboard', () {
    test('D-pad right + A = D + Space', () {
      final pad = GamepadCore()
        ..button(GamepadButton.dpadRight, 1)
        ..button(GamepadButton.a, 1);
      final kb = keyboardIntent(
        {k, LogicalKeyboardKey.space},
        {LogicalKeyboardKey.space},
      );
      expect(view(intentOf(pad)), view(kb));
    });

    test('left stick left + X = A(key) + J (attack)', () {
      final pad = GamepadCore()
        ..axis(GamepadAxis.leftStickX, -1)
        ..button(GamepadButton.x, 1);
      final kb = keyboardIntent(
        {LogicalKeyboardKey.keyA, LogicalKeyboardKey.keyJ},
        {LogicalKeyboardKey.keyJ},
      );
      expect(view(intentOf(pad)), view(kb));
    });

    test('B dashes like Shift, Y throws like K (held for the arc)', () {
      final pad = GamepadCore()
        ..button(GamepadButton.b, 1)
        ..button(GamepadButton.y, 1);
      final kb = keyboardIntent(
        {LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.keyK},
        {LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.keyK},
      );
      expect(view(intentOf(pad)), view(kb));
      // Next frame: still held, no new presses.
      expect(view(intentOf(pad)), view(
        keyboardIntent({LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.keyK}),
      ));
    });

    test('RB dashes and RT (analog, past half) attacks too', () {
      final pad = GamepadCore()
        ..button(GamepadButton.rightBumper, 1)
        ..axis(GamepadAxis.rightTrigger, 0.4);
      var i = intentOf(pad);
      expect(i.rollPressed, isTrue);
      expect(i.attackPressed, isFalse, reason: 'not past half yet');
      pad.axis(GamepadAxis.rightTrigger, 0.8);
      i = intentOf(pad);
      expect(i.attackPressed, isTrue);
      pad.axis(GamepadAxis.rightTrigger, 0.9);
      expect(intentOf(pad).attackPressed, isFalse, reason: 'one press');
    });

    test('D-pad down = Down/S (duck, drop, aim down)', () {
      final pad = GamepadCore()..button(GamepadButton.dpadDown, 1);
      expect(
        view(intentOf(pad)),
        view(keyboardIntent({LogicalKeyboardKey.keyS})),
      );
    });

    test('LB is the spell and Start pauses', () {
      final pad = GamepadCore()
        ..button(GamepadButton.leftBumper, 1)
        ..button(GamepadButton.start, 1);
      final f = pad.frame(pad.takeEdges());
      expect(f.spellPressed, isTrue);
      expect(f.pausePressed, isTrue);
    });
  });

  group('Up never jumps on a pad', () {
    test('D-pad up aims the dash up and never jumps', () {
      final pad = GamepadCore()..button(GamepadButton.dpadUp, 1);
      final i = intentOf(pad);
      expect(i.aimY, -1);
      expect(i.jumpPressed, isFalse);
      expect(i.jumpHeld, isFalse);
    });

    test('stick up (and up-diagonals) aims only', () {
      for (final x in [-0.7, 0.0, 0.7]) {
        final pad = GamepadCore()
          ..axis(GamepadAxis.leftStickX, x)
          ..axis(GamepadAxis.leftStickY, 0.9); // plugin: up = +1
        final i = intentOf(pad);
        expect(i.aimY, -1, reason: 'x=$x');
        expect(i.jumpPressed || i.jumpHeld, isFalse, reason: 'x=$x');
      }
    });

    test('while the keyboard keeps Up and W as jump keys', () {
      expect(isJumpKey(LogicalKeyboardKey.arrowUp), isTrue);
      expect(isJumpKey(LogicalKeyboardKey.keyW), isTrue);
    });

    test('the D-pad cannot be bound to a verb', () {
      final pad = GamepadCore(bindings: {
        PadVerb.jump: [GamepadButton.dpadUp],
      })
        ..button(GamepadButton.dpadUp, 1);
      expect(intentOf(pad).jumpPressed, isFalse);
    });
  });

  group('8-way stick, same snap as the touch joystick', () {
    test('dead zone: a resting thumb never walks', () {
      final pad = GamepadCore()
        ..axis(GamepadAxis.leftStickX, 0.2)
        ..axis(GamepadAxis.leftStickY, -0.1);
      final i = intentOf(pad);
      expect((i.dirX, i.down, i.aimY), (0.0, false, 0.0));
    });

    test('the 8 directions', () {
      const r = 0.70710678;
      final cases = <(double, double), (double, bool, double)>{
        (1, 0): (1, false, 0),
        (r, r): (1, false, -1), // up-right: move, aim up
        (0, 1): (0, false, -1), // up: aim only
        (-r, r): (-1, false, -1),
        (-1, 0): (-1, false, 0),
        (-r, -r): (-1, false, 1), // down-left: move, aim down, no duck
        (0, -1): (0, true, 1), // straight down holds Down
        (r, -r): (1, false, 1),
      };
      cases.forEach((stick, want) {
        final pad = GamepadCore()
          ..axis(GamepadAxis.leftStickX, stick.$1)
          ..axis(GamepadAxis.leftStickY, stick.$2);
        final i = intentOf(pad);
        expect((i.dirX, i.down, i.aimY), want, reason: '$stick');
      });
    });

    test('stick and D-pad add up and clamp', () {
      final pad = GamepadCore()
        ..axis(GamepadAxis.leftStickX, 1)
        ..button(GamepadButton.dpadRight, 1);
      expect(intentOf(pad).dirX, 1);
    });
  });

  group('state', () {
    test('a press is an edge once; release clears held', () {
      final pad = GamepadCore()..button(GamepadButton.a, 1);
      expect(intentOf(pad).jumpPressed, isTrue);
      expect(intentOf(pad).jumpPressed, isFalse);
      expect(intentOf(pad).jumpHeld, isTrue);
      pad.button(GamepadButton.a, 0);
      expect(intentOf(pad).jumpHeld, isFalse);
    });

    test('reset (a pad disconnected) releases everything', () {
      final pad = GamepadCore()
        ..button(GamepadButton.a, 1)
        ..axis(GamepadAxis.leftStickX, 1)
        ..reset();
      final i = intentOf(pad);
      expect((i.dirX, i.jumpHeld, i.jumpPressed), (0.0, false, false));
    });

    test('pad input adds to touch/keyboard input already in the intent', () {
      final i = InputIntent()
        ..dirX = 1
        ..jumpHeld = true;
      const PadFrame(dirX: 1, attackPressed: true).applyTo(i);
      expect((i.dirX, i.jumpHeld, i.attackPressed), (1.0, true, true));
    });

    test('plugin events route to the core (button vs axis)', () {
      final pad = GamepadCore();
      GamepadInput.feed(pad, GamepadButton.a, null, 1);
      GamepadInput.feed(pad, null, GamepadAxis.leftStickX, -1);
      final i = intentOf(pad);
      expect(i.jumpPressed, isTrue);
      expect(i.dirX, -1);
      expect(pad.seen, isTrue);
    });

    test('the pad is idle until the plugin starts (never in tests)', () {
      expect(GamepadInput.instance.started, isFalse);
      expect(GamepadInput.instance.core.seen, isFalse);
    });
  });
}
