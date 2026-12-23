// game/player/player_core.dart — the player brain: movement, jumps, combat
// timers, damage. Pure Dart so game-feel is headless-testable; the Flame
// component only reads state from here and draws.

import 'dart:math' as math;

import '../input_intent.dart';
import '../level/level_data.dart' show TileKind;
import '../physics.dart';
import '../tuning.dart';

/// Movement style (player preference, Settings). Classic: hold-to-jump-
/// higher, fast fall. Forgiving: full-height taps, queued second jump,
/// gentler fall. Steady (P1-02-AK): fixed-height jumps, instant second
/// jump, slow fall, long ledge grace, short fast dash.
enum MoveStyle { classic, forgiving, steady }

enum PlayerState {
  idle,
  run,
  jump,
  fall,
  attack,
  roll,
  hurt,
  dead,
  duck, // P1-07-AK
  slide, // P1-07-AK
  climb, // P2-01-AK: on a ladder
}

enum PlayerEvent {
  jumped,
  airJumped,
  landed,
  landedHard, // fell >= kHardLandTiles - the render layer adds a thud
  attacked,
  rolled,
  airDashed,
  wallJumped, // P1-05-AK
  slid, // P1-07-AK: a ground slide started
  hurt,
  died,
  droppedThrough,
  grabbedLadder, // P2-01-AK
  sprung, // P2-02-AK: launched by a spring
}

class PlayerCore {
  final Body body;
  final TileQuery tileAt;

  // Loadout (injected from save/meta).
  final int maxHearts;
  final int weaponDamage;
  final double weaponRange;
  final int extraAirJumps; // triple-jump special = +1
  final double meleePower;
  // AKP-4b: lunge special (Skypiercer) — swings burst you forward. The
  // specialText has promised this since P-M4; before AKP-4 it was stats-only.
  final bool hasLunge;
  final MoveStyle style;

  /// True for every assisted style (anything but Classic).
  bool get forgivingJumps => style != MoveStyle.classic;
  bool get _queuesAirJump => style == MoveStyle.forgiving;
  bool get _steady => style == MoveStyle.steady;
  double get runSpeed => _steady ? kSteadyRunSpeed : kRunSpeed;
  double get coyoteTime => _steady ? kSteadyCoyoteTime : kCoyoteTime;
  double get rollSpeed => _steady ? kSteadyDashSpeed : kRollSpeed;
  double get rollDuration => _steady ? kSteadyDashDuration : kRollDuration;
  double get rollIFrames => _steady ? kSteadyDashIFrames : kRollIFrames;
  double get rollCooldownTime => _steady ? kSteadyDashCooldown : kRollCooldown;
  double get fallGravityMultiplier => switch (style) {
    MoveStyle.classic => kFallGravityMultiplier,
    MoveStyle.forgiving => kForgivingFallGravityMultiplier,
    MoveStyle.steady => kSteadyFallGravityMultiplier,
  };
  double get maxFallSpeed => switch (style) {
    MoveStyle.classic => kMaxFallSpeed,
    MoveStyle.forgiving => kForgivingMaxFallSpeed,
    MoveStyle.steady => kSteadyMaxFallSpeed,
  };

  int hearts;
  int facing = 1; // -1 left, 1 right
  PlayerState state = PlayerState.idle;

  // Timers.
  double coyote = 0;
  double jumpBuffer = 0;
  double attackBuffer = 0;
  double iFrames = 0;
  double attackTime = 0; // remaining swing time
  double comboWindow = 0;
  double hurtTime = 0;
  double rollTime = 0;
  double rollCooldown = 0;
  double wallJumpLock = 0; // P1-05-AK: steering locked after a wall kick
  /// P1-05-AK: true while pressing into a wall and sliding down it.
  bool wallSliding = false;

  /// P1-07-AK: low (body kDuckHeight tall) and not sliding: holding Down
  /// on solid ground, or kept low by a ceiling.
  bool ducking = false;
  bool _sliding = false;
  double slideTime = 0;
  bool _downWasHeld = false;

  /// P2-01-AK: true while on a ladder (gravity off, climbing or hanging).
  bool climbing = false;

