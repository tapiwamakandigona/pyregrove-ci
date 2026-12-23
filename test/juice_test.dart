// AKP-3 game-juice contracts (headless): damage amounts ride on enemyHit
// events, damage numbers respect their live-cap and lifecycle, and the
// squash timer is render-only state that decays.
import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/components/dash_fx.dart';
import 'package:pyregrove/game/components/fx.dart';
import 'package:pyregrove/game/components/player_component.dart';
import 'package:pyregrove/game/core_loadout.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/player/player_core.dart';
import 'package:pyregrove/game/session.dart';
import 'package:pyregrove/game/tuning.dart';
import 'package:pyregrove/game/swing_weight.dart';

const dt = 1 / 120;

void main() {
  dashStreakTests();
  juiceTuneUpTests();
  test('melee enemyHit events carry the damage dealt', () {
    // Purpose-built arena: a thornling on flat ground next to spawn.
    final rows = List.generate(20, (_) => List.filled(30, '.'));
    for (var x = 0; x < 30; x++) {
      for (var y = 16; y < 20; y++) {
        rows[y][x] = '#';
      }
    }
    rows[15][3] = 'P';
    rows[15][8] = 'T';
    rows[15][27] = 'E';
    final l = LevelData.parse(
        'meta: name=T\nmeta: world=1\n'
        '${rows.map((r) => r.join()).join('\n')}');
    final s = LevelSession(l, Loadout.starter(), seed: 5);
    final intent = InputIntent();
    final amounts = <int>[];
    var t = 0.0;
    while (t < 20 && amounts.isEmpty) {
      intent.clearEdges();
      s.player.hearts = 3;
      // Chase the patrolling thornling itself, swing when in reach.
      final dx = s.enemies.first.centerX - s.player.body.centerX;
      intent.dirX = dx.abs() > 20 ? dx.sign : 0;
      if (dx.abs() < 34 && (t * 120).round() % 40 == 0) {
        intent.attackPressed = true;
      }
      s.update(dt, intent);
      for (final e in s.takeEvents()) {
        if (e.kind == SessionEventKind.enemyHit) amounts.add(e.amount);
      }
      t += dt;
    }
    expect(amounts, isNotEmpty, reason: 'bot never landed a hit in 20s');
    final base = Loadout.starter().weapon.damage;
    for (final a in amounts) {
      expect(a, greaterThanOrEqualTo(base),
          reason: 'enemyHit.amount must carry real damage');
    }
  });

  test('damage numbers: live cap accounting', () {
    // The pool contract is constructor increments, onRemove decrements,
    // update() self-removes after `life`. Exercise it directly — the
    // component needs no game to honor the accounting.
    final spawned = <DamageNumberFx>[];
    while (DamageNumberFx.hasBudget) {
      spawned.add(DamageNumberFx(Vector2.zero(), 3));
      expect(spawned.length, lessThanOrEqualTo(DamageNumberFx.maxLive),
          reason: 'cap must bound live numbers');
    }
    expect(spawned.length, DamageNumberFx.maxLive);
    expect(DamageNumberFx.hasBudget, isFalse);
    for (final fx in spawned) {
      // ignore: invalid_use_of_internal_member
      fx.onRemove();
    }
    expect(DamageNumberFx.hasBudget, isTrue,
        reason: 'removed numbers must return their budget');
    // A crit lives longer than a normal hit (bigger beat, longer read).
    expect(DamageNumberFx(Vector2.zero(), 5, crit: true).life,
        greaterThan(DamageNumberFx(Vector2.zero(), 5).life));
    DamageNumberFx.resetLiveForTest();
  });

  test('takeoff stretch decays; squash outranks stretch on conflict', () {
    final pc = PlayerComponent();
    pc.triggerStretch();
    expect(pc.stretchActive, isTrue);
    pc.decaySquash(0.05);
    expect(pc.stretchActive, isTrue);
    pc.decaySquash(0.06); // past 0.10s total
    expect(pc.stretchActive, isFalse);
    // Both live: render branch checks squash first - assert both flags can
    // coexist so the else-if ordering stays meaningful.
    pc.triggerStretch();
    pc.triggerSquash();
    expect(pc.squashActive && pc.stretchActive, isTrue);
  });

  test('B7 hard-landing crouch: deeper, longer, outranks normal squash', () {
    final pc = PlayerComponent();
    // Hard landing replaces the normal squash outright.
    pc.triggerSquash();
    pc.triggerHardSquash();
    expect(pc.hardSquashActive, isTrue);
    expect(pc.squashActive, isFalse,
        reason: 'deep crouch must replace the 80ms squash, not stack');
    // Longer than the normal squash: still live at 0.10s (normal is gone
    // by 0.08), decayed by 0.17s.
    pc.decaySquash(0.10);
    expect(pc.hardSquashActive, isTrue);
    pc.decaySquash(0.07);
    expect(pc.hardSquashActive, isFalse);
    // Cosmetic only: render-side state, no input/physics coupling to assert
    // — the flag lives on the component, PlayerCore is untouched.
  });

  test('landing squash decays and never touches the body', () {
    final pc = PlayerComponent();
    pc.triggerSquash();
    // Decay is handled in update(); it needs no game reference for that.
    // 0.08s window: still squashing at 0.04, gone by 0.1.
    // (update uses game.session for animation state, so drive the timer
    // directly through the public API contract instead.)
    expect(pc.squashActive, isTrue);
    pc.decaySquash(0.04);
    expect(pc.squashActive, isTrue);
    pc.decaySquash(0.06);
    expect(pc.squashActive, isFalse);
  });
}

