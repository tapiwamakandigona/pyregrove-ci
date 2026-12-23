// ui/controls_screen.dart — P1-10-AK: Pause -> Controls.
//
// One row per verb, three columns: touch, keyboard and gamepad, drawn from
// the player's ACTIVE bindings (P1-11-AK, input_bindings.dart; defaults when
// nothing was changed). Below the table, P1-11-AK rebinding: Change a key or
// pad button per verb (conflicts swap), and Restore defaults. Changes save
// to settings and drive the live keyboard and pad at once. Glyphs are drawn procedurally (key caps, round face buttons, touch
// pads) — no reference art.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:gamepads/gamepads.dart' show GamepadButton;

import '../audio/audio_service.dart';
import '../audio/settings.dart';
import '../game/gamepad_input.dart';
import '../game/gamepad_map.dart';
import '../game/input_bindings.dart';
import '../l10n/language.dart';

/// Which glyph family a binding is drawn with.
enum ControlGlyphKind { touch, key, pad }

/// One verb and its bindings on each input.
class ControlRow {
  final String verb;
  final List<String> touch;
  final List<String> keys;
  final List<String> pad;
  const ControlRow(this.verb, this.touch, this.keys, this.pad);
}

String keyGlyph(LogicalKeyboardKey k) {
  if (k == LogicalKeyboardKey.arrowUp) return '↑';
  if (k == LogicalKeyboardKey.arrowDown) return '↓';
  if (k == LogicalKeyboardKey.arrowLeft) return '←';
  if (k == LogicalKeyboardKey.arrowRight) return '→';
  if (k == LogicalKeyboardKey.space) return 'Space';
  if (k == LogicalKeyboardKey.escape) return 'Esc';
  if (k == LogicalKeyboardKey.shiftLeft || k == LogicalKeyboardKey.shiftRight) {
    return 'Shift';
  }
  return k.keyLabel.toUpperCase();
}

String padGlyph(GamepadButton b) => switch (b) {
  GamepadButton.a => 'A',
  GamepadButton.b => 'B',
  GamepadButton.x => 'X',
  GamepadButton.y => 'Y',
  GamepadButton.leftBumper => 'LB',
  GamepadButton.rightBumper => 'RB',
  GamepadButton.leftTrigger => 'LT',
  GamepadButton.rightTrigger => 'RT',
  GamepadButton.start => 'Start',
  GamepadButton.dpadUp => 'D↑',
  GamepadButton.dpadDown => 'D↓',
  GamepadButton.dpadLeft => 'D←',
  GamepadButton.dpadRight => 'D→',
  _ => b.name,
};

List<String> _keys(Iterable<LogicalKeyboardKey> ks) {
  final out = <String>[];
  for (final k in ks) {
    final g = keyGlyph(k);
    if (!out.contains(g)) out.add(g);
  }
  return out;
}

/// Every verb the player has, from [b] (defaults when null).
List<ControlRow> controlRows([InputBindings? b]) {
  final bs = b ?? InputBindings.defaults();
  List<String> k(List<KeyVerb> vs) =>
      _keys([for (final v in vs) ...bs.keys[v]!]);
  List<String> p(PadVerb v) => [for (final x in bs.pad[v]!) padGlyph(x)];
  return [
    ControlRow(
      'Move',
      const ['◀', '▶'],
      k([KeyVerb.left, KeyVerb.right]),
      const ['Stick', 'D←', 'D→'],
    ),
    ControlRow('Jump', const ['JUMP'], k([KeyVerb.jump]), p(PadVerb.jump)),
    ControlRow('Dash', const ['DASH'], k([KeyVerb.dash]), p(PadVerb.dash)),
    ControlRow(
      'Aim dash',
      const ['Stick'],
      k([KeyVerb.aimUp, KeyVerb.down]),
      const ['Stick', 'D↑', 'D↓'],
    ),
    ControlRow(
      'Duck / slide / drop',
      const ['▼'],
      k([KeyVerb.down]),
      const ['D↓', 'Stick ↓'],
    ),
    ControlRow(
      'Attack',
      const ['SWORD'],
      k([KeyVerb.attack]),
      p(PadVerb.attack),
    ),
    ControlRow(
      'Throw',
      const ['THROW'],
      k([KeyVerb.throwItem]),
      p(PadVerb.throwItem),
    ),
    ControlRow('Spell', const ['SPELL'], k([KeyVerb.spell]), p(PadVerb.spell)),
    ControlRow('Pause', const ['II'], k([KeyVerb.pause]), p(PadVerb.pause)),
  ];
}

