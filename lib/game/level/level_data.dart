// game/level/level_data.dart — ASCII level format: parser + linter.
// Pure Dart (no Flame/Flutter imports) so levels are headless-testable.
//
// FORMAT (assets/levels/*.txt):
//   Lines starting with "meta:" set key=value pairs (name, music, par_s, world).
//   All other non-empty lines are grid rows (top to bottom). Short rows are
//   padded with '.' to the widest row.
//
// LEGEND (the integration contract — do not change meanings, only add):
//   .  empty            #  solid block         =  one-way platform
//   ^  spikes (hazard)  ~  fire (hazard)       B  cracked wall (breakable)
//   P  player spawn     E  exit door           s  tutorial sign
//   K  checkpoint campfire (lights on touch, respawn point after a death)
//   c  coin             a  apple pickup        f  feather (rare currency)
//   h  heart pickup (restores 1 heart; stays put while at full health)
//   C  chest            X  secret chest (counts as chest + secret)
//   T  Thornling        V  Ashbat (flyer)      O  Ember Totem (spitter)
//   R  Rotshield        G  Grove Golem (boss)
//   S  Soot Creeper (W2 walker)                D  Cinder Diver (W2 flyer)
//   W  Pyre Wisp (chasing flyer)               H  Slag Hound (charger)
//   LEVEL PIECES (P2-AK):
//   L  ladder (climb with Jump held or Down; its top tile is a one-way floor)
//   J  spring (bounce pad; sits on a floor; "meta: springs=tall" opts the
//      level into the tall launch that breaks the jump invariants)
//   Q  push block (solid crate: push it by walking into it on the ground;
//      it falls when unsupported and stacks; back home after a death)
//   1-9 portal: the two cells with the same digit are a pair. A portal is a
//      doorway two tiles tall (its cell and the one above). Walk, jump or
//      fall in and you come out of its partner with the same velocity and
//      facing.
//   -  moving platform: a run of '-' in a row is one platform (a one-way
//      floor). Platforms are numbered 1, 2, ... in reading order and each
//      needs "meta: pathN=<legs>[@speed]": legs R/L/U/D + tiles, separated
//      by spaces, e.g. "meta: path1=R6" or "meta: path2=U3 R2@32". It rides
//      the legs out and back again (ping-pong); speed in px/s (default 40,
//      16-96). The whole sweep must stay in the map and clear of solids.
//   Y  locked door (P2-07-AK)                 k  key (opens one locked door)
//   I  gate (P2-08-AK): a vertical run of 'I' is one gate, solid while shut
//   l  lever (P2-08-AK): touching it pulls it for good and opens its gate;
//      levers and gates are numbered in reading order (a gate by its top
//      cell) and lever N drives gate N, so their counts must match
//   %  crumbling platform (a one-way floor; standing on it shakes it, it
//      falls 0.5 s later and comes back whole 3 s after that)
//   DECOR (purely visual, never collides):
//   b  bush             r  rock                m  shrooms
//   t  tree (large, background)

enum TileKind {
  empty,
  solid,
  platform,
  spikes,
  fire,
  crackedWall,
  ladder, // P2-01-AK
  pushBlock, // P2-03-AK: solid; moved by the session
  crumble, // P2-06-AK: one-way floor; the session drops and restores it
  door, // P2-07-AK: locked door; solid until a held key opens it
  gate, // P2-08-AK: solid until its lever is pulled
}

/// Purely visual set dressing. Parsed like spawns but kept in a separate
/// list: zero gameplay meaning, zero collision, renderer-only.
enum DecorKind { bush, rock, shrooms, tree }

class Decor {
  final DecorKind kind;
  final int x, y; // tile coords, (0,0) = top-left
  const Decor(this.kind, this.x, this.y);

  @override
  String toString() => '$kind@($x,$y)';
}

enum SpawnKind {
  brambleMimic,
  player,
  exit,
  sign,
  checkpoint,
  coin,
  apple,
  feather,
  heart,
  chest,
  secretChest,
  thornling,
  ashbat,
  emberTotem,
  rotshield,
  groveGolem,
  kilnGolem,
  sootCreeper,
  cinderDiver,
  pyreWisp,
  slagHound,
  spring, // P2-02-AK
  portal, // P2-04-AK (pair id = Spawn.pair)
  key, // P2-07-AK: opens one locked door
  lever, // P2-08-AK: pulled on touch, opens its gate
}

