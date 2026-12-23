// game/session.dart — headless level runtime: everything that happens inside
// a level run, with ZERO Flame/Flutter imports. The Flame layer
// (ember_game.dart) renders this state and forwards events to sfx/fx.
//
// Owns: mutable tile grid (cracked walls break), player core, enemy cores,
// pickups (coins/apples/feathers), chests + coin bursts, apple projectiles,
// melee hit resolution (crit/burn/hit-pause), signs, exit door, level timer,
// death + results. Unit-tested headlessly (combat/pickup/session tests).

import 'dart:math' as math;

import 'core_loadout.dart';
import '../core/rng.dart';
import 'difficulty.dart';
import '../meta/catalog.dart' show SpellEffect, WeaponSpecial;
import 'enemies/boss_core.dart';
import 'enemies/enemy_core.dart';
import 'input_intent.dart';
import 'level/level_data.dart';
import 'physics.dart'
    show FloorBox, TileQuery, integrate, onFloorBox, touchesHazard;
import 'player/player_core.dart';
import 'swing_weight.dart';
import 'tuning.dart';

/// Session-level events (sfx/fx hooks for the render layer).
enum SessionEventKind {
  coin, // +data: x,y
  applePickup,
  heartPickup, // data: x,y — heart eaten, 1 heart restored
  feather,
  chestOpen,
  secretFound,
  enemyHit, // data: x,y crit
  enemyDeath, // data: x,y
  ashLeft, // data: x,y = foot point; w = body width. Grounded non-boss kill.
  wallHit,
  wallBreak, // data: tile x,y
  appleThrown,
  appleBroke, // data: x,y
  attackBlocked, // data: x,y — Rotshield shield ate a hit ('block' sfx)
  bossAwakened, // data: x,y — dormant boss woke (proximity or a landed hit)
  mimicRevealed, // data: x,y — a bramble mimic dropped its bush disguise
  bossPhase, // boss crossed a phase threshold (x = new phase)
  bossDefeated, // data: x,y — big burst + the exit unlocks
  emberShot, // data: x,y — Ember Totem fired
  emberShotBroke, // data: x,y — ember hit terrain / player / limits
  checkpointLit, // data: x,y — campfire lit, respawn point moved
  playerDied, // data: x,y — death spot; the sim holds kDeathHold, then respawns
  respawned, // data: x,y — died with lives left, back at the checkpoint
  levelComplete,
  levelFailed,
  spellCast, // AKP-4d: data x,y = player centre; one cast per run
  springBounce, // P2-02-AK: data x,y = spring top centre
  blockPushed, // P2-03-AK: data x,y = block foot centre
  portalWarp, // P2-04-AK: data x,y = arrival doorway centre
  crumbleShake, // P2-06-AK: data x,y = tile centre; it starts to shake
  crumbleFall, // P2-06-AK: data x,y = tile centre; it gives way
  crumbleBack, // P2-06-AK: data x,y = tile centre; it is whole again
  keyPickup, // P2-07-AK: data x,y = key centre
  doorOpen, // P2-07-AK: data x,y = door centre; one held key spent
  leverPulled, // P2-08-AK: data x,y = lever centre
  gateOpen, // P2-08-AK: data x,y = gate centre
}

class SessionEvent {
  final SessionEventKind kind;
  final double x, y;
  final bool crit;

  /// Damage dealt, for enemyHit events (AKP-3c floating damage numbers).
  final int amount;

  /// Body width for ashLeft (decal footprint); 0 for every other kind.
  final double w;
  const SessionEvent(
    this.kind, {
    this.x = 0,
    this.y = 0,
    this.crit = false,
    this.amount = 0,
    this.w = 0,
  });
}

class CoinEntity {
  double x, y; // center px
  double vx, vy;
  bool physical; // chest-burst coins fly and settle before collection
  double settleTime = 0;
  bool collected = false;

  /// Spin phase in cycles [0,1), derived from the spawn position so
  /// neighbouring coins twinkle out of step instead of the whole level
  /// hitting the edge-on frame on the same tick (looked like candles in
  /// screenshots). Deterministic — no RNG, stable across restarts.
  final double spinPhase;

  CoinEntity(this.x, this.y, {this.vx = 0, this.vy = 0, this.physical = false})
    : spinPhase = ((x * 0.37 + y * 0.23) % 1.0 + 1.0) % 1.0;
}

class PickupEntity {
  final SpawnKind kind; // apple / feather / heart
  final double x, y;
  bool collected = false;
  PickupEntity(this.kind, this.x, this.y);
}

class ChestEntity {
  final double x, y; // center px
  final bool secret;
  bool opened = false;
  ChestEntity(this.x, this.y, {required this.secret});
}

/// A campfire checkpoint: lights on touch and becomes the respawn point.
class CheckpointEntity {
  final double x, y; // centre px
  bool lit = false;
  CheckpointEntity(this.x, this.y);
}

/// P2-02-AK: a spring (bounce pad) standing on the floor of tile (tx, ty).
class SpringEntity {
  final int tx, ty;

  /// Seconds left of the coil animation after a bounce (render only).
  double squash = 0;
  SpringEntity(this.tx, this.ty);

  double get left => tx * kTileSize;
  double get bottom => (ty + 1) * kTileSize;

  /// The pad's top surface at rest (the sprite is 9 px tall).
  double get top => bottom - 9;
}

/// P2-02-AK: launch speed for a spring rise of [tiles] tiles (v = sqrt 2gh).
double springLaunchSpeed(double tiles) =>
    math.sqrt(2 * kGravity * tiles * kTileSize);

/// P2-03-AK: a push block. Its grid cell (tx, ty) is a solid
/// TileKind.pushBlock tile; (ox, oy) is the sprite's lag behind that cell
/// while it slides or drops (px, easing to 0).
class PushBlock {
  int tx, ty;
  final int homeX, homeY;
  double ox = 0, oy = 0;
  bool gone = false; // fell out of the map
  PushBlock(this.tx, this.ty) : homeX = tx, homeY = ty;

  bool get moving => ox != 0 || oy != 0;

  /// Sprite top-left (px).
  double get x => tx * kTileSize + ox;
  double get y => ty * kTileSize + oy;
}

/// P2-04-AK: one end of a portal pair: a doorway two tiles tall whose base
/// cell is (tx, ty).
class PortalEntity {
  final int pair, tx, ty;
  late final PortalEntity partner;
  double flash = 0; // render: seconds left of the warp flash
  PortalEntity(this.pair, this.tx, this.ty);

  double get left => tx * kTileSize;
  double get top => (ty - 1) * kTileSize;
  double get bottom => (ty + 1) * kTileSize;
  double get centerX => left + kTileSize / 2;

  bool containsPoint(double x, double y) =>
      x >= left && x < left + kTileSize && y >= top && y < bottom;
}

/// P2-05-AK: a moving platform riding its path out and back. [box] is
/// the one-way floor physics lands bodies on; (vx, vy) is the last step's
/// velocity (px/s).
class MovingPlatform {
  final MoverSpec spec;
  final FloorBox box;
  final List<(double, double)> _points; // waypoints, px from the start
  late final double length; // px along the path, one way
  double t = 0; // px travelled in the current out-and-back cycle
  double vx = 0, vy = 0;

  MovingPlatform(this.spec)
      : box = FloorBox(
          spec.x * kTileSize,
          spec.y * kTileSize,
          spec.w * kTileSize,
        ),
        _points = [(0, 0)] {
    var x = 0.0, y = 0.0, len = 0.0;
    for (final (dx, dy) in spec.legs) {
      x += dx * kTileSize;
      y += dy * kTileSize;
      len += (dx.abs() + dy.abs()) * kTileSize;
      _points.add((x, y));
    }
    length = len;
  }

