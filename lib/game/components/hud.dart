// Touch HUD: hold buttons (left/right), round jump/attack buttons, pause,
// plus readouts (procedural pixel hearts, coin/apple counters, chest x/y,
// feather icon, level timer). All live on the camera viewport, driving the
// game's shared TouchState.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/text.dart';
import 'package:flutter/painting.dart' show TextPainter;

import '../ember_game.dart';
import '../hold_button_core.dart';
import '../joystick_core.dart';
import '../pixel_heart.dart';
import '../tutorial_core.dart';
import '../../l10n/language.dart';

/// A HUD button that reports press/release into a callback pair.
///
/// Mixes TapCallbacks AND DragCallbacks: a held thumb that drifts past the
/// platform touch slop gets its tap cancelled and promoted to a drag by the
/// gesture arena. Without drag handling the button would release mid-hold —
/// the alpha.1 "movement controls don't work" bug. HoldButtonCore keeps the
/// button pressed across that hand-off (see its header for the full story).
class HudHoldButton extends SpriteComponent
    with TapCallbacks, DragCallbacks, HasGameReference<EmberGame> {
  // AKP-5c: idle buttons sit at ~0.55 opacity (AK-style) so they stop
  // visually blocking pickups; a pressed button snaps to full opacity.
  static const _idleColor = ui.Color(0x8CFFFFFF);
  static const _pressedColor = ui.Color(0xFFFFFFFF);
  // AKP-5c: movement buttons additionally fade for the first second after
  // spawn so the player is never hidden behind them on levels that spawn
  // near the screen's left edge.
  static const _spawnFadeColor = ui.Color(0x40FFFFFF);
  static const _spawnFadeSeconds = 1.0;
  // alpha.23: ANY button ghosts to the spawn-fade alpha while the player's
  // sprite is behind it (boss-arena framing and the swapped layout can both
  // park the player under a cluster). Drop is instant — the player must
  // never be hidden for even a frame — the recovery eases back over ~0.25 s.
  static const _coverPad = 6.0;
  static const _recoverRate = 12.0;

  final String spritePath;
  final String? iconPath;
  final bool spawnFade;
  final void Function() onPressed;
  final void Function() onReleased;
  SpriteComponent? _icon;
  late final HoldButtonCore _core;

  HudHoldButton({
    required this.spritePath,
    this.iconPath,
    this.spawnFade = false,
    required this.onPressed,
    required this.onReleased,
    required Vector2 position,
    required Vector2 size,
  }) : super(position: position, size: size, priority: 10) {
    paint = ui.Paint()
      ..filterQuality = ui.FilterQuality.none
      ..color = _idleColor;
    _core = HoldButtonCore(
      onPressed: () {
        paint.color = _pressedColor;
        onPressed();
      },
      onReleased: () {
        paint.color = _idleColor;
        onReleased();
      },
    );
  }

  @override
  Future<void> onLoad() async {
    sprite = Sprite(await game.images.load(spritePath));
    if (iconPath != null) {
      _icon = SpriteComponent(
        sprite: Sprite(await game.images.load(iconPath!)),
        size: size * 0.55,
        position: size / 2,
        anchor: Anchor.center,
        paint: ui.Paint()
          ..filterQuality = ui.FilterQuality.none
          ..color = const ui.Color(0xDDFFFFFF),
      );
      add(_icon!);
    }
  }

  /// True when the player's screen rect (padded) overlaps this button.
  bool get coversPlayer =>
      coversRect(toRect(), game.playerScreenRect(), pad: _coverPad);

  @override
  void update(double dt) {
    super.update(dt);
    _core.tick();
    if (_core.pressed) return;
    final spawning = spawnFade && game.session.time < _spawnFadeSeconds;
    if (spawning || coversPlayer) {
      paint.color = _spawnFadeColor;
      return;
    }
    final a = paint.color.a;
    if (a < _idleColor.a) {
      final k = 1 - math.exp(-_recoverRate * dt);
      final next = a + (_idleColor.a - a) * k;
      paint.color = _idleColor.withValues(
        alpha: next >= _idleColor.a - 0.005 ? _idleColor.a : next,
      );
    } else if (a != _idleColor.a) {
      paint.color = _idleColor;
    }
  }

  @override
  void onTapDown(TapDownEvent event) => _core.tapDown(event.pointerId);

  @override
  void onTapUp(TapUpEvent event) => _core.tapUp(event.pointerId);

  @override
  void onTapCancel(TapCancelEvent event) => _core.tapCancel(event.pointerId);

  @override
  void onDragStart(DragStartEvent event) {
    super.onDragStart(event);
    _core.dragStart(event.pointerId);
  }

  @override
  void onDragEnd(DragEndEvent event) {
    super.onDragEnd(event);
    _core.dragEnd(event.pointerId);
  }

  @override
  void onDragCancel(DragCancelEvent event) {
    super.onDragCancel(event);
    _core.dragCancel(event.pointerId);
  }
}

