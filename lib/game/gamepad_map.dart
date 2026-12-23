// game/gamepad_map.dart — P1-06-AK: what a gamepad means (pure Dart, so the
// mapping is headless-testable; the plugin glue is gamepad_input.dart).
//
// Owner decision 6: the D-pad and the left stick move and aim, and the
// face buttons jump, dash, attack and throw. On a gamepad Up never jumps.
//   * Left stick: the same 8-way snap as the on-screen joystick
//     (joystick_core.dart): any left/right part moves, straight down holds
//     Down (duck, slide, drop through), a down-diagonal moves and aims the
//     dash down without ducking, up and the up-diagonals only aim the dash.
//   * D-pad: Left/Right move, Down holds Down and aims down, Up only aims
//     the dash up. Stick and D-pad add up (clamped).
//   * Default buttons (Xbox names; PlayStation in brackets):
//       A (Cross)    jump          X (Square)   attack
//       B (Circle)   dash          Y (Triangle) throw
//       RB (R1)      dash          RT (R2)      attack
//       LB (L1)      spell         Start        pause
//     Bindings live in [GamepadCore.bindings] so they can be changed.
import 'package:gamepads/gamepads.dart' show GamepadAxis, GamepadButton;

import 'input_intent.dart';
import 'joystick_core.dart';

/// The verbs a button can be bound to.
enum PadVerb { jump, attack, dash, throwItem, spell, pause }

/// The default button for each verb (a verb may have several buttons).
const Map<PadVerb, List<GamepadButton>> kDefaultPadBindings = {
  PadVerb.jump: [GamepadButton.a],
  PadVerb.attack: [GamepadButton.x, GamepadButton.rightTrigger],
  PadVerb.dash: [GamepadButton.b, GamepadButton.rightBumper],
  PadVerb.throwItem: [GamepadButton.y],
  PadVerb.spell: [GamepadButton.leftBumper],
  PadVerb.pause: [GamepadButton.start],
};

/// Buttons that move or aim and can never be bound to a verb: the D-pad.
const Set<GamepadButton> kPadDirectionButtons = {
  GamepadButton.dpadUp,
  GamepadButton.dpadDown,
  GamepadButton.dpadLeft,
  GamepadButton.dpadRight,
};

/// Analog trigger travel that counts as a press.
const double kPadTriggerPress = 0.5;

/// Live state of the connected pads (merged) and the presses since the last
/// [takeEdges].
class GamepadCore {
  GamepadCore({Map<PadVerb, List<GamepadButton>>? bindings})
      : bindings = {
          for (final e in (bindings ?? kDefaultPadBindings).entries)
            e.key: List.of(e.value),
        };

  /// Verb -> buttons. D-pad buttons are ignored here (they always move).
  final Map<PadVerb, List<GamepadButton>> bindings;

  final Set<GamepadButton> _held = {};
  final Set<PadVerb> _edges = {};
  double stickX = 0, stickY = 0; // plugin convention: right / up = +1

  /// True once any pad has sent anything (the HUD may show pad hints).
  bool seen = false;

  bool isHeld(GamepadButton b) => _held.contains(b);

  /// P1-11-AK: while set (Controls -> Change), the next press goes here
  /// instead of firing a verb.
  void Function(GamepadButton)? onCapture;

  /// A button changed: [value] 0 released, anything else pressed.
  void button(GamepadButton b, double value) {
    seen = true;
    final down = value != 0;
    final capture = onCapture;
    if (down && capture != null && !_held.contains(b)) {
      _held.add(b);
      capture(b);
      return;
    }
    if (down && _held.add(b)) {
      for (final e in bindings.entries) {
        if (!kPadDirectionButtons.contains(b) && e.value.contains(b)) {
          _edges.add(e.key);
        }
      }
    } else if (!down) {
      _held.remove(b);
    }
  }

  /// An axis moved. Triggers act as buttons past [kPadTriggerPress].
  void axis(GamepadAxis a, double value) {
    seen = true;
    switch (a) {
      case GamepadAxis.leftStickX:
        stickX = value;
      case GamepadAxis.leftStickY:
        stickY = value;
      case GamepadAxis.leftTrigger:
        button(GamepadButton.leftTrigger, value >= kPadTriggerPress ? 1 : 0);
      case GamepadAxis.rightTrigger:
        button(GamepadButton.rightTrigger, value >= kPadTriggerPress ? 1 : 0);
      case GamepadAxis.rightStickX:
      case GamepadAxis.rightStickY:
        break;
    }
  }

  /// Whether any button bound to [v] is held.
  bool verbHeld(PadVerb v) => bindings[v]?.any(_held.contains) ?? false;

  /// The verbs pressed since the last call (each once).
  Set<PadVerb> takeEdges() {
    final out = Set.of(_edges);
    _edges.clear();
    return out;
  }

  /// Release everything (a pad disconnected, or the game lost focus).
  void reset() {
    _held.clear();
    _edges.clear();
    stickX = 0;
    stickY = 0;
  }

  /// What the pad says this frame, as movement intents.
  PadFrame frame(Set<PadVerb> edges) {
    final stick = joystickIntent(stickX, -stickY, radius: 1);
    final padX = (_held.contains(GamepadButton.dpadRight) ? 1.0 : 0.0) -
        (_held.contains(GamepadButton.dpadLeft) ? 1.0 : 0.0);
    final padDown = _held.contains(GamepadButton.dpadDown);
    final padAim = (padDown ? 1.0 : 0.0) -
        (_held.contains(GamepadButton.dpadUp) ? 1.0 : 0.0);
    return PadFrame(
      dirX: (padX + stick.dirX).clamp(-1.0, 1.0),
      down: padDown || stick.down,
      aimY: (padAim + stick.aimY).clamp(-1.0, 1.0),
      jumpHeld: verbHeld(PadVerb.jump),
      jumpPressed: edges.contains(PadVerb.jump),
      attackPressed: edges.contains(PadVerb.attack),
      rollPressed: edges.contains(PadVerb.dash),
      throwPressed: edges.contains(PadVerb.throwItem),
      throwHeld: verbHeld(PadVerb.throwItem),
      spellPressed: edges.contains(PadVerb.spell),
      pausePressed: edges.contains(PadVerb.pause),
    );
  }
}

/// One frame of pad intents.
class PadFrame {
  final double dirX, aimY;
  final bool down, jumpHeld, jumpPressed, attackPressed, rollPressed;
  final bool throwPressed, throwHeld, spellPressed, pausePressed;
  const PadFrame({
    this.dirX = 0,
    this.down = false,
    this.aimY = 0,
    this.jumpHeld = false,
    this.jumpPressed = false,
    this.attackPressed = false,
    this.rollPressed = false,
    this.throwPressed = false,
    this.throwHeld = false,
    this.spellPressed = false,
    this.pausePressed = false,
  });

  /// Merge into [i] (which already holds touch and keyboard input): the
  /// directions add up and clamp, the buttons OR in.
  void applyTo(InputIntent i) {
    i
      ..dirX = (i.dirX + dirX).clamp(-1.0, 1.0)
      ..down = i.down || down
      ..aimY = (i.aimY + aimY).clamp(-1.0, 1.0)
      ..jumpHeld = i.jumpHeld || jumpHeld
      ..jumpPressed = i.jumpPressed || jumpPressed
      ..attackPressed = i.attackPressed || attackPressed
      ..rollPressed = i.rollPressed || rollPressed
      ..throwPressed = i.throwPressed || throwPressed
      ..throwHeld = i.throwHeld || throwHeld;
  }
}
