// game/tutorial_core.dart — P1-12-AK: inline tutorial popups, one per verb.
// Pure Dart (no Flame), so "each popup appears before its first need" is
// headless-testable.
//
// The coach looks a few tiles ahead of the player every frame and, the
// first time a verb is about to be needed, raises a small non-pausing
// popup for it (TutorialPopup in components/hud.dart draws it with the HUD
// button's own glyph). A popup closes as soon as the player performs the
// verb (it is then learned for good, saved in SaveData.tipsSeen), when the
// player walks past the spot that needed it, or after [kTipMaxSeconds]; a
// popup that closed unlearned waits for the next level to try again.
//
// Needs, scanned up to [kTipLookAhead] tiles ahead in the facing direction:
//   run         — at once, the first time ever.
//   jump        — a 1-2 tile step or a hazard pit in the way.
//   double jump — a 3-4 tile wall in the way.
//   wall climb  — a wall of 5 tiles or more in the way.
//   slide       — a one-tile-tall gap in the way.
//   attack      — a live enemy close ahead.
//   dash        — a hazard pit ahead, once jumping is learned (a dash
//                 crosses it too, and the dash aims 8 ways now).
//   throw       — apples in the pouch and a live enemy ahead.
// Only one popup shows at a time; earlier verbs in [TutorialVerb] win.
import 'level/level_data.dart';
import 'player/player_core.dart';
import 'tuning.dart';

enum TutorialVerb {
  run,
  jump,
  doubleJump,
  wallClimb,
  slide,
  attack,
  dash,
  throwApple,
}

/// Popup text (English source; translated through groveText at draw time).
const kTipText = <TutorialVerb, String>{
  TutorialVerb.run: 'Hold LEFT or RIGHT to run',
  TutorialVerb.jump: 'Tap JUMP to jump',
  TutorialVerb.doubleJump: 'Tap JUMP again in the air to jump higher',
  TutorialVerb.wallClimb:
      'Slide down a wall, then tap JUMP to kick off and climb',
  TutorialVerb.slide: 'Tap DOWN while running to slide under',
  TutorialVerb.attack: 'Tap SWORD to swing',
  TutorialVerb.dash: 'Tap DASH for a quick burst - hold a direction to aim it',
  TutorialVerb.throwApple: 'Tap the APPLE to throw one',
};

/// Tiles scanned ahead of the player for a need.
const int kTipLookAhead = 6;

/// A popup never stays up longer than this (s).
const double kTipMaxSeconds = 6.0;

/// Verbs a player who already finished the first level knows.
const kTipsKnownFromFirstLevel = {
  TutorialVerb.run,
  TutorialVerb.jump,
  TutorialVerb.doubleJump,
  TutorialVerb.attack,
  TutorialVerb.throwApple,
};

/// What the coach needs to know about the world each frame.
class TipWorld {
  final TileKind Function(int tx, int ty) tileAt;
  final PlayerCore player;

  /// Centres (px) of live, awake-or-asleep enemies.
  final Iterable<({double x, double y})> enemies;
  final int applesHeld;
  final bool appleThrown; // this frame
  const TipWorld({
    required this.tileAt,
    required this.player,
    this.enemies = const [],
    this.applesHeld = 0,
    this.appleThrown = false,
  });
}

class TutorialCoach {
  /// Verbs learned for good (persisted by the caller).
  final Set<TutorialVerb> seen;

  /// Verbs whose popup closed unlearned this level (no second try here).
  final Set<TutorialVerb> _shelved = {};

  TutorialVerb? _active;
  double _activeTime = 0;
  int _needX = 0; // tile column of the need that raised the popup
  int _needDir = 1;
  double _runTime = 0;

  /// True after [seen] gained a verb (the caller saves, then clears it).
  bool seenChanged = false;

  TutorialCoach({Set<TutorialVerb>? seen}) : seen = seen ?? {};

  /// The popup to show, or null.
  TutorialVerb? get active => _active;

  /// Seconds the current popup has been up (drives the fade).
  double get activeTime => _activeTime;

  void _learn(TutorialVerb v) {
    if (seen.add(v)) seenChanged = true;
    if (_active == v) _active = null;
  }

