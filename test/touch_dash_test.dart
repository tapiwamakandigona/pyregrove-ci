// P1-04-AK: on touch the dash stays exactly the flat horizontal burst it
// was before the 8-way dash. Touch has no up-aim yet (that waits for the
// joystick step, P1-09), and holding the Down chevron while tapping dash
// must not turn it into a down-dash.
import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/game/components/hud.dart';
import 'package:pyregrove/game/ember_game.dart';
import 'package:pyregrove/game/tuning.dart';
import 'package:pyregrove/ui/app_state.dart';

Future<EmberGame> bootGame() async {
  AppState.diskWrites = false;
  AppState.init(store: SaveStore(), save: SaveData(tutorialSeen: true));
  final game = EmberGame(levelId: 'w1_l1', seedOverride: 42);
  game.onGameResize(Vector2(800, 450));
  await game.onLoad();
  game.mount();
  await game.ready();
  game.update(0);
  return game;
}

HudHoldButton dashButton(EmberGame game) => game.camera.viewport.children
    .whereType<HudHoldButton>()
    .firstWhere((b) => b.iconPath == 'hud/icon_dash.png');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final holdDown in [false, true]) {
    test('touch air dash is flat${holdDown ? ' with Down held' : ''}',
        () async {
      final game = await bootGame();
      final p = game.session.player;
      p.body
        ..y -= 120
        ..vx = 0
        ..vy = 0
        ..onGround = false;
      p.wasOnGround = false;
      game.touchRight = true;
      game.touchDown = holdDown;
      dashButton(game).onPressed();
      game.update(1 / 60);
      expect(p.airDashing, isTrue);
      final speed = p.rollSpeed;
      expect(p.body.vy, 0, reason: 'the touch dash never aims up or down');
      expect(p.body.vx, closeTo(speed, 0.01));
      expect(speed, anyOf(kRollSpeed, kSteadyDashSpeed));
    });
  }

  test('touch ground dash is the same ground roll', () async {
    final game = await bootGame();
    final p = game.session.player;
    for (var i = 0; i < 30; i++) {
      game.update(1 / 60);
    }
    expect(p.body.onGround, isTrue);
    dashButton(game).onPressed();
    game.update(1 / 60);
    expect(p.rolling, isTrue);
    expect(p.airDashing, isFalse);
    expect(p.body.vy, 0);
  });
}