  /// Offset from the start after [d] px along the path (one way).
  (double, double) offsetAt(double d) {
    var left = d;
    for (var i = 1; i < _points.length; i++) {
      final (ax, ay) = _points[i - 1];
      final (bx, by) = _points[i];
      final seg = (bx - ax).abs() + (by - ay).abs();
      if (left <= seg) {
        final k = seg == 0 ? 0.0 : left / seg;
        return (ax + (bx - ax) * k, ay + (by - ay) * k);
      }
      left -= seg;
    }
    return _points.last;
  }

  /// Move along the ride by [dt]; returns the step (dx, dy) in px.
  (double, double) advance(double dt) {
    final ox = box.x, oy = box.y;
    t = (t + spec.speed * dt) % (2 * length);
    final d = t <= length ? t : 2 * length - t;
    final (px, py) = offsetAt(d);
    box.x = spec.x * kTileSize + px;
    box.y = spec.y * kTileSize + py;
    final dx = box.x - ox, dy = box.y - oy;
    vx = dt > 0 ? dx / dt : 0;
    vy = dt > 0 ? dy / dt : 0;
    return (dx, dy);
  }
}

/// P2-06-AK: the life of a crumbling platform tile.
enum CrumbleState { whole, shaking, fallen }

/// P2-06-AK: a crumbling platform at grid cell (tx, ty). While whole or
/// shaking the cell is a TileKind.crumble one-way floor; once fallen it is
/// empty. [timer] counts down the current state (shake left, or time until
/// it comes back); [age] counts up from the state's start (render).
class CrumbleTile {
  final int tx, ty;
  CrumbleState state = CrumbleState.whole;
  double timer = 0;
  double age = 0;
  CrumbleTile(this.tx, this.ty);

  double get centerX => tx * kTileSize + kTileSize / 2;
  double get centerY => ty * kTileSize + kTileSize / 2;
}

/// P2-07-AK: a locked door, one vertical run of TileKind.door cells in
/// column [tx] from row [top] to [bottom]. Shut, the cells are solid; a
/// held key opens the whole run at once and the cells become empty.
class DoorEntity {
  final int tx, top, bottom;
  bool open = false;
  double age = 0; // since it opened (render)
  DoorEntity(this.tx, this.top, this.bottom);

  double get centerX => tx * kTileSize + kTileSize / 2;
  double get centerY => (top + bottom + 1) * kTileSize / 2;
}

/// P2-08-AK: a gate, one vertical run of TileKind.gate cells in column
/// [tx] from row [top] to [bottom]. Shut, the cells are solid; pulling its
/// lever opens the whole run for the rest of the run (cells become empty).
class GateEntity {
  final int tx, top, bottom;
  bool open = false;
  double age = 0; // since it opened (render)
  GateEntity(this.tx, this.top, this.bottom);

  double get centerX => tx * kTileSize + kTileSize / 2;
  double get centerY => (top + bottom + 1) * kTileSize / 2;
}

/// P2-08-AK: a lever in cell ([tx], [ty]) driving [gate]. The player
/// touching its cell pulls it; a pulled lever stays pulled (repeated or
/// held contact does nothing more) and never shuts its gate again.
class LeverEntity {
  final int tx, ty;
  final GateEntity gate;
  bool pulled = false;
  LeverEntity(this.tx, this.ty, this.gate);

  double get centerX => tx * kTileSize + kTileSize / 2;
  double get centerY => ty * kTileSize + kTileSize / 2;
}

class SignEntity {
  final double x, y; // center px
  final String text;
  SignEntity(this.x, this.y, this.text);
}

class AppleProjectile {
  double x = 0, y = 0, vx = 0, vy = 0;
  bool active = false;
}

/// Ember Totem projectile: straight-line spit, breaks on terrain/player.
class EmberShot {
  double x = 0, y = 0, vx = 0, vy = 0;
  bool active = false;
}

class CrackedWall {
  final int tx, ty;
  int hp;
  CrackedWall(this.tx, this.ty, this.hp);
}

class LevelResults {
  final int timeMs;
  final int parSeconds;
  final int coinsEarned;
  final int chestsOpened;
  final int chestTotal;
  final int secretsFound;
  final bool finished;
  final bool allChests;
  final bool lowDamage;

  /// Hits the player took this run. Shown on the clear card next to the
  /// low-damage medal so a missed medal explains itself (rule: <= 1 hit).
  final int hitsTaken;
  const LevelResults({
    required this.timeMs,
    required this.parSeconds,
    required this.coinsEarned,
    required this.chestsOpened,
    required this.chestTotal,
    required this.secretsFound,
    required this.finished,
    required this.allChests,
    required this.lowDamage,
    this.hitsTaken = 0,
  });
  int get medals =>
      (finished ? 1 : 0) + (allChests ? 1 : 0) + (lowDamage ? 1 : 0);

  /// Extra coins for a 3-medal run (see kPerfectClearBonus in tuning.dart).
  int get perfectBonus => medals == 3 ? kPerfectClearBonus : 0;

  /// What the wallet actually receives for this run.
  int get totalCoins => coinsEarned + perfectBonus;
}

class LevelSession {
  final LevelData level;
  final Loadout loadout;
  final Difficulty difficulty; // Stage 2: scales enemy behaviour only
  DifficultyMods get mods => DifficultyMods.of(difficulty);
  late final PlayerCore player;
  final Rng combatRng;
  final Rng dropsRng;

  // Mutable tile grid (cracked walls become empty when broken).
  late final List<List<TileKind>> grid;
  final List<CrackedWall> walls = [];
  bool wallsDirty = false; // render layer rebuilds the tile batch when set

  final List<EnemyCore> enemies = [];
  final List<CoinEntity> coins = [];
  final List<PickupEntity> pickups = [];
  final List<ChestEntity> chests = [];
  final List<CheckpointEntity> checkpoints = [];
  final List<SignEntity> signs = [];
  final List<SpringEntity> springs = []; // P2-02-AK
  final List<PushBlock> blocks = []; // P2-03-AK
  final List<PortalEntity> portals = []; // P2-04-AK
  final List<MovingPlatform> movers = []; // P2-05-AK
  final List<CrumbleTile> crumbles = []; // P2-06-AK
  final List<DoorEntity> doors = []; // P2-07-AK
  final List<GateEntity> gates = []; // P2-08-AK, reading order
  final List<LeverEntity> levers = []; // P2-08-AK, lever i drives gates[i]
  MovingPlatform? riding; // P2-05-AK: the platform the player stands on
  PortalEntity? _portalClosed; // the end just arrived at, until left
  double _pushTime = 0; // P2-03-AK: how long the player has leaned in
  int _pushDir = 0;
  PushBlock? _pushed; // the block last pushed (followed while it slides)
  final List<AppleProjectile> _applePool = List.generate(
    kMaxPooledProjectiles,
    (_) => AppleProjectile(),
  );

  /// Read-only view for the render layer.
  List<AppleProjectile> get appleProjectiles => _applePool;

  final List<EmberShot> _emberPool = List.generate(
    kMaxPooledProjectiles,
    (_) => EmberShot(),
  );

  /// Read-only view for the render layer.
  List<EmberShot> get emberShots => _emberPool;

  late final double exitX, exitY; // door center px

  // Run state.
  double time = 0;

  /// Attempts left in this run. A death with lives to spare costs one life
  /// and rewinds to the last lit campfire instead of ending the level.
  int lives = kStartingLives;
  int deaths = 0;
  double respawnX = 0, respawnY = 0;
  int coinsCollected = 0;
  int applesHeld = 0;

  /// P2-07-AK: keys picked up and not yet spent on a door (this run only;
  /// never saved).
  int keysHeld = 0;
  int feathersCollected = 0;
  int hitsTaken = 0;
  int kills = 0;
  int secretsFound = 0;
  double hitPause = 0;
  int _hitsFrozen = 0; // P1-13-AK: hits already given their hurt freeze
  bool spellUsed = false; // AKP-4d: the equipped spell's single run charge
  bool completed = false;
  bool failed = false;
  bool get over => completed || failed;
  LevelResults? results;