/// Throw button: apple icon from items/apple.png (32x32 frame 0), only
/// visible & tappable while the player is actually carrying apples.
class HudThrowButton extends HudHoldButton {
  HudThrowButton({
    required super.onPressed,
    // AKP-4c: release ends the arc preview; the throw itself stays on the
    // press edge (tap-to-throw latency is untouched).
    super.onReleased = _noop,
    required super.position,
    required super.size,
  }) : super(spritePath: 'hud/btn_round.png');

  static void _noop() {}

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    final apple = Sprite(
      await game.images.load('items/apple.png'),
      srcSize: Vector2(32, 32),
    );
    add(
      SpriteComponent(
        sprite: apple,
        size: size * 0.62,
        position: size / 2,
        anchor: Anchor.center,
        paint: ui.Paint()..filterQuality = ui.FilterQuality.none,
      ),
    );
  }

  /// A zero-scaled component does NOT "kill taps": Flame inverts the
  /// (singular) transform, every canvas point collapses to local (0,0), and
  /// (0,0) is inside the button — so the hidden throw button swallowed every
  /// tap on screen before the movement arrows could see it (checked earlier
  /// in reversed child order; jump/attack/pause are checked before it and
  /// kept working, which is why only left/right looked broken). Gate hit
  /// testing on visibility explicitly.
  @override
  bool containsLocalPoint(Vector2 point) =>
      game.session.applesHeld > 0 && super.containsLocalPoint(point);

  @override
  void update(double dt) {
    super.update(dt);
    final visible = game.session.applesHeld > 0;
    scale = visible ? Vector2.all(1) : Vector2.zero(); // hides the sprite
  }
}

/// Spell button (AKP-4d): only visible & tappable while a spell is equipped
/// and its one-per-run charge is unspent. Same zero-scale hide + explicit
/// hit-test gate as HudThrowButton (see its containsLocalPoint note).
class HudSpellButton extends HudHoldButton {
  HudSpellButton({
    required super.onPressed,
    required super.position,
    required super.size,
  }) : super(
         spritePath: 'hud/btn_round.png',
         iconPath: 'hud/icon_spell.png',
         onReleased: _noop,
       );

  static void _noop() {}

  @override
  bool containsLocalPoint(Vector2 point) =>
      game.session.spellReady && super.containsLocalPoint(point);

  @override
  void update(double dt) {
    super.update(dt);
    final visible = game.session.spellReady;
    scale = visible ? Vector2.all(1) : Vector2.zero(); // hides the sprite
  }
}

/// Readouts drawn procedurally each frame from session state.
class HudReadout extends PositionComponent with HasGameReference<EmberGame> {
  HudReadout() : super(priority: 10);

  late Sprite _coinSprite;
  Sprite get coinSprite => _coinSprite;
  bool _spritesReady = false;
  bool get spritesReady => _spritesReady;

  /// Coin-flight arrival pulse (alpha.23): the coin icon scales up briefly
  /// when a flying coin lands on it. Seconds remaining.
  double coinPulse = 0;
  static const _coinPulseSeconds = 0.16;
  void bumpCoin() => coinPulse = _coinPulseSeconds;

