// P1-07-AK: ground slide and duck (owner decision 5, "also copied: ground
// slide, ducking"). Same numbers in every movement style.
//
// Duck: hold Down on solid ground while (nearly) still. The body shrinks
// to kDuckHeight with the feet planted (so the hurtbox shrinks with it)
// and the player stops: steering only turns them around. Release Down to
// stand, unless a ceiling is in the way.
//
// Slide: press Down while running on solid ground. A burst of
// kSlideSpeed that bleeds off over kSlideDuration with the body as low as
// the duck, so it carries the player under a one-tile gap. Under a ceiling
// the slide keeps at least kSlideMinSpeed until there is room to stand, so
// it never strands the player halfway. Leaving the ground or jumping out
// of a slide clamps the speed to the run speed, so no jump reaches farther
// than it did before (test/jump_arc_test.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/tuning.dart';

const dt = 1 / 60;

final flat = LevelData.parse('''
........................................
........................................
........................................
........................................
.P....................................E.
########################################
''');

// A 5-tile-long, 1-tile-tall tunnel (columns 14-18 on row 3) through a
// wall. Standing, the body (20 px) cannot enter it.
final tunnel = LevelData.parse('''
........................................
........................................
..............#####.....................
.P....................................E.
########################################
''');

// The same tunnel, closed at the far end: a dead end.
final deadEnd = LevelData.parse('''
........................................
........................................
..............#####.....................
.P.................#..................E.
########################################
''');

// Solid ground ends at column 12, then a long drop.
final ledge = LevelData.parse('''
........................................
........................................
.P......................................
.............................E..........
############............................
........................................
........................................
........................................
........................................
########################################
''');

final platformLevel = LevelData.parse('''
........................................
..P...................................E.
.======.................................
........................................
########################################
''');