  /// Camera center x (px), fed by the render layer for enemy sleeping.
  double cameraX = 0;

  /// Boss bookkeeping: the exit stays locked while a Grove Golem lives.
  int _bossPhaseSeen = 1;
  BossCore? get boss =>
      enemies.whereType<BossCore>().where((b) => b.alive).firstOrNull;
  bool get bossPresent => enemies.whereType<BossCore>().isNotEmpty;
  bool get exitLocked => boss != null;

  // Melee swing bookkeeping: one damage application per enemy per swing.
  final Set<EnemyCore> _swingVictims = {};
  final Set<CrackedWall> _swingWalls = {};

  final List<SessionEvent> _events = [];
  final List<PlayerEvent> _playerEvents = [];

  LevelSession(
    this.level,
    this.loadout, {
    int seed = 0,
    this.difficulty = Difficulty.medium,
  }) : combatRng = Rng.create(seed, 'combat'),
       dropsRng = Rng.create(seed, 'drops') {
    grid = [for (final row in level.tiles) List<TileKind>.of(row)];
    for (var y = 0; y < level.height; y++) {
      for (var x = 0; x < level.width; x++) {
        if (grid[y][x] == TileKind.crackedWall) {
          walls.add(CrackedWall(x, y, 3));
        }
        if (grid[y][x] == TileKind.pushBlock) blocks.add(PushBlock(x, y));
        if (grid[y][x] == TileKind.crumble) crumbles.add(CrumbleTile(x, y));
        if (grid[y][x] == TileKind.door &&
            (y == 0 || grid[y - 1][x] != TileKind.door)) {
          var b = y;
          while (b + 1 < level.height && grid[b + 1][x] == TileKind.door) {
            b++;
          }
          doors.add(DoorEntity(x, y, b));
        }
        if (grid[y][x] == TileKind.gate &&
            (y == 0 || grid[y - 1][x] != TileKind.gate)) {
          var b = y;
          while (b + 1 < level.height && grid[b + 1][x] == TileKind.gate) {
            b++;
          }
          gates.add(GateEntity(x, y, b));
        }
      }
    }

    final p = level.playerSpawn;
    player = PlayerCore(
      x: p.x * kTileSize + 2,
      y: (p.y + 1) * kTileSize - 20,
      tileAt: tileAt,
      // Easy grants one heart of slack (difficulty.dart); enemy stats are
      // never scaled, so this is the only stat knob difficulty touches.
      maxHearts: loadout.maxHearts + mods.bonusHearts,
      weaponDamage: loadout.weapon.damage,
      weaponRange: loadout.weapon.range,
      extraAirJumps: loadout.extraAirJumps,
      meleePower: loadout.meleePower,
      hasLunge: loadout.weapon.special == WeaponSpecial.lunge,
      style: loadout.style,
    );
    cameraX = player.body.centerX;
    respawnX = player.body.x;
    respawnY = player.body.y;

    var signIndex = 0;
    for (final s in level.spawns) {
      final cx = s.x * kTileSize + kTileSize / 2;
      final cy = s.y * kTileSize + kTileSize / 2;
      switch (s.kind) {
        case SpawnKind.coin:
          coins.add(CoinEntity(cx, cy));
        case SpawnKind.apple:
        case SpawnKind.feather:
        case SpawnKind.heart:
        case SpawnKind.key: // P2-07-AK
          pickups.add(PickupEntity(s.kind, cx, cy));
        case SpawnKind.lever: // P2-08-AK: linked in reading order
          levers.add(LeverEntity(s.x, s.y, gates[levers.length]));
        case SpawnKind.chest:
          chests.add(ChestEntity(cx, cy, secret: false));
        case SpawnKind.secretChest:
          chests.add(ChestEntity(cx, cy, secret: true));
        case SpawnKind.checkpoint:
          checkpoints.add(CheckpointEntity(cx, (s.y + 1) * kTileSize - 8));
        case SpawnKind.sign:
          signIndex++;
          signs.add(SignEntity(cx, cy, level.meta['sign$signIndex'] ?? ''));
        case SpawnKind.thornling:
          enemies.add(ThornlingCore(x: cx - 12, y: (s.y + 1) * kTileSize - 22));
        case SpawnKind.brambleMimic:
          enemies.add(
            BrambleMimicCore(x: cx - 12, y: (s.y + 1) * kTileSize - 22),
          );
        case SpawnKind.ashbat:
          enemies.add(AshbatCore(x: cx - 14, y: cy - 12));
        case SpawnKind.emberTotem:
          enemies.add(
            EmberTotemCore(x: cx - 10, y: (s.y + 1) * kTileSize - 30),
          );
        case SpawnKind.rotshield:
          enemies.add(RotshieldCore(x: cx - 13, y: (s.y + 1) * kTileSize - 24));
        case SpawnKind.groveGolem:
          enemies.add(
            GroveGolemCore(x: cx - 22, y: (s.y + 1) * kTileSize - 52),
          );
        case SpawnKind.kilnGolem:
          enemies.add(KilnGolemCore(x: cx - 22, y: (s.y + 1) * kTileSize - 52));
        case SpawnKind.sootCreeper:
          enemies.add(
            SootCreeperCore(x: cx - 12, y: (s.y + 1) * kTileSize - 22),
          );
        case SpawnKind.cinderDiver:
          enemies.add(CinderDiverCore(x: cx - 14, y: cy - 12));
        case SpawnKind.pyreWisp:
          enemies.add(PyreWispCore(x: cx - 13, y: cy - 11));
        case SpawnKind.slagHound:
          enemies.add(SlagHoundCore(x: cx - 13, y: cy - 11));
        case SpawnKind.spring:
          springs.add(SpringEntity(s.x, s.y));
        case SpawnKind.portal:
          portals.add(PortalEntity(s.pair, s.x, s.y));
        case SpawnKind.player:
          break;
        case SpawnKind.exit:
          break;
      }
    }
    final e = level.exit;
    exitX = e.x * kTileSize + kTileSize / 2;
    exitY = (e.y + 1) * kTileSize; // door base sits on the tile bottom

    // P2-05-AK: moving platforms, and the player lands on them.
    for (final m in level.movers) {
      movers.add(MovingPlatform(m));
    }
    if (movers.isNotEmpty) player.floors = [for (final m in movers) m.box];

    // P2-04-AK: link each portal to the other end with its digit.
    for (final p in portals) {
      p.partner = portals.firstWhere((q) => q.pair == p.pair && q != p);
    }

    // Hoppers have no legend char (frozen legend): levels place them via
    // "meta: hopperN=tx,ty" (tile coords), consumed here.
    for (var i = 1; ; i++) {
      final v = level.meta['hopper$i'];
      if (v == null) break;
      final parts = v.split(',');
      if (parts.length != 2) continue;
      final tx = int.tryParse(parts[0].trim());
      final ty = int.tryParse(parts[1].trim());
      if (tx == null || ty == null) continue;
      addHopper(tx * kTileSize + 2, (ty + 1) * kTileSize - 22);
    }

    // Stage 2 difficulty: stamp the behaviour mods onto every enemy once.
    for (final e in enemies) {
      e.mods = mods;
      _enemyHome[e] = (x: e.body.x, y: e.body.y);
      // Creepers start crawling *toward* the player's side of the level:
      // the relentless walker comes at you first, and only marches off
      // into whatever lies behind it once you have let it pass.
    }
  }

  /// Where each enemy started, so a checkpoint respawn can clear the space
  /// the player is coming back into (see [_onDeath]).
  final Map<EnemyCore, ({double x, double y})> _enemyHome = {};

  /// Spawn a hopper explicitly (used by tests and, later, level scripting).
  void addHopper(double x, double y) =>
      enemies.add(HopperCore(x: x, y: y)..mods = mods);