  /// P2-01-AK: seconds left before a ladder can be grabbed again after
  /// letting go of one (so a drop or a jump off never re-catches at once).
  double ladderLock = 0;

  /// P2-02-AK: true from a spring launch until the rise ends: an early
  /// Jump release must not cut a spring's height.
  bool springRising = false;

  /// P2-05-AK: moving platform tops the session keeps up to date.
  List<FloorBox> floors = const [];

  /// P2-03-AK: top speed while pushing a block (the session sets it every
  /// frame; infinity when not pushing).
  double speedCap = double.infinity;

  /// P1-07-AK: true during a ground slide.
  bool get sliding => _sliding;

  /// P1-07-AK: true while the body is shrunk (ducking or sliding).
  bool get low => body.h < kPlayerHeight;
  int comboIndex = 0; // 0..kComboHits-1, index of CURRENT swing
  int airJumpsUsed = 0;

  /// Seconds since the last jump impulse, and whether an early release is
  /// waiting for [kMinJumpHold] to elapse before it cuts the rise.
  double sinceJump = 999;
  bool cutArmed = false;
  bool airDashUsed = false; // AKP-2b: one air dash per airborne period
  bool _airDashing = false; // current roll started mid-air (gravity off)
  // P1-04-AK: the current dash's velocity (8-way aim), held for its window.
  double _dashVx = 0;
  double _dashVy = 0;
  bool wasOnGround = false;

  // Heavy-landing detection: highest point since last grounded. A landing
  // after falling >= kHardLandTiles emits landedHard alongside landed.
  double _fallTopY = double.infinity;
  bool jumpWasHeld = false;
  bool _airJumpQueued = false;
  bool get airJumpQueued => _airJumpQueued;

  /// Events emitted since the last [takeEvents] call (sfx/fx hooks).
  final List<PlayerEvent> _events = [];

  PlayerCore({
    required double x,
    required double y,
    required this.tileAt,
    this.maxHearts = kBaseMaxHearts,
    this.weaponDamage = 3,
    this.weaponRange = 18,
    this.extraAirJumps = 0,
    this.meleePower = 1.0,
    this.hasLunge = false,
    bool forgivingJumps = false,
    MoveStyle? style,
  }) : style =
           style ?? (forgivingJumps ? MoveStyle.forgiving : MoveStyle.classic),
       body = Body(x: x, y: y, w: 12, h: kPlayerHeight),
       hearts = maxHearts;

  bool get isDead => state == PlayerState.dead;

  List<PlayerEvent> takeEvents() {
    if (_events.isEmpty) return const []; // called every frame: skip the copy
    final out = List<PlayerEvent>.from(_events);
    _events.clear();
    return out;
  }

  bool get attacking => attackTime > 0;

  bool get rolling => rollTime > 0;
  bool get airDashing => _airDashing && rolling;

  /// Active attack hitbox (null when not in the damage window).
  ({double x, double y, double w, double h, int damage})? get attackHitbox {
    if (!attacking) return null;
    // Damage window: middle 60% of the swing.
    final t = 1 - attackTime / kAttackDuration;
    if (t < 0.2 || t > 0.8) return null;
    final reach = weaponRange + 6;
    final x = facing > 0 ? body.right : body.left - reach;
    final isFinisher = comboIndex == kComboHits - 1;
    final dmg = ((weaponDamage * (isFinisher ? 1.5 : 1.0)) * meleePower)
        .round()
        .clamp(1, 99);
    return (x: x, y: body.top - 4, w: reach, h: body.h + 8, damage: dmg);
  }

