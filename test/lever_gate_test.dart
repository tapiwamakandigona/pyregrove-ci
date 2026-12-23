// P2-08-AK levers and gates: legend and linkage, a lever pulled on touch
// opening its own gate, repeated and held contact, what survives a
// respawn, save compatibility, enemies and projectiles at a shut gate, the
// reachability contract and a fixture level the runner bot clears.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/game/core_loadout.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/session.dart';
import 'package:pyregrove/game/tuning.dart';

import 'reachability_test.dart' show loadGrid, unreachableTargets;
import 'support/piece_bot.dart';

const dt = 1 / 120;
const fixture = 'test/fixtures/levels/p2_levers_gates.txt';

LevelSession session(String src, {MoveStyle style = MoveStyle.classic}) =>
    LevelSession(LevelData.parse(src), Loadout.starter(style: style), seed: 1);

/// A two-tall gate at column 10 between the player and the exit; its lever
/// at column 5.
const corridor = '''
..........#.......
..........#.......
..........I.......
.P...l....I....E..
##################
''';

List<SessionEventKind> run(LevelSession s, double seconds, double dirX) {
  final seen = <SessionEventKind>[];
  for (var f = 0; f < seconds / dt; f++) {
    s.update(dt, InputIntent()..dirX = dirX);
    seen.addAll(s.takeEvents().map((e) => e.kind));
  }
  return seen;
}

bool gateShut(LevelSession s, GateEntity g) =>
    !g.open &&
    [
      for (var y = g.top; y <= g.bottom; y++) s.tileAt(g.tx, y),
    ].every((t) => t == TileKind.gate);

