// P1-04-AK: the keyboard's Up overlap, pinned. Up and W stay jump keys
// (owner decision 6) AND aim the dash up while held; Space jumps without
// aiming; Down/S aim down. lib/game/keyboard_map.dart has the full rule.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/keyboard_map.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/tuning.dart';

const up = LogicalKeyboardKey.arrowUp;
const w = LogicalKeyboardKey.keyW;
const space = LogicalKeyboardKey.space;
const down = LogicalKeyboardKey.arrowDown;
const s = LogicalKeyboardKey.keyS;
const shift = LogicalKeyboardKey.shiftLeft;
const right = LogicalKeyboardKey.arrowRight;

void main() {
  test('Up, W and Space are jump keys; the dash keys are not', () {
    expect(isJumpKey(up), isTrue);
    expect(isJumpKey(w), isTrue);
    expect(isJumpKey(space), isTrue);
    expect(isJumpKey(shift), isFalse);
    expect(isDashKey(shift), isTrue);
    expect(isDashKey(LogicalKeyboardKey.keyL), isTrue);
    expect(isDashKey(up), isFalse, reason: 'aiming never fires a dash');
  });

  test('held Up/W aim up, Down/S aim down, Space never aims', () {
    expect(keyboardAimY({up}), -1);
    expect(keyboardAimY({w, right}), -1);
    expect(keyboardAimY({down}), 1);
    expect(keyboardAimY({s}), 1);
    expect(keyboardAimY({space}), 0);
    expect(keyboardAimY({space, shift, right}), 0);
    expect(keyboardAimY({up, down}), 0, reason: 'opposites cancel');
    expect(keyboardAimY(<LogicalKeyboardKey>{}), 0);
  });

  group('the overlap in play', () {
    final l = LevelData.parse([
      for (var i = 0; i < 20; i++) '.' * 40,
      '${'.' * 10}P${'.' * 28}E',
      '#' * 40,
    ].join('\n'));
    const dt = 1 / 120;

    PlayerCore settle() {
      final c = PlayerCore(
        x: 10 * kTileSize + 2,
        y: 21 * kTileSize - 20,
        tileAt: l.tileAt,
      );
      for (var i = 0; i < 30; i++) {
        c.update(dt, InputIntent());
      }
      c.takeEvents();
      return c;
    }

    // What EmberGame builds from the keys on a frame (jump edge from a key
    // press, aim from the keys held).
    InputIntent frame(Set<LogicalKeyboardKey> held,
            {Set<LogicalKeyboardKey> pressed = const {}}) =>
        InputIntent()
          ..dirX = held.contains(right) ? 1 : 0
          ..jumpHeld = held.any(kJumpKeys.contains)
          ..jumpPressed = pressed.any(isJumpKey)
          ..rollPressed = pressed.any(isDashKey)
          ..aimY = keyboardAimY(held);

    test('pressing Up still jumps, exactly like Space', () {
      for (final key in [up, w, space]) {
        final c = settle();
        c.update(dt, frame({key}, pressed: {key}));
        expect(c.takeEvents(), contains(PlayerEvent.jumped),
            reason: '$key must jump');
      }
    });

    test('Up held + dash in the air = up-dash; Space held + dash = flat', () {
      for (final (key, rises) in [(up, true), (w, true), (space, false)]) {
        final c = settle();
        c.update(dt, frame({key}, pressed: {key}));
        for (var i = 0; i < 12; i++) {
          c.update(dt, frame({key}));
        }
        c.rollCooldown = 0;
        c.update(dt, frame({key, shift}, pressed: {shift}));
        expect(c.takeEvents(), contains(PlayerEvent.airDashed));
        if (rises) {
          expect(c.body.vy, lessThan(-100), reason: '$key aims the dash up');
          expect(c.body.vx, 0);
        } else {
          expect(c.body.vy, 0, reason: 'Space jumps but never aims');
          expect(c.body.vx.abs(), closeTo(kRollSpeed, 1));
        }
      }
    });

    test('Up + Right + dash = diagonal up-right', () {
      final c = settle();
      c.update(dt, frame({up}, pressed: {up}));
      c.update(dt, frame({up, right, shift}, pressed: {shift}));
      expect(c.takeEvents(), contains(PlayerEvent.airDashed));
      expect(c.body.vx, greaterThan(100));
      expect(c.body.vy, lessThan(-100));
    });
  });
}
