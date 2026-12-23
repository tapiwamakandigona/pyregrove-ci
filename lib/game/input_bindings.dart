// game/input_bindings.dart — P1-11-AK: the player's keyboard and gamepad
// bindings (pure Dart, headless-testable), saved in settings.
//
// Defaults are exactly the shipped maps (keyboard_map.dart, the keys
// EmberGame.onKeyEvent used to hard-code, and kDefaultPadBindings), so a
// player who never rebinds plays as before.
//
// Rebinding a verb gives it ONE key/button (the new one). Conflicts swap:
// if that key already belonged to another verb, that verb takes over the
// rebound verb's previous first key unless a third verb still owns it, so
// every verb always keeps at least one binding and only Jump/Aim up share. Jump and Aim up deliberately share Up/W (owner decision 6),
// so that pair never counts as a conflict. D-pad buttons always move and
// aim and are never accepted for a pad verb.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:gamepads/gamepads.dart' show GamepadButton;

import 'gamepad_map.dart';
import 'keyboard_map.dart';

/// The keyboard verbs a key can be bound to.
enum KeyVerb {
  left,
  right,
  jump,
  aimUp,
  down,
  dash,
  attack,
  throwItem,
  spell,
  pause,
}

final Map<KeyVerb, List<LogicalKeyboardKey>> kDefaultKeyBindings = {
  KeyVerb.left: [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.keyA],
  KeyVerb.right: [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.keyD],
  KeyVerb.jump: kJumpKeys.toList(),
  KeyVerb.aimUp: kAimUpKeys.toList(),
  KeyVerb.down: kDownKeys.toList(),
  KeyVerb.dash: kDashKeys.toList(),
  KeyVerb.attack: [LogicalKeyboardKey.keyJ, LogicalKeyboardKey.keyX],
  KeyVerb.throwItem: [LogicalKeyboardKey.keyK, LogicalKeyboardKey.keyC],
  KeyVerb.spell: [LogicalKeyboardKey.keyQ, LogicalKeyboardKey.keyM],
  KeyVerb.pause: [LogicalKeyboardKey.escape],
};

bool _sharedByDesign(KeyVerb a, KeyVerb b) =>
    {a, b}.containsAll({KeyVerb.jump, KeyVerb.aimUp});

class InputBindings {
  final Map<KeyVerb, List<LogicalKeyboardKey>> keys;
  final Map<PadVerb, List<GamepadButton>> pad;

  InputBindings({
    Map<KeyVerb, List<LogicalKeyboardKey>>? keys,
    Map<PadVerb, List<GamepadButton>>? pad,
  }) : keys = {
         for (final v in KeyVerb.values)
           v: List.of(
             (keys ?? kDefaultKeyBindings)[v] ?? kDefaultKeyBindings[v]!,
           ),
       },
       pad = {
         for (final v in PadVerb.values)
           v: List.of(
             (pad ?? kDefaultPadBindings)[v] ?? kDefaultPadBindings[v]!,
           ),
       };

  factory InputBindings.defaults() => InputBindings();

  InputBindings copy() => InputBindings(keys: keys, pad: pad);

  bool get isDefault => _sameAs(InputBindings.defaults());

  bool _sameAs(InputBindings o) {
    for (final v in KeyVerb.values) {
      if (!_listEq(keys[v]!, o.keys[v]!)) return false;
    }
    for (final v in PadVerb.values) {
      if (!_listEq(pad[v]!, o.pad[v]!)) return false;
    }
    return true;
  }

