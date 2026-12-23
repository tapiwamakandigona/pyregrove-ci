// P1-05-AK: wall slide and wall climbing on every wall, always on, no
// unlock (owner decision 4, 2026-10-07). Pressing into a wall while falling
// caps the fall at kWallSlideSpeed; jumping off a wall kicks up and away
// (kWallJumpSpeed up, kWallKickSpeed out, steering locked for
// kWallJumpLock) so steering back in and jumping again climbs a single
// wall, as in the reference game. Same numbers in every style.
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/tuning.dart';

const dt = 1 / 120;

// A 16-tile wall (columns 20-21) with a ledge on top, open air to its left.
final tower = LevelData.parse([
  '.' * 40,
  '.' * 40,
  '${'.' * 20}${'#' * 20}',
  for (var i = 0; i < 15; i++) '${'.' * 20}##${'.' * 18}',
  '${'.' * 10}P${'.' * 28}E',
  '#' * 40,
].join('\n'));

// Same floor, no wall: control.
final flat = LevelData.parse([
  for (var i = 0; i < 18; i++) '.' * 40,
  '${'.' * 10}P${'.' * 28}E',
  '#' * 40,
].join('\n'));

PlayerCore mk(LevelData l, MoveStyle style, {double? x, double? y}) {
  final s = l.playerSpawn;
  final c = PlayerCore(
    x: x ?? s.x * kTileSize + 2,
    y: y ?? (s.y + 1) * kTileSize - 20,
    tileAt: l.tileAt,
    style: style,
  );
  return c;
}

/// A player hanging in the air flush against the tower's left face.
PlayerCore onWall(MoveStyle style) {
  final c = mk(tower, style, x: 20 * kTileSize - 12, y: 8 * kTileSize);
  c.body
    ..vx = 0
    ..vy = 0;
  return c;
}

