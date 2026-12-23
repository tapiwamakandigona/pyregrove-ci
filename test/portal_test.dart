// P2-04-AK portals: legend (digit pairs), warps that keep velocity and
// facing, no loop softlock, the reachability model and a fixture level the
// runner bot clears.
//
// Control scheme (pinned here): a portal needs no button. Walk, jump or fall
// into a doorway with any control scheme and you come out of its partner.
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
const fixture = 'test/fixtures/levels/p2_portals.txt';

LevelSession session(String src, {MoveStyle style = MoveStyle.classic}) =>
    LevelSession(LevelData.parse(src), Loadout.starter(style: style), seed: 1);

/// Mid-air pair: fall into 1 at column 4 (rows 3-4), come out of the other
/// end at column 20 (rows 3-4), over open floor on both sides.
const air = '''
..............................
..............................
..............................
....1...............1.........
..............................
..............................
..............................
..............................
.P..........................E.
##############################
''';

void main() {
  group('legend and lint', () {
    test('a digit pair parses to two linked portals', () {
      final l = LevelData.parse(air);
      final ends = l.spawns.where((s) => s.kind == SpawnKind.portal).toList();
      expect(ends.map((e) => (e.x, e.y, e.pair)), [(4, 3, 1), (20, 3, 1)]);
      final s = session(air);
      expect(s.portals[0].partner, same(s.portals[1]));
      expect(s.portals[1].partner, same(s.portals[0]));
    });

    test('a portal without exactly one partner is rejected', () {
      expect(
        () => LevelData.parse('.....\n..2..\nP...E\n#####\n'),
        throwsA(isA<LevelParseException>()),
      );
      expect(
        () => LevelData.parse('.......\n.2.2.2.\nP.....E\n#######\n'),
        throwsA(isA<LevelParseException>()),
      );
    });

    test('a doorway blocked above is rejected', () {
      expect(
        () => LevelData.parse('.#...#.\n.3...3.\nP.....E\n#######\n'),
        throwsA(isA<LevelParseException>()),
      );
    });

    test('a pair you would fall straight back into is rejected (loop)', () {
      expect(
        () => LevelData.parse('''
.......
.4.....
.......
.......
.4.....
P.....E
#######
'''),
        throwsA(isA<LevelParseException>()),
      );
      // A floor between them breaks the fall: fine.
      expect(
        LevelData.parse('''
.......
.4.....
.#.....
.......
.4.....
P.....E
#######
''').spawns.where((s) => s.kind == SpawnKind.portal),
        hasLength(2),
      );
    });

    test('no shipped level uses portals yet', () {
      for (final f in Directory('assets/levels').listSync()) {
        final l = LevelData.parse(File(f.path).readAsStringSync());
        expect(
          l.spawns.any((s) => s.kind == SpawnKind.portal),
          isFalse,
          reason: f.path,
        );
      }
    });
  });

  group('warping', () {
    test('velocity and facing are preserved through a pair', () {
      // Twin runs: one through the portals, one with them removed. On the
      // warp frame the velocities and facing match exactly.
      final s = session(air);
      final twin = session(air.replaceAll('1', '.'));
      for (final x in [s, twin]) {
        x.player.body
          ..x = 4 * kTileSize
          ..y = 0
          ..vx = 30; // drifting right; no air friction keeps it
        x.player.facing = 1;
      }
      final i = InputIntent();
      for (var f = 0; f < 240; f++) {
        s.update(dt, i);
        twin.update(dt, i);
        if (s.takeEvents().any((e) => e.kind == SessionEventKind.portalWarp)) {
          expect(s.player.body.vx, twin.player.body.vx);
          expect(s.player.body.vy, twin.player.body.vy);
          expect(s.player.facing, twin.player.facing);
          expect(s.player.body.centerX, closeTo(20 * kTileSize + 8, 0.01));
          expect(s.player.body.vx, 30);
          return;
        }
      }
      fail('never warped');
    });

    test('arriving never bounces you back: the far door waits', () {
      final s = session(air);
      s.player.body
        ..x = 4 * kTileSize + 2
        ..y = 3 * kTileSize - 4;
      s.update(dt, InputIntent());
      expect(s.player.body.centerX, closeTo(20 * kTileSize + 8, 0.01));
      s.takeEvents(); // the warp in
      // Hover in the far doorway for a second (gravity carries you through
      // it): you are never sent back.
      var warps = 0;
      for (var f = 0; f < 120; f++) {
        s.update(dt, InputIntent());
        warps += s
            .takeEvents()
            .where((e) => e.kind == SessionEventKind.portalWarp)
            .length;
      }
      expect(warps, 0);
      expect(s.player.body.centerX, closeTo(20 * kTileSize + 8, 0.5));
    });

    test('walking back in after leaving warps you back (two-way)', () {
      final s = session(fixtureSrc());
      final i = InputIntent()..dirX = 1;
      var warps = 0;
      for (var f = 0; f < 120 && warps == 0; f++) {
        s.update(dt, i);
        warps += s
            .takeEvents()
            .where((e) => e.kind == SessionEventKind.portalWarp)
            .length;
      }
      expect(warps, 1);
      expect(s.player.body.centerX, greaterThan(16 * kTileSize));
      // Walk right out of the far door, then back left into it.
      final r = InputIntent()..dirX = 1;
      for (var f = 0; f < 30; f++) {
        s.update(dt, r);
      }
      final l = InputIntent()..dirX = -1;
      for (var f = 0; f < 90 && warps == 1; f++) {
        s.update(dt, l);
        warps += s
            .takeEvents()
            .where((e) => e.kind == SessionEventKind.portalWarp)
            .length;
      }
      expect(warps, 2);
      expect(s.player.body.centerX, lessThan(11 * kTileSize));
    });

    test('joystick: pushing right walks through the portal', () {
      final s = session(fixtureSrc());
      final stick = joystickIntent(kJoystickRadius, 0);
      final i = InputIntent()
        ..dirX = stick.dirX
        ..down = stick.down
        ..aimY = stick.aimY;
      for (var f = 0; f < 240; f++) {
        s.update(dt, i);
      }
      expect(s.player.body.centerX, greaterThan(16 * kTileSize));
    });
  });

  group('reachability model and fixture level', () {
    test('fixture door is reachable only through the portals', () {
      final grid = loadGrid(fixture);
      expect(unreachableTargets(grid), isEmpty);
      final none = [for (final r in grid) r.replaceAll('1', '.')];
      expect(unreachableTargets(none), contains(startsWith('E@')));
    });

    for (final style in MoveStyle.values) {
      test('runner bot clears the fixture (${style.name})', () {
        expect(pieceBotCanFinish(fixture, style: style), isTrue);
      });
    }
  });
}

String fixtureSrc() => File(fixture).readAsStringSync();
