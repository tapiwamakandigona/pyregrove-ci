// P1-02-AK: the Steady movement style (owner decision 1, 2026-10-07).
// Steady is the reference game's feel adapted to Pyregrove's scale: every
// jump reaches the same height, the second jump fires at once and adds
// height, the fall is slower, ledge grace is ~0.2 s and the dash is a short
// fast burst. These tests pin its arc, coyote time and dash in TILES and
// MILLISECONDS, and keep it inside the level invariants every shipped level
// was authored against (test/jump_arc_test.dart). Update the pinned values
// in the same commit as any Steady tuning change.
//
// Measured Steady arc (2026-10-07):
//   full jump:  2.33 tiles high, apex 292 ms, airtime 583 ms (Classic 558)
//   tap jump:   identical to the full jump (no hold-to-jump-higher)
//   full+run:   4.08 tiles horizontal range (Classic 4.12; run 112 vs 118)
//   double:     4.20 tiles total rise, 6.36 tiles range at full run
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/game/core_loadout.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/session.dart';
import 'package:pyregrove/game/tuning.dart';
import 'package:pyregrove/ui/app_state.dart';
import 'package:pyregrove/ui/settings_screen.dart';

const dt = 1 / 120;

final flat = LevelData.parse('''
....................................................................
....................................................................
....................................................................
....................................................................
....................................................................
....................................................................
....................................................................
.P................................................................E.
####################################################################
''');

PlayerCore mk({MoveStyle style = MoveStyle.steady}) {
  final s = flat.playerSpawn;
  final c = PlayerCore(
    x: s.x * kTileSize + 2,
    y: (s.y + 1) * kTileSize - 20,
    tileAt: flat.tileAt,
    style: style,
  );
  final idle = InputIntent();
  for (var i = 0; i < 30; i++) {
    c.update(dt, idle);
  }
  c.takeEvents();
  return c;
}

class Arc {
  double heightTiles = 0, apexMs = 0, airtimeMs = 0, rangeTiles = 0;
}

/// Same harness as jump_arc_test.dart, with the movement style injected.
Arc measure({
  required bool tap,
  bool air = false,
  bool run = false,
  MoveStyle style = MoveStyle.steady,
}) {
  final c = mk(style: style);
  final i = InputIntent();
  if (run) {
    final pre = InputIntent()..dirX = 1;
    for (var k = 0; k < 60; k++) {
      pre.clearEdges();
      c.update(dt, pre);
    }
  }
  final y0 = c.body.y, x0 = c.body.x;
  var t = 0.0;
  var minY = c.body.y;
  double apexT = 0;
  var jumped = false, airJumped = false;
  double landedAt = -1;
  while (t < 3.0) {
    i
      ..dirX = (run ? 1 : 0)
      ..down = false;
    i.clearEdges();
    if (!jumped) {
      i.jumpPressed = true;
      jumped = true;
    }
    i.jumpHeld = tap ? (t < 0.09) : true;
    if (air &&
        jumped &&
        !airJumped &&
        c.body.vy > -40 &&
        c.body.vy < 40 &&
        t > 0.05) {
      i.jumpPressed = true;
      airJumped = true;
    }
    c.update(dt, i);
    t += dt;
    if (c.body.y < minY) {
      minY = c.body.y;
      apexT = t;
    }
    if (t > 0.1 && c.body.onGround && landedAt < 0) {
      landedAt = t;
      break;
    }
  }
  return Arc()
    ..heightTiles = (y0 - minY) / kTileSize
    ..apexMs = apexT * 1000
    ..airtimeMs = landedAt * 1000
    ..rangeTiles = (c.body.x - x0) / kTileSize;
}

void step(PlayerCore c, double seconds, void Function(InputIntent) drive) {
  final i = InputIntent();
  var t = 0.0;
  while (t < seconds) {
    i.clearEdges();
    drive(i);
    c.update(dt, i);
    t += dt;
  }
}

