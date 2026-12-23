// game/physics.dart — AABB vs tile-grid movement. Pure Dart, headless-tested.
// Axis-separated sweep with substepping; one-way platforms collide only when
// falling onto them from above (and never while dropping through).

import 'level/level_data.dart';
import 'tuning.dart';

typedef TileQuery = TileKind Function(int tx, int ty);

bool _isSolid(TileKind t) =>
    t == TileKind.solid ||
    t == TileKind.crackedWall ||
    t == TileKind.pushBlock || // P2-03-AK
    t == TileKind.door || // P2-07-AK
    t == TileKind.gate; // P2-08-AK

class Body {
  double x, y; // top-left, px
  final double w;
  // P1-07-AK: the player's height changes while ducking or sliding.
  double h;
  double vx = 0, vy = 0;
  bool onGround = false;
  bool hitCeiling = false;
  bool hitWall = false;

  Body({required this.x, required this.y, required this.w, required this.h});

  double get left => x;
  double get right => x + w;
  double get top => y;
  double get bottom => y + h;
  double get centerX => x + w / 2;
  double get centerY => y + h / 2;
}

/// P2-01-AK: the top tile of a ladder is a one-way floor (stand on it,
/// climb or drop through it), like a platform.
bool _isLadderTop(TileQuery tileAt, int tx, int ty) =>
    tileAt(tx, ty) == TileKind.ladder && tileAt(tx, ty - 1) != TileKind.ladder;

/// A one-way floor: a platform, a crumbling platform (P2-06-AK) or the
/// top of a ladder.
bool _isOneWay(TileQuery tileAt, int tx, int ty) =>
    tileAt(tx, ty) == TileKind.platform ||
    tileAt(tx, ty) == TileKind.crumble ||
    _isLadderTop(tileAt, tx, ty);

/// P2-05-AK: a moving platform's top surface: a one-way floor [w] px wide
/// whose top-left is ([x], [y]). The session moves it; physics only lands
/// bodies on it from above (never while dropping through).
class FloorBox {
  double x, y;
  final double w;
  FloorBox(this.x, this.y, this.w);

  bool spans(Body b) => b.right > x + 0.01 && b.left < x + w - 0.01;
}

int _tileLo(double v) => (v / kTileSize).floor();
int _tileHi(double v) => ((v / kTileSize).ceil() - 1);

/// Move [b] by its velocity over [dt], resolving collisions against the grid.
/// [dropThrough] lets the body pass one-way platforms (down+jump input).
/// [ceilingNudge] > 0 enables corner correction on upward movement: when the
/// body clips a ceiling lip by at most that many px on one side (a single
/// blocking column at the edge of its span), it is nudged sideways around
/// the corner instead of bonking. Forgiveness for the player; enemies pass 0.
void integrate(Body b, double dt, TileQuery tileAt,
    {bool dropThrough = false,
    double ceilingNudge = 0,
    double ledgeNudge = 0,
    List<FloorBox> floors = const []}) {
  b.onGround = false;
  b.hitCeiling = false;
  b.hitWall = false;

  // Substep so fast bodies can't tunnel through a tile.
  final maxDisp =
      (b.vx.abs() > b.vy.abs() ? b.vx.abs() : b.vy.abs()) * dt;
  final steps = (maxDisp / (kTileSize / 2)).ceil().clamp(1, 8);
  final sdt = dt / steps;

  for (var i = 0; i < steps; i++) {
    _stepX(b, sdt, tileAt);
    _stepY(b, sdt, tileAt, dropThrough, ceilingNudge, ledgeNudge, floors);
  }
}

