// Collectible reachability: every chest, secret, feather, coin, campfire
// and exit in every shipped level must be reachable with the player's real
// movement budget. The runner-bot tests prove the DOOR is reachable;
// nothing proved the collectibles were — and alpha.5 shipped sky-vault
// secret rooms 16px tall for a 20px body, so every sky-vault secret was
// physically unenterable and the "all chests" medal impossible on four
// levels.
//
// Model (mirrors tool/reachability_lint.py; budgets verified empirically
// 2026-07-26):
//   * a standing double-jump lands on a ledge up to 4 rows above the feet
//   * airborne horizontal reach ~6 columns; falls are unbounded
//   * the body is taller than one 16px tile: a cell is passable only with
//     head clearance above it
//   * cracked walls are breakable from the side (the swing hitbox is
//     horizontal-only, player_core.dart attackHitbox), so B is passable for
//     horizontal entry and standable-on — but a rise straight up THROUGH a B
//     is impossible: there is no upward swing to break a block overhead.
//     (Model bug found 2026-09-02: B was fully passable, which would have
//     certified a secret vault sealed by an overhead cracked block.)
// Every move is collision-checked per cell, so the fill never reaches
// anything a player could not; exotic-but-legal routes may be missed, so a
// failure here means "review the geometry", and has so far always meant
// "the geometry is wrong".
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const rise = 4; // usable double-jump rise, in tile rows
const reach = 6; // airborne horizontal reach, in columns

const levels = [
  'w1_l1', 'w1_l2', 'w1_l3', 'w1_l4', 'w1_l5', 'w1_boss',
  'w2_l1', 'w2_l2', 'w2_l3', 'w2_l4', 'w2_l5', 'w2_boss',
  'w1_bonus', 'w2_bonus', // alpha.23 side content
  'w1_canopy', 'w2_foundry', // movement workshop side content
];

/// [id] is a shipped level id, or a path ending in .txt (fixture levels).
List<String> loadGrid(String id) {
  final rows = File(
    id.endsWith('.txt') ? id : 'assets/levels/$id.txt',
  ).readAsLinesSync().where((l) => !l.startsWith('meta:')).toList();
  final w = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
  return [for (final r in rows) r.padRight(w, '.')];
}

/// P2-02-AK: rows a spring launch plus the double jump after it lifts the
/// feet: 4.4 + 1.9 tiles -> 6; the tall launch ("meta: springs=tall")
/// 7.5 + 1.9 -> 9.
const springRise = 6, springTallRise = 9;

/// Every collectible the player cannot reach, as 'ch@(x,y)'.
///
/// P2-03-AK push blocks ('Q'): each block is solid and standable where it
/// stands. The model also explores the block layouts the player can make:
/// from a reached standing cell beside a block (same row), the block is
/// pushed one cell into empty space and then drops until supported. A block
/// with a block on top is too heavy. Every reachable layout is flooded and
/// the reached cells are united (at most [maxLayouts] search states; P2-07-AK
/// door openings are search moves too, see below).
List<String> unreachableTargets(
  List<String> g, {
  int springBudget = springRise,
  int maxLayouts = 4000,
}) {
  final h = g.length, w = g[0].length;
  late final int startX, startY;
  outer:
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (g[y][x] == 'P') {
        startX = x;
        startY = y;
        break outer;
      }
    }
  }
  // P2-07-AK: a search state is a layout (block positions, open doors)
  // plus the keys collected on the way there. From each state the player
  // may push a block, or spend an unspent collected key on ANY shut door
  // the reached area touches from the side — every choice is explored, so
  // a dead-end door first in reading order cannot hide the right one, and
  // a key reached only after a push still opens a door.
  final touched = <int>{};
  final seen = <String>{};
  final queue = <(List<String>, Set<int>, int)>[(g, <int>{}, 0)];
  seen.add(g.join('\n'));
  const pieceTiles = {'#', '=', '^', '~', 'B', 'L', 'Q', '%', 'Y', 'I'};
  while (queue.isNotEmpty && seen.length <= maxLayouts) {
    final (layout, had, spent) = queue.removeLast();
    final (t, stands) = _flood(layout, springBudget, startX, startY);
    touched.addAll(t);
    final keys = {...had, ..._keysNear(g, t)};
    String id(List<String> l, Set<int> k) =>
        '${l.join('\n')}|${(k.toList()..sort()).join(',')}';
    void visit(List<String> next, int nextSpent) {
      if (seen.add(id(next, keys))) queue.add((next, keys, nextSpent));
    }

    // P2-08-AK: a reached lever opens its own gate (lever N drives gate N
    // in reading order); no choice is involved, so one successor layout.
    final pulled = _gatesPulled(g, layout, t);
    if (pulled != null) visit(pulled, spent);
    if (keys.length > spent) {
      for (final next in _doorChoices(layout, t)) {
        visit(next, spent + 1);
      }
    }
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (layout[y][x] != 'Q') continue;
        if (y > 0 && layout[y - 1][x] == 'Q') continue; // too heavy
        for (final d in const [-1, 1]) {
          final from = x - d, to = x + d;
          if (from < 0 || from >= w || to < 0 || to >= w) continue;
          if (!stands.contains(y * w + from)) continue;
          if (pieceTiles.contains(layout[y][to])) continue;
          // Push, then drop until supported.
          final rows = [for (final r in layout) r.split('')];
          rows[y][x] = '.';
          var ny = y;
          while (ny + 1 < h && !pieceTiles.contains(rows[ny + 1][to])) {
            ny++;
          }
          rows[ny][to] = 'Q';
          visit([for (final r in rows) r.join()], spent);
        }
      }
    }
  }
  const targets = {'c', 'a', 'f', 'h', 'C', 'X', 'K', 'E', 'k', 'l'};
  int key(int x, int y) => y * w + x;
  final missed = <String>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final ch = g[y][x];
      if (!targets.contains(ch)) continue;
      final near = [
        key(x, y),
        if (y > 0) key(x, y - 1),
        if (y < h - 1) key(x, y + 1),
        if (x > 0) key(x - 1, y),
        if (x < w - 1) key(x + 1, y),
      ];
      if (!near.any(touched.contains)) missed.add('$ch@($x,$y)');
    }
  }
  return missed;
}

