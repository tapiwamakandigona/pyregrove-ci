// P2-05-AK moving platforms: legend and path syntax, the ride, carrying the
// rider, the reachability model and a fixture level the runner bot clears.
//
// Control scheme (pinned here): a moving platform is a one-way floor like
// '='. Land on it from above with any control scheme; Down (the touch
// chevron, the joystick pushed straight down, Down/S on the keyboard) drops
// through it. The rider moves exactly with it; stepping or jumping off keeps
// no platform momentum, so every jump reaches exactly as far as from the
// ground (the jump_arc_test invariants hold on platforms too).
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
const fixture = 'test/fixtures/levels/p2_moving_platforms.txt';

LevelSession session(String src, {MoveStyle style = MoveStyle.classic}) =>
    LevelSession(LevelData.parse(src), Loadout.starter(style: style), seed: 1);

/// The model's view of a level with moving platforms: every cell a
/// platform passes through is a one-way floor ('=') somewhere in its ride.
List<String> withMoverSweeps(List<String> grid, LevelData l) {
  final rows = [for (final r in grid) r.split('')];
  for (final m in l.movers) {
    for (final (x, y) in m.sweptCells()) {
      if (rows[y][x] == '.' || rows[y][x] == '-') rows[y][x] = '=';
    }
  }
  return [for (final r in rows) r.join()];
}

/// A 3-wide platform at row 6, riding 6 tiles right and back at 40 px/s,
/// and a 2-wide one at row 8 riding 3 tiles up and back.
const ride = '''
meta: path1=R6
meta: path2=U3@32
..............................
..............................
..............................
..............................
..............................
..............................
....---.......................
..............................
.P..................--......E.
##############################
''';

PlayerCore riderOn(LevelSession s, MovingPlatform m) {
  final p = s.player;
  p.body
    ..x = m.box.x + 8
    ..y = m.box.y - kPlayerHeight
    ..vx = 0
    ..vy = 0;
  s.update(dt, InputIntent());
  return p;
}