  TileKind tileAt(int tx, int ty) {
    if (tx < 0 || tx >= level.width) return TileKind.solid;
    if (ty < 0 || ty >= level.height) return TileKind.empty;
    return grid[ty][tx];
  }

  /// Cached tear-off: instance-method tear-offs allocate a fresh closure at
  /// every evaluation, and update() passes this per enemy per frame (perf.md).
  late final TileQuery _tileQuery = tileAt;

  /// Test hook: queue a coin event at (x, y) without touching the wallet, so
  /// presentation tests can drive the coin-pickup path deterministically.
  void debugEmitCoin(double x, double y) =>
      _events.add(SessionEvent(SessionEventKind.coin, x: x, y: y));

  List<SessionEvent> takeEvents() {
    if (_events.isEmpty) return const []; // hot path: no per-frame copy
    final out = List<SessionEvent>.of(_events);
    _events.clear();
    return out;
  }

  /// Player events forwarded from the core (jumped/landed/hurt/died...).
  List<PlayerEvent> takePlayerEvents() {
    if (_playerEvents.isEmpty) return const []; // hot path: no per-frame copy
    final out = List<PlayerEvent>.of(_playerEvents);
    _playerEvents.clear();
    return out;
  }

  double get coinPickupRadius =>
      loadout.coinMagnet ? 2 * _baseCoinRadius : _baseCoinRadius;
  static const double _baseCoinRadius = 14;