/// P2-07-AK keys and locked doors ('k', 'Y'; a vertical run of 'Y' is one
/// door): the key cells (y * w + x) of [g] the flood [touched] reaches.
Set<int> _keysNear(List<String> g, Set<int> touched) {
  final h = g.length, w = g[0].length;
  bool near(int x, int y) => [
        (x, y), (x, y - 1), (x, y + 1), (x - 1, y), (x + 1, y),
      ].any((c) =>
          c.$1 >= 0 && c.$1 < w && c.$2 >= 0 && c.$2 < h &&
          touched.contains(c.$2 * w + c.$1));
  return {
    for (var y = 0; y < h; y++)
      for (var x = 0; x < w; x++)
        if (g[y][x] == 'k' && near(x, y)) y * w + x,
  };
}

/// P2-08-AK levers and gates ('l', 'I'; a vertical run of 'I' is one gate):
/// [layout] with the gate of every lever the flood [touched] reaches opened,
/// or null when that opens nothing new. Levers and gate tops are numbered
/// in reading order of the original grid [g]; lever N drives gate N.
List<String>? _gatesPulled(
  List<String> g,
  List<String> layout,
  Set<int> touched,
) {
  final h = g.length, w = g[0].length;
  final levers = <(int, int)>[], gates = <(int, int)>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (g[y][x] == 'l') levers.add((x, y));
      if (g[y][x] == 'I' && (y == 0 || g[y - 1][x] != 'I')) gates.add((x, y));
    }
  }
  bool near(int x, int y) => [
        (x, y), (x, y - 1), (x, y + 1), (x - 1, y), (x + 1, y),
      ].any((c) =>
          c.$1 >= 0 && c.$1 < w && c.$2 >= 0 && c.$2 < h &&
          touched.contains(c.$2 * w + c.$1));
  List<List<String>>? rows;
  for (var i = 0; i < levers.length && i < gates.length; i++) {
    final (lx, ly) = levers[i];
    final (gx, gy) = gates[i];
    if (!near(lx, ly) || layout[gy][gx] != 'I') continue;
    rows ??= [for (final r in layout) r.split('')];
    for (var y = gy; y < h && g[y][gx] == 'I'; y++) {
      rows[y][gx] = '.';
    }
  }
  return rows == null ? null : [for (final r in rows) r.join()];
}

/// One layout per shut door the reached area touches from the side, with
/// that whole door ('Y' run) opened.
List<List<String>> _doorChoices(List<String> layout, Set<int> touched) {
  final h = layout.length, w = layout[0].length;
  final out = <List<String>>[];
  final done = <int>{};
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (layout[y][x] != 'Y') continue;
      var top = y;
      while (top > 0 && layout[top - 1][x] == 'Y') {
        top--;
      }
      if (done.contains(top * w + x)) continue;
      final side = (x > 0 && touched.contains(y * w + x - 1)) ||
          (x < w - 1 && touched.contains(y * w + x + 1));
      if (!side) continue;
      done.add(top * w + x);
      final rows = [for (final r in layout) r.split('')];
      for (var yy = top; yy < h && rows[yy][x] == 'Y'; yy++) {
        rows[yy][x] = '.';
      }
      out.add([for (final r in rows) r.join()]);
    }
  }
  return out;
}