/// Names shown on the rebinding rows.
const Map<KeyVerb, String> kKeyVerbNames = {
  KeyVerb.left: 'Move left',
  KeyVerb.right: 'Move right',
  KeyVerb.jump: 'Jump',
  KeyVerb.aimUp: 'Aim up',
  KeyVerb.down: 'Duck / aim down',
  KeyVerb.dash: 'Dash',
  KeyVerb.attack: 'Attack',
  KeyVerb.throwItem: 'Throw',
  KeyVerb.spell: 'Spell',
  KeyVerb.pause: 'Pause',
};
const Map<PadVerb, String> kPadVerbNames = {
  PadVerb.jump: 'Jump',
  PadVerb.attack: 'Attack',
  PadVerb.dash: 'Dash',
  PadVerb.throwItem: 'Throw',
  PadVerb.spell: 'Spell',
  PadVerb.pause: 'Pause',
};

/// A drawn binding glyph: square key cap, round face button or touch pad.
class ControlGlyph extends StatelessWidget {
  final String label;
  final ControlGlyphKind kind;
  const ControlGlyph(this.label, this.kind, {super.key});

  @override
  Widget build(BuildContext context) {
    final round = kind == ControlGlyphKind.pad && label.length == 1;
    final colour = switch (kind) {
      ControlGlyphKind.touch => const Color(0xFF3E8948),
      ControlGlyphKind.key => const Color(0xFF3A3A52),
      ControlGlyphKind.pad => const Color(0xFF8A4FB5),
    };
    return Container(
      constraints: const BoxConstraints(minWidth: 26, minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.35),
        shape: round ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: round
            ? null
            : BorderRadius.circular(kind == ControlGlyphKind.touch ? 10 : 4),
        border: Border(
          top: BorderSide(color: colour, width: 1),
          left: BorderSide(color: colour, width: 1),
          right: BorderSide(color: colour, width: 1),
          bottom: BorderSide(
            color: colour,
            width: kind == ControlGlyphKind.key ? 3 : 1,
          ),
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: const TextStyle(fontSize: 12, color: Color(0xFFF2E8D5)),
      ),
    );
  }
}

class ControlsScreen extends StatefulWidget {
  /// Bindings to show and edit; defaults to the saved settings' bindings.
  final InputBindings? bindings;

  /// Save hook (tests); defaults to saving settings.
  final Future<void> Function(InputBindings)? onSave;

  /// Live pad to drive and capture from; defaults to the app's pad.
  final GamepadCore? pad;

  const ControlsScreen({super.key, this.bindings, this.onSave, this.pad});

  @override
  State<ControlsScreen> createState() => _ControlsScreenState();
}

class _ControlsScreenState extends State<ControlsScreen> {
  late final InputBindings _b =
      widget.bindings ??
      AudioService.instance?.settings.bindings ??
      InputBindings.defaults();
  GamepadCore get _pad => widget.pad ?? GamepadInput.instance.core;

  static const _head = TextStyle(
    fontSize: 11,
    letterSpacing: 1.5,
    color: Color(0xFFE8A33D),
  );

  Widget _cell(List<String> labels, ControlGlyphKind kind) => Wrap(
    spacing: 4,
    runSpacing: 4,
    children: [for (final l in labels) ControlGlyph(l, kind)],
  );

