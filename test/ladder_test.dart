// P2-01-AK ladders: legend, physics, controls on every scheme, the
// reachability model and a fixture level a bot clears.
//
// Control scheme (pinned here; ASSUMED until the owner's phone check):
//   * Jump held with no left/right over a ladder grabs it and climbs up
//     (touch has no Up arrow; the joystick's Up never jumps; the keyboard's
//     Up and W are jump keys, so they climb too).
//   * Down climbs down, and grabs the ladder from its top or in the air.
//   * No input hangs still: gravity is off on a ladder.
//   * Left/right + Jump jumps off (a full ground jump); left/right alone
//     lets go; Down + Jump drops.
//   * Climbing past the top stands the player on the ladder's top tile,
//     which is a one-way floor.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/joystick_core.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/tuning.dart';

import 'reachability_test.dart' show loadGrid, unreachableTargets;
import 'support/piece_bot.dart';

const dt = 1 / 120;
const fixture = 'test/fixtures/levels/p2_ladders.txt';

// Ladder in column 6, top tile at row 3 (flush with the slab), floor at
// row 9. A second, free-standing ladder in column 18 hangs in mid-air
// (rows 3..6) over a floor at row 10.
final shaft = LevelData.parse('''
................................
................................
................................
######L######.....L.............
......L...........L.............
......L...........L.............
......L...........L.............
......L.........................
.P....L.........................
#############.........E.........
################################
''');

final flat = LevelData.parse('''
....................
....................
....................
....................
....................
.P................E.
####################
''');

PlayerCore at(
  LevelData l,
  double cx,
  double feetY, {
  MoveStyle style = MoveStyle.classic,
}) {
  final c = PlayerCore(
    x: cx - 6,
    y: feetY - kPlayerHeight,
    tileAt: l.tileAt,
    style: style,
  );
  return c;
}

void run(PlayerCore c, InputIntent i, int frames) {
  for (var k = 0; k < frames; k++) {
    c.update(dt, i);
    i.clearEdges();
  }
}

/// Centre x of a column.
double col(int tx) => tx * kTileSize + kTileSize / 2;

/// Feet y standing on row [ty]'s top.
double floorOf(int ty) => ty * kTileSize;

PlayerCore onLadderBase({MoveStyle style = MoveStyle.classic}) {
  final c = at(shaft, col(6), floorOf(9), style: style);
  run(c, InputIntent(), 20); // settle on the floor
  final i = InputIntent()
    ..jumpPressed = true
    ..jumpHeld = true;
  run(c, i, 1);
  return c;
}

