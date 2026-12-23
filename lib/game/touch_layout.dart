// game/touch_layout.dart — P1-08-AK: touch buttons you can move and resize.
//
// Pure geometry (no Flame), shared by the in-game HUD (EmberGame._layoutHud)
// and the layout editor (ui/controls_layout_screen.dart), so the editor
// shows exactly what the game will draw.
//
// Units are view units: the game view is 198 units tall and 352..462 wide
// (flex_viewport.dart). On the smallest supported phone (320 dp tall) one
// unit is 320 / 198 = 1.62 dp, so kMinTargetUnits = 30 units keeps every
// target >= 48 dp, Android's touch-target floor, on any phone.
//
// A saved layout stores each button's centre as a fraction of the view
// (so it follows the screen's shape) and its size in view units (so a
// button is the same physical size everywhere). An empty layout means
// "the default layout", which still follows the Control size, Swap sides
// and Control height settings. A saved layout that would not fit the
// current screen without overlaps falls back to the default layout as a
// whole, so the HUD can never end up with buttons on top of each other.
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/painting.dart' show EdgeInsets;

/// Every touch button a player can move. Pause and the readout stay put.
enum HudControl { left, right, down, dash, sword, jump, throwApple, spell }

/// Default HUD geometry (alpha.27 sizes, AKP-5 layout).
const double kHudBtnBase = 44.0; // arrows + sword
const double kHudJumpBtnBase = 50.0; // jump reads biggest
const double kHudSmallBtnBase = 38.0; // dash / apple / down / pause
const double kHudPad = 8.0;
const double kHudGap = 6.0;

/// Smallest and largest button a player can make, in view units.
const double kMinTargetUnits = 30.0; // >= 48 dp on a 320-dp-tall phone
const double kMaxTargetUnits = 80.0;

/// Resize step of the editor's - and + buttons, in view units.
const double kResizeStep = 4.0;

/// The readout block in the top-left corner (hearts and counters): no
/// button may be dragged over it.
const Size kReadoutSize = Size(72, 64);

/// Smallest supported phone height in dp (the 48 dp floor is checked here).
const double kSmallestPhoneDp = 320.0;

/// Safe-area padding (screen logical px) converted to view units. The view
/// is scaled uniformly and letterboxed; any part of an inset inside the
/// letterbox band costs nothing.
EdgeInsets safeInsetsInView({
  required Size canvas,
  required EdgeInsets padding,
  required double viewW,
  required double viewH,
}) {
  final scale = math.min(canvas.width / viewW, canvas.height / viewH);
  if (scale <= 0) return EdgeInsets.zero;
  final boxX = (canvas.width - viewW * scale) / 2;
  final boxY = (canvas.height - viewH * scale) / 2;
  double side(double inset, double box) => math.max(0, (inset - box) / scale);
  return EdgeInsets.fromLTRB(
    side(padding.left, boxX),
    side(padding.top, boxY),
    side(padding.right, boxX),
    side(padding.bottom, boxY),
  );
}

/// The default layout (AKP-5): arrows and the down chevron bottom-left,
/// the action diamond bottom-right; mirrored for left-handed play; lifted
/// off the bottom edge by [lift] (clamped so the spell button stays below
/// the top pad). Identical to the HUD's geometry before P1-08.
Map<HudControl, Rect> defaultHudRects({
  required double viewW,
  required double viewH,
  EdgeInsets insets = EdgeInsets.zero,
  double scale = 1.0,
  bool mirrored = false,
  double lift = 0.0,
}) {
  final btn = kHudBtnBase * scale;
  final jumpBtn = kHudJumpBtnBase * scale;
  final small = kHudSmallBtnBase * scale;
  final insL = mirrored ? insets.right : insets.left;
  final insR = mirrored ? insets.left : insets.right;
  final left = kHudPad + insL;
  final right = viewW - kHudPad - insR;
  final top = kHudPad + insets.top;
  final spellTopUnlifted =
      viewH - kHudPad - insets.bottom - btn - (small + kHudGap) * 2;
  final headroom = spellTopUnlifted - top;
  final liftC = headroom <= 0 ? 0.0 : lift.clamp(0.0, headroom).toDouble();
  final bottom = viewH - kHudPad - insets.bottom - liftC;

  final bottomY = bottom - btn;
  final jumpX = right - jumpBtn;
  final jumpY = bottom - jumpBtn;
  final swordX = jumpX - btn - kHudGap;
  final swordY = bottom - btn;
  final r = <HudControl, Rect>{
    HudControl.left: Rect.fromLTWH(left, bottomY, btn, btn),
    HudControl.right: Rect.fromLTWH(left + btn + kHudGap, bottomY, btn, btn),
    HudControl.down: Rect.fromLTWH(
      left + (btn + kHudGap) * 2,
      bottom - small,
      small,
      small,
    ),
    HudControl.jump: Rect.fromLTWH(jumpX, jumpY, jumpBtn, jumpBtn),
    HudControl.sword: Rect.fromLTWH(swordX, swordY, btn, btn),
    HudControl.dash: Rect.fromLTWH(
      swordX + (btn - small) / 2,
      swordY - small - kHudGap,
      small,
      small,
    ),
    HudControl.throwApple: Rect.fromLTWH(
      jumpX + (jumpBtn - small) / 2,
      jumpY - small - kHudGap,
      small,
      small,
    ),
    HudControl.spell: Rect.fromLTWH(
      swordX + (btn - small) / 2,
      swordY - (small + kHudGap) * 2,
      small,
      small,
    ),
  };
  if (mirrored) {
    r.updateAll(
      (_, v) => Rect.fromLTWH(viewW - v.right, v.top, v.width, v.height),
    );
    // LEFT still sits left of RIGHT.
    final l = r[HudControl.left]!, rt = r[HudControl.right]!;
    r[HudControl.left] = Rect.fromLTWH(rt.left, l.top, l.width, l.height);
    r[HudControl.right] = Rect.fromLTWH(l.left, rt.top, rt.width, rt.height);
  }
  return r;
}