void _stepX(Body b, double dt, TileQuery tileAt) {
  final dx = b.vx * dt;
  if (dx == 0) return;
  b.x += dx;
  final ty0 = _tileLo(b.top + 0.01), ty1 = _tileHi(b.bottom - 0.01);
  if (dx > 0) {
    final tx = _tileLo(b.right - 0.001);
    for (var ty = ty0; ty <= ty1; ty++) {
      if (_isSolid(tileAt(tx, ty))) {
        b.x = tx * kTileSize - b.w;
        b.vx = 0;
        b.hitWall = true;
        return;
      }
    }
  } else {
    final tx = _tileLo(b.left + 0.001);
    for (var ty = ty0; ty <= ty1; ty++) {
      if (_isSolid(tileAt(tx, ty))) {
        b.x = (tx + 1) * kTileSize;
        b.vx = 0;
        b.hitWall = true;
        return;
      }
    }
  }
}

void _stepY(Body b, double dt, TileQuery tileAt, bool dropThrough,
    double nudge, double ledgeNudge, List<FloorBox> floors) {
  final dy = b.vy * dt;
  if (dy == 0) return;
  final prevBottom = b.bottom;
  b.y += dy;
  final tx0 = _tileLo(b.left + 0.01), tx1 = _tileHi(b.right - 0.01);
  if (dy > 0) {
    // The downward leading edge includes its supporting tile at equality.
    // Subtracting an epsilon here loses contact when a frame's trailing
    // substep moves less than 0.001px. That manufactured a fall/land cycle
    // at rest, repeatedly triggering landing SFX and the crouch squash.
    // No outward probe: a body still above the floor is not snapped down.
    final ty = _tileLo(b.bottom);
    for (var tx = tx0; tx <= tx1; tx++) {
      final t = tileAt(tx, ty);
      final landOnSolid = _isSolid(t);
      final tileTop = ty * kTileSize;
      final landOnPlatform = _isOneWay(tileAt, tx, ty) &&
          !dropThrough &&
          prevBottom <= tileTop + 0.01;
      if (landOnSolid || landOnPlatform) {
        b.y = tileTop - b.h;
        b.vy = 0;
        b.onGround = true;
        return;
      }
    }
    // P2-05-AK: moving platforms, landed on from above only.
    if (!dropThrough) {
      for (final f in floors) {
        if (f.spans(b) && prevBottom <= f.y + 0.01 && b.bottom >= f.y) {
          b.y = f.y - b.h;
          b.vy = 0;
          b.onGround = true;
          return;
        }
      }
    }
    // Landing ledge forgiveness: the falling mirror of the ceiling nudge.
    // Applies only in the sub-step where the foot crosses the lip's plane
    // (prevBottom above it, bottom now below) — never while falling flush
    // alongside a wall face — and only when a sideways slide of <= ledgeNudge
    // px would put the foot on a landable surface with clear air above it.
    // vy guard: only a committed fall gets forgiveness. A player walking off
    // a ledge crosses its own lip plane with near-zero vy in the first
    // sub-steps — without this guard the nudge would yank them back onto the
    // ledge and make deliberate walk-offs sticky.
    if (ledgeNudge > 0 && b.vy >= 120) {
      final tileTop = ty * kTileSize;
      if (prevBottom <= tileTop + 0.01) {
        // Solid ledges only, deliberately: one-way platform lips are
        // drop-down routes (falling past their edge is often the intent —
        // w1_l5/w2_l4 route through dozens of them), so magnetising their
        // edges would make descents sticky. Verified: with platforms
        // included, the w1_l3 completability bot got trapped bouncing on
        // the platform lip above the exit forever.
        bool landable(TileKind t) => _isSolid(t);
        bool columnClearAbove(int tx) {
          final topRow = _tileLo(tileTop - b.h + 0.001);
          for (var r = topRow; r < ty; r++) {
            if (_isSolid(tileAt(tx, r))) return false;
          }
          return true;
        }
        void land() {
          b.y = tileTop - b.h;
          b.vy = 0;
          b.onGround = true;
        }
        // Missed a ledge on the left by <= ledgeNudge px.
        if (landable(tileAt(tx0 - 1, ty)) && columnClearAbove(tx0 - 1)) {
          final shift = b.left - tx0 * kTileSize + 1.0;
          if (shift > 0 && shift <= ledgeNudge) {
            b.x -= shift;
            land();
            return;
          }
        }
        // Missed a ledge on the right by <= ledgeNudge px.
        if (landable(tileAt(tx1 + 1, ty)) && columnClearAbove(tx1 + 1)) {
          final shift = (tx1 + 1) * kTileSize - b.right + 1.0;
          if (shift > 0 && shift <= ledgeNudge) {
            b.x += shift;
            land();
            return;
          }
        }
      }
    }
  } else {
    final ty = _tileLo(b.top + 0.001);
    var firstSolid = -1, lastSolid = -1, solidCount = 0;
    for (var tx = tx0; tx <= tx1; tx++) {
      if (_isSolid(tileAt(tx, ty))) {
        if (firstSolid < 0) firstSolid = tx;
        lastSolid = tx;
        solidCount++;
      }
    }
    if (firstSolid < 0) return;
    // Corner correction: exactly one blocking column, at the edge of the
    // body's span, overlapped by <= nudge px, with clear air on the other
    // side — slide around the lip and keep rising.
    if (nudge > 0 && solidCount == 1) {
      if (firstSolid == tx0) {
        final shift = (tx0 + 1) * kTileSize - b.left + 0.01;
        final newRightTx = _tileLo(b.right + shift - 0.001);
        if (shift <= nudge && !_isSolid(tileAt(newRightTx, ty))) {
          b.x += shift;
          return;
        }
      } else if (lastSolid == tx1) {
        final shift = b.right - tx1 * kTileSize + 0.01;
        final newLeftTx = _tileLo(b.left - shift + 0.001);
        if (shift <= nudge && !_isSolid(tileAt(newLeftTx, ty))) {
          b.x -= shift;
          return;
        }
      }
    }
    b.y = (ty + 1) * kTileSize;
    b.vy = 0;
    b.hitCeiling = true;
  }
}