  void update(double dt, InputIntent input) {
    if (over) return;
    // P1-13-AK: a hit the player took last frame freezes the sim for a
    // beat (never shortening a longer freeze already running).
    if (hitsTaken != _hitsFrozen) {
      _hitsFrozen = hitsTaken;
      if (!player.isDead && hitPause < kHurtPause) hitPause = kHurtPause;
    }
    if (hitPause > 0) {
      // Hit-pause freezes both parties (spec §3).
      hitPause -= dt;
      return;
    }
    if (_respawnPending) {
      _respawnPending = false;
      _respawn();
    }
    if (_failPending) {
      _failPending = false;
      _fail();
      return;
    }
    time += dt;

    // --- apple throw (before player.update consumes edges elsewhere)
    if (input.throwPressed && applesHeld > 0 && !player.isDead) {
      AppleProjectile? p;
      for (final a in _applePool) {
        if (!a.active) {
          p = a;
          break;
        }
      }
      if (p != null) {
        applesHeld--;
        p.active = true;
        p.x = player.facing > 0 ? player.body.right : player.body.left;
        p.y = player.body.top + 4;
        // AKP-4c: ~22.5° up in the facing direction (flat AK-style lob).
        p.vx = player.facing * kAppleThrowSpeed * kAppleThrowCos;
        p.vy = -kAppleThrowSpeed * kAppleThrowSin;
        _events.add(SessionEvent(SessionEventKind.appleThrown, x: p.x, y: p.y));
      }
    }

    // --- moving platforms (P2-05-AK): move, carrying the rider.
    _updateMovers(dt);

    // --- player
    // P2-03-AK: pushing slows the player to the block's speed.
    player.speedCap = _pushTime > 0 ? kPushSpeed : double.infinity;
    final wasAttacking = player.attacking;
    player.update(dt, input);
    final pev = player.takeEvents();
    _playerEvents.addAll(pev);
    if (pev.contains(PlayerEvent.attacked) ||
        (!wasAttacking && player.attacking)) {
      _swingVictims.clear();
      _swingWalls.clear();
    }
    if (pev.contains(PlayerEvent.died)) {
      _onDeath();
      return;
    }
    if (pev.contains(PlayerEvent.hurt)) hitsTaken++;

    // Fall-out death: below level bottom + 3 tiles.
    if (player.body.top > (level.height + 3) * kTileSize) {
      player.kill();
      _playerEvents.addAll(player.takeEvents());
      _onDeath();
      return;
    }

    // --- springs (P2-02-AK): walking or falling onto a pad launches you.
    _updateSprings(dt);

    // --- push blocks (P2-03-AK)
    _updateBlocks(dt, input);

    // --- crumbling platforms (P2-06-AK)
    _updateCrumbles(dt);

    // --- portals (P2-04-AK)
    _updatePortals(dt);

    // --- checkpoints: light the campfire you walk into
    for (final c in checkpoints) {
      if (c.lit) continue;
      if ((player.body.centerX - c.x).abs() < kCheckpointRadius &&
          (player.body.centerY - c.y).abs() < kCheckpointRadius + 8) {
        c.lit = true;
        respawnX = c.x - player.body.w / 2;
        // P1-07-AK: standing height, even if the fire was lit mid-duck.
        respawnY = c.y - kPlayerHeight + 8;
        _events.add(
          SessionEvent(SessionEventKind.checkpointLit, x: c.x, y: c.y),
        );
      }
    }

    // --- enemies
    for (final e in enemies) {
      if (!e.alive) continue;
      e.sleeping = (e.centerX - cameraX).abs() > e.wakeDistance;
      final burnKilled = e.update(
        dt,
        _tileQuery,
        playerX: player.body.centerX,
        playerY: player.body.centerY,
      );
      if (burnKilled) {
        _onEnemyDeath(e);
        continue;
      }
      // Environmental kill: a walker that opted in and crawled into
      // spikes/fire dies where it stands (ash puff, counts as a kill).
      if (e.hazardsKill && !e.sleeping && touchesHazard(e.body, _tileQuery)) {
        e.alive = false;
        _onEnemyDeath(e);
        continue;
      }
      if (e is BrambleMimicCore && e.takeJustRevealed()) {
        _events.add(
          SessionEvent(
            SessionEventKind.mimicRevealed,
            x: e.centerX,
            y: e.centerY,
          ),
        );
      }
      // Totems request aimed shots; the session owns the projectile pool.
      if (e is EmberTotemCore && !e.sleeping) {
        final req = e.takeShotRequest();
        if (req != null) {
          EmberShot? shot;
          for (final s in _emberPool) {
            if (!s.active) {
              shot = s;
              break;
            }
          }
          if (shot != null) {
            shot.active = true;
            shot.x = e.centerX + e.facing * 8;
            shot.y = e.body.top + 6;
            shot.vx = req.dx * kEmberShotSpeed;
            shot.vy = req.dy * kEmberShotSpeed;
            _events.add(
              SessionEvent(SessionEventKind.emberShot, x: shot.x, y: shot.y),
            );
          }
        }
      }
      // Boss extras: phase-change events + hazard collision.
      if (e is BossCore && !e.sleeping) {
        if (e.takeJustWoke()) {
          _events.add(
            SessionEvent(
              SessionEventKind.bossAwakened,
              x: e.centerX,
              y: e.centerY,
            ),
          );
        }
        if (e.phase != _bossPhaseSeen) {
          _bossPhaseSeen = e.phase;
          // Tiered hitstop (B1): phase thresholds are the fight's chapter
          // breaks — the longest freeze short of the killing blow.
          if (hitPause < kBossPhasePause) hitPause = kBossPhasePause;
          _events.add(
            SessionEvent(
              SessionEventKind.bossPhase,
              x: e.phase.toDouble(),
              y: 0,
            ),
          );
        }
        if (e.hazardHits(player.body) &&
            player.damage(1, from: e.hazardSourceX(player.body))) {
          hitsTaken++;
          final dpev = player.takeEvents();
          _playerEvents.addAll(dpev);
          if (dpev.contains(PlayerEvent.died)) {
            _onDeath();
            return;
          }
        }
      }
      // Contact damage: 1 heart. Harmless enemies (disguised / mid-reveal
      // mimics) never hurt — the telegraph is the player's window.
      if (!e.sleeping && !e.harmless && e.overlapsBody(player.body)) {
        if (player.damage(1, from: e.centerX)) {
          hitsTaken++;
          final dpev = player.takeEvents();
          _playerEvents.addAll(dpev);
          if (dpev.contains(PlayerEvent.died)) {
            _onDeath();
            return;
          }
        }
      }
    }

    // --- melee vs enemies + cracked walls
    final hb = player.attackHitbox;
    if (hb != null) {
      for (final e in enemies) {
        if (!e.alive || e.sleeping || _swingVictims.contains(e)) continue;
        if (e.overlaps(hb.x, hb.y, hb.w, hb.h)) {
          _swingVictims.add(e);
          if (e.blocksHit(
            fromX: player.body.centerX,
            fromY: player.body.centerY,
          )) {
            _events.add(
              SessionEvent(
                SessionEventKind.attackBlocked,
                x: e.centerX,
                y: e.centerY,
              ),
            );
            continue;
          }
          var dmg = hb.damage;
          final crit = combatRng.range(1, 100) <= loadout.weapon.critPercent;
          if (crit) dmg = (dmg * loadout.weapon.critMultiplier).round();
          e.damage(dmg);
          if (loadout.burnOnHit && e.alive) e.burnLeft = 3.0;
          // Tiered hitstop (B1): a killing blow freezes twice as long as a
          // plain connect. Boss kills are upgraded again in _onEnemyDeath.
          hitPause =
              (e.alive ? kHitPause : kKillPause) *
              hitPauseMul(swingWeightFor(loadout.weapon));
          _events.add(
            SessionEvent(
              SessionEventKind.enemyHit,
              x: e.centerX,
              y: e.centerY,
              crit: crit,
              amount: dmg,
            ),
          );
          if (!e.alive) _onEnemyDeath(e);
        }
      }
      for (final w in walls) {
        if (w.hp <= 0 || _swingWalls.contains(w)) continue;
        final wx = w.tx * kTileSize, wy = w.ty * kTileSize;
        final hit =
            hb.x < wx + kTileSize &&
            hb.x + hb.w > wx &&
            hb.y < wy + kTileSize &&
            hb.y + hb.h > wy;
        if (hit) {
          _swingWalls.add(w);
          w.hp -= loadout.wallBreaker ? w.hp : 1;
          if (w.hp <= 0) {
            grid[w.ty][w.tx] = TileKind.empty;
            wallsDirty = true;
            _events.add(
              SessionEvent(
                SessionEventKind.wallBreak,
                x: wx + kTileSize / 2,
                y: wy + kTileSize / 2,
              ),
            );
          } else {
            _events.add(
              SessionEvent(
                SessionEventKind.wallHit,
                x: wx + kTileSize / 2,
                y: wy + kTileSize / 2,
              ),
            );
          }
        }
      }
    }

    // --- apple projectiles
    for (final a in _applePool) {
      if (!a.active) continue;
      a.vy += kGravity * dt;
      a.x += a.vx * dt;
      a.y += a.vy * dt;
      final tx = (a.x / kTileSize).floor(), ty = (a.y / kTileSize).floor();
      final t = tileAt(tx, ty);
      if (t == TileKind.solid ||
          t == TileKind.crackedWall ||
          t == TileKind.pushBlock ||
          t == TileKind.door ||
          t == TileKind.gate) {
        a.active = false;
        _events.add(SessionEvent(SessionEventKind.appleBroke, x: a.x, y: a.y));
        continue;
      }
      if (a.y > (level.height + 4) * kTileSize) {
        a.active = false;
        continue;
      }
      for (final e in enemies) {
        if (!e.alive || !e.overlaps(a.x - 4, a.y - 4, 8, 8)) continue;
        a.active = false;
        // Rotshield fronts eat apples too (approach side from velocity).
        if (e.blocksHit(fromX: a.x - a.vx.sign * 6, fromY: a.y)) {
          _events.add(
            SessionEvent(
              SessionEventKind.attackBlocked,
              x: e.centerX,
              y: e.centerY,
            ),
          );
          _events.add(
            SessionEvent(SessionEventKind.appleBroke, x: a.x, y: a.y),
          );
          break;
        }
        e.damage(kAppleDamage);
        _events.add(
          SessionEvent(
            SessionEventKind.enemyHit,
            x: e.centerX,
            y: e.centerY,
            amount: kAppleDamage,
          ),
        );
        _events.add(SessionEvent(SessionEventKind.appleBroke, x: a.x, y: a.y));
        if (!e.alive) _onEnemyDeath(e);
        break;
      }
    }

    // --- ember shots (totem projectiles) vs terrain + player
    for (final sh in _emberPool) {
      if (!sh.active) continue;
      sh.x += sh.vx * dt;
      sh.y += sh.vy * dt;
      final tx = (sh.x / kTileSize).floor(), ty = (sh.y / kTileSize).floor();
      final t = tileAt(tx, ty);
      if (t == TileKind.solid ||
          t == TileKind.crackedWall ||
          t == TileKind.pushBlock ||
          t == TileKind.door ||
          t == TileKind.gate) {
        sh.active = false;
        _events.add(
          SessionEvent(SessionEventKind.emberShotBroke, x: sh.x, y: sh.y),
        );
        continue;
      }
      if (sh.x < -32 ||
          sh.x > (level.width + 2) * kTileSize ||
          sh.y < -64 ||
          sh.y > (level.height + 4) * kTileSize) {
        sh.active = false;
        continue;
      }
      final b = player.body;
      if (!player.isDead &&
          sh.x > b.left - 3 &&
          sh.x < b.right + 3 &&
          sh.y > b.top - 3 &&
          sh.y < b.bottom + 3) {
        sh.active = false;
        _events.add(
          SessionEvent(SessionEventKind.emberShotBroke, x: sh.x, y: sh.y),
        );
        if (player.damage(1, from: sh.x - sh.vx.sign * 8)) {
          hitsTaken++;
          final dpev = player.takeEvents();
          _playerEvents.addAll(dpev);
          if (dpev.contains(PlayerEvent.died)) {
            _onDeath();
            return;
          }
        }
      }
    }

    // --- coins
    final r = coinPickupRadius;
    for (final c in coins) {
      if (c.collected) continue;
      if (c.physical) {
        if (c.settleTime < 0.25) {
          // Spray physics: fly, bounce once on solid ground, then settle.
          c.vy += kGravity * dt;
          c.x += c.vx * dt;
          c.y += c.vy * dt;
          final ty = ((c.y + 4) / kTileSize).floor();
          final tx = (c.x / kTileSize).floor();
          final t = tileAt(tx, ty);
          if ((t == TileKind.solid ||
                  t == TileKind.crackedWall ||
                  t == TileKind.platform) &&
              c.vy > 0) {
            c.y = ty * kTileSize - 4;
            c.vy = -c.vy * 0.35;
            c.vx *= 0.6;
            if (c.vy.abs() < 30) c.settleTime = 0.25; // settled
          }
        }
      }
      final dx = c.x - player.body.centerX, dy = c.y - player.body.centerY;
      if (dx * dx + dy * dy <= r * r) {
        c.collected = true;
        coinsCollected += kCoinValue;
        _events.add(SessionEvent(SessionEventKind.coin, x: c.x, y: c.y));
      }
    }

    // --- apples + feathers
    for (final p in pickups) {
      if (p.collected) continue;
      final dx = p.x - player.body.centerX, dy = p.y - player.body.centerY;
      if (dx * dx + dy * dy <= 14 * 14) {
        if (p.kind == SpawnKind.apple) {
          if (applesHeld >= loadout.appleCapacity) continue; // pouch full
          p.collected = true;
          applesHeld = (applesHeld + 3).clamp(0, loadout.appleCapacity);
          _events.add(
            SessionEvent(SessionEventKind.applePickup, x: p.x, y: p.y),
          );
        } else if (p.kind == SpawnKind.heart) {
          // AKP-7a: hearts are the answer to the measured attrition wipes
          // (w1_l5 colonnade, w2_l4 kiln road: 3 hits per life with zero
          // mid-run healing = a guaranteed loop until the lives run out).
          // At full health the heart stays put — come back for it hurt.
          if (player.hearts >= player.maxHearts) continue;
          p.collected = true;
          player.hearts++;
          _events.add(
            SessionEvent(SessionEventKind.heartPickup, x: p.x, y: p.y),
          );
        } else if (p.kind == SpawnKind.key) {
          p.collected = true;
          keysHeld++;
          _events.add(SessionEvent(SessionEventKind.keyPickup, x: p.x, y: p.y));
        } else {
          p.collected = true;
          feathersCollected++;
          _events.add(SessionEvent(SessionEventKind.feather, x: p.x, y: p.y));
        }
      }
    }

    _updateDoors(dt); // P2-07-AK
    _updateLevers(dt); // P2-08-AK

    // --- chests
    for (final ch in chests) {
      if (ch.opened) continue;
      final dx = ch.x - player.body.centerX, dy = ch.y - player.body.centerY;
      if (dx * dx + dy * dy <= 18 * 18) {
        ch.opened = true;
        if (ch.secret) {
          secretsFound++;
          _events.add(
            SessionEvent(SessionEventKind.secretFound, x: ch.x, y: ch.y),
          );
        }
        final n = dropsRng.range(kChestCoinsMin, kChestCoinsMax);
        for (var i = 0; i < n; i++) {
          final ang = dropsRng.range(-70, 70) * 3.14159 / 180;
          final spd = dropsRng.range(60, 140).toDouble();
          coins.add(
            CoinEntity(
              ch.x,
              ch.y - 8,
              vx: spd * 0.9 * math.sin(ang),
              vy: -spd,
              physical: true,
            ),
          );
        }
        _events.add(SessionEvent(SessionEventKind.chestOpen, x: ch.x, y: ch.y));
      }
    }

    // --- exit door
    final doorLeft = exitX - 8, doorTop = exitY - 30;
    final b = player.body;
    if (b.right > doorLeft &&
        b.left < doorLeft + 16 &&
        b.bottom > doorTop &&
        b.top < exitY) {
      _complete();
    }
  }