/// One flood fill over a fixed layout: (cells touched, standing cells).
(Set<int>, Set<int>) _flood(
  List<String> g,
  int springBudget,
  int startX,
  int startY,
) {
  final h = g.length, w = g[0].length;

  // P2-03-AK: a push block is solid where it stands in this layout.
  String tile(int x, int y) => (x < 0 || x >= w || y < 0 || y >= h)
      ? '#'
      : switch (g[y][x]) {
          'Q' => '#',
          'Y' => '#', // P2-07-AK: a shut door is solid
          'I' => '#', // P2-08-AK: a shut gate is solid
          '%' => '=', // P2-06-AK: a crumbling platform is a one-way floor
          final c => c,
        };
  bool passable(int x, int y) => tile(x, y) != '#' && tile(x, y - 1) != '#';
  // Rising entry: no upward swing exists, so an overhead 'B' is a ceiling.
  bool passV(int x, int y) =>
      tile(x, y) != '#' &&
      tile(x, y) != 'B' &&
      tile(x, y - 1) != '#' &&
      tile(x, y - 1) != 'B';
  // P2-01-AK: a ladder cell can be hung on and a ladder's top is a one-way
  // floor, so climbing is free movement along the ladder column.
  bool standable(int x, int y) {
    final below = tile(x, y + 1);
    return passable(x, y) &&
        (below == '#' ||
            below == '=' ||
            below == 'B' ||
            below == 'L' ||
            tile(x, y) == 'L');
  }

  final seen = <int>{};
  final touched = <int>{};
  int key(int x, int y) => y * w + x;
  void touch(int x, int y) {
    touched.add(key(x, y));
    if (y > 0) touched.add(key(x, y - 1));
  }

  final frontier = <List<int>>[
    [startX, startY],
  ];
  // P2-04-AK: portal ends (digits 1-9), and the ends already warped to.
  final ends = <int, List<(int, int)>>{};
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final d = g[y].codeUnitAt(x) - 48;
      if (d >= 1 && d <= 9) ends.putIfAbsent(d, () => []).add((x, y));
    }
  }
  final warped = <int>{};
  for (;;) {
    while (frontier.isNotEmpty) {
      final cell = frontier.removeLast();
      final sx = cell[0], sy = cell[1];
      if (seen.contains(key(sx, sy)) || !passable(sx, sy)) continue;
      seen.add(key(sx, sy));
      touch(sx, sy);
      // P2-02-AK: standing on a spring launches higher.
      final budget = tile(sx, sy) == 'J' ? springBudget : rise;
      for (var r1 = 0; r1 <= budget; r1++) {
        var ok = true;
        for (var dy = 1; dy <= r1; dy++) {
          if (!passV(sx, sy - dy)) {
            ok = false;
            break;
          }
        }
        if (!ok) continue;
        for (var r2 = 0; r2 <= budget - r1; r2++) {
          final driftY = sy - r1;
          final apexTarget = driftY - r2;
          for (final dir in [-1, 1]) {
            for (var drift = 0; drift <= reach; drift++) {
              var ax = sx, blocked = false;
              for (var dx = 1; dx <= drift; dx++) {
                ax = sx + dir * dx;
                if (!passable(ax, driftY)) {
                  blocked = true;
                  break;
                }
                touch(ax, driftY);
              }
              if (blocked) continue;
              var ok2 = true;
              for (var yy = driftY - 1; yy >= apexTarget; yy--) {
                if (!passV(ax, yy)) {
                  ok2 = false;
                  break;
                }
                touch(ax, yy);
              }
              if (!ok2) continue;
              var fy = apexTarget;
              while (fy < h) {
                if (standable(ax, fy)) {
                  if (!seen.contains(key(ax, fy))) frontier.add([ax, fy]);
                  break;
                }
                if (!passable(ax, fy + 1)) break;
                touch(ax, fy + 1);
                fy++;
              }
            }
          }
        }
      }
    }

    // P2-04-AK: a reached doorway (its cell or the one above) leads out of
    // its partner: fall from there to the first standing cell.
    var warpedAny = false;
    for (final pair in ends.values) {
      if (pair.length != 2) continue;
      for (final (a, b) in [(pair[0], pair[1]), (pair[1], pair[0])]) {
        final reached =
            touched.contains(key(a.$1, a.$2)) ||
            touched.contains(key(a.$1, a.$2 - 1));
        if (!reached || !warped.add(key(b.$1, b.$2))) continue;
        warpedAny = true;
        touch(b.$1, b.$2);
        var fy = b.$2;
        while (fy < h) {
          if (standable(b.$1, fy)) {
            frontier.add([b.$1, fy]);
            break;
          }
          if (!passable(b.$1, fy + 1)) break;
          touch(b.$1, fy + 1);
          fy++;
        }
      }
    }
    if (!warpedAny) break;
  }
  return (touched, seen);
}

void main() {
  for (final id in levels) {
    test('$id: every collectible is reachable', () {
      final missed = unreachableTargets(loadGrid(id));
      expect(
        missed,
        isEmpty,
        reason:
            '$id has unreachable collectibles: ${missed.join(', ')} '
            '— run tool/reachability_lint.py for the same result with '
            'faster iteration',
      );
    });
  }
}