// P1-01-AK: dash motion streaks + poof on the ground roll and the air dash,
// inside the kMaxLiveParticles budget.
LevelSession _flatArena() {
  final rows = List.generate(20, (_) => List.filled(40, '.'));
  for (var x = 0; x < 40; x++) {
    for (var y = 16; y < 20; y++) {
      rows[y][x] = '#';
    }
  }
  rows[15][4] = 'P';
  rows[15][38] = 'E';
  final l = LevelData.parse(
    'meta: name=T\nmeta: world=1\n'
    '${rows.map((r) => r.join()).join('\n')}',
  );
  return LevelSession(l, Loadout.starter(), seed: 3);
}

void _releaseAll(Iterable<PositionComponent> fx) {
  for (final c in fx) {
    // ignore: invalid_use_of_internal_member
    c.onRemove();
  }
}

void dashStreakTests() {
  group('P1-01 dash streaks', () {
    setUp(FxBudget.resetForTest);
    tearDown(FxBudget.resetForTest);

    test('ground roll and air dash each spawn a streak and a poof', () {
      final s = _flatArena();
      final intent = InputIntent();
      final seen = <PlayerEvent, List<PositionComponent>>{};
      var t = 0.0;
      while (t < 3 && seen.length < 2) {
        intent.clearEdges();
        // Settle, roll on the ground at 0.5 s, jump at 1.4 s, air dash
        // at 1.55 s (well after the roll cooldown).
        final f = (t * 120).round();
        if (f == 60) intent.rollPressed = true;
        if (f == 168) {
          intent.jumpPressed = true;
          intent.jumpHeld = true;
        }
        if (f == 186) intent.rollPressed = true;
        s.update(dt, intent);
        for (final e in s.takePlayerEvents()) {
          final fx = dashFxFor(e, s.player);
          if (e == PlayerEvent.rolled || e == PlayerEvent.airDashed) {
            seen[e] = fx;
          } else {
            expect(fx, isEmpty, reason: '$e must not spawn dash fx');
          }
        }
        t += dt;
      }
      for (final e in [PlayerEvent.rolled, PlayerEvent.airDashed]) {
        final fx = seen[e];
        expect(fx, isNotNull, reason: '$e never fired');
        expect(
          fx!.whereType<DashStreakFx>(),
          hasLength(1),
          reason: '$e: one streak',
        );
        expect(fx.whereType<PuffFx>(), hasLength(1), reason: '$e: one poof');
        // The streak trails BEHIND the dash direction.
        final streak = fx.whereType<DashStreakFx>().single;
        expect(streak.dir, s.player.facing);
      }
      expect(FxBudget.live, lessThanOrEqualTo(kMaxLiveParticles));
    });

    test('dash fx never push live particles past kMaxLiveParticles', () {
      final s = _flatArena();
      final spawned = <PositionComponent>[];
      var empties = 0;
      for (var i = 0; i < 200; i++) {
        final fx = dashFxFor(
          i.isEven ? PlayerEvent.rolled : PlayerEvent.airDashed,
          s.player,
        );
        if (fx.isEmpty) empties++;
        spawned.addAll(fx);
        expect(FxBudget.live, lessThanOrEqualTo(kMaxLiveParticles));
      }
      expect(
        empties,
        greaterThan(0),
        reason: 'spam must hit the budget and be skipped',
      );
      _releaseAll(spawned);
      expect(FxBudget.live, 0, reason: 'removed fx return their budget');
      expect(dashFxFor(PlayerEvent.rolled, s.player), isNotEmpty);
    });

    test('streak tracks the dashing body, then fades out and is removed', () {
      var head = 100.0;
      final streak = DashStreakFx(Vector2(100, 50), dir: 1, headX: () => head);
      expect(streak.length, 0);
      head = 140;
      streak.update(0.1);
      expect(streak.length, closeTo(40 - DashStreakFx.headGap, 0.001));
      head = 400; // never longer than the cap, whatever the body does
      streak.update(0.1);
      expect(streak.length, DashStreakFx.maxLength);
      final world = Component();
      streak.parent = world;
      streak.update(DashStreakFx.life);
      expect(streak.isRemoving || streak.parent == null, isTrue);
    });
  });
}

