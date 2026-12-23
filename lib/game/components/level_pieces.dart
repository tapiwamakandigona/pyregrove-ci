// LevelPiecesComponent (P2-AK): one world component drawing the phase 2
// level pieces that move or animate (springs, push blocks, portals,
// moving platforms, crumbling platforms). Static pieces such as
// ladders live in the tile batch (tile_layer.dart). Only levels that use a
// piece load its sheet.
import 'dart:ui' as ui;

import 'package:flame/components.dart';

import '../ember_game.dart';
import '../session.dart' show CrumbleState;
import '../tuning.dart';

class LevelPiecesComponent extends PositionComponent
    with HasGameReference<EmberGame> {
  LevelPiecesComponent() : super(priority: 1);

  ui.Image? _spring;
  ui.Image? _block; // P2-03-AK
  ui.Image? _portal; // P2-04-AK
  ui.Image? _mover; // P2-05-AK
  ui.Image? _crumble; // P2-06-AK
  ui.Image? _door; // P2-07-AK
  ui.Image? _gate; // P2-08-AK
  ui.Image? _lever; // P2-08-AK
  double _clock = 0;

  /// P2-04-AK: each portal pair's swirl colour, by pair digit - 1 (ember,
  /// teal, gold, violet, rose, leaf, ice, copper, white).
  static const portalTints = [
    ui.Color(0xFFE86A17),
    ui.Color(0xFF5AC8D2),
    ui.Color(0xFFF2C14E),
    ui.Color(0xFFA77BE0),
    ui.Color(0xFFE0708C),
    ui.Color(0xFF8CCB5E),
    ui.Color(0xFFB8E4F0),
    ui.Color(0xFFC98A4B),
    ui.Color(0xFFF4EFE6),
  ];
  final List<ui.Paint> _tintPaints = [
    for (final c in portalTints)
      ui.Paint()
        ..filterQuality = ui.FilterQuality.none
        ..colorFilter = ui.ColorFilter.mode(c, ui.BlendMode.modulate),
  ];
  final _flashPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..blendMode = ui.BlendMode.plus;
  final _src32 = ui.Rect.fromLTWH(0, 0, 16, 32);

  /// P2-05-AK: which slice (0 left cap, 1 middle, 2 right cap) tile [i] of
  /// a [w]-tile platform uses.
  static int moverSlice(int i, int w) =>
      w == 1 ? 1 : (i == 0 ? 0 : (i == w - 1 ? 2 : 1));

  /// P2-06-AK: sideways wobble (px) of a crumbling platform [age] seconds
  /// into its state: a 1 px shiver while it shakes, still otherwise.
  static double crumbleShake(CrumbleState state, double age) {
    if (state != CrumbleState.shaking) return 0;
    return (age / 0.04).floor().isEven ? -1 : 1;
  }

  /// P2-06-AK: sheet frame for a crumbling platform: whole, cracking, or
  /// the broken chunks once it has fallen.
  static int crumbleFrame(CrumbleState state, double age) => switch (state) {
        CrumbleState.whole => 0,
        CrumbleState.shaking => 1,
        CrumbleState.fallen => 2,
      };

  /// P2-06-AK: how long the broken chunks are seen dropping (s).
  static const double crumbleDebrisTime = 0.35;
  final _fadePaint = ui.Paint()..filterQuality = ui.FilterQuality.none;

  /// P2-04-AK: swirl frame (1..4) at animation time [t].
  static int portalFrame(double t) => 1 + (t / 0.12).floor() % 4;
  final _paint = ui.Paint()..filterQuality = ui.FilterQuality.none;
  final _src = ui.Rect.fromLTWH(0, 0, 16, 16);

  /// P2-02-AK: which spring frame shows [squash] seconds into the coil
  /// animation (counting down from kSpringSquashTime): coiled down first,
  /// then sprung up, then back at rest. Pure, so tests can pin it.
  static int springFrame(double squash) {
    if (squash <= 0) return 0;
    final t = 1 - squash / kSpringSquashTime; // 0 -> 1
    if (t < 0.25) return 1; // coiled
    if (t < 0.7) return 2; // sprung
    return 0;
  }

  @override
  Future<void> onLoad() async {
    if (game.session.springs.isNotEmpty) {
      _spring = await game.images.load('props/spring.png');
    }
    if (game.session.movers.isNotEmpty) {
      _mover = await game.images.load('props/mover.png');
    }
    if (game.session.portals.isNotEmpty) {
      _portal = await game.images.load('props/portal.png');
    }
    if (game.session.crumbles.isNotEmpty) {
      _crumble = await game.images.load('props/crumble.png');
    }
    if (game.session.doors.isNotEmpty) {
      _door = await game.images.load('props/locked_door.png');
    }
    if (game.session.gates.isNotEmpty) {
      _gate = await game.images.load('props/gate.png');
      _lever = await game.images.load('props/lever.png');
    }
    if (game.session.blocks.isNotEmpty) {
      _block = await game.images.load('props/push_block.png');
    }
  }

  @override
  void update(double dt) => _clock += dt;

  @override
  void render(ui.Canvas canvas) {
    final mover = _mover;
    if (mover != null) {
      final row = (_clock / 0.15).floor() % 2;
      for (final m in game.session.movers) {
        for (var i = 0; i < m.spec.w; i++) {
          canvas.drawImageRect(
            mover,
            ui.Rect.fromLTWH(moverSlice(i, m.spec.w) * 16.0, row * 8.0, 16, 8),
            ui.Rect.fromLTWH(m.box.x + i * kTileSize, m.box.y, 16, 8),
            _paint,
          );
        }
      }
    }
    final door = _door;
    if (door != null) {
      // P2-07-AK: shut doors, the lock plate on the bottom cell.
      for (final d in game.session.doors) {
        if (d.open) continue;
        for (var y = d.top; y <= d.bottom; y++) {
          canvas.drawImageRect(
            door,
            _src.translate(y == d.bottom ? 16 : 0, 0),
            ui.Rect.fromLTWH(d.tx * kTileSize, y * kTileSize, 16, 16),
            _paint,
          );
        }
      }
    }
    final gate = _gate, lever = _lever;
    if (gate != null && lever != null) {
      // P2-08-AK: shut gates (spiked bottom cell); levers ready or pulled.
      for (final g in game.session.gates) {
        if (g.open) continue;
        for (var y = g.top; y <= g.bottom; y++) {
          canvas.drawImageRect(
            gate,
            _src.translate(y == g.bottom ? 16 : 0, 0),
            ui.Rect.fromLTWH(g.tx * kTileSize, y * kTileSize, 16, 16),
            _paint,
          );
        }
      }
      for (final l in game.session.levers) {
        canvas.drawImageRect(
          lever,
          _src.translate(l.pulled ? 16 : 0, 0),
          ui.Rect.fromLTWH(l.tx * kTileSize, l.ty * kTileSize, 16, 16),
          _paint,
        );
      }
    }
    final crumble = _crumble;
    if (crumble != null) {
      for (final c in game.session.crumbles) {
        final x = c.tx * kTileSize + crumbleShake(c.state, c.age);
        var y = c.ty * kTileSize;
        var paint = _paint;
        if (c.state == CrumbleState.fallen) {
          if (c.age >= crumbleDebrisTime) continue;
          // The chunks drop and fade.
          final k = c.age / crumbleDebrisTime;
          y += 40 * k * k;
          _fadePaint.color = ui.Color.fromRGBO(255, 255, 255, 1 - k);
          paint = _fadePaint;
        }
        canvas.drawImageRect(
          crumble,
          _src.translate(crumbleFrame(c.state, c.age) * 16.0, 0),
          ui.Rect.fromLTWH(x, y, 16, 16),
          paint,
        );
      }
    }
    final portal = _portal;
    if (portal != null) {
      final f = portalFrame(_clock);
      for (final p in game.session.portals) {
        final dst = ui.Rect.fromLTWH(p.left, p.top, 16, 32);
        canvas.drawImageRect(
          portal,
          _src32.translate(f * 16.0, 0),
          dst,
          _tintPaints[(p.pair - 1) % _tintPaints.length],
        );
        if (p.flash > 0) {
          _flashPaint.color = ui.Color.fromRGBO(
              255, 255, 255, (p.flash / kPortalFlashTime).clamp(0.0, 1.0));
          canvas.drawImageRect(
              portal, _src32.translate(f * 16.0, 0), dst, _flashPaint);
        }
        canvas.drawImageRect(portal, _src32, dst, _paint);
      }
    }
    final block = _block;
    if (block != null) {
      for (final k in game.session.blocks) {
        // Frame 1 (scuffed, arrows lit) while the block slides or drops.
        canvas.drawImageRect(
          block,
          _src.translate(k.moving ? 16 : 0, 0),
          ui.Rect.fromLTWH(k.x, k.y, 16, 16),
          _paint,
        );
      }
    }
    final spring = _spring;
    if (spring != null) {
      for (final s in game.session.springs) {
        final f = springFrame(s.squash);
        canvas.drawImageRect(
          spring,
          _src.translate(f * 16.0, 0),
          ui.Rect.fromLTWH(s.left, s.bottom - 16, 16, 16),
          _paint,
        );
      }
    }
  }
}
