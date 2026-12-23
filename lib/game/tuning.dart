// game/tuning.dart — ALL game-feel constants live here (spec §3).
// Tests assert the invariants at the bottom; tune freely, keep tests green.

// World scale.
const double kTileSize = 16.0; // logical px per tile
const double kGravity = 1150.0; // px/s^2
const double kMaxFallSpeed = 420.0; // terminal velocity px/s

// Horizontal movement.
const double kRunSpeed = 118.0; // px/s
const double kGroundAccel = 1400.0;
const double kAirAccel = 900.0;
const double kGroundFriction = 1600.0;
// Turnaround assist: extra accel while input opposes current velocity —
// reversing at full run speed snaps in ~0.05s instead of ~0.17s. Touch-first
// games live and die on this (direction changes are the most common input).
const double kTurnAccelMultiplier = 2.0;

// Jumping (feel spec: coyote 0.10s, buffer 0.12s, variable height).
const double kJumpSpeed = 292.0; // initial jump velocity px/s (clears 2 tiles+)
// Jump-cut: vy *= this when jump released early. 0.45 -> 0.55 (2026-09-01,
// owner directive "easier and balanced"): Apple Knight's tap jump reads as a
// near-full jump (frame-measured in docs/reference/apple-knight/feel-notes.md
// section 1, recommended there since 2026-07); a softer cut lifts the tap arc
// ~1.5 -> ~1.8 tiles so taps on glass stop reading as dropped inputs, while
// full-hold height is untouched. Our own choice within AK's direction.
const double kJumpCutMultiplier = 0.55;
// Minimum jump hold: the cut cannot land until the jump has been rising for
// this long. A one-frame tap on a touch button used to leave ~7px of rise —
// less than one 16px tile — so tap-jumps read as dropped inputs. With the
// window a tap clears ~1.5 tiles and a full hold still buys the whole
// 2.3-tile arc, so variable height survives.
const double kMinJumpHold = 0.09;
// Asymmetric gravity (feel research: falls should read snappier than rises —
// 1.5-2.0x is the platformer convention; Celeste additionally halves gravity
// around the apex while jump is held, buying air control without floatiness).
const double kFallGravityMultiplier = 1.6; // gravity scale while vy > 0
const double kApexGravityMultiplier = 0.55; // gravity scale in the apex window
// Apex window half-width. 40 -> 64 px/s (2026-09-01): at 40 the reduced-
// gravity window lasted only ~45 ms of a 517 ms flight — Apple Knight hangs
// ~200 ms near apex (feel-notes.md section 1). 64 px/s (4 tiles/s) roughly
// doubles the hang without touching jump height, making it easier to land ON
// platforms rather than easier to skip past them. Our own choice; direction
// from AK measurement + GDC "Building a Better Jump" non-parabolic arcs.
const double kApexHangSpeed = 64.0; // |vy| px/s that counts as "at the apex"
// Falls of this many tiles or more land with a thud (landedHard event:
// small camera bump + haptic). Tall enough that normal play never triggers
// it - only deliberate drops read as heavy.
const double kHardLandTiles = 4;