void main() {
  group('legend, parser and linkage', () {
    test("'l' is a lever and 'I' a solid gate; a run is one gate", () {
      final l = LevelData.parse(corridor);
      expect(l.tileAt(10, 2), TileKind.gate);
      expect(l.tileAt(10, 3), TileKind.gate);
      expect(l.solidAt(10, 3), isTrue);
      expect(l.spawns.where((s) => s.kind == SpawnKind.lever), hasLength(1));
      final s = session(corridor);
      expect(s.gates, hasLength(1));
      expect((s.gates.single.top, s.gates.single.bottom), (2, 3));
      expect(s.levers.single.gate, same(s.gates.single));
      expect(s.levers.single.pulled, isFalse);
    });

    test('lever count must equal gate count', () {
      expect(
        () => LevelData.parse(corridor.replaceFirst('l', '.')),
        throwsA(isA<LevelParseException>()),
      );
      expect(
        () => LevelData.parse(corridor.replaceFirst('.P', 'lP')),
        throwsA(isA<LevelParseException>()),
      );
    });

    test('the n-th lever drives the n-th gate in reading order', () {
      final s = session('''
....#...#.....
....I...I.....
.llPI...I...E.
##############
''');
      expect(s.levers[0].gate, same(s.gates[0]));
      expect(s.levers[1].gate, same(s.gates[1]));
      expect(s.gates[0].tx, 4);
      expect(s.gates[1].tx, 8);
    });

    test('workshop bonuses introduce one matched lever and gate', () {
      for (final f in Directory('assets/levels').listSync()) {
        final l = LevelData.parse(File(f.path).readAsStringSync());
        final workshop =
            f.path.endsWith('w1_canopy.txt') ||
            f.path.endsWith('w2_foundry.txt');
        expect(
          l.spawns.where((s) => s.kind == SpawnKind.lever).length,
          workshop ? 1 : 0,
          reason: f.path,
        );
        expect(
          l.tiles.any((row) => row.contains(TileKind.gate)),
          workshop,
          reason: f.path,
        );
      }
    });
  });

  group('pulling a lever', () {
    test('the shut gate holds the player back until the lever is pulled', () {
      final s = session(corridor.replaceFirst('.P...l', '.l...P'));
      run(s, 3, 1);
      expect(s.player.body.right, lessThanOrEqualTo(10 * kTileSize + 1e-6));
      expect(gateShut(s, s.gates.single), isTrue);
    });

    test('touching the lever opens its whole gate once', () {
      final s = session(corridor);
      final seen = run(s, 4, 1);
      expect(
        seen.where((k) => k == SessionEventKind.leverPulled),
        hasLength(1),
      );
      expect(seen.where((k) => k == SessionEventKind.gateOpen), hasLength(1));
      expect(s.levers.single.pulled, isTrue);
      expect(s.gates.single.open, isTrue);
      expect(s.tileAt(10, 2), TileKind.empty);
      expect(s.tileAt(10, 3), TileKind.empty);
      expect(s.player.body.left, greaterThan(11 * kTileSize));
      expect(s.wallsDirty, isTrue);
    });

    test('standing on, leaving and re-touching a lever never re-shuts it', () {
      final s = session(corridor);
      final seen = <SessionEventKind>[];
      // Walk onto the lever, stand on it, back off, return several times.
      for (var rep = 0; rep < 4; rep++) {
        seen.addAll(run(s, 0.45, 1));
        seen.addAll(run(s, 0.5, 0));
        seen.addAll(run(s, 0.45, -1));
      }
      expect(
        seen.where((k) => k == SessionEventKind.leverPulled),
        hasLength(1),
      );
      expect(seen.where((k) => k == SessionEventKind.gateOpen), hasLength(1));
      expect(s.gates.single.open, isTrue);
      expect(s.tileAt(10, 3), TileKind.empty);
    });

    test('pulling the first lever leaves the second gate shut', () {
      final s = session('''
....#...#.....
....I...I.....
.Pl.I...I..lE.
##############
''');
      // Lever 0 (column 2) drives gate 0; lever 1 sits past gate 1.
      expect(s.levers, hasLength(2));
      run(s, 3, 1);
      expect(s.levers[0].pulled, isTrue);
      expect(s.gates[0].open, isTrue);
      expect(
        gateShut(s, s.gates[1]),
        isTrue,
        reason: 'lever 1 is unreached, its gate stays shut',
      );
      expect(s.player.body.right, lessThanOrEqualTo(8 * kTileSize + 1e-6));
    });
    test('pulling the second lever opens only the second gate', () {
      // Lever 0 (column 1, row 0) is walled in and never reached; gate 0 is
      // the column-12 run (top row 0). Lever 1 (column 2) drives gate 1 at
      // column 8.
      final s = session('''
#l#.........I...
###.........I...
........I...I...
.Pl.....I...I.E.
################
''');
      expect(s.levers, hasLength(2));
      expect(s.gates.map((g) => g.tx), [12, 8]);
      final seen = run(s, 3, 1);
      expect(s.levers[0].pulled, isFalse);
      expect(s.levers[1].pulled, isTrue);
      expect(s.gates[1].open, isTrue);
      expect(s.tileAt(8, 3), TileKind.empty);
      expect(
        gateShut(s, s.gates[0]),
        isTrue,
        reason: 'lever 0 is unpulled, its gate stays shut',
      );
      expect(seen.where((k) => k == SessionEventKind.gateOpen), hasLength(1));
      expect(s.player.body.right, lessThanOrEqualTo(12 * kTileSize + 1e-6));
    });
  });

  group('respawn and new runs', () {
    test('pulled levers and open gates survive a checkpoint respawn', () {
      final s = session('''
..........#..........
..........I..........
.P..l.....I.....^^.E.
#####################
''');
      final seen = <SessionEventKind>[];
      for (var f = 0; f < 8 / dt && s.lives == kStartingLives; f++) {
        if (seen.contains(SessionEventKind.gateOpen)) s.player.hearts = 1;
        s.update(dt, InputIntent()..dirX = 1);
        seen.addAll(s.takeEvents().map((e) => e.kind));
      }
      expect(seen, contains(SessionEventKind.gateOpen));
      for (var f = 0; f < 3 / dt; f++) {
        s.update(dt, InputIntent());
        seen.addAll(s.takeEvents().map((e) => e.kind));
      }
      expect(seen, contains(SessionEventKind.respawned));
      expect(s.levers.single.pulled, isTrue);
      expect(s.gates.single.open, isTrue);
      expect(s.tileAt(10, 2), TileKind.empty);
      // Back at the start, touching the lever again changes nothing.
      seen.clear();
      seen.addAll(run(s, 1, 1));
      expect(seen, isNot(contains(SessionEventKind.leverPulled)));
      final fresh = session(File(fixture).readAsStringSync());
      expect(fresh.levers.every((l) => !l.pulled), isTrue);
      expect(fresh.gates.every((g) => gateShut(fresh, g)), isTrue);
    });
  });

  group('invariants over seeded input sequences', () {
    test('a gate is open exactly when its lever is pulled', () {
      final src = File(fixture).readAsStringSync();
      for (var seed = 1; seed <= 25; seed++) {
        final s = session(src);
        var r = seed * 2654435761 % 4294967296;
        final i = InputIntent();
        for (var f = 0; f < 120 * 12; f++) {
          if (f % 15 == 0) {
            r = (r * 1103515245 + 12345) % 2147483648;
            i
              ..dirX = (r % 3) - 1.0
              ..jumpHeld = (r >> 4) % 2 == 0;
          }
          s.player.hearts = 3;
          s.update(dt, i);
          s.takeEvents();
          for (final l in s.levers) {
            expect(l.gate.open, l.pulled, reason: 'seed $seed f $f');
            for (var y = l.gate.top; y <= l.gate.bottom; y++) {
              expect(
                s.tileAt(l.gate.tx, y),
                l.pulled ? TileKind.empty : TileKind.gate,
              );
            }
          }
        }
      }
    });
  });

  group('save compatibility', () {
    test('lever state never reaches the save; a legacy save round-trips', () {
      final legacyText = jsonEncode(SaveData(coins: 40, feathers: 2).toJson());
      final back = SaveData.fromJson(
        jsonDecode(legacyText) as Map<String, dynamic>,
      );
      expect(jsonEncode(back.toJson()), legacyText);
      final keys = back.toJson().keys.join(',').toLowerCase();
      expect(keys, isNot(contains('lever')));
      expect(keys, isNot(contains('gate')));
    });
  });

  group('shut gate blocks enemies and projectiles', () {
    // The lever sits behind the player (walled off where a knock-back could
    // reach it), so the gate stays shut.
    const doorLeft = 10 * kTileSize, doorRight = 11 * kTileSize;

    test('a walking Thornling turns at the shut gate', () {
      final s = session('''
..........#.......
..........#.......
..........I.......
l#P....T..I....E..
##################
''');
      final t = s.enemies.single;
      var maxRight = 0.0;
      for (var f = 0; f < 6 / dt; f++) {
        s.player.hearts = 3;
        s.update(dt, InputIntent());
        s.takeEvents();
        maxRight = t.body.right > maxRight ? t.body.right : maxRight;
        expect(t.body.right, lessThanOrEqualTo(doorLeft + 1e-6));
      }
      expect(maxRight, greaterThan(doorLeft - 1));
      expect(gateShut(s, s.gates.single), isTrue);
    });

    test('a thrown apple breaks on the shut gate', () {
      final s = session(corridor.replaceFirst('.P...l', 'l....P'));
      s.applesHeld = 3;
      s.player.facing = 1;
      final seen = <SessionEventKind>[];
      for (var f = 0; f < 2 / dt; f++) {
        s.update(dt, InputIntent()..throwPressed = f == 0);
        seen.addAll(s.takeEvents().map((e) => e.kind));
        for (final a in s.appleProjectiles.where((a) => a.active)) {
          expect(a.x, lessThan(doorRight));
        }
      }
      expect(seen, contains(SessionEventKind.appleBroke));
      expect(s.levers.single.pulled, isFalse, reason: 'apples pull nothing');
    });

    test('an enemy ember shot breaks on the shut gate', () {
      final s = session(corridor.replaceFirst('.P...l', 'l....P'));
      final sh = s.emberShots.first
        ..active = true
        ..x = 6 * kTileSize
        ..y = 3.5 * kTileSize
        ..vx = 120
        ..vy = 0;
      final seen = <SessionEventKind>[];
      for (var f = 0; f < 2 / dt; f++) {
        s.update(dt, InputIntent());
        seen.addAll(s.takeEvents().map((e) => e.kind));
        if (sh.active) expect(sh.x, lessThan(doorRight));
      }
      expect(seen, contains(SessionEventKind.emberShotBroke));
    });

    test('an enemy walking over a lever does not pull it', () {
      final s = session('''
..........#.......
..........#.......
..........I.......
.P.l..T...I....E..
##################
''');
      s.player.body.x = 0; // keep the player clear of the lever
      for (var f = 0; f < 6 / dt; f++) {
        s.player.hearts = 3;
        s.update(dt, InputIntent());
        s.takeEvents();
      }
      expect(s.levers.single.pulled, isFalse);
    });
  });

  group('reachability model and fixtures', () {
    test(
      'fixture exit is unreachable without the lever, reachable with it',
      () {
        final grid = loadGrid(fixture);
        expect(unreachableTargets(grid), isEmpty);
        final without = [for (final r in grid) r.replaceAll('l', '.')];
        expect(unreachableTargets(without), contains(startsWith('E@')));
      },
    );

    test('a lever reached only after a push opens its gate', () {
      final g = loadGrid('test/fixtures/levels/p2_levers_gates_push.txt');
      expect(unreachableTargets(g), isEmpty);
      final noBlock = [for (final r in g) r.replaceAll('Q', '.')];
      expect(unreachableTargets(noBlock), contains(startsWith('E@')));
    });

    test('keys/doors regressions still hold alongside gates', () {
      expect(
        unreachableTargets(
          loadGrid('test/fixtures/levels/p2_keys_doors_choice.txt'),
        ),
        isEmpty,
      );
      expect(
        unreachableTargets(
          loadGrid('test/fixtures/levels/p2_keys_doors_push.txt'),
        ),
        isEmpty,
      );
    });

    for (final style in MoveStyle.values) {
      test('runner bot clears the fixture (${style.name})', () {
        expect(pieceBotCanFinish(fixture, style: style), isTrue);
      });
    }
  });
}