/// Where the pause button sits (never moves, never scales).
Rect pauseRect({required double viewW, EdgeInsets insets = EdgeInsets.zero}) =>
    Rect.fromLTWH(
      viewW - kHudPad - insets.right - kHudSmallBtnBase,
      kHudPad + insets.top,
      kHudSmallBtnBase,
      kHudSmallBtnBase,
    );

/// Fixed areas no button may cover: the pause button and the readout.
List<Rect> hudObstacles({
  required double viewW,
  EdgeInsets insets = EdgeInsets.zero,
}) => [
  pauseRect(viewW: viewW, insets: insets),
  Rect.fromLTWH(
    insets.left,
    insets.top,
    kReadoutSize.width,
    kReadoutSize.height,
  ),
];

/// One moved button: centre as a fraction of the view, size in view units.
class ControlSpot {
  final double cx, cy, size;
  const ControlSpot(this.cx, this.cy, this.size);

  Map<String, Object?> toJson() => {'cx': cx, 'cy': cy, 'size': size};

  static ControlSpot? fromJson(Object? j) {
    if (j is! Map) return null;
    final cx = j['cx'], cy = j['cy'], size = j['size'];
    if (cx is! num || cy is! num || size is! num) return null;
    if (!cx.isFinite || !cy.isFinite || !size.isFinite) return null;
    return ControlSpot(
      cx.toDouble().clamp(0.0, 1.0),
      cy.toDouble().clamp(0.0, 1.0),
      size.toDouble().clamp(kMinTargetUnits, kMaxTargetUnits),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ControlSpot &&
      other.cx == cx &&
      other.cy == cy &&
      other.size == size;

  @override
  int get hashCode => Object.hash(cx, cy, size);
}

/// A player's saved button layout. Empty = the default layout.
class TouchLayout {
  final Map<HudControl, ControlSpot> spots;
  const TouchLayout([this.spots = const {}]);

  static const empty = TouchLayout();

  bool get isDefault => spots.isEmpty;

  Map<String, Object?> toJson() => {
    for (final e in spots.entries) e.key.name: e.value.toJson(),
  };

  /// Unknown names and malformed entries are dropped. A layout missing
  /// any button is not a whole layout and loads as the default.
  factory TouchLayout.fromJson(Object? j) {
    if (j is! Map) return empty;
    final spots = <HudControl, ControlSpot>{};
    for (final c in HudControl.values) {
      final s = ControlSpot.fromJson(j[c.name]);
      if (s != null) spots[c] = s;
    }
    if (spots.length != HudControl.values.length) return empty;
    return TouchLayout(spots);
  }

  @override
  bool operator ==(Object other) {
    if (other is! TouchLayout || other.spots.length != spots.length) {
      return false;
    }
    for (final e in spots.entries) {
      if (other.spots[e.key] != e.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
    spots.entries.map((e) => Object.hash(e.key, e.value)),
  );
}

/// The safe frame buttons must stay inside.
Rect hudFrame(double viewW, double viewH, EdgeInsets insets) => Rect.fromLTRB(
  insets.left,
  insets.top,
  viewW - insets.right,
  viewH - insets.bottom,
);

Rect _clampInto(Rect r, Rect frame) {
  final w = math.min(r.width, frame.width),
      h = math.min(r.height, frame.height);
  final l = r.left.clamp(frame.left, frame.right - w).toDouble();
  final t = r.top.clamp(frame.top, frame.bottom - h).toDouble();
  return Rect.fromLTWH(l, t, w, h);
}

/// True when no two rects overlap, none touches an obstacle, all are
/// inside [frame] and none is smaller than [kMinTargetUnits].
bool layoutValid(
  Map<HudControl, Rect> rects, {
  required Rect frame,
  List<Rect> obstacles = const [],
}) {
  final list = rects.values.toList();
  for (var i = 0; i < list.length; i++) {
    final a = list[i];
    if (a.width < kMinTargetUnits - 1e-6 || a.height < kMinTargetUnits - 1e-6) {
      return false;
    }
    if (a.left < frame.left - 1e-6 ||
        a.top < frame.top - 1e-6 ||
        a.right > frame.right + 1e-6 ||
        a.bottom > frame.bottom + 1e-6) {
      return false;
    }
    for (final o in obstacles) {
      if (a.overlaps(o)) return false;
    }
    for (var j = i + 1; j < list.length; j++) {
      if (a.overlaps(list[j])) return false;
    }
  }
  return true;
}

/// The rects the HUD draws: the saved layout when it fits this screen,
/// otherwise [defaults].
Map<HudControl, Rect> resolveHudRects(
  TouchLayout layout,
  Map<HudControl, Rect> defaults, {
  required double viewW,
  required double viewH,
  EdgeInsets insets = EdgeInsets.zero,
}) {
  if (layout.isDefault) return defaults;
  final frame = hudFrame(viewW, viewH, insets);
  final out = <HudControl, Rect>{};
  for (final c in HudControl.values) {
    final s = layout.spots[c]!;
    out[c] = _clampInto(
      Rect.fromCenter(
        center: Offset(s.cx * viewW, s.cy * viewH),
        width: s.size,
        height: s.size,
      ),
      frame,
    );
  }
  return layoutValid(
        out,
        frame: frame,
        obstacles: hudObstacles(viewW: viewW, insets: insets),
      )
      ? out
      : defaults;
}

/// The editor's model: move and resize buttons, never into each other,
/// the pause button, the readout or off the screen; reset to default.
class TouchLayoutEditor {
  final double viewW, viewH;
  final EdgeInsets insets;
  final Map<HudControl, Rect> defaults;
  final Map<HudControl, Rect> rects;

  TouchLayoutEditor({
    required this.viewW,
    required this.viewH,
    required this.defaults,
    this.insets = EdgeInsets.zero,
    TouchLayout initial = TouchLayout.empty,
  }) : rects = Map.of(
         resolveHudRects(
           initial,
           defaults,
           viewW: viewW,
           viewH: viewH,
           insets: insets,
         ),
       );

  Rect get frame => hudFrame(viewW, viewH, insets);
  List<Rect> get obstacles => hudObstacles(viewW: viewW, insets: insets);

  /// A new rect for [c] fits when it touches nothing it was not already
  /// touching (a default layout may start under the readout with Swap
  /// sides and a high lift; the button can still be dragged out).
  bool _fits(HudControl c, Rect r) {
    final cur = rects[c]!;
    for (final o in obstacles) {
      if (r.overlaps(o) && !cur.overlaps(o)) return false;
    }
    for (final e in rects.entries) {
      if (e.key != c && r.overlaps(e.value) && !cur.overlaps(e.value)) {
        return false;
      }
    }
    return true;
  }

  /// Drag [c] by (dx, dy) view units. Blocked moves slide along the
  /// obstacle when one axis is free. Returns true if the button moved.
  bool move(HudControl c, double dx, double dy) {
    final cur = rects[c]!;
    for (final (mx, my) in [(dx, dy), (dx, 0.0), (0.0, dy)]) {
      if (mx == 0 && my == 0) continue;
      final next = _clampInto(cur.shift(Offset(mx, my)), frame);
      if (next != cur && _fits(c, next)) {
        rects[c] = next;
        return true;
      }
    }
    return false;
  }

  /// Grow (positive) or shrink [c] by [delta] view units around its
  /// centre, within [kMinTargetUnits]..[kMaxTargetUnits]. Returns true if
  /// the size changed.
  bool resize(HudControl c, double delta) {
    final cur = rects[c]!;
    final size = (cur.width + delta)
        .clamp(kMinTargetUnits, kMaxTargetUnits)
        .toDouble();
    if (size == cur.width) return false;
    final next = _clampInto(
      Rect.fromCenter(center: cur.center, width: size, height: size),
      frame,
    );
    if (!_fits(c, next)) return false;
    rects[c] = next;
    return true;
  }

  void reset() => rects
    ..clear()
    ..addAll(defaults);

  bool get isDefault {
    for (final c in HudControl.values) {
      if (rects[c] != defaults[c]) return false;
    }
    return true;
  }

  /// The layout to save. Untouched = the default layout (empty).
  TouchLayout toLayout() {
    if (isDefault) return TouchLayout.empty;
    return TouchLayout({
      for (final e in rects.entries)
        e.key: ControlSpot(
          e.value.center.dx / viewW,
          e.value.center.dy / viewH,
          e.value.width,
        ),
    });
  }
}

/// P1-09-AK: where the joystick sits — centred on the arrows it replaces
/// (the left and right buttons of [rects], default or saved), pulled in
/// just enough that its touch zone ([zoneRadius]) stays inside [frame].
Offset joystickCentre(
  Map<HudControl, Rect> rects, {
  required Rect frame,
  required double zoneRadius,
}) {
  final c = rects[HudControl.left]!
      .expandToInclude(rects[HudControl.right]!)
      .center;
  return Offset(
    c.dx.clamp(frame.left + zoneRadius, frame.right - zoneRadius).toDouble(),
    c.dy.clamp(frame.top + zoneRadius, frame.bottom - zoneRadius).toDouble(),
  );
}
