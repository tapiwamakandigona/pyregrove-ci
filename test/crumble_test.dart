// P2-06-AK crumbling platforms: legend, the timer-driven shake, fall and
// respawn, the reachability model and a fixture level the runner bot clears.
//
// Control scheme (pinned here): a crumbling platform needs no button. It is
// a one-way floor like '=': land on it from above with any control scheme,
// jump up through it, and Down (the touch chevron, the joystick pushed
// straight down, Down/S on the keyboard) drops through it. Standing on it
// starts the shake; it falls kCrumbleDelay later and comes back whole
// kCrumbleRespawn after that.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/components/level_pieces.dart';
import 'package:pyregrove/game/core_loadout.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/joystick_core.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/session.dart';
import 'package:pyregrove/game/tuning.dart';

import 'reachability_test.dart' show loadGrid, unreachableTargets;
import 'support/piece_bot.dart';

const dt = 1 / 120;
const fixture = 'test/fixtures/levels/p2_crumbling_platforms.txt';

LevelSession session(String src, {MoveStyle style = MoveStyle.classic}) =>
    LevelSession(LevelData.parse(src), Loadout.starter(style: style), seed: 1);

/// One crumbling ledge at (6, 4) above the floor, two at row 4 further on.
const ledge = '''
..................
..................
..................
..................
......%.....%%....
..................
.P..............E.
##################
''';

/// Stand the player on top of crumble [c] and settle one frame.
PlayerCore standOn(LevelSession s, CrumbleTile c) {
  final p = s.player;
  p.body
    ..x = c.tx * kTileSize + 2
    ..y = c.ty * kTileSize - kPlayerHeight
    ..vx = 0
    ..vy = 0;
  s.update(dt, InputIntent());
  return p;
}