  void update(double dt, InputIntent input) {
    if (state == PlayerState.dead) return;

    // --- timers
    coyote = (coyote - dt).clamp(0, 10);
    jumpBuffer = (jumpBuffer - dt).clamp(0, 10);
    attackBuffer = (attackBuffer - dt).clamp(0, 10);
    iFrames = (iFrames - dt).clamp(0, 10);
    comboWindow = (comboWindow - dt).clamp(0, 10);
    hurtTime = (hurtTime - dt).clamp(0, 10);
    rollTime = (rollTime - dt).clamp(0, 10);
    rollCooldown = (rollCooldown - dt).clamp(0, 10);
    wallJumpLock = (wallJumpLock - dt).clamp(0, 10);
    if (attackTime > 0) {
      attackTime = (attackTime - dt).clamp(0, 10);
      if (attackTime == 0) comboWindow = kComboWindow;
    }

    if (input.jumpPressed) jumpBuffer = kJumpBufferTime;
    if (input.attackPressed) attackBuffer = kAttackBufferTime;

    final stunned = hurtTime > 0;
    final grounded = body.onGround || groundBelow(body, tileAt, floors);
    // P1-07-AK: can a low body stand up here (no ceiling in the way)?
    var canStand = roomToStand(body, kPlayerHeight, tileAt);

    // --- ladders (P2-01-AK): grab, then climb instead of the usual
    // movement for this frame.
    ladderLock = (ladderLock - dt).clamp(0, 10);
    if (!climbing && _wantsLadder(input, grounded)) _grabLadder();
    if (climbing && _climb(dt, input, stunned)) return;

    // --- slide (P1-07-AK): a burst that bleeds off; under a ceiling it
    // keeps a floor speed so it never strands the player halfway. It ends
    // against a wall, on leaving the ground, or once its window is over
    // with room to stand.
    if (_sliding) {
      slideTime = (slideTime - dt).clamp(0, 10);
      var speed = body.vx.abs() - kSlideFriction * dt;
      if (!canStand && speed < kSlideMinSpeed) speed = kSlideMinSpeed;
      if (!grounded || stunned) {
        _endSlide();
      } else if (body.hitWall) {
        _endSlide();
        body.vx = 0;
      } else if (canStand && (slideTime <= 0 || speed <= 0)) {
        _endSlide();
        body.vx = facing * math.max(0.0, speed);
      } else {
        body.vx = facing * speed;
      }
    }

    // --- horizontal
    // A roll is a commitment: velocity is locked to facing until it ends.
    final dir = (stunned || rolling || wallJumpLock > 0 || _sliding)
        ? 0.0
        : input.dirX.clamp(-1.0, 1.0);
    if (rolling) body.vx = _dashVx;
    // P1-07-AK: a ducking player only turns round; one kept low by a
    // ceiling crawls.
    var moveDir = dir;
    if (ducking && dir != 0) {
      facing = dir > 0 ? 1 : -1;
      if (canStand) moveDir = 0;
    }
    final topSpeed = math.min(ducking ? kCrawlSpeed : runSpeed, speedCap);
    if (moveDir != 0) {
      facing = moveDir > 0 ? 1 : -1;
      var accel = body.onGround ? kGroundAccel : kAirAccel;
      // Turnaround assist: reversing direction is the most latency-sensitive
      // input on touch — boost accel while velocity opposes the stick.
      if (body.vx != 0 && body.vx.sign != moveDir.sign) {
        accel *= kTurnAccelMultiplier;
      }
      body.vx += moveDir * accel * dt;
      if (body.vx.abs() > topSpeed) body.vx = topSpeed * body.vx.sign;
    } else if (body.onGround && !rolling && !_sliding) {
      final f = kGroundFriction * dt;
      if (body.vx.abs() <= f) {
        body.vx = 0;
      } else {
        body.vx -= f * body.vx.sign;
      }
    }

    // --- jumping
    // P1-07-AK: a jump or dash press while low stands the player up first
    // (at run speed at most); with a ceiling overhead it waits.
    final lowBlocked = low && !canStand;
    if (low && canStand && (input.rollPressed || jumpBuffer > 0)) {
      _standUp();
      canStand = true;
    }
    if (grounded) {
      coyote = coyoteTime;
      airJumpsUsed = 0;
      airDashUsed = false; // AKP-2b: landing re-arms the air dash
      _airJumpQueued = false;
    }
    var dropThrough = false;
    if (jumpBuffer > 0 && !stunned && !rolling && !lowBlocked) {
      if (input.down && grounded && platformBelow(body, tileAt, floors)) {
        // Drop through one-way platform.
        dropThrough = true;
        jumpBuffer = 0;
        body.y += 2;
        _events.add(PlayerEvent.droppedThrough);
      } else if (input.down && grounded) {
        // DOWN+JUMP on solid ground = roll: quick commit-dodge with
        // i-frames. Previously this input combination ate the jump. While
        // the roll cools down the press is consumed (never an accidental
        // jump — DOWN+JUMP always means "roll" on solid ground).
        jumpBuffer = 0;
        _tryRoll();
      } else if (coyote > 0) {
        body.vy = -kJumpSpeed;
        coyote = 0;
        jumpBuffer = 0;
        sinceJump = 0;
        cutArmed = false;
        _events.add(PlayerEvent.jumped);
      } else if (airJumpsUsed < kMaxAirJumps + extraAirJumps) {
        // A queued press already owns its charge. Rapid repeated taps must
        // neither overwrite it nor spend a triple-jump charge invisibly.
        if (!_airJumpQueued) {
          airJumpsUsed++;
          if (_queuesAirJump && body.vy < -kApexHangSpeed) {
            _airJumpQueued = true;
          } else {
            _fireAirJump();
          }
        }
        jumpBuffer = 0;
      } else if (wallSliding) {
        // P1-05-AK: with the double jump spent, a jump while sliding down a
        // wall is a wall jump. The double jump always comes first, so every
        // jump that worked before works exactly the same; the wall jump
        // only fills the moment a press used to do nothing. Kick after kick
        // climbs a single wall.
        _wallJump(facing);
      }
    }
    if (_airJumpQueued &&
        !stunned &&
        !rolling &&
        body.vy >= kQueuedAirJumpSpeed) {
      _fireAirJump();
    }
    // AKP-2a: dedicated dash/roll button — same commit-dodge as the
    // DOWN+JUMP chord. On the ground it is the classic roll; in the air
    // (AKP-2b, owner-confirmed 2026-07-25) it is AK's air dash: a flat
    // horizontal burst with gravity suspended, once per airborne period.
    // Rejected presses are simply dropped: a dash button must never buffer
    // into a surprise roll half a second later.
    // P1-04-AK (owner decision 3): the dash goes 8 ways. dirX gives the
    // horizontal part and aimY the vertical part. Any dash aimed up, or
    // aimed down while airborne, is the air dash (one per airborne
    // period, even when it starts on the ground). Aimed down on the ground
    // it stays the classic ground roll.
    if (input.rollPressed && !stunned && !rolling && !lowBlocked) {
      final aimY = input.aimY.sign;
      final aimX = input.dirX.sign;
      if (aimY < 0 || (aimY > 0 && !grounded)) {
        if (kAirDashEnabled && !airDashUsed) {
          _tryRoll(air: true, aimX: aimX, aimY: aimY);
        }
      } else if (grounded) {
        _tryRoll();
      } else if (kAirDashEnabled && !airDashUsed) {
        _tryRoll(air: true);
      }
    }

    // --- posture (P1-07-AK): slide, duck or stand.
    // Down pressed while running on solid ground slides; Down held there
    // ducks. A one-way platform keeps its Down = drop through. A Down +
    // jump chord has already become a roll above, which wins.
    final downEdge = input.down && !_downWasHeld;
    _downWasHeld = input.down;
    final onSolid = grounded && !platformBelow(body, tileAt, floors);
    if (rolling || stunned || !grounded) {
      if (_sliding) _endSlide();
      if (low && roomToStand(body, kPlayerHeight, tileAt)) _standUp();
      ducking = low;
    } else if (_sliding) {
      // carried on by the slide block above
    } else if (downEdge &&
        onSolid &&
        !attacking &&
        !low &&
        body.vx.abs() >= kSlideEntrySpeed) {
      _sliding = true;
      ducking = false;
      slideTime = kSlideDuration;
      facing = body.vx > 0 ? 1 : -1;
      body.vx = facing * kSlideSpeed;
      _goLow();
      _events.add(PlayerEvent.slid);
    } else if (input.down && onSolid) {
      _goLow();
      ducking = true;
    } else if (low) {
      if (roomToStand(body, kPlayerHeight, tileAt)) {
        _standUp();
        ducking = false;
      } else {
        ducking = true; // kept low by a ceiling
      }
    } else {
      ducking = false;
    }

    // Variable height: releasing jump early cuts upward velocity — but never
    // below kMinJumpSpeed. Without the floor, a quick tap on a touch button
    // (one or two frames of hold) left ~7px of rise: not enough to clear a
    // single 16px block, so tap-jumps read as "the jump button didn't work".
    // The floor guarantees every registered jump clears one tile; holding
    // still buys the full 2+ tiles.
    sinceJump += dt;
    if (springRising && body.vy >= 0) springRising = false;
    if (style == MoveStyle.classic &&
        !springRising &&
        jumpWasHeld &&
        !input.jumpHeld &&
        body.vy < 0) {
      cutArmed = true;
    }
    if (cutArmed && body.vy < 0 && sinceJump >= kMinJumpHold) {
      body.vy *= kJumpCutMultiplier;
      cutArmed = false;
    }
    if (body.vy >= 0) cutArmed = false;
    jumpWasHeld = input.jumpHeld;

    // --- attack
    if (attackBuffer > 0 && !attacking && !stunned && !rolling && !_sliding) {
      attackBuffer = 0;
      comboIndex = comboWindow > 0 ? (comboIndex + 1) % kComboHits : 0;
      comboWindow = 0;
      attackTime = kAttackDuration;
      // AKP-4b: lunge special — a forward burst at swing start, ground or
      // air. Friction/walls handle the rest; jump height is untouched.
      if (hasLunge) body.vx = facing * kLungeSpeed;
      _events.add(PlayerEvent.attacked);
    }

    // --- gravity + integrate
    // Asymmetric gravity: apex hang while jump is held (extra beat of air
    // control at the top of the arc), heavier gravity on the way down (snappy
    // landings). Rise gravity is untouched, so jump HEIGHT never changes —
    // the clearance tests pin that.
    var g = kGravity;
    if (!body.onGround &&
        (input.jumpHeld || forgivingJumps) &&
        body.vy.abs() < kApexHangSpeed) {
      g = kGravity * kApexGravityMultiplier;
    } else if (body.vy > 0) {
      g = kGravity * fallGravityMultiplier;
    }
    // AKP-2b: an air dash holds its height — gravity fully suspended and
    // vertical velocity zeroed for the whole dash window.
    // P1-04-AK: an aimed dash flies its own vertical speed instead; when
    // its window ends no upward speed is carried out of it, so an up-dash
    // rises exactly its dash reach.
    if (_airDashing) {
      if (rolling) {
        g = 0;
        body.vy = _dashVy;
      } else {
        _airDashing = false;
        if (body.vy < 0) body.vy = 0;
      }
    }
    body.vy += g * dt;
    final maxFall = maxFallSpeed;
    if (body.vy > maxFall) body.vy = maxFall;
    // P1-05-AK: wall slide — falling while pressing into a wall caps the
    // fall. Rises are never slowed; a dash or a hit cancels the slide.
    final pressSide = input.dirX > 0 ? 1 : (input.dirX < 0 ? -1 : 0);
    wallSliding = !body.onGround &&
        !grounded &&
        !stunned &&
        !rolling &&
        body.vy > 0 &&
        pressSide != 0 &&
        wallSide(body, tileAt, reach: kWallProbe) == pressSide;
    if (wallSliding) {
      if (body.vy > kWallSlideSpeed) body.vy = kWallSlideSpeed;
      facing = pressSide;
    }
    integrate(
      body,
      dt,
      tileAt,
      dropThrough: dropThrough || input.down,
      ceilingNudge: kCeilingCornerNudge,
      ledgeNudge: kLedgeLandNudge,
      floors: floors,
    );
    // P1-04-AK: a vertical dash ends where it meets the floor or a ceiling
    // (no grinding along it for the rest of the window).
    if (_airDashing && rolling) {
      if ((_dashVy > 0 && body.onGround) || (_dashVy < 0 && body.hitCeiling)) {
        rollTime = 0;
        _airDashing = false;
        body.vy = 0;
      }
    }
    if (body.onGround && !wasOnGround) {
      _events.add(PlayerEvent.landed);
      if (body.y - _fallTopY >= kHardLandTiles * kTileSize) {
        _events.add(PlayerEvent.landedHard);
      }
    }
    if (body.onGround) {
      _airJumpQueued = false;
      _fallTopY = body.y;
    } else {
      _fallTopY = math.min(_fallTopY, body.y);
    }
    wasOnGround = body.onGround;

    // --- hazards
    if (iFrames <= 0 && touchesHazard(body, tileAt)) {
      damage(1, from: body.centerX, hazardEject: true);
    }

    // --- state
    if (state != PlayerState.dead) {
      if (hurtTime > 0) {
        state = PlayerState.hurt;
      } else if (rolling) {
        state = PlayerState.roll;
      } else if (attacking) {
        state = PlayerState.attack;
      } else if (!body.onGround) {
        state = body.vy < 0 ? PlayerState.jump : PlayerState.fall;
      } else if (_sliding) {
        state = PlayerState.slide;
      } else if (ducking) {
        state = PlayerState.duck;
      } else {
        state = body.vx.abs() > 5 ? PlayerState.run : PlayerState.idle;
      }
    }
  }

