// test/support/move_reach.dart — the "can a new move skip anything?" model
// (P1-04-AK 8-way dash; reused by P1-05-AK wall climbing).
//
// reachability_test.dart answers "can the player reach every collectible?"
// with a deliberately cautious (under-approximating) model. This file asks
// the opposite question — "could a player reach something they should NOT
// be able to reach yet?" — so it OVER-approximates the player's movement:
// every budget below is rounded UP from the measured physics, falls earn
// sideways drift, open sky above the map is modelled, and a dash may be
// fired from anywhere in the air. If this model cannot reach a place, the
// real player cannot either.
//
// The pass compares two budgets that differ only in the move under test
// (for P1-04: horizontal-only dash vs 8-way dash) and reports:
//   * secrets (X) that become reachable WITHOUT breaking any cracked wall;
//   * campfires (K) that every route to the exit used to pass but that the
//     new budget can route around (a skipped section of the level);
//   * the exit becoming reachable without passing a cracked wall it needed;
//   * how many standing spots are newly reachable (information only).
import 'dart:collection';
import 'dart:io';

/// Movement budget in tile units (rounded up from measured physics).
class MoveBudget {
  /// Rows the jumps (single + double) can lift the feet. Measured double
  /// jump rise is 4.20 tiles (jump_arc_test) -> 4 whole rows of ledge.
  final int jumpRise;

  /// Columns of sideways air travel per take-off (measured double-jump
  /// range 6.33 tiles; the model also adds [driftPerRowFallen] per row of
  /// fall, so this is generous).
  final int airReach;

  /// Extra sideways columns earned per row fallen (air control while
  /// falling: <= 1 column per row at every style's fall speed).
  final int driftPerRowFallen;

  /// Dash length in cells along a straight axis (Classic/Forgiving dash
  /// 190 px/s x 0.38 s = 72 px = 4.51 tiles -> 5).
  final int dashStraight;

  /// Dash length in cells per axis on a diagonal (72 px / sqrt 2 = 51 px =
  /// 3.19 tiles -> 4).
  final int dashDiagonal;

  /// Extra sideways columns after a dash (momentum carried out of it).
  final int dashCarry;

  /// Which dash directions exist: (dx, dy) unit steps, dy < 0 is up.
  final List<(int, int)> dashDirs;

  /// P1-05-AK: walls can be climbed (rising beside a wall costs no jump
  /// budget). Off for P1-04.
  final bool wallClimb;

  /// P1-07-AK: the ground slide and the crawl let the feet move along the
  /// ground through a one-tile-tall gap (only the feet cell must be open).
  /// Over-approximated: a low spot with ground under it counts as standing.
  final bool crawl;

  const MoveBudget({
    this.jumpRise = 4,
    this.airReach = 6,
    this.driftPerRowFallen = 1,
    this.dashStraight = 5,
    this.dashDiagonal = 4,
    this.dashCarry = 2,
    required this.dashDirs,
    this.wallClimb = false,
    this.crawl = false,
  });

  /// Today's game before P1-04: the dash is horizontal only.
  static const horizontalDash = MoveBudget(dashDirs: [(-1, 0), (1, 0)]);

  static const _eight = [
    (-1, 0), (1, 0), (0, -1), (0, 1),
    (-1, -1), (1, -1), (-1, 1), (1, 1),
  ];

  /// P1-04-AK: the dash goes 8 ways.
  static const eightWayDash = MoveBudget(dashDirs: _eight);

  /// P1-05-AK: 8-way dash plus wall slide and climbing on every wall.
  static const wallClimbing = MoveBudget(dashDirs: _eight, wallClimb: true);

  /// P1-07-AK: everything above plus the ground slide and crawl.
  static const sliding =
      MoveBudget(dashDirs: _eight, wallClimb: true, crawl: true);

  /// P1-07-AK: the game before P1-04 plus the ground slide and crawl.
  static const horizontalDashSliding =
      MoveBudget(dashDirs: [(-1, 0), (1, 0)], crawl: true);
}

/// Rows of open sky modelled above every map (the game treats y < 0 as
/// empty air, level_data.dart tileAt).
const skyRows = 12;

class ReachGrid {
  final List<String> rows; // padded, with sky rows on top
  final int w, h;
  ReachGrid(List<String> raw)
      : rows = [
          for (var i = 0; i < skyRows; i++) '.' * raw[0].length,
          ...raw,
        ],
        w = raw[0].length,
        h = raw.length + skyRows;

  static ReachGrid load(String id) {
    final rows = File('assets/levels/$id.txt')
        .readAsLinesSync()
        .where((l) => !l.startsWith('meta:') && l.trim().isNotEmpty)
        .toList();
    final w = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    return ReachGrid([for (final r in rows) r.padRight(w, '.')]);
  }

