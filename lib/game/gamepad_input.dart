// game/gamepad_input.dart — P1-06-AK: the gamepads plugin feeding the one
// shared GamepadCore (gamepad_map.dart). Started once from main(); widget
// tests never start it, so no platform channel is touched headless. If the
// plugin is missing on a platform, the game simply has no pad input.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gamepads/gamepads.dart';

import 'gamepad_map.dart';

class GamepadInput {
  GamepadInput._();
  static final GamepadInput instance = GamepadInput._();

  final GamepadCore core = GamepadCore();
  StreamSubscription<NormalizedGamepadEvent>? _events;
  StreamSubscription<GamepadConnectionEvent>? _gone;

  bool get started => _events != null;

  /// Begin listening. Safe to call more than once; never throws.
  void start() {
    if (started) return;
    try {
      _events = Gamepads.normalizedEvents.listen(
        handle,
        onError: (Object e) => debugPrint('gamepads: $e'),
      );
      _gone = Gamepads.onDisconnected.listen(
        (_) => core.reset(),
        onError: (Object e) => debugPrint('gamepads: $e'),
      );
    } catch (e) {
      debugPrint('gamepads unavailable: $e');
    }
  }

  /// Feed one normalized event to the core.
  void handle(NormalizedGamepadEvent e) => feed(core, e.button, e.axis, e.value);

  /// Pure routing, for tests: a button or an axis event into [core].
  static void feed(
    GamepadCore core,
    GamepadButton? button,
    GamepadAxis? axis,
    double value,
  ) {
    if (button != null) core.button(button, value);
    if (axis != null) core.axis(axis, value);
  }

  Future<void> stop() async {
    await _events?.cancel();
    await _gone?.cancel();
    _events = null;
    _gone = null;
  }
}