  /// P2-01-AK: grab rule, the same for every control scheme. Nothing grabs
  /// while left or right is held, so running or jumping past a ladder never
  /// catches on it. Jump held over a ladder climbs it (the touch arrows have
  /// no Up; on the keyboard Up and W are jump keys). Down climbs onto it
  /// from its top, or catches it in the air.
  bool _wantsLadder(InputIntent input, bool grounded) {
    if (ladderLock > 0 || input.dirX != 0 || rolling || hurtTime > 0) {
      return false;
    }
    if (low && !roomToStand(body, kPlayerHeight, tileAt)) return false;
    final over = ladderColumn(body, tileAt) != null;
    if (input.jumpHeld && !input.down && over) return true;
    if (input.down && !input.jumpHeld) {
      if (grounded && ladderBelowFeet(body, tileAt)) return true;
      if (!grounded && (over || ladderBelowFeet(body, tileAt))) return true;
    }
    return false;
  }

  void _grabLadder() {
    if (low) _standUp();
    final tx = (body.centerX / kTileSize).floor();
    climbing = true;
    body.x = tx * kTileSize + kTileSize / 2 - body.w / 2;
    // From a ladder top, step one pixel down onto the rungs.
    if (ladderColumn(body, tileAt) == null) body.y += 1;
    body.vx = 0;
    body.vy = 0;
    jumpBuffer = 0;
    coyote = 0;
    airJumpsUsed = 0;
    airDashUsed = false; // a ladder re-arms the air moves, like the ground
    _airJumpQueued = false;
    wallSliding = false;
    cutArmed = false;
    _events.add(PlayerEvent.grabbedLadder);
  }

