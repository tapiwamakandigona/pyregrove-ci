// ui/controls_layout_screen.dart — P1-08-AK: move and resize the touch
// buttons. Opened from Settings. The screen draws the game view's frame at
// the size the game will use on this phone, with every movable button where
// the game will put it (touch_layout.dart is the shared geometry). Drag a
// button to move it; tap one to select it and use - / + to resize it.
// Buttons never overlap each other, the pause button or the hearts, and
// never leave the screen. Reset restores the default layout; Done saves.
import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../audio/audio_service.dart';
import '../audio/settings.dart';
import '../game/ember_game.dart';
import '../game/flex_viewport.dart';
import '../game/touch_layout.dart';
import '../l10n/language.dart';
import 'package:flame/components.dart' show Vector2;

const _amber = Color(0xFFE8A33D);

/// Art for each control in the editor (the same HUD images the game uses).
const _art = <HudControl, (String, String?)>{
  HudControl.left: ('assets/images/hud/btn_left.png', null),
  HudControl.right: ('assets/images/hud/btn_right.png', null),
  HudControl.down: ('assets/images/hud/btn_down.png', null),
  HudControl.dash: (
    'assets/images/hud/btn_round.png',
    'assets/images/hud/icon_dash.png',
  ),
  HudControl.sword: (
    'assets/images/hud/btn_round.png',
    'assets/images/hud/icon_sword.png',
  ),
  HudControl.jump: (
    'assets/images/hud/btn_round.png',
    'assets/images/hud/icon_jump.png',
  ),
  HudControl.throwApple: ('assets/images/hud/btn_round.png', null),
  HudControl.spell: (
    'assets/images/hud/btn_round.png',
    'assets/images/hud/icon_spell.png',
  ),
};

class ControlsLayoutScreen extends StatefulWidget {
  /// Settings to edit and save; defaults to the live audio settings.
  final AudioSettings? settings;

  /// Save hook (tests); defaults to [SettingsStore.save].
  final Future<void> Function(AudioSettings)? onSave;

  const ControlsLayoutScreen({super.key, this.settings, this.onSave});

  @override
  State<ControlsLayoutScreen> createState() => _ControlsLayoutScreenState();
}

class _ControlsLayoutScreenState extends State<ControlsLayoutScreen> {
  TouchLayoutEditor? _editor;
  Size? _builtFor;
  HudControl _selected = HudControl.jump;

  AudioSettings get _settings =>
      widget.settings ?? AudioService.instance?.settings ?? AudioSettings();

  TouchLayoutEditor _editorFor(Size canvas, EdgeInsets padding) {
    if (_editor != null && _builtFor == canvas) return _editor!;
    final s = _settings;
    final viewW = FlexWidthViewport.widthFor(
      Vector2(canvas.width, canvas.height),
      height: EmberGame.viewHeight,
      minWidth: EmberGame.viewWidth,
      maxWidth: EmberGame.viewWidthMax,
      fill: s.fillScreen,
    );
    final insets = safeInsetsInView(
      canvas: canvas,
      padding: padding,
      viewW: viewW,
      viewH: EmberGame.viewHeight,
    );
    final keep = _editor?.toLayout() ?? s.touchLayout;
    _builtFor = canvas;
    return _editor = TouchLayoutEditor(
      viewW: viewW,
      viewH: EmberGame.viewHeight,
      insets: insets,
      defaults: defaultHudRects(
        viewW: viewW,
        viewH: EmberGame.viewHeight,
        insets: insets,
        scale: s.controlScale.clamp(
          AudioSettings.controlScaleMin,
          AudioSettings.controlScaleMax,
        ),
        mirrored: s.mirrorControls,
        lift: s.controlLift,
      ),
      initial: keep,
    );
  }

  Future<void> _done() async {
    final e = _editor;
    if (e != null) {
      _settings.touchLayout = e.toLayout();
      await (widget.onSave ?? SettingsStore.save)(_settings);
    }
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0E0E16),
      body: LayoutBuilder(
        builder: (context, box) {
          final canvas = Size(box.maxWidth, box.maxHeight);
          final e = _editorFor(canvas, MediaQuery.paddingOf(context));
          final scale = math.min(
            canvas.width / e.viewW,
            canvas.height / e.viewH,
          );
          final ox = (canvas.width - e.viewW * scale) / 2;
          final oy = (canvas.height - e.viewH * scale) / 2;
          Rect toScreen(Rect r) => Rect.fromLTWH(
            ox + r.left * scale,
            oy + r.top * scale,
            r.width * scale,
            r.height * scale,
          );
          return Stack(
            children: [
              // The game view's frame.
              Positioned.fromRect(
                rect: toScreen(Rect.fromLTWH(0, 0, e.viewW, e.viewH)),
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF26324A),
                    border: Border.all(color: Colors.white12),
                  ),
                ),
              ),
              // Fixed: the hearts readout and the pause button.
              for (final o in e.obstacles)
                Positioned.fromRect(
                  rect: toScreen(o),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white24),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              // Hint and tools, centred in the top of the view.
              Positioned(
                left: 0,
                right: 0,
                top: oy + 8 * scale,
                child: Center(child: _toolbar(context, e)),
              ),
              for (final c in HudControl.values)
                Positioned.fromRect(
                  key: Key('layout-${c.name}'),
                  rect: toScreen(e.rects[c]!),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selected = c),
                    onPanStart: (_) => setState(() => _selected = c),
                    onPanUpdate: (d) => setState(
                      () => e.move(c, d.delta.dx / scale, d.delta.dy / scale),
                    ),
                    child: _button(c, selected: c == _selected),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _toolbar(BuildContext context, TouchLayoutEditor e) {
    Widget tool(String key, String label, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: OutlinedButton(
        key: Key(key),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white38),
          minimumSize: const Size(48, 48),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: onTap,
        child: Text(label),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GroveText(
          'Drag a button to move it. Tap one, then use - and + to resize it.',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            tool(
              'layout-smaller',
              '-',
              () => setState(() => e.resize(_selected, -kResizeStep)),
            ),
            tool(
              'layout-bigger',
              '+',
              () => setState(() => e.resize(_selected, kResizeStep)),
            ),
            tool('layout-reset', gt(context, 'Reset'), () {
              setState(e.reset);
            }),
            tool('layout-done', gt(context, 'Done'), () => unawaited(_done())),
          ],
        ),
      ],
    );
  }

  Widget _button(HudControl c, {required bool selected}) {
    final (base, icon) = _art[c]!;
    return LayoutBuilder(
      builder: (context, box) {
        final s = box.biggest.shortestSide;
        return DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? _amber : Colors.transparent,
              width: 2,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Image.asset(
                base,
                width: s,
                height: s,
                filterQuality: FilterQuality.none,
                opacity: const AlwaysStoppedAnimation(0.75),
              ),
              if (icon != null)
                Image.asset(
                  icon,
                  width: s * 0.55,
                  height: s * 0.55,
                  filterQuality: FilterQuality.none,
                ),
              if (c == HudControl.throwApple)
                // The apple is frame 0 of a 17-frame strip (544 x 32).
                SizedBox(
                  width: s * 0.62,
                  height: s * 0.62,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.centerLeft,
                      maxWidth: s * 0.62 * 17,
                      child: Image.asset(
                        'assets/images/items/apple.png',
                        width: s * 0.62 * 17,
                        height: s * 0.62,
                        filterQuality: FilterQuality.none,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