void main() {
  group('legend', () {
    test("'%' is a crumbling platform tile", () {
      final l = LevelData.parse(ledge);
      expect(l.tileAt(6, 4), TileKind.crumble);
      expect(l.tileAt(12, 4), TileKind.crumble);
      expect(l.solidAt(6, 4), isFalse, reason: 'one-way, not solid');
      final s = session(ledge);
      expect(s.crumbles, hasLength(3));
    });

    test('no shipped level uses crumbling platforms yet', () {
      for (final f in Directory('assets/levels').listSync()) {
        final src = File(f.path).readAsStringSync();
        final l = LevelData.parse(src);
        for (final row in l.tiles) {
          expect(row, isNot(contains(TileKind.crumble)), reason: f.path);
        }
      }
    });
  });

  group('shake, fall and respawn', () {
    test('standing starts a shake; it falls after kCrumbleDelay', () {
      expect(kCrumbleDelay, 0.5);
      final s = session(ledge);
      final c = s.crumbles.first;
      expect(c.state, CrumbleState.whole);
      final p = standOn(s, c);
      expect(c.state, CrumbleState.shaking);
      expect(p.body.onGround, isTrue);
      // Still holding the player just before the delay runs out.
      final frames = (kCrumbleDelay / dt).round();
      for (var f = 1; f < frames - 1; f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.shaking);
      expect(p.body.bottom, closeTo(4 * kTileSize, 1e-6));
      for (var f = 0; f < 3; f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.fallen);
      expect(s.tileAt(6, 4), TileKind.empty);
      for (var f = 0; f < 20; f++) {
        s.update(dt, InputIntent());
      }
      expect(p.body.bottom, greaterThan(4 * kTileSize + 2),
          reason: 'the player drops once it has fallen');
    });

    test('stepping off does not stop a shake once started', () {
      final s = session(ledge);
      final c = s.crumbles.first;
      final p = standOn(s, c);
      p.body.x = 2 * kTileSize; // off the ledge, falls to the floor
      for (var f = 0; f < (kCrumbleDelay / dt).round() + 2; f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.fallen);
    });

    test('it comes back whole after kCrumbleRespawn', () {
      expect(kCrumbleRespawn, 3.0);
      final s = session(ledge);
      final c = s.crumbles.first;
      final p = standOn(s, c);
      p.body.x = 2 * kTileSize;
      for (var f = 0; f < (kCrumbleDelay / dt).round() + 2; f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.fallen);
      for (var f = 0; f < (kCrumbleRespawn / dt).round() - 4; f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.fallen);
      for (var f = 0; f < 6; f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.whole);
      expect(s.tileAt(6, 4), TileKind.crumble);
    });

    test('it waits while a body is inside its cell', () {
      final s = session(ledge);
      final c = s.crumbles.first;
      final p = standOn(s, c);
      p.body.x = 2 * kTileSize;
      for (var f = 0;
          f < ((kCrumbleDelay + kCrumbleRespawn) / dt).round() - 10;
          f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.fallen);
      // Park the player in the cell (as if mid-jump through it).
      for (var f = 0; f < 60; f++) {
        p.body
          ..x = 6 * kTileSize + 2
          ..y = 4 * kTileSize - 4
          ..vx = 0
          ..vy = 0;
        s.update(dt, InputIntent());
        expect(c.state, CrumbleState.fallen);
      }
      p.body.x = 2 * kTileSize;
      for (var f = 0; f < 4; f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.whole);
    });

    test('a death puts every crumbling platform back whole', () {
      final s = session(ledge);
      final c = s.crumbles.first;
      final p = standOn(s, c);
      for (var f = 0; f < (kCrumbleDelay / dt).round() + 2; f++) {
        s.update(dt, InputIntent());
      }
      expect(c.state, CrumbleState.fallen);
      p.kill();
      s.update(dt, InputIntent()); // death beat
      for (var f = 0; f < ((kDeathHold + 0.2) / dt).round(); f++) {
        s.update(dt, InputIntent());
      }
      expect(s.deaths, 1);
      expect(s.crumbles.every((k) => k.state == CrumbleState.whole), isTrue);
      expect(s.tileAt(6, 4), TileKind.crumble);
    });

    test('the shake offset wobbles while shaking and is 0 at rest', () {
      expect(LevelPiecesComponent.crumbleShake(CrumbleState.whole, 0), 0);
      final offs = {
        for (var t = 0.0; t < kCrumbleDelay; t += 0.02)
          LevelPiecesComponent.crumbleShake(CrumbleState.shaking, t),
      };
      expect(offs.length, greaterThan(1));
      expect(offs.every((o) => o.abs() <= 1), isTrue, reason: '1 px wobble');
      expect(LevelPiecesComponent.crumbleFrame(CrumbleState.whole, 0), 0);
      expect(LevelPiecesComponent.crumbleFrame(CrumbleState.shaking, 0.4), 1);
      expect(LevelPiecesComponent.crumbleFrame(CrumbleState.fallen, 2.9), 2);
    });
  });

  group('one-way floor on every control scheme', () {
    test('jump up through it from below and land on top', () {
      final s = session(ledge);
      final p = s.player;
      p.body.x = 6 * kTileSize + 2;
      for (var f = 0; f < 30; f++) {
        s.update(dt, InputIntent());
      }
      var landed = false;
      for (var f = 0; f < 240 && !landed; f++) {
        s.update(
          dt,
          InputIntent()
            ..jumpPressed = f == 0 || f == 30 // 3 tiles up: double jump
            ..jumpHeld = true,
        );
        landed = p.body.onGround && p.body.bottom < 5 * kTileSize;
      }
      expect(landed, isTrue);
      expect(p.body.bottom, closeTo(4 * kTileSize, 1e-6));
    });

    test('Down drops through it (chevron = joystick down = Down/S)', () {
      final s = session(ledge);
      final c = s.crumbles.first;
      final p = standOn(s, c);
      final stick = joystickIntent(0, kJoystickRadius);
      expect(stick.down, isTrue);
      for (var f = 0; f < 10; f++) {
        s.update(dt, InputIntent()..down = stick.down);
      }
      expect(p.body.bottom, greaterThan(4 * kTileSize + 2));
    });

    test('running across a bridge at run speed never drops the player', () {
      final s = session(File(fixture).readAsStringSync());
      final p = s.player;
      var lowest = 0.0;
      for (var f = 0; f < 120 * 4; f++) {
        s.update(dt, InputIntent()..dirX = 1);
        if (p.body.centerX > 7 * kTileSize && p.body.centerX < 21 * kTileSize) {
          if (p.body.bottom > lowest) lowest = p.body.bottom;
        }
        if (p.body.centerX > 22 * kTileSize) break;
      }
      expect(p.body.centerX, greaterThan(22 * kTileSize));
      expect(lowest, closeTo(6 * kTileSize, 1e-6));
    });
  });

  group('reachability model and fixture level', () {
    test('fixture door is reachable only across the crumbling bridge', () {
      final grid = loadGrid(fixture);
      expect(unreachableTargets(grid), isEmpty);
      final without = [for (final r in grid) r.replaceAll('%', '.')];
      expect(unreachableTargets(without), contains(startsWith('E@')));
    });

    for (final style in MoveStyle.values) {
      test('runner bot clears the fixture (${style.name})', () {
        expect(pieceBotCanFinish(fixture, style: style), isTrue);
      });
    }
  });
}