/// P2-05-AK: a moving platform as authored: [w] tiles wide starting at tile
/// ([x], [y]), riding [legs] (tile steps, one axis each) out and back at
/// [speed] px/s.
class MoverSpec {
  final int x, y, w;
  final List<(int, int)> legs;
  final double speed;
  const MoverSpec(this.x, this.y, this.w, this.legs, this.speed);

  /// Default ride speed (px/s) when the path gives none.
  static const double defaultSpeed = 40;

  /// Every tile cell the platform covers at some point of its ride (its
  /// row of cells at each whole-tile step along every leg).
  Set<(int, int)> sweptCells() {
    final out = <(int, int)>{};
    var cx = x, cy = y;
    void cover() {
      for (var i = 0; i < w; i++) {
        out.add((cx + i, cy));
      }
    }

    cover();
    for (final (dx, dy) in legs) {
      final n = dx.abs() + dy.abs();
      for (var k = 0; k < n; k++) {
        cx += dx.sign;
        cy += dy.sign;
        cover();
      }
    }
    return out;
  }
}

/// P2-05-AK: parse a path value ("R6", "U3 R2@32") into legs and a speed.
(List<(int, int)>, double) parseMoverPath(String v) {
  var body = v.trim();
  var speed = MoverSpec.defaultSpeed;
  final at = body.indexOf('@');
  if (at >= 0) {
    final sp = double.tryParse(body.substring(at + 1).trim());
    if (sp == null || sp < 16 || sp > 96) {
      throw LevelParseException('bad mover speed in "$v" (16-96 px/s)');
    }
    speed = sp;
    body = body.substring(0, at).trim();
  }
  final legs = <(int, int)>[];
  for (final part in body.split(RegExp(r'[\s,]+'))) {
    if (part.isEmpty) continue;
    final m = RegExp(r'^([RLUD])(\d+)$').firstMatch(part);
    final n = m == null ? null : int.parse(m.group(2)!);
    if (m == null || n == 0) {
      throw LevelParseException('bad mover leg "$part" in "$v"');
    }
    legs.add(switch (m.group(1)!) {
      'R' => (n!, 0),
      'L' => (-n!, 0),
      'U' => (0, -n!),
      _ => (0, n!),
    });
  }
  if (legs.isEmpty) throw LevelParseException('mover path "$v" has no legs');
  return (legs, speed);
}

class Spawn {
  final SpawnKind kind;
  final int x, y; // tile coords, (0,0) = top-left

  /// P2-04-AK: the portal pair digit (1-9); 0 for everything else.
  final int pair;
  const Spawn(this.kind, this.x, this.y, {this.pair = 0});

  @override
  String toString() => '$kind@($x,$y)';
}

class LevelParseException implements Exception {
  final String message;
  LevelParseException(this.message);
  @override
  String toString() => 'LevelParseException: $message';
}

const Map<String, TileKind> _tileChars = {
  '.': TileKind.empty,
  '#': TileKind.solid,
  '=': TileKind.platform,
  '^': TileKind.spikes,
  '~': TileKind.fire,
  'B': TileKind.crackedWall,
  'L': TileKind.ladder, // P2-01-AK
  'Q': TileKind.pushBlock, // P2-03-AK
  '%': TileKind.crumble, // P2-06-AK
  'Y': TileKind.door, // P2-07-AK
  'I': TileKind.gate, // P2-08-AK
};

const Map<String, DecorKind> _decorChars = {
  'b': DecorKind.bush,
  'r': DecorKind.rock,
  'm': DecorKind.shrooms,
  't': DecorKind.tree,
};