// Coyote 0.10 -> 0.12 s, buffer 0.12 -> 0.16 s (2026-09-01): touch screens
// add ~50-100 ms of input latency over keyboards, and mobile guidance is
// 0.20-0.25 s buffers vs 0.12-0.15 s on PC (solana.garden input guide 2026;
// github raduacg/game-mechanics-optimizations). Celeste ships 5-frame (~83 ms)
// coyote + ~0.15 s buffer ON PC with a keyboard (celeste.ink/wiki/Tech;
// maddymakesgames.com "Celeste & Forgiveness") — we sit deliberately between
// Celeste-PC and the mobile ceiling: generous on glass, not slack on desktop.
const double kCoyoteTime = 0.12; // s of grace after walking off a ledge
const double kJumpBufferTime = 0.16; // s a jump press is remembered
const int kMaxAirJumps = 1; // double jump (2 with triple-jump special)
const double kAirJumpSpeed = 265.0;
// Forgiving traversal is a separate, visible player preference. Classic
// constants above stay unchanged, including the deterministic arc contract.
// Same rise/height, softer descent: 28% less downward acceleration and a
// 24% lower terminal speed. An early second press is spent now, then fired
// near the apex so a normal double tap does not throw away the first jump.
const double kForgivingFallGravityMultiplier = 1.15;
const double kForgivingMaxFallSpeed = 320.0;
const double kQueuedAirJumpSpeed = -20.0;
// P1-02-AK Steady: the third movement style, modelled on the reference
// game's feel (docs/ak-upgrade/reference.md): every jump goes to the same
// height (releasing never cuts it), the second jump fires at once and adds
// height, the fall is slower, ledge grace is about 0.2 s and the dash is a
// short, fast burst (~300 px/s x 0.22 s there; same here, the ground roll
// and the air dash both use it). Run is a touch slower than Classic so the
// slower fall does not stretch horizontal reach past the level invariants
// in test/jump_arc_test.dart (single < 2.9 tiles, double < 4.9, range < 4.5).
// Jump and air-jump speeds are shared with Classic, so heights match.
const double kSteadyRunSpeed = 112.0;
const double kSteadyFallGravityMultiplier = 1.1;
const double kSteadyMaxFallSpeed = 300.0;
const double kSteadyCoyoteTime = 0.20;
const double kSteadyDashSpeed = 300.0;
const double kSteadyDashDuration = 0.22;
const double kSteadyDashIFrames = 0.18; // >= 70 % of the dash window
const double kSteadyDashCooldown = 0.30;
// P1-05-AK wall moves (owner decision 4: on every wall, always on, in
// every style). Pressing into a wall while falling caps the fall at the
// slide speed. Jumping off a wall kicks up at kWallJumpSpeed and out at
// kWallKickSpeed, with steering locked for kWallJumpLock so the kick reads;
// steering back in and jumping again climbs a single wall (~1.7 tiles per
// kick), as in the reference game. A wall jump never spends the double
// jump or the air dash, and touching a wall restores neither.
const double kWallSlideSpeed = 60.0; // px/s fall cap while sliding
const double kWallJumpSpeed = 265.0; // px/s up (same as the air jump)
const double kWallKickSpeed = 110.0; // px/s away from the wall
const double kWallJumpLock = 0.10; // s of locked steering after a kick
const double kWallProbe = 2.0; // px: how close counts as touching

// --- P2-01-AK: ladders. One scheme for every control scheme: Jump held
// (with no left/right) climbs up, Down climbs down, nothing hangs still,
// left/right + Jump jumps off, Down + Jump drops, left/right alone lets go.
// The touch arrows have no Up and the joystick's Up never jumps, so Jump is
// the climb button everywhere; on the keyboard Up and W are jump keys, so
// they climb too.
const double kLadderClimbSpeed = 72.0; // px/s up or down (4.5 tiles/s)
const double kLadderRegrabLock = 0.25; // s after letting go before a regrab

// --- P2-02-AK: springs. Walking or falling onto a spring launches the
// player straight up; the double jump and the air dash come back, and an
// early Jump release never cuts the launch. The launch speed is set from
// the target rise: v = sqrt(2 g h). The normal rise stays inside the
// double-jump invariant (jump_arc_test: < 4.9 tiles); the tall rise is for
// levels that opt in ("meta: springs=tall") and are validated for it.
const double kSpringRiseTiles = 4.4;
const double kSpringTallRiseTiles = 7.5;
const double kSpringSquashTime = 0.28; // s of the coil animation

// --- P2-03-AK: push blocks. Walk into a block on the ground for
// kPushDelay and it slides one tile at kPushSpeed; keep pushing and it
// keeps going, the player slowed to the same speed. A block with a block on
// top is too heavy to push. An unsupported block drops at kPushFallSpeed and
// stacks on whatever it lands on. A death puts every block back home.
const double kPushSpeed = 48.0; // px/s (3 tiles/s)
const double kPushDelay = 0.12; // s of leaning in before the first slide
const double kPushFallSpeed = 240.0; // px/s