void main() {
  for (final style in MoveStyle.values) {
    group(style.name, () {
      test('pressing into a wall while falling caps the fall', () {
        final c = onWall(style);
        final i = InputIntent()..dirX = 1;
        for (var k = 0; k < 60; k++) {
          c.update(dt, i);
        }
        expect(c.wallSliding, isTrue);
        expect(c.body.vy, closeTo(kWallSlideSpeed, 0.01));
        expect(c.body.onGround, isFalse);
      });

      test('not pressing into the wall: an ordinary fall', () {
        final c = onWall(style);
        final i = InputIntent();
        for (var k = 0; k < 30; k++) {
          c.update(dt, i);
        }
        expect(c.body.onGround, isFalse);
        expect(c.wallSliding, isFalse);
        expect(c.body.vy, greaterThan(kWallSlideSpeed * 2));
      });

      test('a rise along a wall is not slowed', () {
        final c = onWall(style);
        c.body.vy = -200;
        c.update(dt, InputIntent()..dirX = 1);
        expect(c.wallSliding, isFalse);
        expect(c.body.vy, lessThan(-180));
      });

      test('sliding with the double jump left: a jump is the double jump',
          () {
        final c = onWall(style);
        for (var k = 0; k < 20; k++) {
          c.update(dt, InputIntent()..dirX = 1);
        }
        expect(c.wallSliding, isTrue);
        c.takeEvents();
        c.update(
            dt,
            InputIntent()
              ..dirX = 1
              ..jumpPressed = true
              ..jumpHeld = true);
        final ev = c.takeEvents();
        expect(ev, contains(PlayerEvent.airJumped));
        expect(ev, isNot(contains(PlayerEvent.wallJumped)));
      });

      test('double jump spent: a jump off a wall kicks up and away', () {
        final c = onWall(style);
        c.airJumpsUsed = kMaxAirJumps;
        final slide = InputIntent()..dirX = 1;
        for (var k = 0; k < 20; k++) {
          c.update(dt, slide);
        }
        c.takeEvents();
        c.update(
            dt,
            InputIntent()
              ..dirX = 1
              ..jumpPressed = true
              ..jumpHeld = true);
        expect(c.takeEvents(), contains(PlayerEvent.wallJumped));
        expect(c.airJumpsUsed, kMaxAirJumps);
        expect(c.facing, -1, reason: 'faces away from the wall');
        expect(c.body.vx, closeTo(-kWallKickSpeed, 0.01));
        expect(c.body.vy, lessThan(-kWallJumpSpeed + kGravity * dt * 2));
      });

      test('rising past a wall, a jump is still the double jump', () {
        final c = onWall(style);
        c.body.vy = -150;
        c.update(dt, InputIntent()..dirX = 1);
        c.takeEvents();
        c.update(
            dt,
            InputIntent()
              ..dirX = 1
              ..jumpPressed = true
              ..jumpHeld = true);
        for (var k = 0; k < 40; k++) {
          c.update(
              dt,
              InputIntent()
                ..dirX = 1
                ..jumpHeld = true);
        }
        final ev = c.takeEvents();
        expect(ev, contains(PlayerEvent.airJumped));
        expect(ev, isNot(contains(PlayerEvent.wallJumped)));
      });

      test('steering is locked for kWallJumpLock after the kick', () {
        final c = onWall(style);
        c.airJumpsUsed = kMaxAirJumps;
        for (var k = 0; k < 20; k++) {
          c.update(dt, InputIntent()..dirX = 1);
        }
        c.update(
            dt,
            InputIntent()
              ..dirX = 1
              ..jumpPressed = true
              ..jumpHeld = true);
        final frames = (kWallJumpLock / dt).floor() - 1;
        for (var k = 0; k < frames; k++) {
          c.update(
              dt,
              InputIntent()
                ..dirX = 1
                ..jumpHeld = true);
        }
        expect(c.body.vx, closeTo(-kWallKickSpeed, 0.01),
            reason: 'holding back toward the wall does not cancel the kick');
      });

      test('a jump on the ground next to a wall is a normal jump', () {
        final c = mk(tower, style, x: 20 * kTileSize - 12);
        for (var k = 0; k < 30; k++) {
          c.update(dt, InputIntent());
        }
        c.takeEvents();
        c.update(
            dt,
            InputIntent()
              ..jumpPressed = true
              ..jumpHeld = true);
        final ev = c.takeEvents();
        expect(ev, contains(PlayerEvent.jumped));
        expect(ev, isNot(contains(PlayerEvent.wallJumped)));
      });

      test('climbs a single 16-tile wall: hold in, jump on every slide', () {
        final c = mk(tower, style, x: 18 * kTileSize);
        var t = 0.0;
        var wasSliding = false;
        while (t < 12 && !(c.body.onGround && c.body.bottom <= 3 * kTileSize)) {
          final i = InputIntent()
            ..dirX = 1
            ..jumpHeld = true;
          // Jump from the floor, then again each time a slide starts.
          if ((c.body.onGround && t < 0.1) ||
              (c.wallSliding && !wasSliding)) {
            i.jumpPressed = true;
          }
          wasSliding = c.wallSliding;
          // Over the top: walk onto the ledge.
          c.update(dt, i);
          t += dt;
        }
        expect(c.body.bottom, closeTo(2 * kTileSize, 0.5),
            reason: 'stands on top of the wall after ${t.toStringAsFixed(1)} s');
        expect(t, lessThan(8));
      });
    });
  }

  test('falling past open air (no wall) never slides', () {
    final c = mk(flat, MoveStyle.classic, y: 4 * kTileSize);
    for (var k = 0; k < 60; k++) {
      c.update(dt, InputIntent()..dirX = 1);
      expect(c.wallSliding, isFalse);
    }
  });

  test('cracked walls are walls too', () {
    final l = LevelData.parse([
      for (var i = 0; i < 6; i++) '.....B${'.' * 10}',
      '..P.......E.....',
      '#' * 16,
    ].join('\n'));
    final c = mk(l, MoveStyle.classic, x: 5 * kTileSize - 12, y: 16);
    for (var k = 0; k < 40; k++) {
      c.update(dt, InputIntent()..dirX = 1);
    }
    expect(c.wallSliding, isTrue, reason: 'cracked wall');
  });

  test('the invisible level edges are not walls: no slide, no climb', () {
    final l = LevelData.parse([
      for (var i = 0; i < 6; i++) '.' * 16,
      '..P.......E.....',
      '#' * 16,
    ].join('\n'));
    for (final (x, dir) in [(0.0, -1.0), (16 * kTileSize - 12, 1.0)]) {
      final c = mk(l, MoveStyle.classic, x: x, y: 16);
      for (var k = 0; k < 40; k++) {
        c.update(dt, InputIntent()..dirX = dir);
        expect(c.wallSliding, isFalse, reason: 'edge at dir $dir');
      }
    }
  });
}
