// P2-07-AK keys and locked doors: legend, pickup, the door opening on
// contact with a key in hand, what survives a respawn, save compatibility,
// the reachability contract and a fixture level the runner bot clears.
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
const fixture = 'test/fixtures/levels/p2_keys_doors.txt';

LevelSession session(String src, {MoveStyle style = MoveStyle.classic}) =>
    LevelSession(LevelData.parse(src), Loadout.starter(style: style), seed: 1);

/// A two-tall door at column 10 between the player and the exit; a key at
/// column 5 only when [withKey].
String corridor({bool withKey = true}) =>
    '''
..........#.......
..........#.......
..........Y.......
.P...${withKey ? 'k' : '.'}....Y....E..
##################
''';

/// Run right for [seconds]; returns the session's events seen.
List<SessionEventKind> runRight(LevelSession s, double seconds) {
  final seen = <SessionEventKind>[];
  for (var f = 0; f < seconds / dt; f++) {
    s.update(dt, InputIntent()..dirX = 1);
    seen.addAll(s.takeEvents().map((e) => e.kind));
  }
  return seen;
}

bool doorShut(LevelSession s, DoorEntity d) =>
    !d.open &&
    [
      for (var y = d.top; y <= d.bottom; y++) s.tileAt(d.tx, y),
    ].every((t) => t == TileKind.door);

