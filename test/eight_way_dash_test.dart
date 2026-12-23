// P1-04-AK: the dash goes 8 ways in every movement style (owner decision 3,
// 2026-10-07). Classic and Forgiving keep their tuned dash speed and reach
// (kRollSpeed x kRollDuration) and only gain directions; Steady keeps its
// own burst (kSteadyDash*). A diagonal dash covers the same distance as a
// straight one, i-frames are the same in every direction, and any dash
// with an up component (or a down component in the air) is the air dash:
// one per airborne period, gravity suspended for its window.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/tuning.dart';

import 'support/move_reach.dart';

const dt = 1 / 120;

// Tall and wide so a dash in any direction from mid-air meets no tile.
final open = LevelData.parse([
  for (var i = 0; i < 30; i++) '.' * 60,
  '${'.' * 30}P${'.' * 28}E',
  '#' * 60,
].join('\n'));

PlayerCore settle(MoveStyle style, {LevelData? level}) {
  final l = level ?? open;
  final s = l.playerSpawn;
  final c = PlayerCore(
    x: s.x * kTileSize + 2,
    y: (s.y + 1) * kTileSize - 20,
    tileAt: l.tileAt,
    style: style,
  );
  final idle = InputIntent();
  for (var i = 0; i < 30; i++) {
    c.update(dt, idle);
  }
  c.takeEvents();
  return c;
}

/// Put the player well clear of every tile, at rest in mid-air.
void launch(PlayerCore c) {
  c.body
    ..y -= 200
    ..vx = 0
    ..vy = 0
    ..onGround = false;
  c.wasOnGround = false;
}

typedef Dash = ({double dx, double dy, List<PlayerEvent> events, double iFrames});

/// Fire one dash aimed (ax, ay) and return the displacement while it ran.
Dash dash(PlayerCore c, int ax, int ay) {
  final x0 = c.body.x, y0 = c.body.y;
  final i = InputIntent()
    ..dirX = ax.toDouble()
    ..aimY = ay.toDouble()
    ..rollPressed = true;
  c.update(dt, i);
  final iFrames = c.iFrames;
  final events = c.takeEvents();
  // Hold nothing for the rest of the dash (a commitment: input is ignored).
  // Displacement is measured over the dash window only (the frames on which
  // the dash is still running); horizontal momentum carried out of it is
  // ordinary air movement.
  final idle = InputIntent();
  var x1 = c.body.x, y1 = c.body.y;
  var guard = 0;
  while (c.rolling && guard++ < 200) {
    c.update(dt, idle);
    if (c.rolling) {
      x1 = c.body.x;
      y1 = c.body.y;
    }
  }
  return (dx: x1 - x0, dy: y1 - y0, events: events, iFrames: iFrames);
}

const dirs = [
  (1, 0), (-1, 0), (0, -1), (0, 1),
  (1, -1), (-1, -1), (1, 1), (-1, 1),
];

