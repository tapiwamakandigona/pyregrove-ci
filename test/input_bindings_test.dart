// input_bindings_test.dart — P1-11-AK: keyboard and pad bindings can be
// changed and are saved; a rebound key fires its intent; defaults restore.
import 'dart:convert';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:gamepads/gamepads.dart' show GamepadButton;
import 'package:pyregrove/audio/settings.dart';
import 'package:pyregrove/game/gamepad_input.dart';
import 'package:pyregrove/game/gamepad_map.dart';
import 'package:pyregrove/game/input_bindings.dart';
import 'package:pyregrove/game/keyboard_map.dart';

void main() {
  test('defaults equal the shipped maps', () {
    final b = InputBindings.defaults();
    expect(b.keys[KeyVerb.jump]!.toSet(), kJumpKeys);
    expect(b.keys[KeyVerb.dash]!.toSet(), kDashKeys);
    expect(b.keys[KeyVerb.down]!.toSet(), kDownKeys);
    for (final v in PadVerb.values) {
      expect(b.pad[v], kDefaultPadBindings[v]);
    }
    expect(b.isDefault, isTrue);
    expect(b.toJson(), isEmpty, reason: 'untouched players save nothing new');
  });

  test('save round-trip through settings JSON (keyboard and pad)', () {
    final s = AudioSettings();
    s.bindings.rebindKey(KeyVerb.attack, LogicalKeyboardKey.keyF);
    s.bindings.rebindPad(PadVerb.jump, GamepadButton.leftTrigger);
    final text = jsonEncode(s.toJson());
    final back = AudioSettings.fromJson(
      jsonDecode(text) as Map<String, dynamic>,
    );
    expect(back.bindings.keys[KeyVerb.attack], [LogicalKeyboardKey.keyF]);
    expect(back.bindings.pad[PadVerb.jump], [GamepadButton.leftTrigger]);
    expect(back.bindings.keys[KeyVerb.jump]!.toSet(), kJumpKeys);
    // Older files without the key load defaults.
    expect(AudioSettings.fromJson({}).bindings.isDefault, isTrue);
    // Junk is tolerated.
    expect(
      InputBindings.fromJson({
        'keys': {
          'jump': ['x', null],
        },
        'pad': 5,
      }).keys[KeyVerb.jump]!.toSet(),
      kJumpKeys,
    );
  });

  test('a rebound key fires its intent and the old key no longer does', () {
    final b = InputBindings.defaults()
      ..rebindKey(KeyVerb.jump, LogicalKeyboardKey.keyZ);
    expect(b.keyIs(KeyVerb.jump, LogicalKeyboardKey.keyZ), isTrue);
    expect(b.keyIs(KeyVerb.jump, LogicalKeyboardKey.space), isFalse);
    expect(b.anyHeld(KeyVerb.jump, {LogicalKeyboardKey.keyZ}), isTrue);
    b.rebindKey(KeyVerb.down, LogicalKeyboardKey.keyN);
    expect(b.aimY({LogicalKeyboardKey.keyN}), 1);
    expect(b.aimY({LogicalKeyboardKey.keyS}), 0);
  });

  test('conflicts swap so every verb keeps a binding', () {
    final b = InputBindings.defaults();
    final lost = b.rebindKey(KeyVerb.attack, LogicalKeyboardKey.keyK);
    expect(lost, KeyVerb.throwItem);
    expect(b.keys[KeyVerb.attack], [LogicalKeyboardKey.keyK]);
    expect(b.keys[KeyVerb.throwItem], contains(LogicalKeyboardKey.keyJ));
    expect(b.keys[KeyVerb.throwItem], isNot(contains(LogicalKeyboardKey.keyK)));
    for (final v in KeyVerb.values) {
      expect(b.keys[v], isNotEmpty, reason: v.name);
    }
    // Jump and Aim up share Up/W by design: not a conflict.
    expect(b.rebindKey(KeyVerb.aimUp, LogicalKeyboardKey.space), isNull);
    expect(b.keyIs(KeyVerb.jump, LogicalKeyboardKey.space), isTrue);
  });

  test('pad rebinding: swap, D-pad refused, live core fires new verb', () {
    final b = InputBindings.defaults();
    PadVerb? swapped;
    expect(
      b.rebindPad(PadVerb.attack, GamepadButton.a, swapped: (v) => swapped = v),
      isTrue,
    );
    expect(swapped, PadVerb.jump);
    expect(b.pad[PadVerb.jump], [GamepadButton.x]);
    expect(b.rebindPad(PadVerb.jump, GamepadButton.dpadUp), isFalse);
    expect(b.pad[PadVerb.jump], [GamepadButton.x]);
    final core = GamepadCore();
    b.applyTo(core);
    GamepadInput.feed(core, GamepadButton.a, null, 1);
    expect(core.takeEdges(), {PadVerb.attack});
  });

  test('defaults restore', () {
    final b = InputBindings.defaults()
      ..rebindKey(KeyVerb.left, LogicalKeyboardKey.keyH)
      ..rebindPad(PadVerb.pause, GamepadButton.back);
    expect(b.isDefault, isFalse);
    b.restoreDefaults();
    expect(b.isDefault, isTrue);
    expect(b.toJson(), isEmpty);
  });

  // Only Jump and Aim up may share a key (owner decision 6).
  void expectNoStrayOverlap(InputBindings b, String why) {
    for (final x in KeyVerb.values) {
      expect(b.keys[x], isNotEmpty, reason: '$why: ${x.name} unbound');
      for (final y in KeyVerb.values) {
        if (x.index >= y.index) continue;
        if ({x, y}.containsAll({KeyVerb.jump, KeyVerb.aimUp})) continue;
        final both = b.keys[x]!.toSet().intersection(b.keys[y]!.toSet());
        expect(both, isEmpty, reason: '$why: ${x.name}/${y.name} share $both');
      }
    }
  }

  test('regression: a swap never hands over a key Aim up still owns', () {
    final b = InputBindings.defaults()
      ..rebindKey(KeyVerb.jump, LogicalKeyboardKey.arrowUp)
      ..rebindKey(KeyVerb.attack, LogicalKeyboardKey.keyF);
    final lost = b.rebindKey(KeyVerb.jump, LogicalKeyboardKey.keyF);
    expect(lost, KeyVerb.attack);
    expect(b.keys[KeyVerb.jump], [LogicalKeyboardKey.keyF]);
    expect(b.keys[KeyVerb.attack], isNot(contains(LogicalKeyboardKey.arrowUp)));
    expect(b.keys[KeyVerb.aimUp], contains(LogicalKeyboardKey.arrowUp));
    expectNoStrayOverlap(b, 'jump->Up, attack->F, jump->F');
  });

  test(
    'random rebind sequences keep every verb bound with no stray overlap',
    () {
      final pool = [
        ...{for (final l in kDefaultKeyBindings.values) ...l},
        LogicalKeyboardKey.keyF,
        LogicalKeyboardKey.keyZ,
      ];
      var seed = 7;
      int next(int n) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % n;
      for (var run = 0; run < 200; run++) {
        final b = InputBindings.defaults();
        final steps = <String>[];
        for (var i = 0; i < 12; i++) {
          final v = KeyVerb.values[next(KeyVerb.values.length)];
          final k = pool[next(pool.length)];
          steps.add('${v.name}->${k.keyLabel}');
          b.rebindKey(v, k);
          expectNoStrayOverlap(b, steps.join(', '));
        }
      }
    },
  );
}
