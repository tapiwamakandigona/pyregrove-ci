// P2-02-AK springs: legend, launch height per style, the level-invariant
// bound and its opt-in, controls on every scheme, the reachability model and
// a fixture level the runner bot clears.
//
// Control scheme (pinned here): a spring needs no button. Walking or falling
// onto it launches you, so the touch arrows, the joystick and the keyboard
// all work the same. The double jump and air dash come back on launch, and
// an early Jump release never cuts a spring's height.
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

import 'reachability_test.dart'
    show loadGrid, springTallRise, unreachableTargets;
import 'support/piece_bot.dart';

const dt = 1 / 120;
const fixture = 'test/fixtures/levels/p2_springs.txt';

/// The level invariant from test/jump_arc_test.dart: a double jump rises
/// less than 4.9 tiles. A normal spring launch must stay under it.
const doubleJumpInvariant = 4.9;

String pad({String meta = ''}) =>
    '''
$meta
..............................
..............................
..............................
..............................
..............................
..............................
..............................
..............................
..............................
..............................
..P...J.....................E.
##############################
''';

LevelSession session(String src, {MoveStyle style = MoveStyle.classic}) =>
    LevelSession(LevelData.parse(src), Loadout.starter(style: style), seed: 1);

/// Walk right onto the pad, then let go of everything except [hold] (Jump
/// held or not) and return the launch's peak rise in tiles.
double launchPeak(
  LevelSession s, {
  bool hold = false,
  bool releaseEarly = false,
  void Function(LevelSession s, double riseTiles)? during,
}) {
  final floor = s.player.body.bottom;
  final i = InputIntent()..dirX = 1;
  var launched = false;
  var since = 0;
  var peak = floor;
  for (var f = 0; f < 600; f++) {
    i.clearEdges();
    s.update(dt, i);
    final ev = s.takePlayerEvents();
    if (ev.contains(PlayerEvent.sprung)) {
      launched = true;
      i
        ..dirX = 0
        ..jumpHeld = hold || releaseEarly;
      since = 0;
    }
    if (launched) {
      since++;
      if (releaseEarly && since > 4) i.jumpHeld = false;
      final b = s.player.body;
      if (b.bottom < peak) peak = b.bottom;
      during?.call(s, (floor - b.bottom) / kTileSize);
    }
  }
  expect(launched, isTrue, reason: 'never reached the spring');
  return (floor - peak) / kTileSize;
}