  /// True when grid cell (tx, ty) overlaps the player or a live enemy (a
  /// block never moves into a body).
  bool _cellOccupied(int tx, int ty) {
    final l = tx * kTileSize, t = ty * kTileSize;
    bool hits(double x, double y, double w, double h) =>
        x < l + kTileSize && x + w > l && y < t + kTileSize && y + h > t;
    final b = player.body;
    if (!player.isDead && hits(b.x, b.y, b.w, b.h)) return true;
    for (final e in enemies) {
      if (e.alive && hits(e.body.x, e.body.y, e.body.w, e.body.h)) {
        return true;
      }
    }
    return false;
  }

  bool _cellFree(int tx, int ty) =>
      tx >= 0 &&
      tx < level.width &&
      (ty >= level.height || ty < 0 || grid[ty][tx] == TileKind.empty);

  void _moveBlock(PushBlock k, int dx, int dy) {
    grid[k.ty][k.tx] = TileKind.empty;
    k.tx += dx;
    k.ty += dy;
    k.ox -= dx * kTileSize;
    k.oy -= dy * kTileSize;
    if (k.ty >= level.height) {
      k.gone = true; // dropped out of the map
    } else {
      grid[k.ty][k.tx] = TileKind.pushBlock;
    }
    wallsDirty = true; // the tile layer re-picks grass tops
  }

  void _updateBlocks(double dt, InputIntent input) {
    if (blocks.isEmpty) return;
    // Slide / drop the sprites toward their cells.
    for (final k in blocks) {
      if (k.gone) continue;
      final sx = kPushSpeed * dt, sy = kPushFallSpeed * dt;
      k.ox = k.ox.abs() <= sx ? 0 : k.ox - sx * k.ox.sign;
      k.oy = k.oy.abs() <= sy ? 0 : k.oy - sy * k.oy.sign;
    }
    // Gravity: an unsupported block at rest drops a tile (stacks on
    // anything solid, a platform, a ladder or another block).
    for (final k in blocks) {
      if (k.gone || k.moving) continue;
      final below = k.ty + 1;
      if (_cellFree(k.tx, below) &&
          (below >= level.height || !_cellOccupied(k.tx, below))) {
        _moveBlock(k, 0, 1);
      }
    }
    blocks.removeWhere((k) => k.gone && !k.moving);
    // Pushing: on the ground, pressing into a block at foot height.
    final b = player.body;
    final dir = input.dirX > 0 ? 1 : (input.dirX < 0 ? -1 : 0);
    PushBlock? target;
    if (dir != 0 && b.onGround && !player.isDead && !player.rolling) {
      final tx = dir > 0
          ? ((b.right + 0.5) / kTileSize).floor()
          : ((b.left - 0.5) / kTileSize).floor();
      final ty = ((b.bottom - 0.5) / kTileSize).floor();
      for (final k in blocks) {
        if (!k.gone && k.tx == tx && k.ty == ty) target = k;
      }
    }
    if (target == null) {
      // Following a block that is still sliding away: keep leaning in (and
      // keep the push speed, so the player never runs into its sprite).
      final k = _pushed;
      if (k != null && dir != 0 && dir == _pushDir && b.onGround) {
        final gap = dir > 0
            ? k.tx * kTileSize - b.right
            : b.left - (k.tx + 1) * kTileSize;
        // Still sliding, or it just arrived and the player is a step behind.
        if (k.moving || gap <= 4) return;
      }
      _pushTime = 0;
      _pushDir = 0;
      _pushed = null;
      return;
    }
    if (dir != _pushDir) _pushTime = 0;
    _pushDir = dir;
    _pushTime += dt;
    final heavy = target.ty > 0 &&
        grid[target.ty - 1][target.tx] == TileKind.pushBlock;
    if (_pushTime >= kPushDelay &&
        !target.moving &&
        !heavy &&
        _cellFree(target.tx + dir, target.ty) &&
        target.ty < level.height &&
        !_cellOccupied(target.tx + dir, target.ty)) {
      _moveBlock(target, dir, 0);
      _pushed = target;
      _events.add(SessionEvent(
        SessionEventKind.blockPushed,
        x: target.tx * kTileSize + kTileSize / 2,
        y: (target.ty + 1) * kTileSize,
      ));
    }
  }

  /// P2-03-AK: a death puts every block back home (a block shoved into a
  /// corner can never strand a run).
  void _resetBlocks() {
    for (final k in blocks) {
      if (!k.gone) grid[k.ty][k.tx] = TileKind.empty;
    }
    final keep = <PushBlock>[];
    for (final k in blocks) {
      final fresh = PushBlock(k.homeX, k.homeY);
      keep.add(fresh);
    }
    blocks
      ..clear()
      ..addAll(keep);
    for (final k in blocks) {
      grid[k.ty][k.tx] = TileKind.pushBlock;
    }
    _pushTime = 0;
    _pushDir = 0;
    _pushed = null;
    wallsDirty = true;
  }

  /// True when the body overlaps a solid tile.
  bool _inSolid(double x, double y, double w, double h) {
    final tx0 = (x / kTileSize).floor(), tx1 = ((x + w) / kTileSize).ceil() - 1;
    final ty0 = (y / kTileSize).floor(), ty1 = ((y + h) / kTileSize).ceil() - 1;
    for (var ty = ty0; ty <= ty1; ty++) {
      for (var tx = tx0; tx <= tx1; tx++) {
        final t = tileAt(tx, ty);
        if (t == TileKind.solid ||
            t == TileKind.crackedWall ||
            t == TileKind.pushBlock ||
            t == TileKind.door ||
          t == TileKind.gate) {
          return true;
        }
      }
    }
    return false;
  }