  String tile(int x, int y) {
    if (x < 0 || x >= w) return '#'; // level edges are walls
    if (y < 0) return '.'; // sky beyond the modelled rows
    if (y >= h) return '.'; // death plane
    return rows[y][x];
  }

  /// Cells of [ch] in map coordinates of the padded grid.
  List<(int, int)> find(String ch) => [
        for (var y = 0; y < h; y++)
          for (var x = 0; x < w; x++)
            if (rows[y][x] == ch) (x, y),
      ];
}

class ReachResult {
  /// Every cell the body's feet can occupy (air or ground).
  final Set<int> visited;

  /// Standing spots reached.
  final Set<int> standing;
  final int w;
  ReachResult(this.visited, this.standing, this.w);
  bool touches(int x, int y) =>
      visited.contains(y * w + x) ||
      visited.contains((y - 1) * w + x) ||
      visited.contains((y + 1) * w + x) ||
      visited.contains(y * w + x - 1) ||
      visited.contains(y * w + x + 1);
}

/// Flood the reachable feet positions from the spawn.
///
/// [breakWalls]: cracked walls ('B') can be broken from the side (the swing
/// is horizontal), never from below. Off = every 'B' is a solid wall.
/// [avoid]: cells the feet may not enter (used to ask "is the exit
/// reachable without passing this campfire?").
ReachResult flood(ReachGrid g, MoveBudget b,
    {bool breakWalls = true, Set<int> avoid = const {}}) {
  bool solidH(String t) => t == '#' || (!breakWalls && t == 'B');
  bool solidV(String t) => t == '#' || t == 'B';
  bool blocked(int x, int y) => avoid.contains(y * g.w + x);
  // Feet at (x,y): the 20 px body fills the feet cell and the one above.
  bool passH(int x, int y) =>
      y < g.h &&
      !blocked(x, y) &&
      !solidH(g.tile(x, y)) &&
      !solidH(g.tile(x, y - 1));
  // Rising into (x,y): its head row is entered from below — no upward swing.
  bool passUp(int x, int y) =>
      !blocked(x, y) && !solidV(g.tile(x, y)) && !solidV(g.tile(x, y - 1));
  // P1-07-AK: low body (slide / crawl): only the feet cell must be open.
  bool passLow(int x, int y) =>
      y < g.h && !blocked(x, y) && !solidH(g.tile(x, y));
  bool standable(int x, int y) {
    if (!(b.crawl ? passLow(x, y) : passH(x, y))) return false;
    final below = g.tile(x, y + 1);
    return below == '#' || below == '=' || below == 'B';
  }

  // Real wall tiles only: the invisible level edges are not climbable
  // (physics.dart wallSide).
  bool wallAt(int x, int y) => x >= 0 && x < g.w && solidV(g.tile(x, y));
  bool besideWall(int x, int y) =>
      wallAt(x - 1, y) ||
      wallAt(x + 1, y) ||
      wallAt(x - 1, y - 1) ||
      wallAt(x + 1, y - 1);

  const hzCap = 16;
  final maxRise = b.jumpRise;
  // State: (x, y, riseLeft, hzLeft, dashLeft).
  int sk(int x, int y, int r, int hz, int d) =>
      ((((y * g.w + x) * (maxRise + 1) + r) * (hzCap + 1) + hz) * 2) + d;
  final seen = HashSet<int>();
  final visited = <int>{};
  final standing = <int>{};
  final q = Queue<List<int>>();

  void push(int x, int y, int r, int hz, int d) {
    if (x < 0 || x >= g.w || y < 0 || y >= g.h) return;
    if (hz > hzCap) hz = hzCap;
    if (standable(x, y)) {
      // Landing restores every budget.
      standing.add(y * g.w + x);
      r = maxRise;
      hz = hzCap < b.airReach ? hzCap : b.airReach;
      d = 1;
    }
    final k = sk(x, y, r, hz, d);
    if (!seen.add(k)) return;
    visited.add(y * g.w + x);
    q.add([x, y, r, hz, d]);
  }

  final spawn = g.find('P').first;
  push(spawn.$1, spawn.$2, maxRise, b.airReach, 1);
  while (q.isNotEmpty) {
    final s = q.removeFirst();
    final x = s[0], y = s[1], r = s[2], hz = s[3], d = s[4];
    final onGround = standable(x, y);
    // Walk / air-steer sideways.
    for (final dx in const [-1, 1]) {
      if (b.crawl && onGround && passLow(x + dx, y)) {
        push(x + dx, y, r, hz, d); // slide or crawl along the ground
        continue;
      }
      if (!passH(x + dx, y)) continue;
      if (onGround) {
        push(x + dx, y, r, hz, d); // walking costs nothing
      } else if (hz > 0) {
        push(x + dx, y, r, hz - 1, d);
      }
    }
    // Rise (jump budget, or free beside a wall when climbing exists).
    if (passUp(x, y - 1)) {
      if (b.wallClimb && besideWall(x, y)) {
        // Kick after kick: free rise, and each kick gives fresh air reach.
        push(x, y - 1, r, hz > b.airReach ? hz : b.airReach, d);
      } else if (r > 0) {
        push(x, y - 1, r - 1, hz, d);
      }
    }
    // Fall (or drop through a one-way platform): earns air control.
    final below = g.tile(x, y + 1);
    final canDrop = !onGround || below == '=';
    if (canDrop && passH(x, y + 1)) {
      push(x, y + 1, 0, hz + b.driftPerRowFallen, d);
    }
    // Dash.
    if (d == 1) {
      for (final (dx, dy) in b.dashDirs) {
        final len = (dx != 0 && dy != 0) ? b.dashDiagonal : b.dashStraight;
        var cx = x, cy = y;
        for (var i = 0; i < len; i++) {
          final nx = cx + dx, ny = cy + dy;
          final ok = dy < 0 ? passUp(nx, ny) : passH(nx, ny);
          // A diagonal squeeze needs one of the two orthogonal cells open.
          final cornerOk = dx == 0 ||
              dy == 0 ||
              passH(cx + dx, cy) ||
              (dy < 0 ? passUp(cx, cy + dy) : passH(cx, cy + dy));
          if (!ok || !cornerOk) break;
          cx = nx;
          cy = ny;
          // Jump budget left over stays usable after the dash (a double
          // jump after an up-dash is legal).
          push(cx, cy, r, hz + b.dashCarry, 0);
        }
      }
    }
  }
  return ReachResult(visited, standing, g.w);
}