void main() {
  for (final style in MoveStyle.values) {
    final speed = style == MoveStyle.steady ? kSteadyDashSpeed : kRollSpeed;
    final dur =
        style == MoveStyle.steady ? kSteadyDashDuration : kRollDuration;
    final iF = style == MoveStyle.steady ? kSteadyDashIFrames : kRollIFrames;
    final reach = speed * dur;

    group('${style.name} 8-way dash', () {
      test('keeps its tuned dash: speed $speed px/s for $dur s', () {
        final c = settle(style);
        expect(c.rollSpeed, speed);
        expect(c.rollDuration, dur);
        expect(c.rollIFrames, iF);
      });

      for (final (ax, ay) in dirs) {
        test('aim ($ax,$ay): goes that way, full reach, same i-frames', () {
          final c = settle(style);
          launch(c);
          final d = dash(c, ax, ay);
          expect(d.events, contains(PlayerEvent.airDashed));
          final len = math.sqrt(d.dx * d.dx + d.dy * d.dy);
          expect(len, closeTo(reach, speed * dt * 1.5),
              reason: 'every direction covers the straight dash reach');
          final n = math.sqrt((ax * ax + ay * ay).toDouble());
          final dot = (d.dx * ax + d.dy * ay) / (len * n);
          expect(dot, greaterThan(0.999), reason: 'flies along the aim');
          expect(d.iFrames, closeTo(iF, 1e-9),
              reason: 'i-frames are the same in every direction');
        });
      }

      test('diagonal reach equals straight reach', () {
        final a = settle(style);
        launch(a);
        final s = dash(a, 1, 0);
        final b = settle(style);
        launch(b);
        final d = dash(b, 1, -1);
        final ls = math.sqrt(s.dx * s.dx + s.dy * s.dy);
        final ld = math.sqrt(d.dx * d.dx + d.dy * d.dy);
        expect(ld, closeTo(ls, 0.5));
      });

      test('an up-dash carries no upward speed out of its window', () {
        final c = settle(style);
        launch(c);
        // Let the jump die so the dash starts from a hover-ish apex.
        final idle = InputIntent();
        while (c.body.vy < 0) {
          c.update(dt, idle);
        }
        final yStart = c.body.y;
        dash(c, 0, -1);
        expect(c.body.vy, greaterThanOrEqualTo(0));
        var top = c.body.y;
        for (var k = 0; k < 60; k++) {
          c.update(dt, idle);
          top = math.min(top, c.body.y);
        }
        expect(yStart - top, closeTo(reach, speed * dt * 1.5),
            reason: 'the rise is the dash reach, nothing more');
      });
    });
  }

  test('no aim: the air dash is the same flat burst as before', () {
    final c = settle(MoveStyle.classic);
    launch(c);
    final d = dash(c, 0, 0);
    expect(d.dy.abs(), lessThan(0.5));
    expect(d.dx, closeTo(kRollSpeed * kRollDuration, 3));
  });

  test('up-aimed dash on the ground lifts off and spends the air dash', () {
    final c = settle(MoveStyle.forgiving);
    final d = dash(c, 0, -1);
    expect(d.events, contains(PlayerEvent.airDashed));
    expect(d.events, isNot(contains(PlayerEvent.rolled)));
    expect(-d.dy, closeTo(kRollSpeed * kRollDuration, 3));
    expect(c.airDashUsed, isTrue);
    // A second dash before landing is refused.
    c.rollCooldown = 0;
    final again = dash(c, 1, 0);
    expect(again.events, isNot(contains(PlayerEvent.airDashed)));
  });

  test('down-aimed dash on the ground is the normal ground roll', () {
    final c = settle(MoveStyle.classic);
    final d = dash(c, 1, 1);
    expect(d.events, contains(PlayerEvent.rolled));
    expect(d.dy.abs(), lessThan(0.5));
    expect(d.dx, closeTo(kRollSpeed * kRollDuration, 3));
  });

  test('a down-dash ends the moment it lands', () {
    final c = settle(MoveStyle.steady);
    // Small hop: the floor is closer than the dash reach.
    final i = InputIntent()
      ..jumpPressed = true
      ..jumpHeld = true;
    c.update(dt, i);
    for (var k = 0; k < 10; k++) {
      c.update(dt, InputIntent()..jumpHeld = true);
    }
    c.takeEvents();
    final d = dash(c, 0, 1);
    expect(d.events, contains(PlayerEvent.airDashed));
    expect(c.body.onGround, isTrue);
    expect(c.rolling, isFalse, reason: 'landing ends a downward dash');
    c.update(dt, InputIntent());
    expect(c.airDashUsed, isFalse, reason: 'and landing re-arms the dash');
  });

  test('an up-dash into a ceiling stops there', () {
    final low = LevelData.parse([
      '#' * 20,
      for (var k = 0; k < 3; k++) '.' * 20,
      '${'.' * 9}P${'.' * 9}E',
      '#' * 20,
    ].join('\n'));
    final c = settle(MoveStyle.classic, level: low);
    final d = dash(c, 0, -1);
    expect(d.events, contains(PlayerEvent.airDashed));
    expect(c.rolling, isFalse, reason: 'the ceiling ends an upward dash');
    expect(c.body.top, closeTo(kTileSize, 0.5));
  });

  // The new ceiling: full jump, double jump at its apex, then an up-dash.
  // This is far above the old double-jump line (4.20 tiles, jump_arc_test),
  // which is why every level is re-checked by dash_skip_reach_test.dart.
  // The skip model's budget must stay above the real numbers, or that pass
  // would stop being an over-approximation.
  double ceilingTiles(MoveStyle st) {
    final c = settle(st);
    final y0 = c.body.y;
    var top = y0;
    var phase = 0;
    for (var k = 0; k < 400; k++) {
      final i = InputIntent()..jumpHeld = true;
      if (k == 0) i.jumpPressed = true;
      if (k > 2 && c.body.vy >= -5) {
        if (phase == 0) {
          i.jumpPressed = true;
          phase = 1;
        } else if (phase == 1 && c.airJumpsUsed > 0 && !c.airJumpQueued) {
          i
            ..rollPressed = true
            ..aimY = -1;
          phase = 2;
        }
      }
      c.update(dt, i);
      top = math.min(top, c.body.y);
    }
    return (y0 - top) / kTileSize;
  }

  test('ceiling: jump + double jump + up-dash, pinned per style', () {
    expect(ceilingTiles(MoveStyle.classic), closeTo(8.81, 0.05));
    expect(ceilingTiles(MoveStyle.forgiving), closeTo(8.81, 0.05));
    expect(ceilingTiles(MoveStyle.steady), closeTo(8.48, 0.05));
  });

  test('the skip model over-approximates every measured dash number', () {
    const b = MoveBudget.eightWayDash;
    for (final st in MoveStyle.values) {
      expect(ceilingTiles(st), lessThan(b.jumpRise + b.dashStraight));
    }
    const longest = kRollSpeed * kRollDuration; // > Steady's 66 px
    expect(kSteadyDashSpeed * kSteadyDashDuration, lessThan(longest));
    expect(longest / kTileSize, lessThan(b.dashStraight));
    expect(longest * math.sqrt1_2 / kTileSize, lessThan(b.dashDiagonal));
  });
}