  static bool _listEq<T>(List<T> a, List<T> b) =>
      a.length == b.length &&
      [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  // -- queries ----------------------------------------------------------------

  bool keyIs(KeyVerb v, LogicalKeyboardKey k) => keys[v]!.contains(k);
  bool anyHeld(KeyVerb v, Set<LogicalKeyboardKey> held) =>
      keys[v]!.any(held.contains);

  /// Same rule as keyboardAimY, with these bindings.
  double aimY(Set<LogicalKeyboardKey> held) =>
      (anyHeld(KeyVerb.down, held) ? 1.0 : 0.0) -
      (anyHeld(KeyVerb.aimUp, held) ? 1.0 : 0.0);

  // -- rebinding --------------------------------------------------------------

  /// Bind [v] to [k] alone. Returns the verb that lost [k] (a swap), or
  /// null when there was no conflict. The loser takes over [v]'s old first
  /// key when no other verb still owns it (Jump and Aim up share Up/W, so
  /// that key may not be free); otherwise it keeps its remaining keys, or,
  /// if it has none left, gets its first free default (then any free
  /// default). Only the Jump/Aim up pair ever shares a key.
  KeyVerb? rebindKey(KeyVerb v, LogicalKeyboardKey k) {
    final old = keys[v]!.isEmpty ? null : keys[v]!.first;
    keys[v] = [k];
    KeyVerb? swapped;
    for (final o in KeyVerb.values) {
      if (o == v || _sharedByDesign(o, v)) continue;
      if (!keys[o]!.remove(k)) continue;
      swapped = o;
      if (old != null && old != k && _freeFor(o, old)) {
        if (!keys[o]!.contains(old)) keys[o]!.insert(0, old);
      } else if (keys[o]!.isEmpty) {
        final spare = [
          ...kDefaultKeyBindings[o]!,
          for (final x in KeyVerb.values) ...kDefaultKeyBindings[x]!,
        ].where((c) => _freeFor(o, c));
        if (spare.isNotEmpty) keys[o]!.add(spare.first);
      }
    }
    return swapped;
  }

  /// No verb except [o] (and its by-design partner) owns [c].
  bool _freeFor(KeyVerb o, LogicalKeyboardKey c) => KeyVerb.values.every(
    (x) => x == o || _sharedByDesign(x, o) || !keys[x]!.contains(c),
  );

  /// Bind pad verb [v] to [b] alone (swap on conflict, like [rebindKey]).
  /// D-pad buttons are refused: returns false and changes nothing.
  bool rebindPad(
    PadVerb v,
    GamepadButton b, {
    void Function(PadVerb)? swapped,
  }) {
    if (kPadDirectionButtons.contains(b)) return false;
    final old = pad[v]!.isEmpty ? null : pad[v]!.first;
    for (final o in PadVerb.values) {
      if (o == v) continue;
      if (pad[o]!.remove(b)) {
        if (old != null && old != b && !pad[o]!.contains(old)) {
          pad[o]!.insert(0, old);
        }
        swapped?.call(o);
      }
    }
    pad[v] = [b];
    return true;
  }

  void restoreDefaults() {
    final d = InputBindings.defaults();
    keys
      ..clear()
      ..addAll(d.keys);
    pad
      ..clear()
      ..addAll(d.pad);
  }

  /// Copy the pad half into a live [GamepadCore].
  void applyTo(GamepadCore core) {
    core.bindings
      ..clear()
      ..addAll({for (final e in pad.entries) e.key: List.of(e.value)});
  }

  // -- persistence -----------------------------------------------------------

  /// Empty map when nothing differs from the defaults, so older settings
  /// files and untouched players stay byte-identical.
  Map<String, Object?> toJson() => isDefault
      ? const {}
      : {
          'keys': {
            for (final e in keys.entries)
              e.key.name: [for (final k in e.value) k.keyId],
          },
          'pad': {
            for (final e in pad.entries)
              e.key.name: [for (final b in e.value) b.name],
          },
        };

  /// Tolerant: unknown verbs/keys/buttons are dropped and any verb left
  /// with nothing falls back to its default.
  factory InputBindings.fromJson(Object? j) {
    if (j is! Map) return InputBindings.defaults();
    final keys = <KeyVerb, List<LogicalKeyboardKey>>{};
    final pad = <PadVerb, List<GamepadButton>>{};
    final jk = j['keys'];
    if (jk is Map) {
      for (final v in KeyVerb.values) {
        final raw = jk[v.name];
        if (raw is! List) continue;
        final ks = <LogicalKeyboardKey>[
          for (final id in raw)
            if (id is int)
              LogicalKeyboardKey.findKeyByKeyId(id) ?? LogicalKeyboardKey(id),
        ];
        if (ks.isNotEmpty) keys[v] = ks;
      }
    }
    final jp = j['pad'];
    if (jp is Map) {
      for (final v in PadVerb.values) {
        final raw = jp[v.name];
        if (raw is! List) continue;
        final bs = <GamepadButton>[
          for (final n in raw)
            for (final b in GamepadButton.values)
              if (b.name == n && !kPadDirectionButtons.contains(b)) b,
        ];
        if (bs.isNotEmpty) pad[v] = bs;
      }
    }
    return InputBindings(
      keys: {...kDefaultKeyBindings, ...keys},
      pad: {...kDefaultPadBindings, ...pad},
    );
  }
}
