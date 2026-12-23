// P1-12-AK: inline, non-pausing tutorial popups for each verb (run, jump,
// double jump, dash, wall climb, slide, attack, throw). Each popup must
// appear BEFORE the spot that first needs its verb, close once the verb is
// performed, and never come back; the game never pauses for one. The
// naive hold-right bot's >= 30 s survival on w1_l1 stays pinned in
// test/onboarding_test.dart (the coach only reads the simulation).
import 'dart:io';

import 'package:flame/components.dart' show Vector2;
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/components/hud.dart';
import 'package:pyregrove/game/ember_game.dart';
import 'package:pyregrove/ui/app_state.dart';
import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/game/core_loadout.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/session.dart';
import 'package:pyregrove/game/tuning.dart';
import 'package:pyregrove/game/tutorial_core.dart';

const dt = 1 / 60;

/// Floor on row 16, spawn at column 2, the need at column 20.
LevelData fixture(List<String> rowsAbove, {String floor = ''}) {
  final rows = <String>[
    for (var i = 0; i < 16 - rowsAbove.length; i++) '.' * 40,
    ...rowsAbove,
    floor.isEmpty ? '#' * 40 : floor,
    '#' * 40,
  ];
  return LevelData.parse(rows.join('\n'));
}

String row(Map<int, String> at, {String spawn = ''}) {
  final r = List.filled(40, '.');
  at.forEach((x, c) => r[x] = c);
  if (spawn.isNotEmpty) r[2] = spawn;
  r[38] = r[38] == '.' && spawn.isNotEmpty ? 'E' : r[38];
  return r.join();
}

/// Walk right holding [dirX] = 1 until the popup for [verb] appears (or
/// [maxSeconds]); returns the player's tile column at that moment.
({int? at, LevelSession s, TutorialCoach coach}) walkUntil(
  LevelData l,
  TutorialVerb verb, {
  Set<TutorialVerb>? seen,
  double maxSeconds = 4,
}) {
  final s = LevelSession(l, Loadout.starter(), seed: 3);
  final coach = TutorialCoach(
    seen: seen ??
        {
          for (final v in TutorialVerb.values)
            if (v != verb) v,
        },
  );
  final intent = InputIntent();
  for (var i = 0; i < maxSeconds / dt; i++) {
    intent
      ..dirX = 1
      ..down = false
      ..jumpHeld = false;
    intent.clearEdges();
    s.update(dt, intent);
    coach.update(
      dt,
      TipWorld(
        tileAt: s.tileAt,
        player: s.player,
        enemies: [
          for (final e in s.enemies)
            if (e.alive) (x: e.centerX, y: e.centerY),
        ],
        applesHeld: s.applesHeld,
      ),
      s.takePlayerEvents(),
    );
    if (coach.active == verb) {
      return (
        at: (s.player.body.centerX / kTileSize).floor(),
        s: s,
        coach: coach,
      );
    }
  }
  return (at: null, s: s, coach: coach);
}