void main() {
  group('Steady arc', () {
    test('full jump: 2.33 tiles high, apex ~292 ms, airtime ~583 ms', () {
      final a = measure(tap: false);
      expect(a.heightTiles, closeTo(2.33, 0.05));
      expect(a.apexMs, closeTo(292, 10));
      expect(a.airtimeMs, closeTo(583, 10));
    });

    test('every jump goes to the same height: a tap equals a full hold', () {
      final tap = measure(tap: true);
      final full = measure(tap: false);
      expect(tap.heightTiles, closeTo(full.heightTiles, 0.01));
      expect(tap.airtimeMs, closeTo(full.airtimeMs, 1));
    });

    test('the fall is slower than Classic (longer airtime, same height)', () {
      final steady = measure(tap: false);
      final classic = measure(tap: false, style: MoveStyle.classic);
      expect(steady.heightTiles, closeTo(classic.heightTiles, 0.05));
      expect(steady.airtimeMs, greaterThan(classic.airtimeMs + 10));
    });

    test('full jump at run speed: ~4.08 tiles of horizontal range', () {
      expect(measure(tap: false, run: true).rangeTiles, closeTo(4.08, 0.08));
    });

    test('double jump fires at once, adds height: ~4.20 tiles total', () {
      final c = mk();
      step(c, 0.15, (i) {
        if (c.body.onGround) {
          i.jumpPressed = true;
          i.jumpHeld = true;
        }
      });
      c.takeEvents();
      final rising = c.body.vy;
      expect(rising, lessThan(-kApexHangSpeed), reason: 'still rising fast');
      step(c, dt, (i) => i.jumpPressed = true);
      expect(
        c.takeEvents(),
        contains(PlayerEvent.airJumped),
        reason: 'Steady never queues the second jump',
      );
      expect(c.body.vy, lessThan(rising));
      expect(measure(tap: false, air: true).heightTiles, closeTo(4.20, 0.08));
    });

    test('double jump at run speed: ~6.36 tiles, covers the 6-tile budget', () {
      final a = measure(tap: false, air: true, run: true);
      expect(a.rangeTiles, closeTo(6.36, 0.10));
      expect(
        a.rangeTiles,
        greaterThan(6.0),
        reason: 'must cover the 6-tile gap budget in world*_levels_test',
      );
    });

    test('terminal fall speed is kSteadyMaxFallSpeed', () {
      final c = PlayerCore(
        x: 32,
        y: 0,
        tileAt: (x, y) => TileKind.empty,
        style: MoveStyle.steady,
      );
      step(c, 2, (_) {});
      expect(c.body.vy, kSteadyMaxFallSpeed);
      expect(kSteadyMaxFallSpeed, lessThan(kForgivingMaxFallSpeed));
    });

    test(
      'level-margin invariants hold in Steady (all 14 levels stay valid)',
      () {
        final ground = measure(tap: false, run: true);
        expect(
          ground.rangeTiles,
          lessThan(4.5),
          reason: 'range creep would trivialise gap set-pieces',
        );
        final single = measure(tap: false);
        expect(
          single.heightTiles,
          lessThan(2.9),
          reason: '3-tile ledges must stay out of single-jump reach',
        );
        final dbl = measure(tap: false, air: true);
        expect(
          dbl.heightTiles,
          lessThan(4.9),
          reason: '5-tile walls must stay out of double-jump reach',
        );
      },
    );
  });

  group('Steady coyote time', () {
    // Walk off a ledge and press jump N seconds after the floor ends.
    bool jumpsAfter(double delay, MoveStyle style) {
      final l = LevelData.parse('''
....................
....................
....................
....................
.P..................
#####...............
....................
....................
....................
....................
....................
....................
....................
....................
..................E.
####################
''');
      final s = l.playerSpawn;
      final c = PlayerCore(
        x: s.x * kTileSize + 2,
        y: (s.y + 1) * kTileSize - 20,
        tileAt: l.tileAt,
        style: style,
      );
      step(c, 0.3, (_) {});
      var leftAt = -1.0;
      var t = 0.0;
      final i = InputIntent();
      while (t < 2) {
        i.clearEdges();
        i.dirX = 1;
        if (leftAt >= 0 && t - leftAt >= delay) {
          i.jumpPressed = true;
          i.jumpHeld = true;
          c.update(dt, i);
          return c.takeEvents().contains(PlayerEvent.jumped);
        }
        c.update(dt, i);
        if (leftAt < 0 && !c.body.onGround) leftAt = t;
        t += dt;
      }
      return false;
    }

    test('kSteadyCoyoteTime is 0.20 s', () {
      expect(kSteadyCoyoteTime, 0.20);
      expect(mk().coyoteTime, kSteadyCoyoteTime);
      expect(mk(style: MoveStyle.classic).coyoteTime, kCoyoteTime);
    });

    test(
      'a jump 0.17 s after leaving the ledge still fires in Steady only',
      () {
        expect(jumpsAfter(0.17, MoveStyle.steady), isTrue);
        expect(jumpsAfter(0.17, MoveStyle.classic), isFalse);
      },
    );

    test('a jump 0.25 s after leaving the ledge is a fall in Steady', () {
      expect(jumpsAfter(0.25, MoveStyle.steady), isFalse);
    });
  });

  group('Steady dash', () {
    test('ground dash: kSteadyDashSpeed for kSteadyDashDuration', () {
      final c = mk();
      step(c, dt, (i) => i.rollPressed = true);
      expect(c.takeEvents(), contains(PlayerEvent.rolled));
      expect(c.body.vx, closeTo(kSteadyDashSpeed * c.facing, 1));
      expect(c.rollDuration, kSteadyDashDuration);
      final x0 = c.body.x;
      step(c, kSteadyDashDuration, (_) {});
      expect(c.rolling, isFalse);
      // ~300 px/s x 0.22 s ≈ 66 px, the reference burst.
      expect(
        c.body.x - x0,
        closeTo(
          kSteadyDashSpeed * kSteadyDashDuration,
          kSteadyDashSpeed * dt * 3,
        ),
      );
    });

    test('i-frames cover at least 70 % of the dash', () {
      final c = mk();
      step(c, dt, (i) => i.rollPressed = true);
      expect(c.iFrames, greaterThanOrEqualTo(0.7 * kSteadyDashDuration));
      expect(
        kSteadyDashIFrames,
        greaterThanOrEqualTo(0.7 * kSteadyDashDuration),
      );
    });

    test('air dash: same burst, height held, once per airborne period', () {
      final c = mk();
      step(c, 0.25, (i) {
        if (c.body.onGround) {
          i.jumpPressed = true;
          i.jumpHeld = true;
        }
        i.jumpHeld = true;
      });
      c.takeEvents();
      step(c, dt, (i) => i.rollPressed = true);
      expect(c.takeEvents(), contains(PlayerEvent.airDashed));
      final y0 = c.body.y;
      step(c, kSteadyDashDuration * 0.8, (_) {});
      expect(c.body.y, closeTo(y0, 0.5));
      expect(c.body.vx, closeTo(kSteadyDashSpeed * c.facing, 1));
      step(c, 0.6, (i) => i.rollPressed = true);
      expect(c.takeEvents(), isNot(contains(PlayerEvent.airDashed)));
    });

    test('Classic and Forgiving dashes are unchanged', () {
      for (final style in [MoveStyle.classic, MoveStyle.forgiving]) {
        final c = mk(style: style);
        step(c, dt, (i) => i.rollPressed = true);
        expect(c.body.vx, closeTo(kRollSpeed * c.facing, 1), reason: '$style');
        expect(c.rollDuration, kRollDuration);
      }
    });
  });

  group('Steady in the save, loadout and Settings', () {
    test('Steady round-trips through the save and reaches the player', () {
      final save = SaveData(moveStyle: 'steady');
      final back = SaveData.fromJson(save.toJson());
      expect(back.moveStyle, 'steady');
      expect(Loadout.fromSave(back).style, MoveStyle.steady);
      final level = LevelData.parse('''
.P..E
#####
''');
      expect(
        LevelSession(level, Loadout.fromSave(back)).player.style,
        MoveStyle.steady,
      );
    });

    test('older builds reading a Steady save see an assisted style', () {
      // Builds before Steady only know the bool; Forgiving is the nearest.
      expect(SaveData(moveStyle: 'steady').toJson()['forgivingJumps'], isTrue);
      expect(
        SaveData(moveStyle: 'classic').toJson()['forgivingJumps'],
        isFalse,
      );
    });

    test('saves without moveStyle keep the style they play now', () {
      expect(
        SaveData.fromJson({'version': 2, 'forgivingJumps': false}).moveStyle,
        'classic',
      );
      expect(
        SaveData.fromJson({'version': 2, 'forgivingJumps': true}).moveStyle,
        'forgiving',
      );
      expect(SaveData.fromJson({'version': 2}).moveStyle, 'forgiving');
      expect(
        SaveData.fromJson({'version': 2, 'moveStyle': 'warp'}).moveStyle,
        'forgiving',
        reason: 'an unknown style falls back to the legacy bool',
      );
    });

    testWidgets('Settings offers Forgiving and Steady; the switch is Classic', (
      tester,
    ) async {
      AppState.diskWrites = false;
      AppState.init(
        store: SaveStore(),
        save: SaveData(moveStyle: 'forgiving'),
      );
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      final steady = find.text('Steady');
      await tester.scrollUntilVisible(steady, 100);
      await tester.tap(steady);
      await tester.pump();
      expect(AppState.save.moveStyle, 'steady');
      final setting = find.widgetWithText(SwitchListTile, 'Forgiving jumps');
      await tester.scrollUntilVisible(setting, -100);
      await tester.tap(setting);
      await tester.pump();
      expect(AppState.save.moveStyle, 'classic');
      expect(
        find.text('Steady'),
        findsNothing,
        reason: 'the feel choice hides while Classic is on',
      );
      await tester.tap(setting);
      await tester.pump();
      expect(
        AppState.save.moveStyle,
        'steady',
        reason: 'turning assists back on returns to the last feel',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      AppState.diskWrites = true;
    });
  });
}
