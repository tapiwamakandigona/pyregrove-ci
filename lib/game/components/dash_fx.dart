// P1-01-AK: dash motion streaks. The ground roll and the air dash leave a
// short burst of speed lines from where the dash started to just behind the
// body, plus a poof at the take-off point. The feel notes measured the
// reference game's dash as reading "fast" mostly through this streak; ours
// is drawn fresh (three pale lines, no sprite).
//
// Every dash effect reserves its draw units from [FxBudget] so spamming the
// dash can never push the frame past kMaxLiveParticles; when the budget is
// spent the effect is skipped, which is invisible in play.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';

import '../player/player_core.dart';
import '../tuning.dart';
import 'fx.dart';

/// Live-particle accounting for budgeted effects (units = drawn primitives).
class FxBudget {
  static int _live = 0;
  static int get live => _live;

  /// Reserve [n] units; false (and nothing reserved) when it would exceed
  /// [kMaxLiveParticles].
  static bool reserve(int n) {
    if (_live + n > kMaxLiveParticles) return false;
    _live += n;
    return true;
  }

  static void release(int n) => _live = math.max(0, _live - n);

  /// Test hook: clear the accounting between tests.
  static void resetForTest() => _live = 0;
}

/// Speed lines from the dash origin to just behind the moving body.
class DashStreakFx extends PositionComponent {
  static const int cost = 3; // three lines
  static const double life = 0.42; // a touch longer than kRollDuration
  static const double maxLength = 80; // px, a bit over one dash of travel
  static const double headGap = 6; // px kept clear behind the body
  static const _lineY = [-5.0, 0.0, 5.0];
  static const _lineLen = [0.7, 1.0, 0.85];

  /// Dash direction: +1 right, -1 left. The streak extends from the origin
  /// toward this side.
  final int dir;
  final double Function()? headX;
  final double _originX;
  double _t = 0;
  double length = 0;
  bool _released = false;
  final _paint = ui.Paint()..color = const ui.Color(0xCCEDE4CF);

  DashStreakFx(Vector2 at, {required this.dir, this.headX})
    : _originX = at.x,
      super(position: at, priority: 4);

  @override
  void update(double dt) {
    _t += dt;
    final h = headX;
    if (h != null) {
      final d = (h() - _originX) * dir - headGap;
      length = d.clamp(0.0, maxLength).toDouble();
    }
    if (_t >= life) removeFromParent();
  }

  @override
  void onRemove() {
    if (!_released) {
      _released = true;
      FxBudget.release(cost);
    }
    super.onRemove();
  }

  @override
  void render(ui.Canvas canvas) {
    if (length <= 0) return;
    final k = (1 - _t / life).clamp(0.0, 1.0);
    _paint.color = const ui.Color(0xCCEDE4CF).withValues(alpha: 0.8 * k);
    for (var i = 0; i < _lineY.length; i++) {
      final len = length * _lineLen[i];
      // Lines hug the body end and the tail thins out as it fades.
      final tail = length - len;
      final x0 = dir > 0 ? tail : -length;
      canvas.drawRect(ui.Rect.fromLTWH(x0, _lineY[i], len, 1), _paint);
    }
  }
}

/// A [PuffFx] that holds its three circles in [FxBudget] while alive.
class BudgetPuffFx extends PuffFx {
  static const int cost = 3;
  bool _released = false;

  BudgetPuffFx(super.at, {super.color, super.life, super.radius});

  @override
  void onRemove() {
    if (!_released) {
      _released = true;
      FxBudget.release(cost);
    }
    super.onRemove();
  }
}

/// The effects for one player event: a streak plus a poof for the ground
/// roll and the air dash, nothing for anything else or when the particle
/// budget is spent. The caller adds them to the world.
List<PositionComponent> dashFxFor(PlayerEvent e, PlayerCore p) {
  if (e != PlayerEvent.rolled && e != PlayerEvent.airDashed) return const [];
  if (!FxBudget.reserve(DashStreakFx.cost + BudgetPuffFx.cost)) {
    return const [];
  }
  final b = p.body;
  final dir = p.facing;
  final air = e == PlayerEvent.airDashed;
  // Ground roll: lines at hip height, poof at the heels. Air dash: lines
  // through the body, poof trailing behind at body height (no ground).
  final streakY = air ? b.centerY : b.bottom - 6;
  return [
    DashStreakFx(Vector2(b.centerX, streakY), dir: dir, headX: () => b.centerX),
    air
        ? BudgetPuffFx(Vector2(b.centerX - dir * 8, b.centerY), life: 0.22)
        : BudgetPuffFx(Vector2(b.centerX, b.bottom), life: 0.22),
  ];
}

/// P1-13-AK: landing dust — two small puffs spreading from the feet (wider
/// and longer-lived on a hard landing). Budgeted; nothing when spent.
List<PositionComponent> landingDustFor(PlayerCore p, {bool hard = false}) {
  if (!FxBudget.reserve(BudgetPuffFx.cost * 2)) return const [];
  final b = p.body;
  final spread = hard ? 7.0 : 5.0;
  final radius = hard ? 4.0 : 3.0;
  final life = hard ? 0.34 : 0.24;
  return [
    BudgetPuffFx(Vector2(b.centerX - spread, b.bottom),
        radius: radius, life: life),
    BudgetPuffFx(Vector2(b.centerX + spread, b.bottom),
        radius: radius, life: life),
  ];
}

/// P1-13-AK: one small puff where the body scrapes the wall it is sliding
/// down. Budgeted; nothing when spent.
List<PositionComponent> wallDustFor(PlayerCore p) {
  if (!FxBudget.reserve(BudgetPuffFx.cost)) return const [];
  final b = p.body;
  final x = p.facing > 0 ? b.right : b.left;
  return [BudgetPuffFx(Vector2(x, b.bottom - 4), radius: 2, life: 0.25)];
}

/// P1-13-AK: paces wall dust at one puff per [kWallDustInterval] while
/// sliding; the first puff comes at once when a slide starts.
class WallDustTimer {
  double _t = 0;
  bool _was = false;

  /// True when a puff is due this frame.
  bool tick(double dt, bool sliding) {
    if (!sliding) {
      _was = false;
      return false;
    }
    if (!_was) {
      _was = true;
      _t = 0;
      return true;
    }
    _t += dt;
    if (_t >= kWallDustInterval) {
      _t -= kWallDustInterval;
      return true;
    }
    return false;
  }
}