// --- P2-04-AK: portals. A doorway two tiles tall; the body's centre
// entering it warps the player to the partner doorway, centred in it at the
// same height within the door, keeping velocity and facing. The partner
// stays closed until the player's centre has left it, so a warp can never
// bounce straight back.
const double kPortalFlashTime = 0.3; // s of the warp flash (render only)

// --- P2-06-AK: crumbling platforms. A one-way floor tile. Standing on it
// starts a shake that cannot be stopped; kCrumbleDelay later it falls (the
// cell holds nothing) and kCrumbleRespawn after that it comes back whole,
// waiting while a body is in its cell. A death restores them all.
const double kCrumbleDelay = 0.5; // s of shaking before it falls
const double kCrumbleRespawn = 3.0; // s gone before it comes back
// P1-07-AK ground slide and duck (owner decision 5). Same numbers in
// every style. The standing body is kPlayerHeight px tall; ducking or
// sliding shrinks it to kDuckHeight with the feet planted (the hurtbox is
// the body, so it shrinks too) and fits under a one-tile gap with 4 px to
// spare. A slide starts at kSlideSpeed and bleeds kSlideFriction px/s^2
// for at most kSlideDuration (~2.8 tiles in the open); under a ceiling it
// keeps at least kSlideMinSpeed so it carries the player through. A
// player kept low by a ceiling crawls at kCrawlSpeed. Leaving the ground
// or jumping out of a slide clamps the speed to the run speed, so no jump
// reaches farther than before (test/jump_arc_test.dart invariants).
const double kPlayerHeight = 20.0;
const double kDuckHeight = 12.0;
const double kSlideSpeed = 210.0; // px/s at slide start
const double kSlideFriction = 380.0; // px/s^2 bled off during the slide
const double kSlideDuration = 0.40; // s, longest slide in the open
const double kSlideMinSpeed = 70.0; // px/s floor while under a ceiling
const double kSlideEntrySpeed = 60.0; // px/s of run needed to slide
const double kCrawlSpeed = 40.0; // px/s while kept low by a ceiling
// Ceiling corner correction (Celeste-style forgiveness): a rising jump that
// clips a ceiling lip by up to this many px slides around it instead of
// bonking. Player-only; enemies keep exact collision.
const double kCeilingCornerNudge = 4.0;
// Landing ledge forgiveness (2026-09-01): the falling mirror of the ceiling
// nudge. A falling player whose foot overlaps a ledge lip by >= (tile - this)
// px — i.e. misses the ledge by <= this many px — is slid onto it instead of
// scraping past. Fixes the asymmetry where rising jumps got corner help but
// landings a pixel short got nothing. Player-only; enemies keep exact
// collision. Same 4 px budget as the ceiling nudge.
const double kLedgeLandNudge = 4.0;

// Footsteps: cadence while running on ground. Deliberately quiet +
// alternating samples so it never grates on phone speakers.
const double kFootstepInterval = 0.26; // s between steps at full run

// Roll (DOWN+JUMP on solid ground): a quick commit-dodge. 11-frame sheet.
const double kRollDuration = 0.38; // s locked in the roll
const double kRollSpeed = 190.0; // px/s in facing direction
const double kRollIFrames = 0.28; // s of invulnerability from roll start
const double kRollCooldown = 0.35; // s after the roll ends before the next
// AKP-2b (owner-confirmed 2026-07-25): AK-style air dash — the dash button
// also fires mid-air: horizontal kRollSpeed burst, gravity suspended for
// the duration, ONE air dash per airborne period (resets on landing).
// Tuning flag kept so it can be A/B'd on-device before the beta.
const bool kAirDashEnabled = true;

// Spells (AKP-4d, owner-confirmed 2026-07-25). One cast per level run.
const double kSpellBurstRadius = 56.0; // px around the player centre
const int kSpellBurstDamage = 4; // + 3s ignite on survivors
const double kSpellVeilSeconds = 3.0; // stone veil immunity window
const int kSpellHealHearts = 2; // hearth light restore (clamped to max)