void main() {
  group('each popup appears before its first need', () {
    void expectBefore(LevelData l, TutorialVerb v, int needX,
        {Set<TutorialVerb>? seen}) {
      final r = walkUntil(l, v, seen: seen);
      expect(r.at, isNotNull, reason: '$v never appeared');
      expect(needX - r.at!, greaterThanOrEqualTo(3),
          reason: '$v appeared at column ${r.at}, need at $needX');
    }

    test('jump: a two-tile step', () {
      expectBefore(
          fixture([row({20: '#'}), row({20: '#'}, spawn: 'P')]),
          TutorialVerb.jump,
          20);
    });

    test('jump: a spike pit', () {
      expectBefore(
          fixture([row({}, spawn: 'P')],
              floor: '${'#' * 20}^^${'#' * 18}'),
          TutorialVerb.jump,
          20);
    });

    test('double jump: a four-tile wall', () {
      expectBefore(
          fixture([
            for (var i = 0; i < 3; i++) row({20: '#'}),
            row({20: '#'}, spawn: 'P'),
          ]),
          TutorialVerb.doubleJump,
          20);
    });

    test('wall climb: an eight-tile wall', () {
      expectBefore(
          fixture([
            for (var i = 0; i < 7; i++) row({20: '#'}),
            row({20: '#'}, spawn: 'P'),
          ]),
          TutorialVerb.wallClimb,
          20);
    });

    test('slide: a one-tile-tall gap', () {
      expectBefore(
          fixture([
            row({for (var x = 20; x < 25; x++) x: '#'}),
            row({}, spawn: 'P'),
          ]),
          TutorialVerb.slide,
          20);
    });

    test('dash: a spike pit, once jumping is learned', () {
      expectBefore(
          fixture([row({}, spawn: 'P')],
              floor: '${'#' * 20}^^${'#' * 18}'),
          TutorialVerb.dash,
          20,
          seen: {
            for (final v in TutorialVerb.values)
              if (v != TutorialVerb.dash) v,
          });
    });

    // The need is the enemy itself (it patrols): at the moment the popup
    // rises the enemy must still be >= 3 tiles ahead.
    void expectEnemyAhead(LevelData l, TutorialVerb v) {
      final r = walkUntil(l, v);
      expect(r.at, isNotNull, reason: '$v never appeared');
      final e = r.s.enemies.firstWhere((e) => e.alive);
      final gap = (e.centerX - r.s.player.body.centerX) / kTileSize;
      expect(gap, greaterThanOrEqualTo(3), reason: '$v with the enemy $gap tiles ahead');
    }

    test('attack: an enemy ahead', () {
      expectEnemyAhead(fixture([row({22: 'T'}, spawn: 'P')]), TutorialVerb.attack);
    });

    test('throw: apples in the pouch and an enemy ahead', () {
      expectEnemyAhead(fixture([row({4: 'a', 26: 'T'}, spawn: 'P')]),
          TutorialVerb.throwApple);
    });

    test('run: at once, the very first time', () {
      final s = LevelSession(fixture([row({}, spawn: 'P')]),
          Loadout.starter(), seed: 1);
      final coach = TutorialCoach();
      coach.update(dt, TipWorld(tileAt: s.tileAt, player: s.player), const []);
      expect(coach.active, TutorialVerb.run);
    });
  });

  group('closing and learning', () {
    final step = fixture([row({20: '#'}), row({20: '#'}, spawn: 'P')]);

    test('performing the verb closes its popup for good', () {
      final r = walkUntil(step, TutorialVerb.jump);
      final s = r.s, coach = r.coach;
      final intent = InputIntent()..jumpPressed = true;
      s.update(dt, intent);
      coach.update(dt, TipWorld(tileAt: s.tileAt, player: s.player),
          s.takePlayerEvents());
      expect(coach.active, isNull);
      expect(coach.seen, contains(TutorialVerb.jump));
      expect(coach.seenChanged, isTrue);
      // Never again, even at the next step.
      final again = walkUntil(step, TutorialVerb.jump, seen: coach.seen);
      expect(again.at, isNull);
    });

    test('running learns "run" and closes it', () {
      final s = LevelSession(fixture([row({}, spawn: 'P')]),
          Loadout.starter(), seed: 1);
      final coach = TutorialCoach();
      final intent = InputIntent()..dirX = 1;
      for (var i = 0; i < 60; i++) {
        s.update(dt, intent);
        coach.update(dt, TipWorld(tileAt: s.tileAt, player: s.player),
            s.takePlayerEvents());
      }
      expect(coach.seen, contains(TutorialVerb.run));
      expect(coach.active, isNot(TutorialVerb.run));
    });

    test('an ignored popup times out and is shelved for the level', () {
      final s = LevelSession(fixture([row({20: '#'}), row({20: '#'}, spawn: 'P')]),
          Loadout.starter(), seed: 1);
      final coach = TutorialCoach(seen: {
        for (final v in TutorialVerb.values)
          if (v != TutorialVerb.jump) v,
      });
      // Stand still 6 tiles from the step facing it: the popup rises...
      s.player.body.x = 14 * kTileSize + 2;
      final idle = InputIntent();
      var shown = false;
      for (var i = 0; i < (kTipMaxSeconds + 1) / dt; i++) {
        s.update(dt, idle);
        coach.update(dt, TipWorld(tileAt: s.tileAt, player: s.player),
            s.takePlayerEvents());
        if (coach.active == TutorialVerb.jump) shown = true;
      }
      expect(shown, isTrue);
      // ...then closes, unlearned, and does not nag again this level.
      expect(coach.active, isNull);
      expect(coach.seen, isNot(contains(TutorialVerb.jump)));
    });

    test('the game never pauses for a popup: time runs on', () {
      final r = walkUntil(step, TutorialVerb.jump);
      final t0 = r.s.time;
      final intent = InputIntent()..dirX = 1;
      for (var i = 0; i < 30; i++) {
        r.s.update(dt, intent);
      }
      expect(r.s.time, closeTo(t0 + 30 * dt, 1e-6));
    });
  });

  group('first level and saves', () {
    test('w1_l1: "run" at spawn, "jump" before the first step', () {
      final l = LevelData.parse(
          File('assets/levels/w1_l1.txt').readAsStringSync());
      final s = LevelSession(l, Loadout.starter(), seed: 5);
      final coach = TutorialCoach();
      final intent = InputIntent();
      final order = <TutorialVerb, int>{};
      for (var i = 0; i < 6 / dt; i++) {
        intent
          ..dirX = 1
          ..down = false
          ..jumpHeld = false;
        intent.clearEdges();
        s.update(dt, intent);
        coach.update(dt, TipWorld(tileAt: s.tileAt, player: s.player),
            s.takePlayerEvents());
        final a = coach.active;
        if (a != null) {
          order.putIfAbsent(a, () => (s.player.body.centerX / kTileSize).floor());
        }
      }
      expect(order.keys.first, TutorialVerb.run);
      // The first step of w1_l1 is the 2-tile block at column 20.
      expect(order[TutorialVerb.jump], isNotNull);
      expect(order[TutorialVerb.jump]!, lessThanOrEqualTo(17));
    });

    test('learned verbs round-trip through the save; old saves start empty',
        () {
      final save = SaveData(tipsSeen: {'jump', 'slide'});
      final back = SaveData.fromJson(save.toJson());
      expect(back.tipsSeen, {'jump', 'slide'});
      final legacy = save.toJson()..remove('tipsSeen');
      expect(SaveData.fromJson(legacy).tipsSeen, isEmpty);
    });

    test('a player who finished the first level is not taught its verbs', () {
      expect(kTipsKnownFromFirstLevel, {
        TutorialVerb.run,
        TutorialVerb.jump,
        TutorialVerb.doubleJump,
        TutorialVerb.attack,
        TutorialVerb.throwApple,
      });
      // The new verbs still get their popups.
      for (final v in [
        TutorialVerb.dash,
        TutorialVerb.wallClimb,
        TutorialVerb.slide,
      ]) {
        expect(kTipsKnownFromFirstLevel, isNot(contains(v)));
      }
    });
  });

  group('in game', () {
    Future<EmberGame> boot(SaveData save) async {
      TestWidgetsFlutterBinding.ensureInitialized();
      AppState.diskWrites = false;
      AppState.init(store: SaveStore(), save: save);
      final game = EmberGame(levelId: 'w1_l1', seedOverride: 42);
      game.onGameResize(Vector2(800, 450));
      await game.onLoad();
      game.mount();
      await game.ready();
      game.update(0);
      return game;
    }

    test('a new player sees "run" at once, and time keeps running', () async {
      final game = await boot(SaveData());
      expect(
          game.camera.viewport.children.whereType<TutorialPopup>().length, 1);
      game.update(1 / 60);
      expect(game.coach.active, TutorialVerb.run);
      final t0 = game.session.time;
      for (var i = 0; i < 30; i++) {
        game.update(1 / 60);
      }
      expect(game.session.time, greaterThan(t0 + 0.4));
    });

    test('learning a verb in game is written to the save', () async {
      final save = SaveData();
      final game = await boot(save);
      game.touchRight = true;
      for (var i = 0; i < 90; i++) {
        game.update(1 / 60);
      }
      expect(save.tipsSeen, contains('run'));
    });

    test('a returning player is only taught the new verbs', () async {
      final game = await boot(SaveData(tutorialSeen: true));
      game.update(1 / 60);
      expect(game.coach.seen, containsAll(kTipsKnownFromFirstLevel));
      expect(game.coach.active, isNot(TutorialVerb.run));
    });
  });
}