  /// P2-05-AK: the rider moves exactly with the platform (walls stop the
  /// sideways carry; a ceiling stops the lift). Leaving it keeps no
  /// momentum, so jumps reach exactly as far as from the ground.
  void _updateMovers(double dt) {
    if (movers.isEmpty) return;
    final b = player.body;
    final standing = player.isDead || player.climbing
        ? null
        : onFloorBox(b, player.floors);
    riding = null;
    for (final m in movers) {
      final rider = identical(standing, m.box) && b.vy >= 0;
      final (dx, dy) = m.advance(dt);
      if (!rider) continue;
      riding = m;
      if (dx != 0) {
        final svx = b.vx, svy = b.vy;
        b
          ..vx = dx / dt
          ..vy = 0;
        integrate(b, dt, tileAt);
        b
          ..vx = svx
          ..vy = svy;
      }
      if (dy != 0) {
        b.y += dy;
        if (_inSolid(b.x, b.y, b.w, b.h)) b.y -= dy;
      }
      b.onGround = true;
    }
  }

  /// P2-06-AK: standing on a whole crumble starts its shake; a shake runs
  /// out into a fall; a fallen tile comes back once its time is up and no
  /// body is in its cell.
  void _updateCrumbles(double dt) {
    if (crumbles.isEmpty) return;
    final b = player.body;
    final standing = !player.isDead && !player.climbing && b.vy >= 0;
    for (final c in crumbles) {
      c.age += dt;
      switch (c.state) {
        case CrumbleState.whole:
          final left = c.tx * kTileSize, top = c.ty * kTileSize;
          if (standing &&
              (b.bottom - top).abs() < 0.5 &&
              b.right > left + 0.01 &&
              b.left < left + kTileSize - 0.01) {
            c
              ..state = CrumbleState.shaking
              ..timer = kCrumbleDelay
              ..age = 0;
            _events.add(SessionEvent(SessionEventKind.crumbleShake,
                x: c.centerX, y: c.centerY));
          }
        case CrumbleState.shaking:
          c.timer -= dt;
          if (c.timer <= 1e-9) {
            c
              ..state = CrumbleState.fallen
              ..timer = kCrumbleRespawn
              ..age = 0;
            grid[c.ty][c.tx] = TileKind.empty;
            _events.add(SessionEvent(SessionEventKind.crumbleFall,
                x: c.centerX, y: c.centerY));
          }
        case CrumbleState.fallen:
          c.timer -= dt;
          if (c.timer <= 1e-9 && !_cellOccupied(c.tx, c.ty)) {
            c
              ..state = CrumbleState.whole
              ..timer = 0
              ..age = 0;
            grid[c.ty][c.tx] = TileKind.crumble;
            _events.add(SessionEvent(SessionEventKind.crumbleBack,
                x: c.centerX, y: c.centerY));
          }
      }
    }
  }

  /// P2-06-AK: a death makes every crumbling platform whole again.
  /// P2-07-AK: touching a shut door (the body pressed against or overlapping
  /// one of its cells, 1 px of slack) with a key in hand spends the key and
  /// opens the whole door. Without a key nothing happens: the door is solid.
  void _updateDoors(double dt) {
    if (doors.isEmpty) return;
    final b = player.body;
    for (final d in doors) {
      if (d.open) {
        d.age += dt;
        continue;
      }
      if (keysHeld <= 0 || player.isDead) continue;
      final left = d.tx * kTileSize.toDouble(), right = left + kTileSize;
      final top = d.top * kTileSize.toDouble();
      final bottom = (d.bottom + 1) * kTileSize.toDouble();
      final touching = b.right >= left - 1 &&
          b.left <= right + 1 &&
          b.bottom > top &&
          b.top < bottom;
      if (!touching) continue;
      keysHeld--;
      d
        ..open = true
        ..age = 0;
      for (var y = d.top; y <= d.bottom; y++) {
        grid[y][d.tx] = TileKind.empty;
      }
      wallsDirty = true;
      _events.add(
        SessionEvent(SessionEventKind.doorOpen, x: d.centerX, y: d.centerY),
      );
    }
  }

  /// P2-08-AK: the player's body overlapping an unpulled lever's cell pulls
  /// it and opens its gate. Pulled levers ignore further contact.
  void _updateLevers(double dt) {
    if (levers.isEmpty) return;
    for (final g in gates) {
      if (g.open) g.age += dt;
    }
    if (player.isDead) return;
    final b = player.body;
    for (final l in levers) {
      if (l.pulled) continue;
      final left = l.tx * kTileSize.toDouble();
      final top = l.ty * kTileSize.toDouble();
      if (b.right <= left ||
          b.left >= left + kTileSize ||
          b.bottom <= top ||
          b.top >= top + kTileSize) {
        continue;
      }
      l.pulled = true;
      _events.add(
        SessionEvent(SessionEventKind.leverPulled, x: l.centerX, y: l.centerY),
      );
      final g = l.gate;
      if (g.open) continue;
      g
        ..open = true
        ..age = 0;
      for (var y = g.top; y <= g.bottom; y++) {
        grid[y][g.tx] = TileKind.empty;
      }
      wallsDirty = true;
      _events.add(
        SessionEvent(SessionEventKind.gateOpen, x: g.centerX, y: g.centerY),
      );
    }
  }

  void _resetCrumbles() {
    for (final c in crumbles) {
      c
        ..state = CrumbleState.whole
        ..timer = 0
        ..age = 0;
      grid[c.ty][c.tx] = TileKind.crumble;
    }
  }

  void _updatePortals(double dt) {
    if (portals.isEmpty) return;
    for (final p in portals) {
      if (p.flash > 0) p.flash = math.max(0, p.flash - dt);
    }
    if (player.isDead) return;
    final b = player.body;
    final cx = b.centerX, cy = b.centerY;
    final closed = _portalClosed;
    if (closed != null && !closed.containsPoint(cx, cy)) _portalClosed = null;
    for (final p in portals) {
      if (p == _portalClosed || !p.containsPoint(cx, cy)) continue;
      final to = p.partner;
      // Same height within the doorway, centred across it; velocity and
      // facing are untouched.
      final dy = (b.y - p.top).clamp(0.0, 2 * kTileSize - b.h);
      b.x = to.centerX - b.w / 2;
      b.y = to.top + dy;
      _portalClosed = to;
      p.flash = kPortalFlashTime;
      to.flash = kPortalFlashTime;
      _events.add(SessionEvent(
        SessionEventKind.portalWarp,
        x: to.centerX,
        y: to.top + kTileSize,
      ));
      break;
    }
  }

  void _updateSprings(double dt) {
    if (springs.isEmpty) return;
    final b = player.body;
    for (final sp in springs) {
      if (sp.squash > 0) sp.squash = math.max(0, sp.squash - dt);
      if (player.isDead || b.vy < 0) continue;
      // Feet on or in the pad, overlapping its 14 px wide coil.
      if (b.right <= sp.left + 1 || b.left >= sp.left + kTileSize - 1) {
        continue;
      }
      if (b.bottom < sp.top || b.bottom > sp.bottom + 0.5) continue;
      player.springLaunch(springLaunchSpeed(
        level.tallSprings ? kSpringTallRiseTiles : kSpringRiseTiles,
      ));
      _playerEvents.addAll(player.takeEvents());
      sp.squash = kSpringSquashTime;
      _events.add(SessionEvent(
        SessionEventKind.springBounce,
        x: sp.left + kTileSize / 2,
        y: sp.top,
      ));
    }
  }

  /// AKP-4d: whether the spell button should show (spell equipped, charge
  /// unspent, run still live).
  bool get spellReady => loadout.spell != null && !spellUsed && !over;