  /// Viewport-space centre of the coin icon — where coin flights land.
  Vector2 coinIconCenter() => position + _coinPos + _icon12 / 2;
  late Sprite _appleSprite;
  late Sprite _featherSprite;
  late Sprite _chestSprite;

  /// Ink outline behind every in-world HUD glyph. World 1's sunburst sky is
  /// almost the same value as the ivory text — counters/timer/lore were
  /// unreadable over it (2026-08-31 look pass). Four 1px cardinal shadows
  /// give a crisp pixel outline; they bake into each slot's cached
  /// TextPainter, so steady-state frames pay nothing extra.
  static const hudTextStyle = TextStyle(
    fontSize: 8,
    color: ui.Color(0xFFF4EAD5),
    fontFamily: 'Inter',
    shadows: [
      ui.Shadow(offset: ui.Offset(1, 0), color: ui.Color(0xFF201826)),
      ui.Shadow(offset: ui.Offset(-1, 0), color: ui.Color(0xFF201826)),
      ui.Shadow(offset: ui.Offset(0, 1), color: ui.Color(0xFF201826)),
      ui.Shadow(offset: ui.Offset(0, -1), color: ui.Color(0xFF201826)),
    ],
  );
  static final _text = TextPaint(style: hudTextStyle);
  final _heartFill = ui.Paint()..color = const ui.Color(0xFFD53C3C);
  final _bossBarBack = ui.Paint()..color = const ui.Color(0xCC201826);
  final _bossBarFill = ui.Paint()..color = const ui.Color(0xFF8FBF3F);
  final _bossBarTick = ui.Paint()..color = const ui.Color(0x88FFFFFF);
  final _heartEmpty = ui.Paint()..color = const ui.Color(0x66201826);
  final _spritePaint = ui.Paint()..filterQuality = ui.FilterQuality.none;

  // Per-slot text caches: TextPaint's internal painter cache is a 10-entry
  // LRU shared across every string — five readouts churning values would
  // constantly evict each other and re-run text layout. Each slot below
  // re-layouts only when ITS value actually changes (perf.md §render).
  final _coinText = _HudText(_text, 17, 18);
  final _appleText = _HudText(_text, 17, 30);
  final _chestText = _HudText(_text, 17, 42);
  final _featherText = _HudText(_text, 17, 53);
  final _timerText = _HudText(_text, EmberGame.viewWidth / 2, 6, centerX: true);
  // Lives ("x2") sit right of the heart row — AK shows the same thing as a
  // small counter, and a player has to be able to see what a death costs.
  final _livesText = _HudText(_text, 0, 4);
  // Stage 2 lore intro: level name + one-line blurb, shown for the first
  // few seconds of a run (meta: lore=... in the level file).
  static const _loreSeconds = 4.5;
  final _loreTitle = _HudText(
    _text,
    EmberGame.viewWidth / 2,
    26,
    centerX: true,
  );
  final _loreLine = _HudText(_text, EmberGame.viewWidth / 2, 38, centerX: true);
  // AKP-5d: boss name sits BELOW the bar — at _barTop - 10 it overlapped
  // the level timer (both top-centre).
  final _bossName = _HudText(
    _text,
    EmberGame.viewWidth / 2,
    _barTop + _barH + 3,
    centerX: true,
  );

  // Fixed geometry, allocated once (icon positions/sizes never change).
  static final _coinPos = Vector2(4, 16);
  static final _applePos = Vector2(4, 28);
  static final _chestPos = Vector2(4, 40);
  static final _featherPos = Vector2(5, 52);
  static final _icon12 = Vector2(12, 12);
  static final _featherSize = Vector2(11, 10);