  Future<void> _changed(String? notice) async {
    _b.applyTo(_pad);
    setState(() {});
    if (notice != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: GroveText(notice)));
    }
    final save = widget.onSave;
    if (save != null) {
      await save(_b);
    } else {
      final s = AudioService.instance?.settings;
      if (s != null) await SettingsStore.save(s);
    }
  }

  Future<void> _captureKey(KeyVerb v) async {
    final k = await showDialog<LogicalKeyboardKey>(
      context: context,
      builder: (ctx) => _CaptureDialog(
        prompt: 'Press a key for ${kKeyVerbNames[v]}',
        onKey: (k) => Navigator.of(ctx).pop(k),
      ),
    );
    if (k == null) return;
    final lost = _b.rebindKey(v, k);
    await _changed(
      lost == null
          ? null
          : '${keyGlyph(k)} moved from ${kKeyVerbNames[lost]}; it now uses '
                '${_b.keys[lost]!.map(keyGlyph).join(' ')}',
    );
  }

  Future<void> _capturePad(PadVerb v) async {
    final b = await showDialog<GamepadButton>(
      context: context,
      builder: (ctx) {
        _pad.onCapture = (b) {
          _pad.onCapture = null;
          Navigator.of(ctx).pop(b);
        };
        return _CaptureDialog(
          prompt: 'Press a pad button for ${kPadVerbNames[v]}',
        );
      },
    ).whenComplete(() => _pad.onCapture = null);
    if (b == null) return;
    PadVerb? lost;
    final ok = _b.rebindPad(v, b, swapped: (o) => lost = o);
    await _changed(
      !ok
          ? 'The D-pad always moves and aims'
          : lost == null
          ? null
          : '${padGlyph(b)} moved from ${kPadVerbNames[lost]}',
    );
  }

  Widget _rebindRow(
    String name,
    List<String> labels,
    ControlGlyphKind kind,
    String keyId,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        GroveText(
          name,
          style: const TextStyle(fontSize: 13, color: Color(0xFFF2E8D5)),
        ),
        _cell(labels, kind),
        Semantics(
          container: true,
          button: true,
          label: 'Change $name',
          excludeSemantics: true,
          onTap: onTap,
          child: TextButton(
            key: ValueKey(keyId),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onTap,
            child: const GroveText('Change'),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rows = controlRows(_b);
    return Scaffold(
      backgroundColor: const Color(0xFF141420),
      appBar: AppBar(
        backgroundColor: const Color(0xFF141420),
        foregroundColor: const Color(0xFFF2E8D5),
        title: const GroveText('Controls'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final r in rows)
              Padding(
                key: ValueKey('controls-row-${r.verb}'),
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GroveText(
                      r.verb,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFFF2E8D5),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const GroveText('Touch', style: _head),
                            const SizedBox(width: 4),
                            _cell(r.touch, ControlGlyphKind.touch),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const GroveText('Keys', style: _head),
                            const SizedBox(width: 4),
                            _cell(r.keys, ControlGlyphKind.key),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const GroveText('Pad', style: _head),
                            const SizedBox(width: 4),
                            _cell(r.pad, ControlGlyphKind.pad),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            const Divider(color: Color(0xFF3A3A52)),
            const GroveText('Change keyboard keys', style: _head),
            const SizedBox(height: 6),
            for (final v in KeyVerb.values)
              _rebindRow(
                kKeyVerbNames[v]!,
                [for (final k in _b.keys[v]!) keyGlyph(k)],
                ControlGlyphKind.key,
                'rebind-key-${v.name}',
                () => _captureKey(v),
              ),
            const SizedBox(height: 6),
            const GroveText('Change pad buttons', style: _head),
            const SizedBox(height: 6),
            for (final v in PadVerb.values)
              _rebindRow(
                kPadVerbNames[v]!,
                [for (final b in _b.pad[v]!) padGlyph(b)],
                ControlGlyphKind.pad,
                'rebind-pad-${v.name}',
                () => _capturePad(v),
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const ValueKey('rebind-restore'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () {
                  _b.restoreDefaults();
                  _changed('Default controls restored');
                },
                child: const GroveText('Restore defaults'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Waits for one key (keyboard) or, via GamepadCore.onCapture, one pad
/// button. Cancel closes without changing anything.
class _CaptureDialog extends StatelessWidget {
  final String prompt;
  final void Function(LogicalKeyboardKey)? onKey;
  const _CaptureDialog({required this.prompt, this.onKey});

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (node, e) {
      if (onKey != null && e is KeyDownEvent) {
        onKey!(e.logicalKey);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: AlertDialog(
      key: const ValueKey('rebind-capture'),
      backgroundColor: const Color(0xFF141420),
      content: GroveText(
        prompt,
        style: const TextStyle(color: Color(0xFFF2E8D5)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const GroveText('Cancel'),
        ),
      ],
    ),
  );
}