  void _letGoOfLadder() {
    climbing = false;
    ladderLock = kLadderRegrabLock;
  }

  /// One frame on a ladder. Returns false when the player left the ladder
  /// and the normal movement code should run this frame.
  bool _climb(double dt, InputIntent input, bool stunned) {
    if (stunned || input.rollPressed) {
      _letGoOfLadder();
      return false; // a dash fires from the normal code below
    }
    if (jumpBuffer > 0 && input.down) {
      // Down + Jump: drop.
      jumpBuffer = 0;
      _letGoOfLadder();
      _events.add(PlayerEvent.droppedThrough);
      return false;
    }
    if (input.dirX != 0) {
      _letGoOfLadder();
      if (jumpBuffer > 0) {
        // Jump off: a full ground jump, steered by the held direction.
        body.vy = -kJumpSpeed;
        body.vx = input.dirX.sign * runSpeed * 0.5;
        facing = input.dirX > 0 ? 1 : -1;
        jumpBuffer = 0;
        coyote = 0;
        sinceJump = 0;
        cutArmed = false;
        jumpWasHeld = input.jumpHeld;
        _events.add(PlayerEvent.jumped);
      }
      return false; // let go: fall, steering normally
    }
    final up = input.jumpHeld && !input.down;
    final down = input.down && !input.jumpHeld;
    body.vx = 0;
    body.vy = up ? -kLadderClimbSpeed : (down ? kLadderClimbSpeed : 0);
    final tx = (body.centerX / kTileSize).floor();
    integrate(body, dt, tileAt, dropThrough: true);
    jumpWasHeld = input.jumpHeld;
    sinceJump += dt;
    if (up && tileAt(tx, footRow(body)) != TileKind.ladder) {
      // Climbed past the top: stand on the ladder top.
      body.y = (footRow(body) + 1) * kTileSize - body.h;
      body.vy = 0;
      body.onGround = true;
      climbing = false;
      jumpBuffer = 0;
      coyote = coyoteTime;
    } else if (body.onGround) {
      climbing = false; // climbed down onto the floor
    } else if (ladderColumn(body, tileAt) == null) {
      climbing = false; // climbed off the bottom into the air: fall
    }
    if (body.onGround && !wasOnGround) _events.add(PlayerEvent.landed);
    wasOnGround = body.onGround;
    _fallTopY = body.y;
    if (iFrames <= 0 && touchesHazard(body, tileAt)) {
      climbing = false;
      damage(1, from: body.centerX, hazardEject: true);
    }
    if (state != PlayerState.dead && hurtTime <= 0) {
      state = climbing
          ? PlayerState.climb
          : (body.vx.abs() > 5 ? PlayerState.run : PlayerState.idle);
    }
    return true;
  }