const Map<String, SpawnKind> _spawnChars = {
  'P': SpawnKind.player,
  'E': SpawnKind.exit,
  's': SpawnKind.sign,
  'K': SpawnKind.checkpoint,
  'c': SpawnKind.coin,
  'a': SpawnKind.apple,
  'f': SpawnKind.feather,
  'h': SpawnKind.heart,
  'C': SpawnKind.chest,
  'X': SpawnKind.secretChest,
  'T': SpawnKind.thornling,
  'N': SpawnKind.brambleMimic,
  'V': SpawnKind.ashbat,
  'O': SpawnKind.emberTotem,
  'R': SpawnKind.rotshield,
  'G': SpawnKind.groveGolem,
  'M': SpawnKind.kilnGolem,
  'S': SpawnKind.sootCreeper,
  'D': SpawnKind.cinderDiver,
  'W': SpawnKind.pyreWisp,
  'H': SpawnKind.slagHound,
  'J': SpawnKind.spring, // P2-02-AK
  'k': SpawnKind.key, // P2-07-AK
  'l': SpawnKind.lever, // P2-08-AK
};

class LevelData {
  final int width, height;
  final List<List<TileKind>> tiles; // [y][x]
  final List<Spawn> spawns;
  final List<Decor> decor;
  final Map<String, String> meta;

  /// P2-05-AK: moving platforms in reading order (path1, path2, ...).
  final List<MoverSpec> movers;

  LevelData._(this.width, this.height, this.tiles, this.spawns, this.decor,
      this.meta, this.movers);

  String get name => meta['name'] ?? 'Unnamed';
  String get music => meta['music'] ?? 'combat';

  /// Environment set: 'forest' (World 1) or 'cave' (World 2). Selects the
  /// tile atlas (tiles/tileset[_cave].png) and parallax layer family
  /// (bg/forest_* vs bg/cave_*).
  String get environment => meta['env'] ?? 'forest';

  /// P2-02-AK: springs launch to the tall height only when the level opts
  /// in with "meta: springs=tall"; otherwise every spring stays inside the
  /// double-jump invariant.
  bool get tallSprings => meta['springs'] == 'tall';
  int get parSeconds => int.tryParse(meta['par_s'] ?? '') ?? 120;

  Spawn get playerSpawn => spawns.firstWhere((s) => s.kind == SpawnKind.player);
  Spawn get exit => spawns.firstWhere((s) => s.kind == SpawnKind.exit);
  int get chestCount => spawns
      .where((s) =>
          s.kind == SpawnKind.chest || s.kind == SpawnKind.secretChest)
      .length;
  int get secretCount =>
      spawns.where((s) => s.kind == SpawnKind.secretChest).length;
  int get featherCount =>
      spawns.where((s) => s.kind == SpawnKind.feather).length;

  TileKind tileAt(int x, int y) {
    if (x < 0 || x >= width) return TileKind.solid; // walls beyond level edges
    if (y < 0) return TileKind.empty; // open sky
    if (y >= height) return TileKind.empty; // fall = death plane
    return tiles[y][x];
  }

  bool solidAt(int x, int y) => tileAt(x, y) == TileKind.solid ||
      tileAt(x, y) == TileKind.crackedWall ||
      tileAt(x, y) == TileKind.pushBlock ||
      tileAt(x, y) == TileKind.door ||
      tileAt(x, y) == TileKind.gate;

  static LevelData parse(String source) {
    final meta = <String, String>{};
    final rows = <String>[];
    for (final raw in source.split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty) continue;
      if (line.startsWith('meta:')) {
        final body = line.substring(5).trim();
        final eq = body.indexOf('=');
        if (eq <= 0) {
          throw LevelParseException('bad meta line: "$line"');
        }
        meta[body.substring(0, eq).trim()] = body.substring(eq + 1).trim();
        continue;
      }
      rows.add(line);
    }
    if (rows.isEmpty) throw LevelParseException('level has no grid rows');

    final width = rows.fold<int>(0, (w, r) => r.length > w ? r.length : w);
    final height = rows.length;
    final tiles = List.generate(
        height, (_) => List.filled(width, TileKind.empty),
        growable: false);
    final spawns = <Spawn>[];
    final decor = <Decor>[];
    final moverCells = <(int, int)>[];