  // Boss bar geometry (constant), precomputed once.
  // Bar top at 20: the timer text (y=6, 8px font) ends ~y16 — bar + name
  // stack cleanly under it (AKP-5d).
  static const _barW = 180.0, _barH = 6.0, _barTop = 20.0;
  static const _barLeft = (EmberGame.viewWidth - _barW) / 2;
  static final _bossBackRRect = ui.RRect.fromRectAndRadius(
    const ui.Rect.fromLTWH(_barLeft - 1, _barTop - 1, _barW + 2, _barH + 2),
    const ui.Radius.circular(2),
  );
  static const _tick1 = ui.Rect.fromLTWH(
    _barLeft + _barW * 2 / 3,
    _barTop,
    1,
    _barH,
  );
  static const _tick2 = ui.Rect.fromLTWH(
    _barLeft + _barW * 1 / 3,
    _barTop,
    1,
    _barH,
  );

  @override
  Future<void> onLoad() async {
    _coinSprite = Sprite(
      await game.images.load('items/coin.png'),
      srcSize: Vector2(16, 16),
    );
    _appleSprite = Sprite(
      await game.images.load('items/apple.png'),
      srcSize: Vector2(32, 32),
    );
    _featherSprite = Sprite(
      await game.images.load('items/feather.png'),
      srcSize: Vector2(15, 13),
    );
    _chestSprite = Sprite(
      await game.images.load('items/chest.png'),
      srcSize: Vector2(48, 48),
    );
    _spritesReady = true;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (coinPulse > 0) coinPulse = math.max(0, coinPulse - dt);
  }

  /// 8x8 pixel heart, rasterised once per colour (lib/game/pixel_heart.dart,
  /// alpha.23 #37) — one drawImage per heart per frame instead of 40
  /// drawRects. Same bitmask and colours as before.
  late final ui.Image _heartFullImg = rasterHeart(fill: _heartFill.color);
  late final ui.Image _heartEmptyImg = rasterHeart(fill: _heartEmpty.color);

  void _drawHeart(ui.Canvas canvas, double x, double y, ui.Paint paint) {
    canvas.drawImage(
      identical(paint, _heartEmpty) ? _heartEmptyImg : _heartFullImg,
      ui.Offset(x, y),
      _heartImgPaint,
    );
  }

  static final _heartImgPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;

  @override
  void onRemove() {
    _heartFullImg.dispose();
    _heartEmptyImg.dispose();
    super.onRemove();
  }