void main() {
  group('legend and path syntax', () {
    test("runs of '-' are platforms, numbered in reading order", () {
      final l = LevelData.parse(ride);
      expect(l.movers, hasLength(2));
      expect((l.movers[0].x, l.movers[0].y, l.movers[0].w), (4, 6, 3));
      expect(l.movers[0].legs, [(6, 0)]);
      expect(l.movers[0].speed, MoverSpec.defaultSpeed);
      expect((l.movers[1].x, l.movers[1].y, l.movers[1].w), (20, 8, 2));
      expect(l.movers[1].legs, [(0, -3)]);
      expect(l.movers[1].speed, 32);
    });

    test('multi-leg paths parse', () {
      final (legs, speed) = parseMoverPath('R4 U2, L1 D2@48');
      expect(legs, [(4, 0), (0, -2), (-1, 0), (0, 2)]);
      expect(speed, 48);
    });

    for (final (why, src) in [
      (
        'a platform without a path',
        ride.replaceFirst('meta: path2=U3@32\n', ''),
      ),
      ('a bad leg', ride.replaceFirst('R6', 'X6')),
      ('a zero leg', ride.replaceFirst('R6', 'R0')),
      ('a speed out of range', ride.replaceFirst('U3@32', 'U3@200')),
      ('a path with no platform', 'meta: path3=R1\n$ride'),
      ('a ride into a solid', ride.replaceFirst('R6', 'D3')),
      ('a ride out of the map', ride.replaceFirst('U3@32', 'U12')),
    ]) {
      test('rejects $why', () {
        expect(() => LevelData.parse(src), throwsA(isA<LevelParseException>()));
      });
    }

    test('no shipped level uses moving platforms yet', () {
      for (final f in Directory('assets/levels').listSync()) {
        final l = LevelData.parse(File(f.path).readAsStringSync());
        expect(l.movers, isEmpty, reason: f.path);
      }
    });
  });

  group('the ride', () {
    test('rides out and back at its speed (ping-pong)', () {
      final s = session(ride);
      final m = s.movers[0];
      final x0 = m.box.x;
      s.update(dt, InputIntent());
      expect(m.box.x - x0, closeTo(40 * dt, 1e-9));
      expect(m.vx, closeTo(40, 1e-6));
      // 6 tiles out takes 96/40 = 2.4 s; then it comes back.
      for (var f = 1; f < 288; f++) {
        s.update(dt, InputIntent());
      }
      expect(m.box.x, closeTo(x0 + 96, 0.5));
      for (var f = 0; f < 60; f++) {
        s.update(dt, InputIntent());
      }
      expect(m.vx, closeTo(-40, 1e-6));
      expect(m.box.x, lessThan(x0 + 96));
    });

    test('the 3-slice sprite picks caps and middles', () {
      expect(LevelPiecesComponent.moverSlice(0, 1), 1);
      expect(
        [for (var i = 0; i < 4; i++) LevelPiecesComponent.moverSlice(i, 4)],
        [0, 1, 1, 2],
      );
    });
  });

  group('carrying the rider', () {
    test('an idle rider inherits the platform velocity exactly', () {
      final s = session(ride);
      final m = s.movers[0];
      final p = riderOn(s, m);
      final px0 = p.body.x, mx0 = m.box.x;
      for (var f = 0; f < 120; f++) {
        s.update(dt, InputIntent());
        expect(s.riding, same(m));
        expect(p.body.bottom, closeTo(m.box.y, 1e-6));
      }
      expect(p.body.x - px0, closeTo(m.box.x - mx0, 1e-6));
    });

    test('a vertical platform lifts and lowers its rider', () {
      final s = session(ride);
      final m = s.movers[1];
      final p = riderOn(s, m);
      var top = p.body.bottom;
      for (var f = 0; f < 120 * 4; f++) {
        s.update(dt, InputIntent());
        expect(p.body.bottom, closeTo(m.box.y, 1e-6));
        if (p.body.bottom < top) top = p.body.bottom;
      }
      expect(top, closeTo(5 * kTileSize, 0.5), reason: 'lifted 3 tiles');
    });

    test('running on a platform adds to its speed', () {
      final s = session(ride);
      final m = s.movers[0];
      final p = riderOn(s, m);
      p.body.x = m.box.x + 1;
      for (var f = 0; f < 12; f++) {
        s.update(dt, InputIntent()..dirX = 1); // up to run speed
      }
      final px0 = p.body.x, mx0 = m.box.x;
      for (var f = 0; f < 6; f++) {
        s.update(dt, InputIntent()..dirX = 1);
        expect(s.riding, same(m));
      }
      final own = (p.body.x - px0) - (m.box.x - mx0);
      expect(own, closeTo(p.runSpeed * 6 * dt, 0.5));
    });

    test('jumping off keeps no platform momentum', () {
      final s = session(ride);
      final m = s.movers[0];
      final p = riderOn(s, m);
      s.update(
        dt,
        InputIntent()
          ..jumpPressed = true
          ..jumpHeld = true,
      );
      expect(p.body.vy, lessThan(0));
      expect(p.body.vx, 0, reason: 'own velocity only');
      s.update(dt, InputIntent()..jumpHeld = true);
      expect(s.riding, isNull);
      expect(p.body.vx, 0);
    });

    test('walls stop the sideways carry', () {
      final s = session('''
meta: path1=R6
..............
........#.....
...---........
..............
.P..........E.
##############
''');
      final m = s.movers[0];
      final p = riderOn(s, m);
      for (var f = 0; f < 200; f++) {
        s.update(dt, InputIntent());
      }
      expect(p.body.right, lessThanOrEqualTo(8 * kTileSize + 0.01));
    });

    test('one-way: jump up through it, land on top, Down drops through', () {
      final s = session(ride);
      final m = s.movers[1]; // at rest low: top at row 8
      final p = s.player;
      p.body
        ..x = m.box.x + 8
        ..y = 9 * kTileSize - kPlayerHeight; // on the floor, under it
      // Joystick straight down = the down chevron = Down/S.
      final stick = joystickIntent(0, kJoystickRadius);
      expect(stick.down, isTrue);
      // Ride up once it carries us, then drop through with Down.
      for (var f = 0; f < 600 && s.riding == null; f++) {
        s.update(
          dt,
          InputIntent()
            ..jumpPressed = f % 40 == 0
            ..jumpHeld = true,
        );
      }
      expect(s.riding, same(m), reason: 'jumped up through and landed');
      for (var f = 0; f < 20; f++) {
        s.update(dt, InputIntent()..down = stick.down);
      }
      expect(s.riding, isNull);
      expect(p.body.bottom, greaterThan(m.box.y + 2));
    });
  });

  group('reachability model and fixture level', () {
    test('fixture door is reachable only by riding the platforms', () {
      final l = loadFixture(fixture);
      final grid = loadGrid(fixture);
      expect(unreachableTargets(withMoverSweeps(grid, l)), isEmpty);
      expect(unreachableTargets(grid), contains(startsWith('E@')));
    });

    for (final style in MoveStyle.values) {
      test('runner bot rides and clears the fixture (${style.name})', () {
        expect(pieceBotCanFinish(fixture, style: style), isTrue);
      });
    }
  });
}