  /// P2-02-AK: a spring launches the player straight up at [speed] px/s.
  /// Any dash, slide or climb ends; the double jump and the air dash come
  /// back, as after a landing.
  void springLaunch(double speed) {
    if (state == PlayerState.dead) return;
    climbing = false;
    if (_sliding) _endSlide();
    if (low && roomToStand(body, kPlayerHeight, tileAt)) _standUp();
    rollTime = 0;
    _airDashing = false;
    body.vy = -speed;
    body.onGround = false;
    wasOnGround = false;
    coyote = 0;
    jumpBuffer = 0;
    airJumpsUsed = 0;
    airDashUsed = false;
    _airJumpQueued = false;
    cutArmed = false;
    sinceJump = 999;
    springRising = true;
    _fallTopY = body.y;
    state = PlayerState.jump;
    _events.add(PlayerEvent.sprung);
  }

  /// P1-07-AK: shrink to the duck height, feet planted.
  void _goLow() {
    if (body.h == kDuckHeight) return;
    body.y += body.h - kDuckHeight;
    body.h = kDuckHeight;
  }

  /// P1-07-AK: grow back to standing height, feet planted. Callers check
  /// [roomToStand] first. Ends a slide at no more than run speed.
  void _standUp() {
    if (_sliding) _endSlide();
    ducking = false;
    if (body.h == kPlayerHeight) return;
    body.y -= kPlayerHeight - body.h;
    body.h = kPlayerHeight;
  }