    for (var y = 0; y < height; y++) {
      final row = rows[y];
      for (var x = 0; x < row.length; x++) {
        final ch = row[x];
        final tile = _tileChars[ch];
        if (tile != null) {
          tiles[y][x] = tile;
          continue;
        }
        // P2-04-AK: digits are portal pairs.
        final digit = ch.codeUnitAt(0) - 48;
        if (digit >= 1 && digit <= 9) {
          spawns.add(Spawn(SpawnKind.portal, x, y, pair: digit));
          continue;
        }
        final spawn = _spawnChars[ch];
        if (spawn != null) {
          spawns.add(Spawn(spawn, x, y));
          continue;
        }
        final dec = _decorChars[ch];
        if (dec != null) {
          decor.add(Decor(dec, x, y));
          continue;
        }
        if (ch == '-') {
          moverCells.add((x, y)); // P2-05-AK
          continue;
        }
        throw LevelParseException('unknown char "$ch" at ($x,$y)');
      }
    }

    final movers = _parseMovers(moverCells, meta);
    final level =
        LevelData._(width, height, tiles, spawns, decor, meta, movers);
    _lint(level);
    return level;
  }

  /// P2-05-AK: group runs of '-' into platforms (reading order) and give
  /// each its "meta: pathN".
  static List<MoverSpec> _parseMovers(
      List<(int, int)> cells, Map<String, String> meta) {
    final movers = <MoverSpec>[];
    var i = 0;
    while (i < cells.length) {
      final (x0, y0) = cells[i];
      var w = 1;
      while (i + w < cells.length &&
          cells[i + w] == (x0 + w, y0)) {
        w++;
      }
      i += w;
      final n = movers.length + 1;
      final path = meta['path$n'];
      if (path == null) {
        throw LevelParseException('moving platform $n at ($x0,$y0) needs '
            '"meta: path$n=..."');
      }
      final (legs, speed) = parseMoverPath(path);
      movers.add(MoverSpec(x0, y0, w, legs, speed));
    }
    for (final k in meta.keys) {
      final m = RegExp(r'^path(\d+)$').firstMatch(k);
      if (m != null && int.parse(m.group(1)!) > movers.length) {
        throw LevelParseException('"$k" has no moving platform');
      }
    }
    return movers;
  }

  /// P2-05-AK: a platform's whole ride stays inside the map and clear of
  /// solid, cracked and push-block tiles.
  static void _lintMovers(LevelData l) {
    for (final m in l.movers) {
      for (final (x, y) in m.sweptCells()) {
        if (x < 0 || x >= l.width || y < 0 || y >= l.height) {
          throw LevelParseException('mover at (${m.x},${m.y}) leaves the map');
        }
        final t = l.tiles[y][x];
        if (t == TileKind.solid ||
            t == TileKind.crackedWall ||
            t == TileKind.pushBlock ||
            t == TileKind.door ||
            t == TileKind.gate) {
          throw LevelParseException(
              'mover at (${m.x},${m.y}) runs into a solid at ($x,$y)');
        }
      }
    }
  }

  /// P2-08-AK: lever N drives gate N (reading order), so the counts match.
  static void _lintLevers(LevelData l) {
    var gates = 0;
    for (var y = 0; y < l.height; y++) {
      for (var x = 0; x < l.width; x++) {
        if (l.tiles[y][x] == TileKind.gate &&
            (y == 0 || l.tiles[y - 1][x] != TileKind.gate)) {
          gates++;
        }
      }
    }
    final levers = l.spawns.where((s) => s.kind == SpawnKind.lever).length;
    if (gates != levers) {
      throw LevelParseException('$gates gates but $levers levers');
    }
  }

  /// P2-07-AK: a vertical run of door cells is one door and each door
  /// spends one key, so a level never has more doors than keys.
  static void _lintKeys(LevelData l) {
    var doors = 0;
    for (var y = 0; y < l.height; y++) {
      for (var x = 0; x < l.width; x++) {
        if (l.tiles[y][x] == TileKind.door &&
            (y == 0 || l.tiles[y - 1][x] != TileKind.door)) {
          doors++;
        }
      }
    }
    final keys = l.spawns.where((s) => s.kind == SpawnKind.key).length;
    if (doors > keys) {
      throw LevelParseException('$doors locked doors but only $keys keys');
    }
  }

  /// P2-04-AK: every digit used marks exactly two portals; each doorway
  /// (the cell and the one above) is open; and dropping out of one portal
  /// never falls straight back into its partner (a fall loop with no way
  /// out is the one portal softlock).
  static void _lintPortals(LevelData l) {
    final byPair = <int, List<Spawn>>{};
    for (final s in l.spawns.where((s) => s.kind == SpawnKind.portal)) {
      byPair.putIfAbsent(s.pair, () => []).add(s);
    }
    bool open(int x, int y) {
      final t = l.tileAt(x, y);
      return t != TileKind.solid &&
          t != TileKind.crackedWall &&
          t != TileKind.pushBlock &&
          t != TileKind.door &&
          t != TileKind.gate;
    }
    for (final e in byPair.entries) {
      if (e.value.length != 2) {
        throw LevelParseException(
            'portal ${e.key} needs exactly 2 ends, got ${e.value.length}');
      }
      for (final p in e.value) {
        if (!open(p.x, p.y - 1)) {
          throw LevelParseException('$p doorway is blocked above');
        }
      }
      for (final (from, to) in [
        (e.value[0], e.value[1]),
        (e.value[1], e.value[0]),
      ]) {
        if (from.x != to.x || to.y <= from.y) continue;
        // Falling out of [from]: does the drop reach [to] before a floor?
        var fell = true;
        for (var y = from.y + 1; y < to.y; y++) {
          final t = l.tileAt(from.x, y);
          if (!open(from.x, y) || t == TileKind.platform) {
            fell = false;
            break;
          }
        }
        if (fell) {
          throw LevelParseException(
              'portal ${e.key}: falling out of $from drops into $to (loop)');
        }
      }
    }
  }

  /// Structural sanity: exactly one spawn/exit, nothing embedded in solids,
  /// hazards can't sit on the spawn row-adjacent tile, level is bounded below
  /// the spawn column (no instant-death starts).
  static void _lint(LevelData l) {
    int count(SpawnKind k) => l.spawns.where((s) => s.kind == k).length;
    if (count(SpawnKind.player) != 1) {
      throw LevelParseException(
          'need exactly 1 player spawn, got ${count(SpawnKind.player)}');
    }
    if (count(SpawnKind.exit) != 1) {
      throw LevelParseException(
          'need exactly 1 exit, got ${count(SpawnKind.exit)}');
    }
    for (final s in l.spawns) {
      if (l.tiles[s.y][s.x] != TileKind.empty) {
        throw LevelParseException('$s overlaps a non-empty tile');
      }
    }
    // Spawn must have ground somewhere below it.
    final p = l.playerSpawn;
    var grounded = false;
    for (var y = p.y + 1; y < l.height; y++) {
      final t = l.tiles[y][p.x];
      if (t == TileKind.solid || t == TileKind.platform) {
        grounded = true;
        break;
      }
      if (t == TileKind.spikes || t == TileKind.fire) break;
    }
    if (!grounded) {
      throw LevelParseException('player spawn has no safe ground below');
    }
    // A checkpoint the player can't stand on is a checkpoint they can't
    // light: campfires must sit on solid ground, like decor.
    for (final c in l.spawns.where((s) => s.kind == SpawnKind.checkpoint)) {
      if (c.y + 1 >= l.height || l.tiles[c.y + 1][c.x] != TileKind.solid) {
        throw LevelParseException('$c has no solid ground below');
      }
    }
    _lintPortals(l);
    _lintKeys(l);
    _lintLevers(l);
    _lintMovers(l);
    // P2-02-AK: a spring sits on a floor (solid, cracked or one-way).
    for (final s in l.spawns.where((s) => s.kind == SpawnKind.spring)) {
      final below = s.y + 1 < l.height ? l.tiles[s.y + 1][s.x] : TileKind.empty;
      if (below != TileKind.solid &&
          below != TileKind.crackedWall &&
          below != TileKind.platform) {
        throw LevelParseException('$s has no floor below');
      }
    }
    final springs = l.meta['springs'];
    if (springs != null && springs != 'tall') {
      throw LevelParseException('meta springs must be "tall", got "$springs"');
    }
    // Decor is set dressing: it must sit in open air on solid ground so it
    // never reads as an interactable or floats mid-air.
    for (final d in l.decor) {
      if (l.tiles[d.y][d.x] != TileKind.empty) {
        throw LevelParseException('$d overlaps a non-empty tile');
      }
      if (d.y + 1 >= l.height || l.tiles[d.y + 1][d.x] != TileKind.solid) {
        throw LevelParseException('$d has no solid ground below');
      }
    }
  }
}
