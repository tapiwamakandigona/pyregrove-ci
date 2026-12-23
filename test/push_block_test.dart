// P2-03-AK push blocks: legend, push speed, falling and stacking, the
// reachability model (block layouts) and a fixture level the bot clears.
//
// Control scheme (pinned here): pushing needs no button. Walk into a block
// on the ground (left/right on the touch arrows, the joystick or the
// keyboard) and after kPushDelay it slides one tile at kPushSpeed; keep
// leaning in and it keeps sliding. Blocks are solid: stand on them and
// jump from them like any floor.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
const fixture = 'test/fixtures/levels/p2_push_blocks.txt';

LevelSession session(String src, {MoveStyle style = MoveStyle.classic}) =>
    LevelSession(LevelData.parse(src), Loadout.starter(style: style), seed: 1);

void step(LevelSession s, InputIntent i, int frames) {
  for (var f = 0; f < frames; f++) {
    s.update(dt, i);
    i.clearEdges();
  }
}

const flat = '''
................................
................................
................................
................................
.P....Q.......................E.
################################
''';

void main() {
  group('legend and parser', () {
    test("'Q' parses to a solid push block", () {
      final l = LevelData.parse(flat);
      expect(l.tileAt(6, 4), TileKind.pushBlock);
      expect(l.solidAt(6, 4), isTrue);
      final s = session(flat);
      expect(s.blocks.single.tx, 6);
      expect(s.blocks.single.ty, 4);
    });

    test('no shipped level uses push blocks yet', () {
      for (final f in Directory('assets/levels').listSync()) {
        final l = LevelData.parse(File(f.path).readAsStringSync());
        for (final row in l.tiles) {
          expect(row.contains(TileKind.pushBlock), isFalse, reason: f.path);
        }
      }
    });
  });

  group('pushing', () {
    test('leaning in for kPushDelay starts the slide', () {
      final s = session(flat);
      final i = InputIntent()..dirX = 1;
      // Walk up to the block.
      var touchFrame = -1;
      for (var f = 0; f < 240; f++) {
        s.update(dt, i);
        if (touchFrame < 0 && s.player.body.right >= 6 * kTileSize - 0.01) {
          touchFrame = f;
        }
        if (s.blocks.single.tx != 6) {
          final waited = (f - touchFrame) * dt;
          expect(waited, greaterThanOrEqualTo(kPushDelay - 0.02));
          expect(waited, lessThan(kPushDelay + 0.05));
          return;
        }
      }
      fail('the block never moved');
    });

    test('push speed is kPushSpeed, and the player is held to it', () {
      final s = session(flat);
      final i = InputIntent()..dirX = 1;
      while (s.blocks.single.tx == 6) {
        s.update(dt, i);
      }
      final k = s.blocks.single;
      final x0 = k.x;
      var maxVx = 0.0;
      for (var f = 0; f < 240; f++) {
        s.update(dt, i);
        maxVx = s.player.body.vx > maxVx ? s.player.body.vx : maxVx;
        // The player never overlaps the block's sprite.
        expect(s.player.body.right, lessThanOrEqualTo(k.x + 0.5));
      }
      final speed = (k.x - x0) / 2.0;
      expect(speed, closeTo(kPushSpeed, 3.0));
      expect(maxVx, lessThanOrEqualTo(kPushSpeed + 0.01));
    });

    test('a block stops at a wall', () {
      final s = session('''
..........
..........
.P..Q#...E
##########
''');
      step(s, InputIntent()..dirX = 1, 360);
      expect(s.blocks.single.tx, 4);
      expect(s.tileAt(4, 2), TileKind.pushBlock);
    });

    test('a block with a block on top is too heavy to push', () {
      final s = session('''
..........
....Q.....
.P..Q....E
##########
''');
      step(s, InputIntent()..dirX = 1, 240);
      expect(s.blocks.map((k) => k.tx), everyElement(4));
    });

    test('joystick: pushing the stick right pushes the block', () {
      final s = session(flat);
      final stick = joystickIntent(kJoystickRadius, 0);
      step(
        s,
        InputIntent()
          ..dirX = stick.dirX
          ..down = stick.down
          ..aimY = stick.aimY,
        240,
      );
      expect(s.blocks.single.tx, greaterThan(6));
    });
  });

  group('falling and stacking', () {
    test('pushed off a ledge, a block drops and stacks on another', () {
      final s = session('''
..............
..............
.P..Q.........
######........
######........
......Q......E
##############
''');
      step(s, InputIntent()..dirX = 1, 360);
      final pushed = s.blocks.firstWhere((k) => k.homeX == 4);
      expect(pushed.moving, isFalse);
      expect((pushed.tx, pushed.ty), (6, 4), reason: 'sits on the lower block');
      expect(s.tileAt(6, 4), TileKind.pushBlock);
      expect(s.tileAt(6, 5), TileKind.pushBlock);
    });

    test('a falling block waits rather than land in the player', () {
      final s = session('''
.........
.Q.......
.=.......
.P......E
#########
''');
      // Open the platform under the block; the player stands right below.
      s.grid[2][1] = TileKind.empty;
      step(s, InputIntent(), 60);
      final k = s.blocks.single;
      expect(k.ty, 1, reason: "the player's head fills the row below");
      expect(s.player.isDead, isFalse);
      step(s, InputIntent()..dirX = 1, 60); // step out from under
      step(s, InputIntent(), 60);
      expect(k.ty, 3, reason: 'then it drops to the floor');
    });

    test('blocks are floors: stand on one and jump from it', () {
      final s = session('''
..........
..........
....Q.....
.P..Q....E
##########
''');
      final p = s.player;
      p.body
        ..x = 4 * kTileSize + 2
        ..y = 2 * kTileSize - kPlayerHeight;
      step(s, InputIntent(), 30);
      expect(p.body.onGround, isTrue);
      expect(p.body.bottom, closeTo(2 * kTileSize, 0.01));
      step(
        s,
        InputIntent()
          ..jumpPressed = true
          ..jumpHeld = true,
        10,
      );
      expect(p.body.bottom, lessThan(2 * kTileSize - 8));
    });

    test('a death puts every block back home', () {
      final s = session(flat);
      step(s, InputIntent()..dirX = 1, 240);
      expect(s.blocks.single.tx, greaterThan(6));
      s.player.kill();
      s.update(dt, InputIntent()); // death is noticed
      for (var f = 0; f < 600 && s.blocks.single.tx != 6; f++) {
        s.update(dt, InputIntent());
      }
      expect(s.blocks.single.tx, 6);
      expect(s.tileAt(6, 4), TileKind.pushBlock);
    });
  });

  group('reachability model and fixture level', () {
    test('fixture door is reached only by pushing the block to the wall', () {
      final grid = loadGrid(fixture);
      expect(unreachableTargets(grid), isEmpty);
      final noBlock = [for (final r in grid) r.replaceAll('Q', '.')];
      expect(unreachableTargets(noBlock), contains(startsWith('E@')));
    });

    test('the model never pushes a block that is too heavy', () {
      // The door needs one block against the 5-high wall. The only blocks
      // are a stack: the bottom one is too heavy and the top one has no
      // floor beside it to push from.
      final grid = [
        '...............E..',
        '............######',
        '............######',
        '............######',
        '..Q.........######',
        '.PQ.........######',
        '##################',
      ];
      expect(unreachableTargets(grid), contains(startsWith('E@')));
    });

    for (final style in MoveStyle.values) {
      test('runner bot pushes and clears the fixture (${style.name})', () {
        expect(pieceBotCanFinish(fixture, style: style), isTrue);
      });
    }
  });
}