PlayerCore settle(LevelData l, MoveStyle style) {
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

void step(PlayerCore c, double seconds, void Function(InputIntent) config) {
  final frames = (seconds / dt).round();
  final intent = InputIntent();
  for (var i = 0; i < frames; i++) {
    intent
      ..dirX = 0
      ..down = false
      ..jumpHeld = false;
    intent.clearEdges();
    config(intent);
    c.update(dt, intent);
  }
}

/// Run right at full speed for [seconds].
void runRight(PlayerCore c, double seconds) =>
    step(c, seconds, (i) => i.dirX = 1);

void main() {
  test('tuning: the duck fits under a one-tile gap with room to spare', () {
    expect(kDuckHeight, lessThan(kTileSize));
    expect(kDuckHeight, greaterThanOrEqualTo(8));
    expect(kPlayerHeight, 20);
    expect(kSlideSpeed, greaterThan(kRunSpeed));
    expect(kSlideMinSpeed, greaterThan(0));
  });

  for (final style in MoveStyle.values) {
    group(style.name, () {
      test('holding Down while still ducks: lower body, feet planted', () {
        final c = settle(flat, style);
        final bottom = c.body.bottom;
        final top = c.body.top;
        step(c, 0.1, (i) => i.down = true);
        expect(c.ducking, isTrue);
        expect(c.state, PlayerState.duck);
        expect(c.body.h, kDuckHeight);
        expect(c.body.bottom, closeTo(bottom, 0.01));
        // The hurtbox is the body: its top dropped by the height lost.
        expect(c.body.top, closeTo(top + kPlayerHeight - kDuckHeight, 0.01));
      });

      test('a ducking player stops: steering only turns them round', () {
        final c = settle(flat, style);
        step(c, 0.1, (i) => i.down = true);
        final x = c.body.x;
        step(c, 0.5, (i) {
          i.down = true;
          i.dirX = -1;
        });
        expect(c.body.x, closeTo(x, 0.01));
        expect(c.facing, -1);
        expect(c.ducking, isTrue);
      });

      test('releasing Down stands back up', () {
        final c = settle(flat, style);
        final top = c.body.top;
        step(c, 0.1, (i) => i.down = true);
        step(c, 0.05, (i) {});
        expect(c.ducking, isFalse);
        expect(c.body.h, kPlayerHeight);
        expect(c.body.top, closeTo(top, 0.01));
        expect(c.state, PlayerState.idle);
      });

      test('pressing Down while running slides, faster than the run', () {
        final c = settle(flat, style);
        runRight(c, 0.4);
        step(c, dt, (i) {
          i.dirX = 1;
          i.down = true;
        });
        expect(c.sliding, isTrue);
        expect(c.state, PlayerState.slide);
        expect(c.takeEvents(), contains(PlayerEvent.slid));
        expect(c.body.h, kDuckHeight);
        expect(c.body.vx, greaterThan(c.runSpeed));
      });

      test('the slide bleeds off and ends within its window', () {
        final c = settle(flat, style);
        runRight(c, 0.4);
        step(c, kSlideDuration + 0.05, (i) {
          i.dirX = 1;
          i.down = true;
        });
        expect(c.sliding, isFalse);
        // Down still held: the slide settles into a duck.
        expect(c.ducking, isTrue);
      });

      test('a slide carries momentum under a one-tile gap', () {
        final c = settle(tunnel, style);
        runRight(c, 0.4);
        expect(c.body.right, lessThan(14 * kTileSize));
        // Tap Down once (not held) just before the tunnel.
        var guard = 0;
        while (c.body.right < 13 * kTileSize && guard++ < 200) {
          runRight(c, dt);
        }
        step(c, dt, (i) {
          i.dirX = 1;
          i.down = true;
        });
        step(c, 1.2, (i) {}); // hands off: momentum does the rest
        expect(
          c.body.left,
          greaterThan(19 * kTileSize),
          reason: 'the slide must carry the body out the far side',
        );
        expect(c.body.h, kPlayerHeight, reason: 'stood up once clear');
      });

      test('standing, the same tunnel is a wall', () {
        final c = settle(tunnel, style);
        runRight(c, 2.5);
        expect(c.body.right, closeTo(14 * kTileSize, 0.5));
        expect(c.body.hitWall, isTrue);
      });

      test('no standing up or jumping under a ceiling; crawling works', () {
        final c = settle(deadEnd, style);
        var guard = 0;
        while (c.body.right < 13 * kTileSize && guard++ < 200) {
          runRight(c, dt);
        }
        step(c, dt, (i) {
          i.dirX = 1;
          i.down = true;
        });
        step(c, 1.0, (i) {});
        // Stopped by the dead end, still inside the tunnel.
        expect(c.body.left, greaterThan(14 * kTileSize));
        expect(c.body.h, kDuckHeight);
        expect(c.ducking, isTrue);
        final y = c.body.y;
        step(c, 0.3, (i) => i.jumpPressed = true);
        expect(c.body.y, closeTo(y, 0.01), reason: 'no jump into the roof');
        expect(c.body.h, kDuckHeight);
        // Crawl back out to the left and stand.
        step(c, 3.0, (i) => i.dirX = -1);
        expect(c.body.right, lessThan(14 * kTileSize));
        expect(c.body.h, kPlayerHeight);
      });

      test('sliding off a ledge clamps the speed to the run speed', () {
        final c = settle(ledge, style);
        var guard = 0;
        while (c.body.right < 10 * kTileSize && guard++ < 200) {
          runRight(c, dt);
        }
        step(c, dt, (i) {
          i.dirX = 1;
          i.down = true;
        });
        step(c, 0.3, (i) {});
        expect(c.body.onGround, isFalse);
        expect(c.sliding, isFalse);
        expect(c.body.h, kPlayerHeight);
        expect(c.body.vx.abs(), lessThanOrEqualTo(c.runSpeed + 0.01));
      });

      test('jumping out of a slide: run speed, normal jump', () {
        final c = settle(flat, style);
        runRight(c, 0.4);
        step(c, dt, (i) {
          i.dirX = 1;
          i.down = true;
        });
        c.takeEvents();
        step(c, dt, (i) => i.jumpPressed = true);
        expect(c.takeEvents(), contains(PlayerEvent.jumped));
        expect(c.sliding, isFalse);
        expect(c.body.h, kPlayerHeight);
        expect(c.body.vx.abs(), lessThanOrEqualTo(c.runSpeed + 0.01));
      });

      test('Down + jump on solid ground still rolls, never slides', () {
        final c = settle(flat, style);
        runRight(c, 0.4);
        step(c, dt, (i) {
          i.dirX = 1;
          i.down = true;
          i.jumpPressed = true;
        });
        final ev = c.takeEvents();
        expect(ev, contains(PlayerEvent.rolled));
        expect(ev, isNot(contains(PlayerEvent.slid)));
        expect(c.state, PlayerState.roll);
        expect(c.body.h, kPlayerHeight);
      });

      test('Down on a one-way platform still drops through', () {
        final c = settle(platformLevel, style);
        final top = c.body.bottom;
        step(c, dt, (i) => i.down = true);
        expect(c.ducking, isFalse, reason: 'no duck on a platform');
        expect(c.body.h, kPlayerHeight);
        step(c, 0.5, (i) => i.down = true);
        expect(
          c.body.bottom,
          greaterThan(top + kTileSize),
          reason: 'fell through to the floor below',
        );
      });

      test('a hit while ducking or sliding stands the player up', () {
        final c = settle(flat, style);
        step(c, 0.1, (i) => i.down = true);
        expect(c.damage(1, from: c.body.centerX - 10), isTrue);
        step(c, dt, (i) => i.down = true);
        expect(c.ducking, isFalse);
        expect(c.body.h, kPlayerHeight);
      });

      test('a respawn always stands the player up', () {
        final c = settle(flat, style);
        step(c, 0.1, (i) => i.down = true);
        c.reviveAt(2 * kTileSize, 2 * kTileSize);
        expect(c.body.h, kPlayerHeight);
        expect(c.ducking, isFalse);
        expect(c.sliding, isFalse);
      });
    });
  }
}