void main() {
  group('legend and parser', () {
    test("'k' is a key and 'Y' a solid locked door", () {
      final l = LevelData.parse(corridor());
      expect(l.tileAt(10, 2), TileKind.door);
      expect(l.tileAt(10, 3), TileKind.door);
      expect(l.solidAt(10, 3), isTrue);
      expect(l.spawns.where((s) => s.kind == SpawnKind.key), hasLength(1));
      final s = session(corridor());
      expect(s.doors, hasLength(1), reason: 'a vertical run is one door');
      expect((s.doors.single.top, s.doors.single.bottom), (2, 3));
      expect(s.keysHeld, 0);
    });

    test('a level with more doors than keys is rejected', () {
      expect(
        () => LevelData.parse(corridor(withKey: false)),
        throwsA(isA<LevelParseException>()),
      );
    });

    test('no shipped level uses keys or doors yet', () {
      for (final f in Directory('assets/levels').listSync()) {
        final l = LevelData.parse(File(f.path).readAsStringSync());
        expect(l.spawns.where((s) => s.kind == SpawnKind.key), isEmpty);
        for (final row in l.tiles) {
          expect(row, isNot(contains(TileKind.door)), reason: f.path);
        }
      }
    });
  });

  group('pickup and door', () {
    test('without a key the door holds the player back', () {
      // Bypass the parser's key count to test the shut door on its own.
      final s = session(corridor());
      s.pickups.where((p) => p.kind == SpawnKind.key).single.collected = true;
      runRight(s, 3);
      expect(s.player.body.right, lessThanOrEqualTo(10 * kTileSize + 1e-6));
      expect(doorShut(s, s.doors.single), isTrue);
      expect(s.keysHeld, 0);
    });

    test('the key is picked up, then spent opening the whole door', () {
      final s = session(corridor());
      final seen = runRight(s, 4);
      expect(seen, contains(SessionEventKind.keyPickup));
      expect(seen, contains(SessionEventKind.doorOpen));
      expect(
        seen.indexOf(SessionEventKind.keyPickup),
        lessThan(seen.indexOf(SessionEventKind.doorOpen)),
      );
      final d = s.doors.single;
      expect(d.open, isTrue);
      expect(s.tileAt(10, 2), TileKind.empty);
      expect(s.tileAt(10, 3), TileKind.empty);
      expect(s.keysHeld, 0);
      expect(s.player.body.left, greaterThan(11 * kTileSize));
      expect(s.wallsDirty, isTrue, reason: 'tile layer must redraw');
    });

    test('one key opens one door; the next stays shut', () {
      final s = session('''
..........#....#...
..........Y....Y...
.P..kk....Y....Y.E.
###################
''');
      // Two keys parsed; take one away so only one is in play.
      s.pickups.where((p) => p.kind == SpawnKind.key).first.collected = true;
      runRight(s, 5);
      expect(s.doors[0].open, isTrue);
      expect(doorShut(s, s.doors[1]), isTrue);
      expect(s.keysHeld, 0);
      expect(s.player.body.right, lessThanOrEqualTo(15 * kTileSize + 1e-6));
    });
  });

  group('respawn and new runs', () {
    test('keys held and opened doors survive a checkpoint respawn', () {
      final s = session('''
..........#..........
..........Y..........
.P..kk....Y.....^^.E.
#####################
''');
      // Collect both keys, open the door with one, then die on the spikes.
      final seen = <SessionEventKind>[];
      for (var f = 0; f < 8 / dt && s.lives == kStartingLives; f++) {
        if (seen.contains(SessionEventKind.doorOpen)) s.player.hearts = 1;
        s.update(dt, InputIntent()..dirX = 1);
        seen.addAll(s.takeEvents().map((e) => e.kind));
      }
      expect(seen, contains(SessionEventKind.doorOpen));
      for (var f = 0; f < 3 / dt; f++) {
        s.update(dt, InputIntent());
        seen.addAll(s.takeEvents().map((e) => e.kind));
      }
      expect(seen, contains(SessionEventKind.respawned));
      expect(s.doors.single.open, isTrue);
      expect(s.tileAt(10, 2), TileKind.empty);
      expect(s.keysHeld, 1);
      // A new run starts over.
      final fresh = session(File(fixture).readAsStringSync());
      expect(fresh.keysHeld, 0);
      expect(fresh.doors.every((d) => doorShut(fresh, d)), isTrue);
    });
  });

  group('invariants over seeded input sequences', () {
    test('keys are conserved and doors are either fully shut or open', () {
      final src = File(fixture).readAsStringSync();
      final keys = LevelData.parse(
        src,
      ).spawns.where((s) => s.kind == SpawnKind.key).length;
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
          final collected = s.pickups
              .where((p) => p.kind == SpawnKind.key && p.collected)
              .length;
          final opened = s.doors.where((d) => d.open).length;
          expect(s.keysHeld, greaterThanOrEqualTo(0));
          expect(s.keysHeld + opened, collected, reason: 'seed $seed f $f');
          expect(collected, lessThanOrEqualTo(keys));
          for (final d in s.doors) {
            for (var y = d.top; y <= d.bottom; y++) {
              expect(
                s.tileAt(d.tx, y),
                d.open ? TileKind.empty : TileKind.door,
              );
            }
          }
        }
      }
    });
  });

  group('save compatibility', () {
    test('keys never reach the save; a legacy save round-trips unchanged', () {
      final legacy = {...SaveData(coins: 40, feathers: 2).toJson()};
      final legacyText = jsonEncode(legacy);
      final back = SaveData.fromJson(
        jsonDecode(legacyText) as Map<String, dynamic>,
      );
      expect(jsonEncode(back.toJson()), legacyText);
      final keys = back.toJson().keys.join(',').toLowerCase();
      expect(keys, isNot(contains('door')));
      expect(keys, isNot(contains('keys')));
    });
  });

  group('closed door blocks enemies and projectiles', () {
    // Door at column 10 (rows 0-3 sealed: '#' above 'Y'); the key is taken
    // out of play so the door stays shut.
    LevelSession shut(String src) {
      final s = session(src);
      for (final p in s.pickups.where((p) => p.kind == SpawnKind.key)) {
        p.collected = true;
      }
      return s;
    }

    const doorLeft = 10 * kTileSize, doorRight = 11 * kTileSize;

    test('a walking Thornling turns at the shut door', () {
      final s = shut('''
..........#.......
..........#.......
..........Y.......
.Pk....T..Y....E..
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
      expect(maxRight, greaterThan(doorLeft - 1), reason: 'it met the door');
      expect(doorShut(s, s.doors.single), isTrue);
    });

    test('a thrown apple breaks on the shut door', () {
      final s = shut(corridor().replaceFirst('.P...k', '.k...P'));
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
      expect(seen, contains(SessionEventKind.appleThrown));
      expect(seen, contains(SessionEventKind.appleBroke));
      expect(s.appleProjectiles.where((a) => a.active), isEmpty);
    });

    test('an enemy ember shot breaks on the shut door', () {
      final s = shut(corridor());
      // Fire one shot rightwards at door height (pool entry, as a totem).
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
      expect(sh.active, isFalse);
    });
  });

  group('reachability: door choice and push-block keys', () {
    test('a dead-end door first in reading order does not hide the exit', () {
      // Two doors, two keys: opening the right door first reaches the
      // second key and the exit; the left door is an empty dead end.
      final g = loadGrid('test/fixtures/levels/p2_keys_doors_choice.txt');
      expect(unreachableTargets(g), isEmpty);
    });

    test('a key reached only after a push opens a door', () {
      final g = loadGrid('test/fixtures/levels/p2_keys_doors_push.txt');
      expect(unreachableTargets(g), isEmpty);
      final noBlock = [for (final r in g) r.replaceAll('Q', '.')];
      expect(unreachableTargets(noBlock), contains(startsWith('k@')));
      final noKey = [for (final r in g) r.replaceAll('k', '.')];
      expect(unreachableTargets(noKey), contains(startsWith('E@')));
    });
  });

  group('reachability model and fixture level', () {
    test('fixture exit is unreachable without the key, reachable with it', () {
      final grid = loadGrid(fixture);
      expect(unreachableTargets(grid), isEmpty);
      final without = [for (final r in grid) r.replaceAll('k', '.')];
      expect(unreachableTargets(without), contains(startsWith('E@')));
    });

    for (final style in MoveStyle.values) {
      test('runner bot clears the fixture (${style.name})', () {
        expect(pieceBotCanFinish(fixture, style: style), isTrue);
      });
    }
  });
}