// Combat.
const double kAttackBufferTime = 0.15; // s an attack press is remembered
const double kComboWindow = 0.38; // s after a swing in which next chains
const int kComboHits = 3; // 3-hit chain; 3rd hit +50% damage
const double kAttackDuration = 0.22; // s per swing
// B1 tiered hitstop (FEEL-POLISH): freeze scales with impact meaning —
// plain connect < killing blow < boss phase < boss kill. Anything past
// ~0.12s on ordinary hits reads as lag, not weight (kept well under).
const double kHitPause = 0.035; // s freeze on a plain melee connect
const double kKillPause = 0.070; // s freeze when the blow kills
const double kBossPhasePause = 0.100; // s freeze when a boss changes phase
const double kBossKillPause = 0.22; // s freeze on a boss's killing blow
// P1-13-AK: taking a hit freezes the sim briefly too, so the hit reads
// (the reference game stops for a beat on every hurt). Ordinary tier.
const double kHurtPause = 0.06; // s freeze when the player is hurt
/// P1-13-AK: the ceiling every ordinary (non-boss) freeze stays under.
const double kOrdinaryPauseCeiling = 0.12;
// P1-13-AK movement juice: landing dust (two puffs spreading from the
// feet, bigger on a hard landing) and wall dust (a small puff at the wall
// every kWallDustInterval while sliding). Both budgeted (FxBudget).
const double kWallDustInterval = 0.09; // s between wall-slide puffs
const double kHurtIFrames = 1.0; // s invulnerability after taking a hit
const double kKnockbackSpeed = 150.0; // px/s away from damage source
// AKP-6b: hazard tiles (spike/fire pits) eject the player up and along the
// direction of travel instead of the normal shallow knockback, which left
// you inside the pit chain-taking hits. 340 px/s rises ~50px (3 tiles);
// 170 px/s across ~0.6s of airtime clears a 4-tile pit from its lip.
const double kHazardEjectSpeedY = 340.0;
const double kHazardEjectSpeedX = 170.0;
// AKP-4c: apple lob flattened 40° -> 22.5° (feel-notes vs the AK reference:
// AK's lob is flat and readable; the 40° arc overshot close targets and the
// apex hid behind the HUD). Speed stays 220 px/s — flight time drops and
// flat-ground range is nearly unchanged (~56px), so level balance holds.
const double kAppleThrowSpeed = 220.0; // px/s
const double kAppleThrowCos = 0.924; // cos 22.5°
const double kAppleThrowSin = 0.383; // sin 22.5°
const int kAppleDamage = 2;
// AKP-4c: honest arc preview while the throw button is held — dots sampled
// from the SAME launch params + gravity the projectile integrates with.
const double kApplePreviewStep = 0.05; // s between preview dots
const int kApplePreviewDots = 10;
// AKP-4b: Skypiercer's lunge special — a forward velocity burst at swing
// start. Ground friction (1600) bleeds 150 px/s in ~0.09s ≈ a 7px step
// forward per swing: reads as AK's aggressive lunge without breaking any
// reachability contract (it is horizontal-only and wall-clipped by the
// normal integrator).
const double kLungeSpeed = 150.0; // px/s at swing start
const double kEmberShotSpeed = 120.0; // px/s, Ember Totem spit (dodgeable)

// Camera.
// AKP-1c: 24 -> 32 for the 384x216 zoom, 32 -> 40 for the owner-confirmed
// 352x198 AK-exact zoom (half-width shrank 192 -> 176; +8 look-ahead keeps
// forward sight at 216px ≈ 1.8s of run travel at kRunSpeed 118 — hazards
// must never appear later than ~1s before they need a reaction).
const double kCameraLookAhead = 40.0; // px in facing direction
const double kCameraSmooth = 8.0; // exp smoothing factor
// P1-13-AK camera lead toward motion: the look-ahead follows the player's
// horizontal speed (full kCameraLookAhead at run speed and above, as before)
// and settles to a small lead in the facing direction when standing, so
// the camera points where the player is going rather than snapping a
// fixed 40 px on every turn. A fast fall leads the camera down (up to
// kCameraFallLead) so the landing is in view, which matters more with
// Steady's slower, longer falls.
const double kCameraIdleLead = 16.0; // px in facing direction at rest
const double kCameraFallLead = 36.0; // px down at terminal fall speed
const double kCameraFallLeadStart = 160.0; // px/s of fall before it leads
const double kCameraPeekDown = 56.0; // px when holding down