  /// P1-07-AK: the slide is over; never carry more than run speed out of
  /// it, so jumps and falls reach exactly as far as before.
  void _endSlide() {
    _sliding = false;
    slideTime = 0;
    if (body.vx.abs() > runSpeed) body.vx = runSpeed * body.vx.sign;
  }

  void _wallJump(int side) {
    _airJumpQueued = false;
    body.vy = -kWallJumpSpeed;
    body.vx = -side * kWallKickSpeed;
    facing = -side;
    wallJumpLock = kWallJumpLock;
    wallSliding = false;
    jumpBuffer = 0;
    sinceJump = 0;
    cutArmed = false;
    _events.add(PlayerEvent.wallJumped);
  }

  void _fireAirJump() {
    _airJumpQueued = false;
    body.vy = -kAirJumpSpeed;
    sinceJump = 0;
    cutArmed = false;
    _events.add(PlayerEvent.airJumped);
  }

  /// Start a roll if allowed (not mid-attack, cooldown elapsed). Shared by
  /// the DOWN+JUMP chord and the dedicated dash/roll button (AKP-2a).
  /// With [air] (AKP-2b) it becomes the air dash: same speed/i-frames but
  /// height is held for the duration and the charge arms only on landing.
  ///
  /// P1-04-AK: [aimY] (-1 up, 1 down) with [aimX] aims an air dash in one of
  /// 8 directions. The speed is the style's dash speed along the aim, so a
  /// diagonal covers the same distance as a straight dash. With no vertical
  /// aim the dash follows [facing], exactly as before.
  void _tryRoll({bool air = false, double aimX = 0, double aimY = 0}) {
    if (attacking || rollCooldown > 0) return;
    rollTime = rollDuration;
    rollCooldown = rollDuration + rollCooldownTime;
    if (iFrames < rollIFrames) iFrames = rollIFrames;
    if (aimY != 0) {
      final scale = aimX != 0 ? math.sqrt1_2 : 1.0;
      _dashVx = aimX * rollSpeed * scale;
      _dashVy = aimY * rollSpeed * scale;
      if (aimX != 0) facing = aimX > 0 ? 1 : -1;
    } else {
      _dashVx = facing * rollSpeed;
      _dashVy = 0;
    }
    body.vx = _dashVx;
    if (air) {
      _airJumpQueued = false; // never surprise-launch after a dash
      airDashUsed = true;
      _airDashing = true;
      body.vy = _dashVy;
    }
    _events.add(air ? PlayerEvent.airDashed : PlayerEvent.rolled);
  }