void main() {
  group('legend and parser', () {
    test("'J' parses to a spring standing on its floor", () {
      final l = LevelData.parse(pad());
      expect(l.spawns.where((s) => s.kind == SpawnKind.spring), hasLength(1));
      final s = session(pad());
      expect(s.springs.single.tx, 6);
      expect(s.springs.single.bottom, 11 * kTileSize);
      expect(l.tallSprings, isFalse);
    });

    test('a spring with no floor under it is rejected', () {
      expect(
        () => LevelData.parse('''
......
..J...
......
P....E
######
'''),
        throwsA(isA<LevelParseException>()),
      );
    });

    test('only "meta: springs=tall" opts in', () {
      expect(
        LevelData.parse(pad(meta: 'meta: springs=tall')).tallSprings,
        isTrue,
      );
      expect(
        () => LevelData.parse(pad(meta: 'meta: springs=huge')),
        throwsA(isA<LevelParseException>()),
      );
    });

    test('only the workshop bonuses introduce normal-height springs', () {
      for (final f in Directory('assets/levels').listSync()) {
        final src = File(f.path).readAsStringSync();
        final l = LevelData.parse(src);
        expect(
          l.spawns.any((s) => s.kind == SpawnKind.spring),
          f.path.endsWith('w1_canopy.txt') || f.path.endsWith('w2_foundry.txt'),
          reason: f.path,
        );
        expect(l.tallSprings, isFalse, reason: f.path);
      }
    });
  });

  group('launch height', () {
    for (final style in MoveStyle.values) {
      test('${style.name}: rises ~kSpringRiseTiles, inside the invariant', () {
        final plain = launchPeak(session(pad(), style: style));
        final held = launchPeak(session(pad(), style: style), hold: true);
        expect(plain, closeTo(kSpringRiseTiles, 0.15));
        expect(held, closeTo(kSpringRiseTiles, 0.25));
        expect(plain, lessThan(doubleJumpInvariant));
        expect(held, lessThan(doubleJumpInvariant));
      });

      test('${style.name}: the tall launch only in a level that opts in', () {
        final tall = launchPeak(
          session(pad(meta: 'meta: springs=tall'), style: style),
          hold: true,
        );
        expect(tall, closeTo(kSpringTallRiseTiles, 0.25));
      });
    }

    test('Classic: letting go of Jump early never cuts the launch', () {
      final plain = launchPeak(session(pad()));
      final cut = launchPeak(session(pad()), releaseEarly: true);
      expect(cut, closeTo(plain, 0.05));
    });

    test('the double jump comes back and adds height', () {
      final s = session(pad());
      s.player.airJumpsUsed = 1;
      s.player.airDashUsed = true;
      var fired = false;
      final peak = launchPeak(
        s,
        during: (s, rise) {
          if (s.player.airJumpsUsed > 0 || fired) return;
          expect(s.player.airDashUsed, isFalse);
          if (s.player.body.vy > -10) {
            // Near the apex: double jump.
            final i = InputIntent()
              ..jumpPressed = true
              ..jumpHeld = true;
            s.update(dt, i);
            fired = true;
          }
        },
      );
      expect(fired, isTrue);
      expect(peak, greaterThan(kSpringRiseTiles + 1.5));
    });
  });

  group('contact', () {
    test('falling onto a spring bounces you back up', () {
      final s = session(pad());
      // Drop the player from 5 tiles above the pad.
      s.player.body
        ..x = 6 * kTileSize + 2
        ..y = 5 * kTileSize;
      var sprung = false;
      for (var f = 0; f < 240 && !sprung; f++) {
        s.update(dt, InputIntent());
        sprung = s.takePlayerEvents().contains(PlayerEvent.sprung);
      }
      expect(sprung, isTrue);
      expect(s.player.body.vy, lessThan(0));
      expect(s.springs.single.squash, greaterThan(0));
    });

    test('a dash into a spring ends the dash and launches', () {
      final s = session(pad());
      final i = InputIntent()..rollPressed = true;
      var sprung = false;
      for (var f = 0; f < 120 && !sprung; f++) {
        s.update(dt, i);
        i.clearEdges();
        sprung = s.takePlayerEvents().contains(PlayerEvent.sprung);
      }
      expect(sprung, isTrue);
      expect(s.player.rolling, isFalse);
    });

    test('the coil animation: coiled, sprung, then rest', () {
      expect(LevelPiecesComponent.springFrame(0), 0);
      expect(LevelPiecesComponent.springFrame(kSpringSquashTime), 1);
      expect(LevelPiecesComponent.springFrame(kSpringSquashTime * 0.5), 2);
      expect(LevelPiecesComponent.springFrame(kSpringSquashTime * 0.1), 0);
    });
  });

  group('every control scheme', () {
    test('joystick: pushing right walks onto the spring and launches', () {
      final s = session(pad());
      final stick = joystickIntent(kJoystickRadius, 0);
      final i = InputIntent()
        ..dirX = stick.dirX
        ..down = stick.down
        ..aimY = stick.aimY;
      var sprung = false;
      for (var f = 0; f < 240 && !sprung; f++) {
        s.update(dt, i);
        sprung = s.takePlayerEvents().contains(PlayerEvent.sprung);
      }
      expect(sprung, isTrue);
    });
    // The touch arrows and the keyboard feed the same dirX = 1, which every
    // launch test above uses.
  });

  group('reachability model and fixture level', () {
    test(
      'fixture door is unreachable without its spring, reachable with it',
      () {
        final grid = loadGrid(fixture);
        expect(unreachableTargets(grid), isEmpty);
        final noSpring = [for (final r in grid) r.replaceAll('J', '.')];
        expect(unreachableTargets(noSpring), contains(startsWith('E@')));
      },
    );

    test('the tall budget only reaches further', () {
      final grid = loadGrid(fixture);
      expect(unreachableTargets(grid, springBudget: springTallRise), isEmpty);
    });

    for (final style in MoveStyle.values) {
      test('runner bot clears the fixture (${style.name})', () {
        expect(pieceBotCanFinish(fixture, style: style), isTrue);
      });
    }
  });
}