/// True when the body is standing on ground right now (probe 1px down).
bool groundBelow(Body b, TileQuery tileAt,
    [List<FloorBox> floors = const []]) {
  if (onFloorBox(b, floors) != null) return true;
  final ty = _tileLo(b.bottom + 0.5);
  final tx0 = _tileLo(b.left + 0.01), tx1 = _tileHi(b.right - 0.01);
  final onTileTop = (b.bottom % kTileSize) < 1.0;
  for (var tx = tx0; tx <= tx1; tx++) {
    final t = tileAt(tx, ty);
    if (_isSolid(t)) return true;
    if (onTileTop && _isOneWay(tileAt, tx, ty)) return true;
  }
  return false;
}

/// P1-05-AK: which side a wall touches the body on: -1 left, 1 right, 0
/// none. A wall is solid or cracked tiles within [reach] px of the body's
/// side, covering it from head to foot (2 px are trimmed off the top and
/// bottom so the floor or ceiling a body rests against never counts).
/// Rows above the map (the open sky) never count.
///
/// The invisible level edges are not walls to slide or climb: they are a
/// boundary, not a wall in the art, and climbing one would lift a player
/// out of the map (a boss could never reach them). An edge column is the
/// one that reports solid in the sky row above the map (y = -1); every real
/// column is open sky there (LevelData.tileAt, LevelSession.tileAt).
int wallSide(Body b, TileQuery tileAt, {double reach = 1.0}) {
  final ty0 = _tileLo(b.top + 2), ty1 = _tileHi(b.bottom - 2);
  // Whole-body contact: the wall must cover both the head row and the foot
  // row. A ledge lip at the feet (or a ceiling lip at the head) is a corner
  // to land on or slip past, never a wall to grab.
  bool solidColumn(int tx) {
    if (_isSolid(tileAt(tx, -1))) return false; // level edge
    if (ty0 < 0) return false; // head in the open sky above the map
    return _isSolid(tileAt(tx, ty0)) && _isSolid(tileAt(tx, ty1));
  }
  if (solidColumn(_tileLo(b.right + reach - 0.001))) return 1;
  if (solidColumn(_tileLo(b.left - reach + 0.001))) return -1;
  return 0;
}

