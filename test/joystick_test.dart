// P1-09-AK: on-screen joystick option for touch (owner decision 5, no
// library). The stick must feed exactly the intents the arrows feed, with a
// pinned dead zone, persist as a setting, and bring the 8-way dash aim to
// touch (deferred here from P1-04-AK).
import 'dart:math' show cos, sin;
import 'dart:ui' show Offset, Rect;

import 'package:flame/components.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/audio/settings.dart';
import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/game/components/hud.dart';
import 'package:pyregrove/game/ember_game.dart';
import 'package:pyregrove/game/joystick_core.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/touch_layout.dart';
import 'package:pyregrove/ui/app_state.dart';

Future<EmberGame> bootGame({bool joystick = true, bool? mirrored}) async {
  AppState.diskWrites = false;
  AppState.init(store: SaveStore(), save: SaveData(tutorialSeen: true));
  final game = EmberGame(
    levelId: 'w1_l1',
    seedOverride: 42,
    joystickOverride: joystick,
    hudMirroredOverride: mirrored,
  );
  game.onGameResize(Vector2(800, 450));
  await game.onLoad();
  game.mount();
  await game.ready();
  game.update(0);
  return game;
}

Offset canvasPoint(double vx, double vy) =>
    Offset(vx * 800 / EmberGame.viewWidth, vy * 800 / EmberGame.viewWidth);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const r = kJoystickRadius;

  group('mapping (pure)', () {
    test('pinned: radius, dead zone and the 8 equal sectors', () {
      expect(kJoystickRadius, 26.0);
      expect(kJoystickDeadZone, 0.25);
      expect(kJoystickAxisShare, closeTo(0.3827, 1e-4)); // sin 22.5 deg
      // The base ring is a comfortable target (>= 48 dp on a 320 dp phone).
      expect(r * 2 * kSmallestPhoneDp / EmberGame.viewHeight,
          greaterThanOrEqualTo(48));
    });

    test('inside the dead zone nothing is pressed', () {
      for (final (dx, dy) in [(0.0, 0.0), (6.0, 0.0), (0.0, -6.4), (4.0, 4.0)]) {
        expect(joystickIntent(dx, dy), JoystickIntent.none, reason: '($dx,$dy)');
      }
      // Just outside it (0.25 * 26 = 6.5) the stick counts.
      expect(joystickIntent(6.6, 0).dirX, 1);
    });

    test('left and right give exactly what the arrows give', () {
      expect(joystickIntent(-r, 0), const JoystickIntent(-1, false, 0));
      expect(joystickIntent(r, 0), const JoystickIntent(1, false, 0));
    });

    test('straight down holds Down like the chevron; diagonals never do', () {
      expect(joystickIntent(0, r), const JoystickIntent(0, true, 1));
      expect(joystickIntent(r * 0.7, r * 0.7), const JoystickIntent(1, false, 1));
      expect(joystickIntent(-r * 0.7, r * 0.7),
          const JoystickIntent(-1, false, 1));
    });

    test('up only aims: never jumps, never holds Down', () {
      expect(joystickIntent(0, -r), const JoystickIntent(0, false, -1));
      expect(joystickIntent(r * 0.7, -r * 0.7),
          const JoystickIntent(1, false, -1));
    });

    test('all 8 directions, sector edges at 22.5 degrees', () {
      final seen = <JoystickIntent>{};
      for (var deg = 0; deg < 360; deg++) {
        final a = deg * 3.141592653589793 / 180;
        final j = joystickIntent(r * cos(a), r * sin(a));
        seen.add(j);
      }
      expect(seen.length, 8);
      // 20 degrees below horizontal is still plain right; 25 is diagonal.
      expect(joystickIntent(r * cos(0.349), r * sin(0.349)).aimY, 0);
      expect(joystickIntent(r * cos(0.436), r * sin(0.436)).aimY, 1);
    });

    test('the knob clamps to the ring, one finger owns it, release centres',
        () {
      final c = JoystickCore();
      c.press(1, 100, 0);
      expect(c.knobX, r);
      c.press(2, -100, 0); // a second finger is ignored
      expect(c.knobX, r);
      c.release(2);
      expect(c.active, isTrue);
      c.release(1);
      expect(c.active, isFalse);
      expect(c.intent, JoystickIntent.none);
      expect(c.knobX, 0);
    });
  });

  group('setting', () {
    test('persists, and old settings files load with the arrows', () {
      final s = AudioSettings(touchJoystick: true);
      expect(AudioSettings.fromJson(s.toJson()).touchJoystick, isTrue);
      expect(AudioSettings.fromJson({'musicVolume': 0.5}).touchJoystick,
          isFalse);
    });
  });

  group('in game', () {
    test('the joystick replaces the arrows and the chevron', () async {
      final game = await bootGame();
      final vp = game.camera.viewport.children;
      expect(vp.whereType<HudJoystick>().length, 1);
      final paths = vp.whereType<HudHoldButton>().map((b) => b.spritePath);
      expect(paths, isNot(contains('hud/btn_left.png')));
      expect(paths, isNot(contains('hud/btn_right.png')));
      expect(paths, isNot(contains('hud/btn_down.png')));
      final arrows = await bootGame(joystick: false);
      expect(arrows.camera.viewport.children.whereType<HudJoystick>(), isEmpty);
    });

    for (final mirrored in [false, true]) {
      test('its touch zone stays on screen and clear of every action button '
          '(mirrored: $mirrored)', () async {
        final game = await bootGame(mirrored: mirrored);
        final j = game.joystick!;
        final zone = Rect.fromCircle(
            center: Offset(j.position.x, j.position.y), radius: j.size.x / 2);
        expect(zone.left, greaterThanOrEqualTo(0));
        expect(zone.top, greaterThanOrEqualTo(0));
        expect(zone.right, lessThanOrEqualTo(EmberGame.viewWidth));
        expect(zone.bottom, lessThanOrEqualTo(EmberGame.viewHeight));
        for (final b
            in game.camera.viewport.children.whereType<HudHoldButton>()) {
          final br = Rect.fromLTWH(
              b.position.x, b.position.y, b.size.x, b.size.y);
          expect(zone.overlaps(br), isFalse, reason: b.spritePath);
        }
      });
    }

    test('a thumb pushed left walks the knight left (full tap routing)',
        () async {
      final game = await bootGame();
      for (var i = 0; i < 120; i++) {
        game.update(1 / 60);
      }
      final j = game.joystick!;
      final x0 = game.session.player.body.x;
      final at = canvasPoint(j.position.x - r, j.position.y);
      game.handleTapDown(
          5, TapDownDetails(globalPosition: at, localPosition: at));
      expect(game.touchLeft, isTrue);
      expect(game.touchRight, isFalse);
      for (var i = 0; i < 30; i++) {
        game.update(1 / 60);
      }
      expect(game.session.player.body.x, lessThan(x0 - 10));
      game.handleTapUp(
          5,
          TapUpDetails(
              kind: PointerDeviceKind.touch,
              globalPosition: at,
              localPosition: at));
      expect(game.touchLeft, isFalse);
      expect(j.core.active, isFalse);
    });

    test('a thumb in the dead zone does nothing', () async {
      final game = await bootGame();
      final j = game.joystick!;
      j.pressAt(3, j.position + Vector2(3, 3));
      expect(game.touchLeft || game.touchRight || game.touchDown, isFalse);
      expect(game.touchAimY, 0);
    });

    test('touch now aims the dash: stick up + dash dashes up', () async {
      final game = await bootGame();
      for (var i = 0; i < 120; i++) {
        game.update(1 / 60);
      }
      final p = game.session.player;
      expect(p.body.onGround, isTrue);
      final y0 = p.body.y;
      final j = game.joystick!;
      j.pressAt(4, j.position + Vector2(0, -r));
      expect(game.touchAimY, -1);
      final dash = game.camera.viewport.children
          .whereType<HudHoldButton>()
          .firstWhere((b) => b.iconPath == 'hud/icon_dash.png');
      final at = canvasPoint(dash.position.x + dash.size.x / 2,
          dash.position.y + dash.size.y / 2);
      game.handleTapDown(
          9, TapDownDetails(globalPosition: at, localPosition: at));
      game.update(1 / 60);
      game.update(1 / 60);
      expect(p.airDashing, isTrue, reason: 'an up-aimed dash is an air dash');
      for (var i = 0; i < 6; i++) {
        game.update(1 / 60);
      }
      expect(p.body.y, lessThan(y0 - 16), reason: 'it rose');
    });

    test('stick straight down ducks, like the chevron', () async {
      final game = await bootGame();
      for (var i = 0; i < 120; i++) {
        game.update(1 / 60);
      }
      final j = game.joystick!;
      j.pressAt(6, j.position + Vector2(0, r));
      expect(game.touchDown, isTrue);
      game.update(1 / 60);
      game.update(1 / 60);
      expect(game.session.player.state, PlayerState.duck);
    });
  });
}