  @override
  void render(ui.Canvas canvas) {
    final s = game.session;

    // Hearts (top-left) + remaining lives.
    final maxHearts = s.loadout.maxHearts;
    for (var i = 0; i < maxHearts; i++) {
      _drawHeart(
        canvas,
        6.0 + i * 10,
        6,
        i < s.player.hearts ? _heartFill : _heartEmpty,
      );
    }
    _drawHeart(canvas, 6.0 + maxHearts * 10 + 2, 6, _heartFill);
    _livesText.moveTo(6.0 + maxHearts * 10 + 12);
    if (_livesText.dirty(s.lives)) _livesText.text = 'x${s.lives}';
    _livesText.paint(canvas);

    // Coins (icon pulses on a coin-flight arrival).
    if (coinPulse > 0) {
      final k = coinPulse / _coinPulseSeconds; // 1 → 0
      final grow = 1 + 0.45 * math.sin(k * math.pi);
      final sz = _icon12 * grow;
      _coinSprite.render(
        canvas,
        position: _coinPos + (_icon12 - sz) / 2,
        size: sz,
        overridePaint: _spritePaint,
      );
    } else {
      _coinSprite.render(
        canvas,
        position: _coinPos,
        size: _icon12,
        overridePaint: _spritePaint,
      );
    }
    if (_coinText.dirty(s.coinsCollected)) {
      _coinText.text = '${s.coinsCollected}';
    }
    _coinText.paint(canvas);

    // Apples.
    _appleSprite.render(
      canvas,
      position: _applePos,
      size: _icon12,
      overridePaint: _spritePaint,
    );
    if (_appleText.dirty(s.applesHeld)) {
      _appleText.text = '${s.applesHeld}';
    }
    _appleText.paint(canvas);

    // Chests opened/total (only when the level has chests).
    if (s.chestTotal > 0) {
      _chestSprite.render(
        canvas,
        position: _chestPos,
        size: _icon12,
        overridePaint: _spritePaint,
      );
      if (_chestText.dirty(s.chestsOpened * 1000 + s.chestTotal)) {
        _chestText.text = '${s.chestsOpened}/${s.chestTotal}';
      }
      _chestText.paint(canvas);
    }

    // Feather icon when collected this run.
    if (s.feathersCollected > 0) {
      _featherSprite.render(
        canvas,
        position: _featherPos,
        size: _featherSize,
        overridePaint: _spritePaint,
      );
      if (s.feathersCollected > 1) {
        if (_featherText.dirty(s.feathersCollected)) {
          _featherText.text = '${s.feathersCollected}';
        }
        _featherText.paint(canvas);
      }
    }

    // Top-centre block (boss bar + name, lore intro, timer): its geometry is
    // laid out for the 352px design view; on a wider fill-screen view shift
    // the whole block so it stays centred (one translate, no re-layout).
    final centreShift = (game.viewW - EmberGame.viewWidth) / 2;
    canvas.save();
    if (centreShift != 0) canvas.translate(centreShift, 0);

    // Boss HP bar (top-center, under the timer) with phase threshold ticks.
    // Hidden while the boss is dormant: the bar appearing IS the intro beat.
    final boss = s.boss;
    if (boss != null && !boss.dormant) {
      canvas.drawRRect(_bossBackRRect, _bossBarBack);
      final frac = boss.hp / boss.maxHpTotal;
      canvas.drawRect(
        ui.Rect.fromLTWH(_barLeft, _barTop, _barW * frac, _barH),
        _bossBarFill,
      );
      // Phase threshold ticks at 2/3 and 1/3.
      canvas.drawRect(_tick1, _bossBarTick);
      canvas.drawRect(_tick2, _bossBarTick);
      if (_bossName.dirty(0)) {
        _bossName.text = game.session.level.name.toUpperCase();
      }
      _bossName.paint(canvas);
    }

    // Lore intro (Stage 2): name + blurb for the first seconds, then gone.
    // Suppressed during a boss fight intro (the bar owns that space).
    final lore = s.level.meta['lore'];
    if (boss == null &&
        s.time < _loreSeconds &&
        lore != null &&
        lore.isNotEmpty) {
      if (_loreTitle.dirty(0)) {
        _loreTitle.text = s.level.name.toUpperCase();
      }
      _loreTitle.paint(canvas);
      if (_loreLine.dirty(0)) _loreLine.text = lore;
      _loreLine.paint(canvas);
    }

    // Level timer (top-center): re-layout only when the second ticks over.
    final t = s.time.floor();
    if (_timerText.dirty(t)) {
      final mm = t ~/ 60;
      final ss = (t % 60).toString().padLeft(2, '0');
      _timerText.text = '$mm:$ss';
    }
    _timerText.paint(canvas);
    canvas.restore();
  }
}

/// One HUD text slot: caches its laid-out TextPainter and rebuilds it only
/// when [key] changes. Rendering a slot is then a pure `TextPainter.paint`
/// — no string interpolation, no TextSpan/TextPainter construction, and no
/// text layout in the steady-state frame. (TextPaint.toTextPainter has its
/// own cache, but it is a 10-entry LRU shared across all strings — mixed
/// HUD readouts + timer churn would evict each other every frame.)
class _HudText {
  _HudText(this._style, this._x, this._y, {this.centerX = false});

  final TextPaint _style;
  double _x;
  final double _y;
  final bool centerX;
  int _key = -0x7fffffff; // sentinel: first dirty() is always true
  ui.Offset _offset = ui.Offset.zero;
  TextPainter? _tp;

  /// True when [key] differs from the cached one; caller must then set
  /// [text]. Marks the new key as current either way.
  bool dirty(int key) {
    if (key == _key) return false;
    _key = key;
    return true;
  }