class SkipReport {
  final String level;
  final List<String> secretsOpened = []; // X reachable with no wall broken
  final List<String> secretsAlreadyOpen = []; // same, before the change
  final List<String> campfiresBypassed = [];
  final List<String> campfiresMandatoryBefore = [];
  bool exitWallSkipped = false;
  int newStandingSpots = 0;
  SkipReport(this.level);

  bool get clean =>
      secretsOpened.isEmpty && campfiresBypassed.isEmpty && !exitWallSkipped;

  @override
  String toString() => '$level: '
      'secretsOpened=$secretsOpened alreadyOpen=$secretsAlreadyOpen '
      'mandatoryCampfires=$campfiresMandatoryBefore '
      'bypassed=$campfiresBypassed exitWallSkipped=$exitWallSkipped '
      'newStandingSpots=$newStandingSpots';
}

Set<int> _near(ReachGrid g, int x, int y) => {
      y * g.w + x,
      (y - 1) * g.w + x,
      y * g.w + x - 1,
      y * g.w + x + 1,
    };

/// Compare [before] with [after] on one level.
SkipReport skipPass(String id, MoveBudget before, MoveBudget after) =>
    skipPassGrid(id, ReachGrid.load(id), before, after);

SkipReport skipPassGrid(
    String id, ReachGrid g, MoveBudget before, MoveBudget after) {
  final rep = SkipReport(id);
  final exits = g.find('E');

  // Secrets: reachable with every cracked wall left standing?
  final sealedBefore = flood(g, before, breakWalls: false);
  final sealedAfter = flood(g, after, breakWalls: false);
  for (final (x, y) in g.find('X')) {
    final label = 'X@($x,${y - skyRows})';
    final was = sealedBefore.touches(x, y);
    final now = sealedAfter.touches(x, y);
    if (was) rep.secretsAlreadyOpen.add(label);
    if (now && !was) rep.secretsOpened.add(label);
  }
  // Exit: did it need a wall broken before, and not now?
  if (exits.isNotEmpty) {
    final (ex, ey) = exits.first;
    if (!sealedBefore.touches(ex, ey) && sealedAfter.touches(ex, ey)) {
      rep.exitWallSkipped = true;
    }
  }

  // Sections: campfires every route to the exit had to pass.
  if (exits.isNotEmpty) {
    final (ex, ey) = exits.first;
    for (final (kx, ky) in g.find('K')) {
      final avoid = _near(g, kx, ky);
      final reachBefore = flood(g, before, avoid: avoid).touches(ex, ey);
      if (reachBefore) continue; // never mandatory
      final label = 'K@($kx,${ky - skyRows})';
      rep.campfiresMandatoryBefore.add(label);
      if (flood(g, after, avoid: avoid).touches(ex, ey)) {
        rep.campfiresBypassed.add(label);
      }
    }
  }

  final standBefore = flood(g, before).standing;
  final standAfter = flood(g, after).standing;
  rep.newStandingSpots = standAfter.difference(standBefore).length;
  return rep;
}

const allLevels = [
  'w1_l1', 'w1_l2', 'w1_l3', 'w1_l4', 'w1_l5', 'w1_boss',
  'w2_l1', 'w2_l2', 'w2_l3', 'w2_l4', 'w2_l5', 'w2_boss',
  'w1_bonus', 'w2_bonus', 'w1_canopy', 'w2_foundry',
];