  /// Cast the equipped spell (AKP-4d). One charge per run. Returns true if
  /// the cast happened. Spells ignore Rotshield block — magic pierces
  /// shields, which is the slot's identity vs the sword.
  bool castSpell() {
    if (!spellReady || player.state == PlayerState.dead) return false;
    spellUsed = true;
    final p = player.body;
    switch (loadout.spell!.effect) {
      case SpellEffect.emberBurst:
        for (final e in enemies) {
          if (!e.alive || e.sleeping) continue;
          final dx = e.centerX - p.centerX;
          final dy = e.centerY - p.centerY;
          if (dx * dx + dy * dy <= kSpellBurstRadius * kSpellBurstRadius) {
            e.damage(kSpellBurstDamage);
            if (e.alive) e.burnLeft = 3.0;
            _events.add(
              SessionEvent(
                SessionEventKind.enemyHit,
                x: e.centerX,
                y: e.centerY,
                amount: kSpellBurstDamage,
              ),
            );
            if (!e.alive) _onEnemyDeath(e);
          }
        }
      case SpellEffect.stoneVeil:
        if (player.iFrames < kSpellVeilSeconds) {
          player.iFrames = kSpellVeilSeconds;
        }
      case SpellEffect.hearthLight:
        player.hearts = math.min(
          player.maxHearts,
          player.hearts + kSpellHealHearts,
        );
    }
    _events.add(
      SessionEvent(SessionEventKind.spellCast, x: p.centerX, y: p.centerY),
    );
    return true;
  }

  /// AKP-4c: fills [xs]/[ys] with up to [kApplePreviewDots] points along the
  /// trajectory an apple thrown RIGHT NOW would follow — same launch point,
  /// velocity and gravity as the projectile integrator (fine-stepped Euler,
  /// one dot every [kApplePreviewStep] s), stopping at the first solid or
  /// cracked tile. Returns the dot count. Buffers are caller-owned so the
  /// render layer can preallocate; an honest preview or none at all.
  int appleArcPreview(List<double> xs, List<double> ys) {
    var x = player.facing > 0 ? player.body.right : player.body.left;
    var y = player.body.top + 4;
    final vx = player.facing * kAppleThrowSpeed * kAppleThrowCos;
    var vy = -kAppleThrowSpeed * kAppleThrowSin;
    const dt = 1 / 120;
    // Integer step counting (never float time accumulation): a dot lands
    // exactly every stepsPerDot integration steps, so the preview and a
    // 120Hz-stepped projectile agree to the float ulp.
    final stepsPerDot = (kApplePreviewStep / dt).round();
    var n = 0;
    var step = 0;
    while (n < kApplePreviewDots && n < xs.length) {
      vy += kGravity * dt;
      x += vx * dt;
      y += vy * dt;
      step++;
      final tile = tileAt((x / kTileSize).floor(), (y / kTileSize).floor());
      if (tile == TileKind.solid || tile == TileKind.crackedWall) break;
      if (y > (level.height + 4) * kTileSize) break;
      if (step % stepsPerDot == 0) {
        xs[n] = x;
        ys[n] = y;
        n++;
      }
    }
    return n;
  }

  void _onEnemyDeath(EnemyCore e) {
    kills++;
    _events.add(
      SessionEvent(SessionEventKind.enemyDeath, x: e.centerX, y: e.centerY),
    );
    if (e is! BossCore && e.body.onGround) {
      // B4 kill permanence: ash smudge at the feet (bosses get the burst).
      _events.add(
        SessionEvent(
          SessionEventKind.ashLeft,
          x: e.centerX,
          y: e.body.bottom,
          w: e.body.w,
        ),
      );
    }
    if (e is BossCore) {
      // The killing blow lands hard: a long freeze before the victory burst
      // (covers every death path — sword, apple, burn tick).
      hitPause = kBossKillPause;
      // Victory burst: a shower of coins + feathers, then the door opens.
      final n = dropsRng.range(45, 60);
      for (var i = 0; i < n; i++) {
        final ang = dropsRng.range(-80, 80) * 3.14159 / 180;
        final spd = dropsRng.range(80, 200).toDouble();
        coins.add(
          CoinEntity(
            e.centerX,
            e.centerY - 8,
            vx: spd * 0.9 * math.sin(ang),
            vy: -spd,
            physical: true,
          ),
        );
      }
      for (final off in const [-14.0, 0.0, 14.0]) {
        pickups.add(
          PickupEntity(SpawnKind.feather, e.centerX + off, e.centerY - 16),
        );
      }
      _events.add(
        SessionEvent(SessionEventKind.bossDefeated, x: e.centerX, y: e.centerY),
      );
    }
  }

  /// Sign text to show, or null (player within 1.5 tiles of a sign).
  SignEntity? get activeSign {
    const r = 1.5 * kTileSize;
    for (final s in signs) {
      final dx = s.x - player.body.centerX, dy = s.y - player.body.centerY;
      if (dx * dx + dy * dy <= r * r) return s;
    }
    return null;
  }

  int get chestsOpened => chests.where((c) => c.opened).length;
  int get chestTotal => chests.length;

  void _complete() {
    if (over) return;
    if (exitLocked) return; // boss arenas: door opens only when the boss dies
    completed = true;
    results = LevelResults(
      timeMs: (time * 1000).round(),
      parSeconds: level.parSeconds,
      coinsEarned: coinsCollected,
      chestsOpened: chestsOpened,
      chestTotal: chestTotal,
      secretsFound: secretsFound,
      finished: true,
      allChests: chestTotal > 0 ? chestsOpened == chestTotal : true,
      lowDamage: hitsTaken <= 1,
      hitsTaken: hitsTaken,
    );
    _events.add(const SessionEvent(SessionEventKind.levelComplete));
  }

  /// A death costs a life and rewinds to the last lit campfire (or the level
  /// spawn). Only running out of lives ends the run — the measured alpha
  /// behaviour, one hit-chain and the whole level restarts, is what made the
  /// game read as unfair next to Apple Knight.
  void _onDeath() {
    if (over) return;
    deaths++;
    if (lives <= 1) {
      lives = 0;
      // Same death beat as a checkpoint death, then the run ends: the last
      // hit deserves to be seen before the FALLEN screen covers it.
      _events.add(
        SessionEvent(
          SessionEventKind.playerDied,
          x: player.body.centerX,
          y: player.body.centerY,
        ),
      );
      hitPause = kDeathHold;
      _failPending = true;
      return;
    }
    lives--;
    // Death beat: hold at the death spot (player stays dead, sim frozen via
    // hitPause) so the cause reads, then respawn on the next live update.
    _events.add(
      SessionEvent(
        SessionEventKind.playerDied,
        x: player.body.centerX,
        y: player.body.centerY,
      ),
    );
    hitPause = kDeathHold;
    _respawnPending = true;
  }

  bool _respawnPending = false;
  bool _failPending = false;

  void _respawn() {
    player.reviveAt(respawnX, respawnY, iFrames: kRespawnIFrames);
    _resetBlocks(); // P2-03-AK
    _resetCrumbles(); // P2-06-AK
    _portalClosed = null; // P2-04-AK
    cameraX = player.body.centerX;
    // Clear the landing zone. Without this a campfire next to a patrol route
    // means respawning straight back into the thing that just killed you —
    // measured: three lives gone at one spot in under 15 s. Enemies that were
    // crowding the respawn go home; nothing dead is resurrected.
    for (final e in enemies) {
      if (!e.alive) continue;
      if ((e.centerX - player.body.centerX).abs() > kRespawnClearRadius) {
        continue;
      }
      final home = _enemyHome[e];
      if (home == null) continue;
      e.body
        ..x = home.x
        ..y = home.y
        ..vx = 0
        ..vy = 0;
      if (e is BrambleMimicCore) e.rehide();
    }
    _events.add(
      SessionEvent(
        SessionEventKind.respawned,
        x: player.body.centerX,
        y: player.body.centerY,
      ),
    );
  }

  void _fail() {
    if (over) return;
    failed = true;
    _events.add(const SessionEvent(SessionEventKind.levelFailed));
  }
}