  /// Move the slot (used by the lives counter, whose x depends on how many
  /// heart pips the loadout draws). Re-lays out only if text already exists.
  void moveTo(double x) {
    if (x == _x) return;
    _x = x;
    final tp = _tp;
    if (tp != null) {
      _offset = ui.Offset(centerX ? _x - tp.width / 2 : _x, _y);
    }
  }

  set text(String value) {
    final tp = _style.toTextPainter(value);
    _tp = tp;
    _offset = ui.Offset(centerX ? _x - tp.width / 2 : _x, _y);
  }

  void paint(ui.Canvas canvas) => _tp?.paint(canvas, _offset);
}

/// Pure: does [button] overlap [target] once [target] is grown by [pad] on
/// every side? Used for the ghost-when-covering rule (tested directly).
bool coversRect(ui.Rect button, ui.Rect target, {double pad = 0}) =>
    button.overlaps(target.inflate(pad));

/// P1-09-AK: the on-screen joystick (Settings > Joystick). Replaces the
/// arrows and the down chevron; [JoystickCore] maps the knob to the same
/// intents (plus the 8-way dash aim). Drawn procedurally (two rings and a
/// knob), no image assets. The touch zone is [zoneScale] times the knob
/// travel so a thumb that lands a little off the ring still grabs it.
class HudJoystick extends PositionComponent
    with TapCallbacks, DragCallbacks, HasGameReference<EmberGame> {
  static const zoneScale = 1.5;
  final JoystickCore core;
  final void Function(JoystickIntent) onChanged;

  HudJoystick({required this.onChanged, double radius = kJoystickRadius})
      : core = JoystickCore(radius: radius),
        super(
          size: Vector2.all(radius * zoneScale * 2),
          anchor: Anchor.center,
          priority: 10,
        );

  static final _ring = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2;
  static final _fill = ui.Paint();
  static final _knob = ui.Paint();

  /// Centre of the stick in viewport units.
  Vector2 get centre => position;

  @override
  bool containsLocalPoint(Vector2 point) {
    final r = size.x / 2;
    final dx = point.x - r, dy = point.y - r;
    return dx * dx + dy * dy <= r * r;
  }

  /// Feed a finger at viewport point [p].
  void pressAt(int pointer, Vector2 p) {
    core.press(pointer, p.x - position.x, p.y - position.y);
    onChanged(core.intent);
  }

  void releasePointer(int pointer) {
    core.release(pointer);
    onChanged(core.intent);
  }

  Vector2 _viewportPoint(Vector2 canvas) =>
      game.camera.viewport.globalToLocal(canvas);

  @override
  void onTapDown(TapDownEvent event) =>
      pressAt(event.pointerId, _viewportPoint(event.canvasPosition));

  @override
  void onTapUp(TapUpEvent event) => releasePointer(event.pointerId);

  // A held thumb that drifts past the touch slop is promoted from a tap to
  // a drag (see HudHoldButton): the tap is cancelled, the drag picks up.
  @override
  void onTapCancel(TapCancelEvent event) {}

  @override
  void onDragStart(DragStartEvent event) {
    super.onDragStart(event);
    pressAt(event.pointerId, _viewportPoint(event.canvasPosition));
  }

  @override
  void onDragUpdate(DragUpdateEvent event) =>
      pressAt(event.pointerId, _viewportPoint(event.canvasEndPosition));

  @override
  void onDragEnd(DragEndEvent event) {
    super.onDragEnd(event);
    releasePointer(event.pointerId);
  }

  @override
  void onDragCancel(DragCancelEvent event) {
    super.onDragCancel(event);
    releasePointer(event.pointerId);
  }

  @override
  void render(ui.Canvas canvas) {
    final c = ui.Offset(size.x / 2, size.y / 2);
    final r = core.radius;
    final alpha = core.active ? 0.9 : 0.5;
    _fill.color = ui.Color.fromRGBO(20, 16, 28, alpha * 0.45);
    _ring.color = ui.Color.fromRGBO(244, 234, 213, alpha);
    _knob.color = ui.Color.fromRGBO(244, 234, 213, alpha * 0.9);
    canvas.drawCircle(c, r, _fill);
    canvas.drawCircle(c, r, _ring);
    canvas.drawCircle(
      c.translate(core.knobX, core.knobY),
      r * 0.45,
      _knob,
    );
  }
}

