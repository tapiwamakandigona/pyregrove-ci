// ui/settings_screen.dart — music/sfx volume sliders (persisted via
// SettingsStore) and a confirm-guarded reset-save. Credits live on their own
// screen; this links to it too (license requirement: reachable in-app).
import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/audio_service.dart';
import '../audio/settings.dart';
import '../core/save.dart';
import '../l10n/language.dart';
import '../telemetry/telemetry_service.dart';
import 'app_state.dart';
import 'controls_layout_screen.dart';
import 'credits_screen.dart';
import 'more_games.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// The assisted style the switch returns to after Classic (P1-02-AK).
  String _lastAssistStyle = 'forgiving';

  @override
  Widget build(BuildContext context) {
    final audio = AudioService.instance;
    final settings = audio?.settings;
    return Scaffold(
      backgroundColor: const Color(0xFF141420),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const GroveText(
          'SETTINGS',
          style: TextStyle(
            fontFamily: 'Cinzel',
            color: Color(0xFFE8A33D),
            fontWeight: FontWeight.bold,
            letterSpacing: 3,
          ),
        ),
        actions: [
          IconButton(
            key: const Key('open-language-picker'),
            tooltip: gt(context, 'Language'),
            icon: const Icon(Icons.language, color: Color(0xFFE8A33D)),
            onPressed: () => showGroveLanguage(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        children: [
          // Stage 2 (owner-directed 2026-07-25): difficulty. Scales enemy
          // behaviour (speed / reaction windows / detection) + one heart of
          // slack on Easy. Never enemy hp/damage — no cheap stat walls.
          const Padding(
            padding: EdgeInsets.only(left: 16, top: 8, bottom: 4),
            child: GroveText(
              'DIFFICULTY',
              style: TextStyle(
                color: Color(0xFFE8A33D),
                fontSize: 12,
                letterSpacing: 2,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: SegmentedButton<String>(
              // Tight padding + showSelectedIcon: false — at 390px-wide
              // phones the default checkmark + padding wrapped "Medium"
              // onto two lines.
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                foregroundColor: Colors.white54,
                selectedForegroundColor: Colors.black,
                selectedBackgroundColor: const Color(0xFFE8A33D),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                textStyle: const TextStyle(fontSize: 13),
              ),
              segments: const [
                ButtonSegment(value: 'easy', label: GroveText('Easy')),
                ButtonSegment(value: 'medium', label: GroveText('Medium')),
                ButtonSegment(value: 'hard', label: GroveText('Hard')),
              ],
              selected: {AppState.save.difficulty},
              onSelectionChanged: (sel) {
                setState(() => AppState.save.difficulty = sel.first);
                AudioService.instance?.playSfx('ui_tap');
                unawaited(AppState.persist());
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 16, top: 2, bottom: 8),
            child: GroveText(
              'Enemies think faster and reach farther on Hard. '
              'Easy adds a heart of slack.',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ),
          const Divider(color: Colors.white12, height: 32),
          SwitchListTile(
            title: const GroveText(
              'Forgiving jumps',
              style: TextStyle(color: Colors.white),
            ),
            subtitle: const GroveText(
              'Full-height taps, easier double jumps and a gentler fall. '
              'Turn off for classic hold-to-jump controls. '
              'Applies at the next level.',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            activeThumbColor: const Color(0xFFE8A33D),
            value: AppState.save.forgivingJumps,
            onChanged: (value) {
              setState(() {
                if (!value && AppState.save.moveStyle != 'classic') {
                  _lastAssistStyle = AppState.save.moveStyle;
                }
                AppState.save.moveStyle = value ? _lastAssistStyle : 'classic';
              });
              unawaited(AppState.persist());
            },
          ),
          // P1-02-AK: which assisted feel. Classic is the switch above off.
          if (AppState.save.forgivingJumps) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: SegmentedButton<String>(
                key: const Key('move-style'),
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  foregroundColor: Colors.white54,
                  selectedForegroundColor: Colors.black,
                  selectedBackgroundColor: const Color(0xFFE8A33D),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  textStyle: const TextStyle(fontSize: 13),
                ),
                segments: const [
                  ButtonSegment(
                    value: 'forgiving',
                    label: GroveText('Forgiving'),
                  ),
                  ButtonSegment(value: 'steady', label: GroveText('Steady')),
                ],
                selected: {AppState.save.moveStyle},
                onSelectionChanged: (sel) {
                  setState(() => AppState.save.moveStyle = sel.first);
                  AudioService.instance?.playSfx('ui_tap');
                  unawaited(AppState.persist());
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 16, top: 2, bottom: 8),
              child: GroveText(
                AppState.save.moveStyle == 'steady'
                    ? 'Steady: every jump the same height, a slower fall, '
                          'longer ledge grace and a short, fast dash.'
                    : 'Forgiving: an early second tap waits for the top of '
                          'the jump.',
                style: const TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ),
          ],
          if (settings != null) ...[
            _SliderTile(
              label: 'Music',
              value: settings.musicVolume,
              onChanged: (v) {
                setState(() => settings.musicVolume = v);
                audio!.applySettings();
              },
              onChangeEnd: (_) => SettingsStore.save(settings),
            ),
            _SliderTile(
              label: 'Sound effects',
              value: settings.sfxVolume,
              onChanged: (v) => setState(() => settings.sfxVolume = v),
              onChangeEnd: (v) {
                audio!.playSfx('ui_tap');
                SettingsStore.save(settings);
              },
            ),
            SwitchListTile(
              title: const GroveText(
                'Haptics',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const GroveText(
                'Vibrate on hits and boss beats',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              activeThumbColor: const Color(0xFFE8A33D),
              value: settings.haptics,
              onChanged: (v) {
                setState(() => settings.haptics = v);
                if (v) HapticFeedback.mediumImpact(); // instant preview
                SettingsStore.save(settings);
              },
            ),
            SwitchListTile(
              title: const GroveText(
                'Screen shake',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const GroveText(
                'Camera kick on hits and boss beats',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              activeThumbColor: const Color(0xFFE8A33D),
              value: settings.screenShake,
              onChanged: (v) {
                setState(() => settings.screenShake = v);
                AudioService.instance?.playSfx('ui_tap');
                unawaited(SettingsStore.save(settings));
              },
            ),
            SwitchListTile(
              title: const GroveText(
                'Fill screen',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const GroveText(
                'Use the whole width of wide phones',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              activeThumbColor: const Color(0xFFE8A33D),
              value: settings.fillScreen,
              onChanged: (v) {
                setState(() => settings.fillScreen = v);
                AudioService.instance?.playSfx('ui_tap');
                unawaited(SettingsStore.save(settings));
              },
            ),
            ListTile(
              title: const GroveText(
                'Control size',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const GroveText(
                'Touch buttons; applies at the next level',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              trailing: SegmentedButton<double>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  selectedForegroundColor: Colors.black,
                  selectedBackgroundColor: const Color(0xFFE8A33D),
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(value: 0.85, label: GroveText('Small')),
                  ButtonSegment(value: 1.0, label: GroveText('Normal')),
                  ButtonSegment(value: 1.2, label: GroveText('Large')),
                ],
                selected: {nearestControlScale(settings.controlScale)},
                onSelectionChanged: (sel) {
                  setState(() => settings.controlScale = sel.first);
                  AudioService.instance?.playSfx('ui_tap');
                  unawaited(SettingsStore.save(settings));
                },
              ),
            ),
            SwitchListTile(
              title: const GroveText(
                'Swap control sides',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const GroveText(
                'Move-pad on the right, action buttons on the left; '
                'applies at the next level',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              activeThumbColor: const Color(0xFFE8A33D),
              value: settings.mirrorControls,
              onChanged: (v) {
                setState(() => settings.mirrorControls = v);
                AudioService.instance?.playSfx('ui_tap');
                unawaited(SettingsStore.save(settings));
              },
            ),
            ListTile(
              title: const GroveText(
                'Control height',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const GroveText(
                'Lift the buttons off the bottom edge; applies at the next '
                'level',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              trailing: SegmentedButton<double>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  selectedForegroundColor: Colors.black,
                  selectedBackgroundColor: const Color(0xFFE8A33D),
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(value: 0.0, label: GroveText('Flush')),
                  ButtonSegment(value: 14.0, label: GroveText('Raised')),
                  ButtonSegment(value: 28.0, label: GroveText('High')),
                ],
                selected: {nearestControlLift(settings.controlLift)},
                onSelectionChanged: (sel) {
                  setState(() => settings.controlLift = sel.first);
                  AudioService.instance?.playSfx('ui_tap');
                  unawaited(SettingsStore.save(settings));
                },
              ),
            ),
            // P1-09-AK: joystick instead of the arrows.
            SwitchListTile(
              key: const Key('touch-joystick'),
              title: const GroveText(
                'Joystick',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const GroveText(
                'A thumb stick instead of the arrows; it also aims the dash '
                'in 8 directions. Applies at the next level',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              activeThumbColor: const Color(0xFFE8A33D),
              value: settings.touchJoystick,
              onChanged: (v) {
                setState(() => settings.touchJoystick = v);
                AudioService.instance?.playSfx('ui_tap');
                unawaited(SettingsStore.save(settings));
              },
            ),
            // P1-08-AK: free placement and size for every touch button.
            ListTile(
              key: const Key('open-controls-layout'),
              title: const GroveText(
                'Move and resize buttons',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const GroveText(
                'Put each touch button where your thumbs rest; applies at '
                'the next level',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              trailing: const Icon(Icons.open_with, color: Colors.white54),
              onTap: () {
                AudioService.instance?.playSfx('ui_tap');
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ControlsLayoutScreen(),
                  ),
                );
              },
            ),
          ] else
            const ListTile(
              title: GroveText(
                'Audio unavailable',
                style: TextStyle(color: Colors.white38),
              ),
            ),
          const Divider(color: Colors.white12, height: 32),
          SwitchListTile(
            title: const Text(
              'Gameplay analytics',
              style: TextStyle(color: Colors.white),
            ),
            subtitle: const Text(
              'Anonymous level/settings stats to help improve the game. '
              'Off by default; no personal data ever.',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
            activeThumbColor: const Color(0xFFE8A33D),
            value: TelemetryService.instance.analyticsConsented,
            onChanged: (v) {
              TelemetryService.instance.logEvent('settings_changed', {
                'setting': 'analytics_consent',
                'value': '$v',
              });
              TelemetryService.instance.setAnalyticsConsent(v);
              setState(() {});
            },
          ),
          const Divider(color: Colors.white12, height: 32),
          ListTile(
            leading: const Icon(Icons.menu_book, color: Color(0xFFE8A33D)),
            title: const GroveText(
              'Credits & Licenses',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const CreditsScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.delete_forever, color: Colors.redAccent),
            title: const Text(
              'Reset save',
              style: TextStyle(color: Colors.redAccent),
            ),
            subtitle: const Text(
              'Erases coins, purchases and level progress',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
            onTap: _confirmReset,
          ),
          // Owner directive 2026-09-05b: one quiet row for the other Tsoro
          // Studios games, at the very bottom.
          const MoreFromTsoro(),
        ],
      ),
    );
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        title: const Text('Reset save?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'All coins, feathers, purchases and level progress will be '
          'erased. This cannot be undone.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('RESET'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    AppState.save = SaveData();
    unawaited(AppState.persist()); // atomic write; UI must not block on disk
    setState(() {});
    AudioService.instance?.playSfx('ui_tap');
  }
}

class _SliderTile extends StatelessWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  const _SliderTile({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 120,
          child: GroveText(
            label,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(0.0, 1.0),
            activeColor: const Color(0xFFE8A33D),
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '${(value * 100).round()}%',
            style: const TextStyle(color: Colors.white38, fontSize: 12),
          ),
        ),
      ],
    );
  }
}