// P1-13-AK: hit freeze and movement juice tune-up.
void juiceTuneUpTests() {
  group('P1-13 hit freeze', () {
    test('every ordinary freeze stays under 0.12 s', () {
      expect(kOrdinaryPauseCeiling, 0.12);
      for (final w in SwingWeight.values) {
        expect(kHitPause * hitPauseMul(w), lessThan(kOrdinaryPauseCeiling));
        expect(kKillPause * hitPauseMul(w), lessThan(kOrdinaryPauseCeiling));
      }
      expect(kHurtPause, lessThan(kOrdinaryPauseCeiling));
      expect(kHurtPause, greaterThan(0));
    });

    test('taking a hit freezes the sim for kHurtPause, then play resumes',
        () {
      final s = _flatArena();
      final idle = InputIntent();
      for (var i = 0; i < 60; i++) {
        s.update(dt, idle);
      }
      expect(s.player.damage(1, from: s.player.body.centerX + 10), isTrue);
      // As every damage site in the session does: count it, take events.
      s.hitsTaken++;
      s.player.takeEvents();
      s.update(dt, idle);
      expect(s.hitPause, closeTo(kHurtPause - dt, 1e-9));
      final t0 = s.time;
      s.update(dt, idle);
      expect(s.time, t0, reason: 'frozen');
      for (var i = 0; i < (kHurtPause / dt).ceil() + 1; i++) {
        s.update(dt, idle);
      }
      expect(s.time, greaterThan(t0), reason: 'resumed');
      // One freeze per hit, not one per frame.
      final t1 = s.time;
      s.update(dt, idle);
      expect(s.time, greaterThan(t1));
    });

    test('a hurt freeze never shortens a longer freeze already running', () {
      final s = _flatArena();
      s.hitPause = 0.2;
      s.hitsTaken++;
      s.update(dt, InputIntent());
      expect(s.hitPause, closeTo(0.2 - dt, 1e-9));
    });
  });

  group('P1-13 landing and wall dust', () {
    setUp(FxBudget.resetForTest);
    tearDown(FxBudget.resetForTest);

    test('a landing spreads two puffs from the feet; hard ones are bigger',
        () {
      final s = _flatArena();
      final p = s.player;
      final soft = landingDustFor(p);
      expect(soft.whereType<PuffFx>(), hasLength(2));
      final xs = soft.map((c) => c.position.x).toList()..sort();
      expect(xs.first, lessThan(p.body.centerX));
      expect(xs.last, greaterThan(p.body.centerX));
      for (final c in soft) {
        expect(c.position.y, p.body.bottom);
      }
      final hard = landingDustFor(p, hard: true);
      expect((hard.first as PuffFx).radius,
          greaterThan((soft.first as PuffFx).radius));
      _releaseAll([...soft, ...hard]);
      expect(FxBudget.live, 0);
    });

    test('sliding down a wall puffs dust at the wall, paced', () {
      final timer = WallDustTimer();
      expect(timer.tick(dt, false), isFalse);
      expect(timer.tick(dt, true), isTrue, reason: 'first puff at once');
      var puffs = 0;
      for (var i = 0; i < 120; i++) {
        if (timer.tick(dt, true)) puffs++;
      }
      // One second of sliding: one puff per kWallDustInterval.
      expect(puffs, (1 / kWallDustInterval).floor());
      expect(timer.tick(dt, false), isFalse);
      final s = _flatArena();
      s.player.facing = 1;
      final fx = wallDustFor(s.player);
      expect(fx.single.position.x, s.player.body.right);
      s.player.facing = -1;
      expect(wallDustFor(s.player).single.position.x, s.player.body.left);
    });

    test('dust spam never pushes live particles past kMaxLiveParticles', () {
      final s = _flatArena();
      final spawned = <PositionComponent>[];
      var skipped = 0;
      for (var i = 0; i < 200; i++) {
        final fx = i.isEven ? landingDustFor(s.player) : wallDustFor(s.player);
        if (fx.isEmpty) skipped++;
        spawned.addAll(fx);
        expect(FxBudget.live, lessThanOrEqualTo(kMaxLiveParticles));
      }
      expect(skipped, greaterThan(0));
      _releaseAll(spawned);
      expect(FxBudget.live, 0);
    });
  });
}