/// P1-12-AK: the inline tutorial popup — a small panel under the timer with
/// the HUD button's own glyph and one line of text. Never pauses; reads
/// [EmberGame.coach] every frame and re-lays its text only when the verb
/// or the language changes.
class TutorialPopup extends PositionComponent with HasGameReference<EmberGame> {
  TutorialPopup() : super(priority: 10, anchor: Anchor.topCenter);

  static const double top = 20;
  static const double glyph = 14;
  static const double fadeIn = 0.2;
  static final _text = TextPaint(
    style: HudReadout.hudTextStyle.copyWith(fontSize: 7),
  );
  final _panel = ui.Paint();
  final _glyphPaint = ui.Paint()..filterQuality = ui.FilterQuality.none;
  final Map<String, Sprite> _sprites = {};
  static final _pos = Vector2.zero();
  static final _size = Vector2.all(glyph);

  TutorialVerb? _laidFor;
  String _languageFor = '';
  TextPainter? _tp;

  /// The verb drawn last frame (tests).
  TutorialVerb? shown;

  static const _glyphs = <TutorialVerb, List<String>>{
    TutorialVerb.run: ['hud/btn_left.png', 'hud/btn_right.png'],
    TutorialVerb.jump: ['hud/icon_jump.png'],
    TutorialVerb.doubleJump: ['hud/icon_jump.png', 'hud/icon_jump.png'],
    TutorialVerb.wallClimb: ['hud/icon_jump.png'],
    TutorialVerb.slide: ['hud/btn_down.png'],
    TutorialVerb.attack: ['hud/icon_sword.png'],
    TutorialVerb.dash: ['hud/icon_dash.png'],
    TutorialVerb.throwApple: ['items/apple.png'],
  };

  @override
  Future<void> onLoad() async {
    for (final path in {for (final l in _glyphs.values) ...l}) {
      final img = await game.images.load(path);
      _sprites[path] = path == 'items/apple.png'
          ? Sprite(img, srcSize: Vector2(32, 32))
          : Sprite(img);
    }
  }

  @override
  void render(ui.Canvas canvas) {
    final verb = game.coach.active;
    shown = verb;
    if (verb == null) return;
    if (verb != _laidFor || _languageFor != game.interfaceLanguage) {
      _laidFor = verb;
      _languageFor = game.interfaceLanguage;
      _tp = _text.toTextPainter(groveText(kTipText[verb]!, _languageFor))
        ..layout(maxWidth: game.viewW * 0.6);
    }
    final tp = _tp!;
    final glyphs = _glyphs[verb]!;
    final glyphW = glyphs.length * (glyph + 2);
    final w = glyphW + tp.width + 10;
    final h = (tp.height > glyph ? tp.height : glyph) + 6;
    final a = (game.coach.activeTime / fadeIn).clamp(0.0, 1.0);
    final left = game.viewW / 2 - w / 2;
    _panel.color = ui.Color.fromRGBO(20, 16, 28, 0.78 * a);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(left, top, w, h),
        const ui.Radius.circular(3),
      ),
      _panel,
    );
    _glyphPaint.color = ui.Color.fromRGBO(255, 255, 255, a);
    var x = left + 4;
    for (final g in glyphs) {
      _sprites[g]?.render(
        canvas,
        position: _pos..setValues(x, top + (h - glyph) / 2),
        size: _size,
        overridePaint: _glyphPaint,
      );
      x += glyph + 2;
    }
    if (a >= 1) tp.paint(canvas, ui.Offset(x + 2, top + (h - tp.height) / 2));
  }
}
