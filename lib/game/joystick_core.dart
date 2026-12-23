// game/joystick_core.dart — P1-09-AK: the on-screen joystick's brain.
// Pure Dart (no Flame), so the mapping is headless-testable.
//
// The stick feeds exactly the intents the arrow buttons feed (left, right,
// down) plus the dash aim that the arrows cannot give (P1-04-AK deferred
// touch aiming to this step):
//   * Inside the dead zone (kJoystickDeadZone of the radius) nothing is
//     pressed, so a resting thumb never walks.
//   * Outside it the deflection snaps to one of 8 directions (45-degree
//     sectors). Any direction with a left/right part moves (dirX = +-1).
//   * Straight down (the bottom sector only) holds Down, exactly like the
//     down chevron: duck, slide, drop through. A down-diagonal moves and
//     aims a dash down but never holds Down, so running diagonally never
//     ducks by accident.
//   * Up never jumps (jump stays a button); up and the up-diagonals only
//     aim the dash.
import 'dart:math' as math;

/// Knob travel in view units (the base ring is twice this across).
const double kJoystickRadius = 26.0;

/// Fraction of [kJoystickRadius] that counts as "centred".
const double kJoystickDeadZone = 0.25;

/// sin(22.5 deg): an axis counts when its share of the deflection is at
/// least this, which splits the circle into 8 equal 45-degree sectors.
const double kJoystickAxisShare = 0.38268343236508984;

/// What the stick says this frame.
class JoystickIntent {
  final double dirX; // -1, 0, 1
  final bool down; // held, like the down chevron
  final double aimY; // dash aim: -1 up, 0 level, 1 down
  const JoystickIntent(this.dirX, this.down, this.aimY);

  static const none = JoystickIntent(0, false, 0);

  @override
  bool operator ==(Object other) =>
      other is JoystickIntent &&
      other.dirX == dirX &&
      other.down == down &&
      other.aimY == aimY;

  @override
  int get hashCode => Object.hash(dirX, down, aimY);

  @override
  String toString() => 'JoystickIntent(dirX: $dirX, down: $down, aimY: $aimY)';
}

/// Map a knob offset ([dx], [dy] in view units, y down) to intents.
JoystickIntent joystickIntent(
  double dx,
  double dy, {
  double radius = kJoystickRadius,
}) {
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < kJoystickDeadZone * radius || len == 0) return JoystickIntent.none;
  final nx = dx / len, ny = dy / len;
  final dirX = nx >= kJoystickAxisShare
      ? 1.0
      : (nx <= -kJoystickAxisShare ? -1.0 : 0.0);
  final aimY = ny >= kJoystickAxisShare
      ? 1.0
      : (ny <= -kJoystickAxisShare ? -1.0 : 0.0);
  return JoystickIntent(dirX, aimY > 0 && dirX == 0, aimY);
}

/// One-finger stick state: which pointer owns it and where the knob is.
class JoystickCore {
  final double radius;
  JoystickCore({this.radius = kJoystickRadius});

  int? _pointer;
  double knobX = 0, knobY = 0; // clamped to [radius]

  bool get active => _pointer != null;

  /// A finger lands (or moves) at ([dx], [dy]) from the centre. Only the
  /// finger that grabbed the stick steers it.
  void press(int pointer, double dx, double dy) {
    _pointer ??= pointer;
    if (_pointer != pointer) return;
    final len = math.sqrt(dx * dx + dy * dy);
    final k = len > radius ? radius / len : 1.0;
    knobX = dx * k;
    knobY = dy * k;
  }

  /// The owning finger lifts: the knob springs back to centre.
  void release(int pointer) {
    if (_pointer != pointer) return;
    _pointer = null;
    knobX = 0;
    knobY = 0;
  }

  JoystickIntent get intent => active
      ? joystickIntent(knobX, knobY, radius: radius)
      : JoystickIntent.none;
}
