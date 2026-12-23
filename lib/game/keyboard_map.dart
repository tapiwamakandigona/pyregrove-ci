// game/keyboard_map.dart — which keyboard keys mean what (pure, testable).
//
// P1-04-AK, the Up overlap (owner decision 6: "On the keyboard, Up and W
// stay jump keys"): Up and W are BOTH a jump key and the dash's up-aim.
//   * Pressing Up/W jumps, exactly as before (an edge, like Space).
//   * Holding Up/W at the moment the dash key fires aims that dash up
//     (diagonally up with Left/Right held). Holding Down/S aims it down.
//   * Space jumps but never aims, so a player who jumps with Space and
//     dashes with Shift always gets the flat dash they had before.
// So "Up + dash" on the ground is jump + up-dash, and in the air it is an
// up-dash. To dash flat after an Up-jump, let go of Up first or jump with
// Space. The dash key itself (Shift / L) never jumps.
import 'package:flutter/services.dart';

final Set<LogicalKeyboardKey> kJumpKeys = {
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.keyW,
  LogicalKeyboardKey.arrowUp,
};

final Set<LogicalKeyboardKey> kAimUpKeys = {
  LogicalKeyboardKey.keyW,
  LogicalKeyboardKey.arrowUp,
};

final Set<LogicalKeyboardKey> kDownKeys = {
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.keyS,
};

final Set<LogicalKeyboardKey> kDashKeys = {
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.keyL,
};

bool isJumpKey(LogicalKeyboardKey k) => kJumpKeys.contains(k);
bool isDashKey(LogicalKeyboardKey k) => kDashKeys.contains(k);

/// Dash aim from the keys held right now: -1 up, 1 down, 0 level (both or
/// neither cancel out).
double keyboardAimY(Set<LogicalKeyboardKey> held) =>
    (held.any(kDownKeys.contains) ? 1.0 : 0.0) -
    (held.any(kAimUpKeys.contains) ? 1.0 : 0.0);