/// P1-07-AK: true when the body could grow to [standH] px tall, keeping its
/// feet where they are, without a solid or cracked tile in the way. Rows
/// above the map are open sky.
bool roomToStand(Body b, double standH, TileQuery tileAt) {
  if (b.h >= standH) return true;
  final ty0 = _tileLo(b.bottom - standH + 0.01);
  final ty1 = _tileLo(b.top - 0.01);
  final tx0 = _tileLo(b.left + 0.01), tx1 = _tileHi(b.right - 0.01);
  for (var ty = ty0; ty <= ty1; ty++) {
    if (ty < 0) continue;
    for (var tx = tx0; tx <= tx1; tx++) {
      if (_isSolid(tileAt(tx, ty))) return false;
    }
  }
  return true;
}

/// True when the tile row under the body's feet contains a one-way platform
/// (and no solid): used to disambiguate DOWN+JUMP = drop-through vs roll.
bool platformBelow(Body b, TileQuery tileAt,
    [List<FloorBox> floors = const []]) {
  if (onFloorBox(b, floors) != null) return true; // P2-05-AK
  final ty = _tileLo(b.bottom + 0.5);
  final tx0 = _tileLo(b.left + 0.01), tx1 = _tileHi(b.right - 0.01);
  var sawPlatform = false;
  for (var tx = tx0; tx <= tx1; tx++) {
    final t = tileAt(tx, ty);
    if (_isSolid(t)) return false;
    if (_isOneWay(tileAt, tx, ty)) sawPlatform = true;
  }
  return sawPlatform;
}

/// Hazard contact: any spikes/fire tile overlapping a slightly shrunken box.
bool touchesHazard(Body b, TileQuery tileAt) {
  const inset = 2.0;
  final tx0 = _tileLo(b.left + inset), tx1 = _tileHi(b.right - inset);
  final ty0 = _tileLo(b.top + inset), ty1 = _tileHi(b.bottom - inset);
  for (var ty = ty0; ty <= ty1; ty++) {
    for (var tx = tx0; tx <= tx1; tx++) {
      final t = tileAt(tx, ty);
      if (t == TileKind.spikes || t == TileKind.fire) return true;
    }
  }
  return false;
}

/// P2-01-AK: the ladder column under the body's centre when a ladder tile
/// overlaps the body there (head to foot), else null.
int? ladderColumn(Body b, TileQuery tileAt) {
  final tx = _tileLo(b.centerX);
  final ty0 = _tileLo(b.top + 0.01), ty1 = _tileLo(b.bottom - 0.01);
  for (var ty = ty0; ty <= ty1; ty++) {
    if (tileAt(tx, ty) == TileKind.ladder) return tx;
  }
  return null;
}

/// P2-01-AK: true when the tile right under the body's feet, at its
/// centre, is a ladder (standing on a ladder top, or hanging above one).
bool ladderBelowFeet(Body b, TileQuery tileAt) =>
    tileAt(_tileLo(b.centerX), _tileLo(b.bottom + 0.5)) == TileKind.ladder;

/// P2-01-AK: the tile row the body's feet are in.
int footRow(Body b) => _tileLo(b.bottom - 0.01);

/// P2-05-AK: the moving platform the body stands on (feet within half a
/// pixel of its top, overlapping it), or null.
FloorBox? onFloorBox(Body b, List<FloorBox> floors) {
  for (final f in floors) {
    if (f.spans(b) && (b.bottom - f.y).abs() < 0.5) return f;
  }
  return null;
}