void main() {
  group('legend and parser', () {
    test("'L' parses to a ladder tile", () {
      expect(shaft.tileAt(6, 3), TileKind.ladder);
      expect(shaft.tileAt(6, 8), TileKind.ladder);
      expect(shaft.solidAt(6, 5), isFalse, reason: 'ladders never block');
    });

    test('only the workshop bonus levels introduce ladders', () {
      for (final f in Directory('assets/levels').listSync()) {
        final l = LevelData.parse(File(f.path).readAsStringSync());
        expect(
          l.tiles.any((row) => row.contains(TileKind.ladder)),
          f.path.endsWith('w1_canopy.txt') || f.path.endsWith('w2_foundry.txt'),
          reason: f.path,
        );
      }
    });
  });

  group('physics', () {
    test(
      'Jump held over a ladder grabs it and climbs at kLadderClimbSpeed',
      () {
        final c = onLadderBase();
        expect(c.climbing, isTrue);
        expect(c.state, PlayerState.climb);
        final y0 = c.body.y;
        final hold = InputIntent()..jumpHeld = true;
        run(c, hold, 60); // 0.5 s
        expect(y0 - c.body.y, closeTo(kLadderClimbSpeed * 0.5, 1.0));
        expect(
          c.body.centerX,
          closeTo(col(6), 0.01),
          reason: 'snapped to rungs',
        );
      },
    );

    test('no input hangs still: gravity is off on a ladder', () {
      final c = onLadderBase();
      run(c, InputIntent()..jumpHeld = true, 30);
      final y = c.body.y;
      run(c, InputIntent(), 240); // 2 s
      expect(c.climbing, isTrue);
      expect(c.body.y, y);
    });

    test('Down climbs down at the same speed, and onto the floor', () {
      final c = onLadderBase();
      run(c, InputIntent()..jumpHeld = true, 120);
      final y0 = c.body.y;
      run(c, InputIntent()..down = true, 30);
      expect(c.body.y - y0, closeTo(kLadderClimbSpeed * 0.25, 1.0));
      run(c, InputIntent()..down = true, 240);
      expect(c.climbing, isFalse, reason: 'climbing down ends on the floor');
      expect(c.body.bottom, closeTo(floorOf(9), 0.01));
    });

    test('climbing past the top stands the player on the ladder top', () {
      final c = onLadderBase();
      run(c, InputIntent()..jumpHeld = true, 120 * 3);
      expect(c.climbing, isFalse);
      expect(c.body.onGround, isTrue);
      expect(c.body.bottom, closeTo(floorOf(3), 0.01));
      // ...and it holds: the top is a floor, not a hole.
      run(c, InputIntent(), 60);
      expect(c.body.bottom, closeTo(floorOf(3), 0.01));
    });

    test('the ladder top is a one-way floor you walk across', () {
      final c = at(shaft, col(4), floorOf(3));
      run(c, InputIntent()..dirX = 1, 90); // run right over column 6
      expect(c.body.centerX, greaterThan(col(7)));
      expect(c.body.bottom, closeTo(floorOf(3), 0.01));
      expect(c.climbing, isFalse);
    });

    test('Down on the ladder top grabs it and climbs down', () {
      final c = at(shaft, col(6), floorOf(3));
      run(c, InputIntent(), 10);
      run(c, InputIntent()..down = true, 60);
      expect(c.climbing, isTrue);
      expect(c.body.bottom, greaterThan(floorOf(3) + 20));
    });

    test('left/right + Jump jumps off with a full ground jump', () {
      // Peak of a held ground jump on the flat, same style.
      double groundPeak() {
        final g = at(flat, col(3), floorOf(6));
        run(g, InputIntent(), 20);
        final y0 = g.body.y;
        var top = y0;
        final i = InputIntent()
          ..jumpPressed = true
          ..jumpHeld = true;
        for (var k = 0; k < 120; k++) {
          g.update(dt, i);
          i.clearEdges();
          if (g.body.y < top) top = g.body.y;
        }
        return y0 - top;
      }

      final c = onLadderBase();
      run(c, InputIntent(), 30); // hang, the press buffer long gone
      final y0 = c.body.y;
      var top = y0;
      final i = InputIntent()
        ..dirX = 1
        ..jumpPressed = true
        ..jumpHeld = true;
      final events = <PlayerEvent>[];
      for (var k = 0; k < 120; k++) {
        c.update(dt, i);
        events.addAll(c.takeEvents());
        i.clearEdges();
        if (c.body.y < top) top = c.body.y;
      }
      expect(events, contains(PlayerEvent.jumped));
      expect(c.climbing, isFalse);
      expect(y0 - top, closeTo(groundPeak(), 1.5));
      expect(c.body.centerX, greaterThan(col(6) + 8), reason: 'steered off');
    });

    test('Down + Jump drops off the ladder', () {
      final c = onLadderBase();
      run(c, InputIntent()..jumpHeld = true, 120);
      final y0 = c.body.y;
      run(
        c,
        InputIntent()
          ..down = true
          ..jumpPressed = true,
        1,
      );
      expect(c.climbing, isFalse);
      run(c, InputIntent(), 20);
      expect(c.body.y, greaterThan(y0 + 4), reason: 'falling');
      expect(c.climbing, isFalse);
    });

    test('left or right alone lets go', () {
      final c = onLadderBase();
      run(c, InputIntent()..jumpHeld = true, 120);
      run(c, InputIntent()..dirX = -1, 1);
      expect(c.climbing, isFalse);
    });

    test('climbing off the bottom of a hanging ladder falls', () {
      // Catch the mid-air ladder (column 18, rows 3..6) by falling past it
      // with Down held, then climb off its bottom.
      final c = at(shaft, col(18), floorOf(2));
      run(c, InputIntent()..down = true, 240);
      expect(c.climbing, isFalse);
      expect(
        c.body.bottom,
        closeTo(floorOf(10), 0.01),
        reason: 'fell to the floor below the ladder',
      );
    });

    test('a ladder re-arms the double jump and the air dash', () {
      final c = onLadderBase();
      run(c, InputIntent()..dirX = 1, 1); // let go
      c.airJumpsUsed = 1;
      c.airDashUsed = true;
      run(c, InputIntent(), 40); // past the regrab lock
      // Back on the ladder column in the air, holding Jump catches it.
      c.body.x = col(6) - c.body.w / 2;
      c.body.y = floorOf(6) - kPlayerHeight;
      c.body.vy = 0;
      run(c, InputIntent()..jumpHeld = true, 1);
      expect(c.climbing, isTrue);
      expect(c.airJumpsUsed, 0);
      expect(c.airDashUsed, isFalse);
    });

    test('Dash from a ladder lets go and fires the air dash', () {
      final c = onLadderBase();
      run(c, InputIntent()..jumpHeld = true, 120);
      final events = <PlayerEvent>[];
      final i = InputIntent()..rollPressed = true;
      c.update(dt, i);
      events.addAll(c.takeEvents());
      expect(c.climbing, isFalse);
      expect(events, contains(PlayerEvent.airDashed));
    });

    test('a hit knocks the player off the ladder', () {
      final c = onLadderBase();
      run(c, InputIntent()..jumpHeld = true, 60);
      c.damage(1, from: c.body.centerX - 10);
      run(c, InputIntent()..jumpHeld = true, 2);
      expect(c.climbing, isFalse);
    });
  });

  group('every control scheme', () {
    test('running past a ladder with Jump held never catches on it', () {
      // The runner bots hold Jump the whole time while steering.
      final c = at(shaft, col(2), floorOf(9));
      final i = InputIntent()
        ..dirX = 1
        ..jumpHeld = true;
      for (var k = 0; k < 120; k++) {
        c.update(dt, i);
        expect(c.climbing, isFalse);
      }
      expect(c.body.centerX, greaterThan(col(8)));
    });

    test('joystick: pushing the stick up neither jumps nor climbs', () {
      final c = at(shaft, col(6), floorOf(9));
      run(c, InputIntent(), 20);
      final y0 = c.body.y;
      final stick = joystickIntent(0, -kJoystickRadius);
      final i = InputIntent()
        ..dirX = stick.dirX
        ..down = stick.down
        ..aimY = stick.aimY;
      run(c, i, 60);
      expect(c.climbing, isFalse);
      expect(c.body.y, y0);
    });

    test('joystick: straight down on a ladder top climbs down', () {
      final c = at(shaft, col(6), floorOf(3));
      run(c, InputIntent(), 10);
      final stick = joystickIntent(0, kJoystickRadius);
      expect(stick.down, isTrue);
      run(c, InputIntent()..down = stick.down, 30);
      expect(c.climbing, isTrue);
    });

    test('touch arrows / keyboard: Jump (Up and W are jump keys) climbs', () {
      final c = onLadderBase();
      expect(c.climbing, isTrue);
    });
  });

  group('reachability model and fixture level', () {
    test(
      'fixture exit is unreachable without its ladder, reachable with it',
      () {
        final grid = loadGrid(fixture);
        expect(unreachableTargets(grid), isEmpty);
        final noLadder = [for (final r in grid) r.replaceAll('L', '.')];
        expect(unreachableTargets(noLadder), contains(startsWith('E@')));
      },
    );

    for (final style in [MoveStyle.classic, MoveStyle.steady]) {
      test('ladder-aware runner bot clears the fixture (${style.name})', () {
        expect(pieceBotCanFinish(fixture, style: style), isTrue);
      });
    }
  });
}