  /// Apply [amount] hearts of damage from a source at x=[from].
  /// Returns true if damage landed (not invulnerable).
  ///
  /// [hazardEject] (AKP-6b): hazard-tile damage launches the player up and
  /// along the direction of travel so a pit throws you back OUT — the
  /// normal knockback left you at the pit bottom, chain-dying every time
  /// the i-frames lapsed.
  bool damage(int amount, {required double from, bool hazardEject = false}) {
    if (iFrames > 0 || state == PlayerState.dead) return false;
    _airJumpQueued = false;
    hearts -= amount;
    iFrames = kHurtIFrames;
    hurtTime = 0.25;
    attackTime = 0;
    rollTime = 0;
    _sliding = false; // P1-07-AK: the posture step stands the player up
    slideTime = 0;
    _airDashing = false; // knockback owns the velocity now
    climbing = false; // P2-01-AK
    if (hazardEject) {
      final travel = body.vx.abs() > 5 ? body.vx.sign : -facing.toDouble();
      body.vx = travel * kHazardEjectSpeedX;
      body.vy = -kHazardEjectSpeedY;
    } else {
      final dir = body.centerX >= from ? 1 : -1;
      body.vx = dir * kKnockbackSpeed;
      body.vy = -kKnockbackSpeed * 0.6;
    }
    body.onGround = false;
    if (hearts <= 0) {
      hearts = 0;
      state = PlayerState.dead;
      _events.add(PlayerEvent.died);
    } else {
      _events.add(PlayerEvent.hurt);
    }
    return true;
  }

  /// Put the player back at [x],[y] after a checkpoint death: full hearts,
  /// every timer cleared, a grace window so the respawn can't chain into the
  /// same threat that just killed them.
  void reviveAt(double x, double y, {double iFrames = 1.5}) {
    body.h = kPlayerHeight; // P1-07-AK: respawn standing
    ducking = false;
    _sliding = false;
    slideTime = 0;
    _downWasHeld = false;
    body
      ..x = x
      ..y = y
      ..vx = 0
      ..vy = 0
      ..onGround = false;
    hearts = maxHearts;
    state = PlayerState.idle;
    this.iFrames = iFrames;
    hurtTime = 0;
    attackTime = 0;
    attackBuffer = 0;
    rollTime = 0;
    _airDashing = false;
    climbing = false; // P2-01-AK
    ladderLock = 0;
    springRising = false; // P2-02-AK
    wallJumpLock = 0;
    wallSliding = false;
    rollCooldown = 0;
    jumpBuffer = 0;
    _airJumpQueued = false;
    coyote = 0;
    airJumpsUsed = 0;
    airDashUsed = false;
    sinceJump = 999;
    cutArmed = false;
    comboIndex = 0;
    comboWindow = 0;
    _events.clear();
  }

  void kill() {
    if (state == PlayerState.dead) return;
    _airJumpQueued = false;
    hearts = 0;
    state = PlayerState.dead;
    _events.add(PlayerEvent.died);
  }
}