  void update(double dt, TipWorld w, List<PlayerEvent> events) {
    final p = w.player;
    // --- learning: performing a verb learns it, popup or not.
    for (final e in events) {
      switch (e) {
        case PlayerEvent.jumped:
          _learn(TutorialVerb.jump);
        case PlayerEvent.airJumped:
          _learn(TutorialVerb.doubleJump);
        case PlayerEvent.wallJumped:
          _learn(TutorialVerb.wallClimb);
        case PlayerEvent.slid:
          _learn(TutorialVerb.slide);
        case PlayerEvent.rolled:
        case PlayerEvent.airDashed:
          _learn(TutorialVerb.dash);
        case PlayerEvent.attacked:
          _learn(TutorialVerb.attack);
        default:
          break;
      }
    }
    if (w.appleThrown) _learn(TutorialVerb.throwApple);
    if (p.body.onGround && p.body.vx.abs() > 30) {
      _runTime += dt;
      if (_runTime > 0.4) _learn(TutorialVerb.run);
    }

    if (p.isDead) {
      _active = null;
      return;
    }

    // --- the current popup: keep, or close (time up / need passed).
    final px = (p.body.centerX / kTileSize).floor();
    if (_active != null) {
      _activeTime += dt;
      final passed = _needDir > 0 ? px > _needX : px < _needX;
      if (_activeTime >= kTipMaxSeconds ||
          (passed && _active != TutorialVerb.run)) {
        _shelved.add(_active!);
        _active = null;
      } else {
        return;
      }
    }

    // --- a new popup for the first unlearned verb that is needed now.
    for (final v in TutorialVerb.values) {
      if (seen.contains(v) || _shelved.contains(v)) continue;
      final need = _needFor(v, w, px);
      if (need != null) {
        _active = v;
        _activeTime = 0;
        _needX = need;
        _needDir = p.facing;
        return;
      }
    }
  }

  /// Tile column of the nearest need for [v] ahead, or null.
  int? _needFor(TutorialVerb v, TipWorld w, int px) {
    final p = w.player;
    final d = p.facing;
    final tileAt = w.tileAt;
    final feet = ((p.body.bottom - 1) / kTileSize).floor(); // row of the feet
    bool solid(int x, int y) {
      final t = tileAt(x, y);
      return t == TileKind.solid || t == TileKind.crackedWall;
    }

    bool hazard(int x, int y) {
      final t = tileAt(x, y);
      return t == TileKind.spikes || t == TileKind.fire;
    }

    int wallHeight(int x) {
      var h = 0;
      while (h < 12 && solid(x, feet - h)) {
        h++;
      }
      return h;
    }

    switch (v) {
      case TutorialVerb.run:
        return px;
      case TutorialVerb.jump:
      case TutorialVerb.doubleJump:
      case TutorialVerb.wallClimb:
      case TutorialVerb.slide:
        if (!p.body.onGround) return null;
        for (var k = 1; k <= kTipLookAhead; k++) {
          final x = px + d * k;
          final h = wallHeight(x);
          if (h > 0) {
            final want = h <= 2
                ? TutorialVerb.jump
                : (h <= 4 ? TutorialVerb.doubleJump : TutorialVerb.wallClimb);
            return want == v ? x : null;
          }
          if (!solid(x, feet) && solid(x, feet - 1)) {
            return v == TutorialVerb.slide ? x : null; // one-tile gap
          }
          if (hazard(x, feet + 1) || hazard(x, feet)) {
            return v == TutorialVerb.jump ? x : null;
          }
        }
        return null;
      case TutorialVerb.dash:
        if (!seen.contains(TutorialVerb.jump) || !p.body.onGround) return null;
        for (var k = 1; k <= kTipLookAhead; k++) {
          final x = px + d * k;
          if (wallHeight(x) > 0) return null;
          if (hazard(x, feet + 1) || hazard(x, feet)) return x;
        }
        return null;
      case TutorialVerb.attack:
      case TutorialVerb.throwApple:
        if (v == TutorialVerb.throwApple && w.applesHeld <= 0) return null;
        final reach = (v == TutorialVerb.attack ? 7 : 10) * kTileSize;
        for (final e in w.enemies) {
          final dx = (e.x - p.body.centerX) * d;
          if (dx > 0 &&
              dx <= reach &&
              (e.y - p.body.centerY).abs() < 3 * kTileSize) {
            return (e.x / kTileSize).floor();
          }
        }
        return null;
    }
  }
}