// Player.
const int kBaseMaxHearts = 3;
const int kHeartsHardCap = 5;

// Lives & checkpoints (Apple-Knight parity, 2026-07-25 alpha pass).
// Measured problem: a bot playing every shipped level lost all three hearts
// in 4-16s and was thrown back to the level select — the whole run gone.
// AK answers this with lit-campfire checkpoints plus a small pool of lives,
// so a mistake costs a section, never the level. Same model here.
const int kStartingLives = 3; // extra attempts per level run
const double kRespawnIFrames = 2.0; // grace after a checkpoint respawn
/// Death beat (alpha.23): the sim holds this long at the death spot before
/// the checkpoint respawn, so the player sees WHAT killed them and the 0.3 s
/// death animation actually plays (it never did — revive was instant).
/// Comparables hold ~0.5–0.8 s (Celeste's burst, Apple Knight's fall).
const double kDeathHold = 0.55;

/// Enemies this close to a respawn are sent back to their patrol start, so a
/// campfire can never become a meat grinder.
const double kRespawnClearRadius = 96.0;
const double kCheckpointRadius = 14.0; // px from campfire centre to light it

// Economy pacing.
const int kCoinValue = 1;
const int kChestCoinsMin = 12;
const int kChestCoinsMax = 30;

/// Perfect-clear bonus: earning all three medals in a single run
/// (finished + all chests + low damage) pays this many extra coins.
/// Paid on every perfect run, not just the first — it rewards mastery,
/// so replaying for a clean run always feels worth it.
const int kPerfectClearBonus = 25;

// Performance budgets (enforced by review, referenced in tests).
const int kMaxLiveParticles = 120;
const int kMaxPooledProjectiles = 16;

// Boss intro readability: bosses spawn DORMANT (a mossy statue) and only wake
// when the player closes to this distance (px) or lands a hit. The statue
// becomes visible at ~198px gap (camera half-view 176 + half boss body); at
// 120 the player sees the sleeping statue clearly on screen for a real beat
// (~78px ≈ 0.7s of approach, past the touch-HUD buttons at the screen edge)
// and can choose the ranged apple opener before it stirs — the old behavior
// started the attack cycle at spawn, and in w1_boss the first shockwave
// arrived from off-camera, unseen. Verified visually 2026-08-31 (160 woke
// the boss the moment its edge entered the screen; the beat never read).
const double kBossWakeDistance = 120;

/// Enemies further than this from the camera centre skip their update
/// (1.5 screens at the 480 px design width).
const double kEnemySleepDistance = 720;

/// Soot Creepers wake late — as they enter the view (half-width 176 px)
/// — so the player *sees* them start to crawl and, since they never stop
/// at ledges, sees where that crawl ends. Scaled by DifficultyMods.aggro.
const double kCreeperWakeDistance = 24 * kTileSize;

/// Grace between the wake roar and the first telegraph — long enough to read
/// the roar and square up, short enough not to feel scripted.
const double kBossWakeGrace = 1.5;

// Wake presentation only (no gameplay effect): for this long after the roar
// the statue tint crossfades back to flesh while the body trembles, shedding
// its stone shell (RubbleFx burst fires once at the wake event).
// B4 kill permanence: ash smudge left where a grounded enemy died.
const double kAshDecalLife = 10.0; // s on the floor before it is gone
const double kAshDecalFade = 2.0; // s of alpha decay at the end of life
const int kAshDecalCap = 8; // live decals per level, oldest evicted

const double kBossWakeFxTime = 0.6;

// Phase-up presentation only (no gameplay effect): rage flash + tremble for
// this long when a boss crosses a phase threshold; in phase 3 the boss also
// keeps a constant warm enrage tint so "faster now" is readable at a glance.
const double kBossPhaseFxTime = 0.5;
