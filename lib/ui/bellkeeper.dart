import 'dart:ui' as ui;
import 'package:flame/flame.dart';
import 'dart:math' as m;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../audio/audio_service.dart';
import '../telemetry/telemetry_service.dart';

import 'bell_routes.dart';
import 'app_state.dart';
import '../game/gamepad_input.dart';
import '../game/input_bindings.dart';

const looks = ['Rose ash', 'Moonweave', 'Sunbird & Pip', 'Orchid & Pip'];
const pigments = [0xffed465d, 0xff50eadb, 0xffffab35, 0xffba83ff];

class Bellkeeper extends StatefulWidget {
  const Bellkeeper({super.key, this.gallery = false, this.onSample});

  /// Optional read-only diagnostics for the browser test harness.
  final void Function(Map<String, num>)? onSample;
  final bool gallery;
  @override
  State<Bellkeeper> createState() => _BellkeeperState();
}

class _BellkeeperState extends State<Bellkeeper>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int chapter = 0, cleared = 0, reward = 0, chain = 0;
  bool chart = false, pipSaved = false, whistleSaved = false;
  double tide = -55,
      combo = 0,
      sparks = 0,
      sparkX = 0,
      sparkY = 0,
      strikeQueue = 0;
  bool dawn = false;
  int calls = 0;
  double sunrise = 0;
  double get nextBell => calls == 0 ? 2270 : 690;
  int get missing => route.signals.asMap().keys.firstWhere(
    (i) => !lit.contains(i),
    orElse: () => 0,
  );
  String get hint {
    if (dawn) {
      return calls == 2
          ? '← Bring Finn home'
          : '← Strike bell ${calls + 1} with Cut';
    }
    if (beyond) {
      return springRoute
          ? 'Spring launch  ·  Dash in air'
          : 'Cut to reflect  ·  Dash to break';
    }
    if (gatesOpen && route.signals.isNotEmpty && !arena) {
      return fight ? 'Reach the guardian →' : 'Reach the far bank →';
    }
    if (!gatesOpen && x > route.signals[missing].$1 + 25) {
      return '← Back to ${chapter == 1
          ? "moth"
          : chapter == 2
          ? "seal"
          : "root"} ${missing + 1}';
    }
    return route.objective;
  }

  void returnHome(double dt) {
    sunrise += dt;
    if (calls < 2) {
      if (x < nextBell - 26) {
        x = nextBell - 26;
        vx = 0;
      }
      if ((x - nextBell).abs() < 33 && slam > .12) {
        burst(nextBell, 135);
        calls++;
        sound(calls == 1 ? 'feather' : 'secret');
        say(
          calls == 1
              ? (pipSaved
                    ? 'Pip: I have the last family. Keep ringing!'
                    : 'Finn: There! They heard us. Ring again!')
              : 'Mara: Two rings. Come home.',
        );
      }
    } else if (x < 84) {
      complete();
    }
  }

  final lit = <int>{};
  final bindings =
      AudioService.instance?.settings.bindings ?? InputBindings.defaults();
  BellRoute get route => expandedRoutes[chapter];
  Crossing get crossing => crossings[chapter];
  final art = <String, ui.Image>{};
  Future<void> preload() async {
    await Future.wait(
      [
        for (final kind in ['forest', 'cave'])
          for (final layer in ['back', 'middle', 'front', 'lights'])
            'bg/${kind}_$layer',
        for (final prop in [
          'platform',
          'rock',
          'bush',
          'shrooms',
          'tree',
          'campfire_lit',
          'spring',
        ])
          'props/$prop',
        'fx/fire',
        'enemies/slag_hound',
        'enemies/ashbat',
        'enemies/soot_creeper',
        'enemies/pyre_wisp',
      ].map((key) async {
        try {
          final image = await Flame.images.load('$key.png');
          if (mounted) art[key] = image;
        } catch (_) {
          /* Procedural fallback when an image cannot be decoded. */
        }
      }),
    );
  }

  double checkpoint = 42,
      boltX = 0,
      boltY = 0,
      boltV = 0,
      reload = 1,
      parry = 0,
      launch = 0;
  bool counter = false, broken = false;
  final records = List.filled(5, 0);
  double aftershock = -100;
  bool get armored => chapter == 2 && phase > cycle - .65;
  bool get highPulse => chapter == 4 && boss <= 3;

  final crests = <int>{};
  bool get beyond => x > (fight ? 1050 : 1390) && !arena && !dawn;
  bool get springRoute => chapter == 1 || chapter == 3;
  bool get readyCut => slam > .196;
  void counterHit() {
    parry = .55;
    cool = 0;
    counter = fight;
    if (!fight) {
      hp = m.min(5, hp + 1);
    }
    freeze = .045;
    sound('block');
    burst(x, y - 12);
  }

  void crossingStep(double dt) {
    if (arena || dawn) return;
    if (checkpoint == 42 && beyond) {
      checkpoint = fight ? 1090 : 1420;
      hp = m.min(5, hp + 2);
      say(crossing.line);
      sound('chest_open');
    }
    if (checkpoint < 1980 && x >= 1980) {
      checkpoint = 1980;
      hp = m.min(5, hp + 1);
      sound('heal');
    }
    for (int i = 0; i < 3; i++) {
      final (cx, cy) = crossing.crests[i];
      if (!crests.contains(i) && (x - cx).abs() < 17 && (y - cy).abs() < 23) {
        crests.add(i);
        sound('feather');
        burst(cx.toDouble(), cy - 12.0);
        if (crests.length == 3) {
          hp = m.min(5, hp + 1);
          counter = fight;
          say(
            fight
                ? 'Three sparks! Next boss hit doubled.'
                : 'Three sparks! +1 heart, up to five.',
          );
        }
      }
    }
    if (springRoute && ground && launch <= 0) {
      for (final pad in crossing.ledges.where((p) => p.$3 >= 128)) {
        if (y == pad.$3 && (x - pad.$2 + 12).abs() < 10) {
          launch = .32;
          vy = -366;
          ground = false;
          grace = 0;
          queue = 0;
          sound('double_jump');
        }
      }
    }
    final guard = crossing.sentry;
    if (broken) return;
    if ((x - guard).abs() < 24 && (dash > 0 || slam > .15) && y > 126) {
      broken = true;
      boltV = 0;
      burst(guard.toDouble(), 142);
      sound('enemy_death');
      return;
    }
    if (boltV == 0) {
      if ((x - guard).abs() > 215) return;
      reload -= dt;
      if (reload <= 0) {
        boltX = guard.toDouble();
        boltY = 152;
        boltV = x < guard ? -139 : 139;
        reload = 1.45;
        sound('swing2');
      }
    } else {
      boltX += dt * boltV;
      if ((boltX - guard).abs() > 253) boltV = 0;
      if ((boltX - x).abs() < 21 && y > 133) {
        if (readyCut) {
          counterHit();
          broken = true;
          boltV = 0;
          say(
            fight
                ? 'Reflected! Next boss hit doubled.'
                : 'Reflected! Dash ready. +1 heart, up to five.',
          );
        } else if ((boltX - x).abs() < 10) {
          damage();
          boltV = 0;
        }
      }
    }
  }

  bool get fight => route.guardian.isNotEmpty;
  bool get gatesOpen => lit.length == route.signals.length;
  int get strength => switch (chapter) {
    0 => secret ? 3 : 4,
    2 => 5,
    _ => whistleSaved ? 5 : 6,
  };
  int height(int e) => e > 1100
      ? route.perches.where((p) => p.$1 <= e && e <= p.$2).firstOrNull?.$3 ??
            165
      : chapter == 0
      ? (e == 441 ? 128 : 165)
      : chapter == 1
      ? (130 + 23 * m.sin(time * 3 + e)).round()
      : route.perches.where((p) => p.$1 <= e && e <= p.$2).firstOrNull?.$3 ??
            165;
  double get surge => chapter == 2 ? m.max(0.0, m.sin(time * 3)) * 26 : 0;
  void burst(double a, double b) {
    sparks = .29;
    sparkX = a;
    sparkY = b;
  }

  void complete() {
    won = true;
    reward = 0;
    holds.clear();
    sound('victory');
    if (chapter == 0) {
      pipSaved = rescue;
      whistleSaved = secret;
      if (!earned) {
        TelemetryService.instance.logEvent('bell_first_clear', {
          'rescued': rescue ? 1 : 0,
          'secret': secret ? 1 : 0,
        });
        prefs?.setBool('bell.clear', true);
        earned = true;
      }
      if (prefs?.getInt('bell.look') == null) {
        look = 1;
        prefs?.setInt('bell.look', 1);
      }
    }
    if (AppState.isReady) {
      final save = AppState.save;
      records[chapter] = m.max(records[chapter], crests.length);
      save.bellSparks = List.of(records);
      save.bellPip = pipSaved;
      save.bellWhistle = whistleSaved;
      if (chapter >= save.bellChapters) {
        reward = chapter == 4 ? 100 : 40;
        save.coins += reward;
        save.bellChapters = chapter + 1;
      }
      AppState.persist();
    }
    cleared = m.max(cleared, chapter + 1);
  }

  void enter(int index) {
    if (index > cleared || index >= routes.length) return;
    chapter = index;
    chart = false;
    replay(index == 4 && !pipSaved);
    say(route.opening);
  }

  void padInput() {
    final pad = GamepadInput.instance.core;
    if (!pad.seen || widget.gallery || chart) return;
    final frame = pad.frame(pad.takeEdges());
    if (frame.pausePressed && !won) pause();
    if (paused || won) return;
    holds.remove('pad');
    if (frame.dirX.abs() > .25) {
      holds['pad'] = frame.dirX < 0 ? 'left' : 'right';
    }
    if (frame.jumpPressed) press('padAction', 'jump');
    if (frame.attackPressed) press('padAction', 'strike');
    if (frame.rollPressed) press('padAction', 'dash');
    holds.remove('padAction');
  }

  late final Ticker ticker;
  final holds = <Object, String>{};
  final slain = <int>{};
  SharedPreferences? prefs;
  bool ready = false,
      paused = false,
      won = false,
      earned = false,
      secret = false,
      rescue = false,
      arena = false,
      ground = true,
      echo = false,
      airStep = true;
  int hp = 5, boss = 4, dir = 1, look = 0;
  double time = 0,
      x = 42,
      y = 165,
      vy = 0,
      vx = 0,
      cam = 0,
      dash = 0,
      cool = 0,
      hurt = 0,
      grace = .1,
      queue = 0,
      slam = 0,
      freeze = 0,
      flash = 0,
      clock = 0,
      wave = -100,
      land = 0,
      notice = 4;
  String line = 'Mara: Finn? Two rings means come home.';
  Duration last = Duration.zero;
  bool get galleryMode => widget.gallery;
  double tollX = 0, tollTime = 0;
  bool blocked = false;
  int waveDir = -1;
  double get bx =>
      1800 +
      (chapter == 4
          ? 1250 + 108 * m.sin(clock * 1.45)
          : chapter == 2
          ? 1280 + 68 * m.sin(clock * 1.24)
          : 1320 + 35 * m.sin(clock * 1.7));
  double get cycle => boss <= 2 ? 1.65 : 2.25;
  double get phase => clock % cycle;
  void sound(String id) {
    AudioService.instance?.playSfx(id);
  }

  void say(String s) {
    line = s;
    notice = 3.1;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = createTicker(tick)..start();
    preload();
    load();
  }

  Future<void> load() async {
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {}
    if (!mounted) return;
    earned = prefs?.getBool('bell.clear') ?? false;
    if (AppState.isReady) {
      final save = AppState.save;
      cleared = save.bellChapters;
      for (int i = 0; i < 5; i++) {
        records[i] = save.bellSparks[i];
      }
      pipSaved = save.bellPip;
      whistleSaved = save.bellWhistle;
    }
    if (earned && cleared == 0) {
      cleared = 1;
      if (AppState.isReady) {
        AppState.save.bellChapters = 1;
        AppState.persist();
      }
    }
    earned = cleared > 0;
    chart = earned && !widget.gallery;
    look = widget.gallery
        ? 2
        : earned
        ? (prefs?.getInt('bell.look') ?? 1).clamp(0, 1)
        : 0;
    ready = true;
    if (widget.gallery) {
      preview();
    } else if (!chart) {
      AudioService.instance?.playMusic("combat");
    }
  }

  void preview() =>
      TelemetryService.instance.logEvent('bell_preview', {'look': look});
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        !widget.gallery &&
        !chart &&
        !won) {
      holds.clear();
      setState(() {
        paused = true;
      });
    }
  }

  @override
  void dispose() {
    ticker.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void press(Object id, String key) {
    if (chart || paused || won || widget.gallery || !ready) return;
    holds[id] = key;
    if (key == 'jump') queue = .14;
    if (key == 'dash' && cool <= 0) {
      dir = axis == 0 ? dir : axis;
      dash = .16;
      cool = .52;
      vy = 0;
      sound('swing2');
    }
    if (key == 'strike' && slam > 0 && slam < .13) strikeQueue = .14;
    if (key == 'strike' && slam <= 0) {
      chain = combo > 0 ? (chain + 1) % 3 : 0;
      combo = .74;

      slam = .32;
      sound('swing${chain + 1}');
    }
  }

  int get axis =>
      (holds.containsValue('right') ? 1 : 0) -
      (holds.containsValue('left') ? 1 : 0);
  void tick(Duration now) {
    var dt = ((now - last).inMicroseconds / 1e6).clamp(0.0, .08);
    last = now;
    if (ready) padInput();
    if (widget.onSample != null) {
      widget.onSample!({
        'x': x,
        'y': y,
        'hp': hp,
        'boss': boss,
        'bx': bx,
        'lit': lit.length,
        'calls': calls,
        'dawn': dawn ? 1 : 0,
        'won': won ? 1 : 0,
        'chapter': chapter,
      });
    }
    if (!ready || paused) return;
    time += dt;
    while (dt > 0 && !widget.gallery && !won && !chart) {
      final step = m.min(dt, 1 / 100);
      update(step);
      dt -= step;
    }
    setState(() {});
  }

  void damage() {
    if (hurt > 0 || dash > 0) return;
    hurt = 1.25;
    hp--;
    sound('player_hit');
    vy = -115;
    vx = -dir * 100;
    ground = false;
    if (hp == 0) {
      hp = 5;
      x = arena ? 2910 : checkpoint;
      cam = (x - 141).clamp(0, 2850);
      boltV = 0;
      y = 165;
      vy = vx = 0;
      wave = aftershock = -100;
      tollTime = 0;
      blocked = false;
      clock = 0;
      boss = strength;
      if (!arena) {
        slain.clear();
        if (checkpoint == 42) rescue = chapter > 0 && pipSaved;
        tide = checkpoint - 130;
      }
      say(
        arena ? 'Through the wave. Cut the mask.' : 'Mara: One more try, Finn.',
      );
    }
  }

  void update(double dt) {
    if (freeze > 0) {
      freeze -= dt;
      return;
    }
    parry -= dt;
    launch -= dt;
    combo -= dt;
    sparks -= dt;
    strikeQueue -= dt;
    if (strikeQueue > 0 && slam <= 0) {
      strikeQueue = 0;
      press('buffer', 'strike');
      holds.remove('buffer');
    }
    if (chapter == 3 && (x > 70 || tide > -55)) {
      tide += dt * 87;
      if (x < tide) {
        x = checkpoint;
        cam = (x - 141).clamp(0, 2850);
        tide = x - 140;
        hp = 5;
        y = 165;
        vx = vy = 0;
        boltV = 0;
        say('Finn: Dash between the vents!');
        return;
      }
    }
    cool -= dt;
    dash -= dt;
    slam -= dt;
    hurt -= dt;
    flash -= dt;
    land -= dt;
    if (y >= 84) {
      notice -= dt;
    }
    if (ground) {
      grace = .11;
      airStep = true;
    } else {
      grace -= dt;
    }
    if (queue > 0 && (grace > 0 || echo && airStep) && dash <= 0) {
      if (grace <= 0) airStep = false;
      queue = grace = 0;
      ground = false;
      vy = -268;
      sound('jump');
    }
    queue -= dt;
    if (dash <= 0) {
      vx = vx.clamp(-140, 140);
      if (axis != 0) dir = axis;
      vx +=
          (axis * (dawn ? 189 : 123) - vx) * m.min(1, dt * (ground ? 32 : 18));
      vy += dt * (vy.abs() < 48 ? 525 : 720);
    } else {
      vx = 405.0 * dir;
      vy = 0;
    }
    x = (x + vx * dt).clamp(arena ? 2862.0 : 12.0, 3235.0);
    final old = y;
    y += vy * dt;
    double floor = 165;
    for (final (l, r, h) in route.perches) {
      if (x >= l - 4 && x <= r + 4 && old <= h && vy >= 0) {
        floor = m.min(floor, h.toDouble());
      }
    }
    if (y >= floor && vy >= 0) {
      if (!ground && vy > 95) {
        land = .14;
        sound('land');
      }
      ground = true;
      y = floor;
      vy = 0;
    } else {
      ground = false;
    }
    cam += ((x - 141 + dir * 18).clamp(0, 2850) - cam) * dt * 7;
    if (dawn) {
      returnHome(dt);
      return;
    }
    crossingStep(dt);
    final cutting = slam > .15;
    for (final (l, r) in route.hazards) {
      if (x > l && x < r && y > 156 - surge) damage();
    }
    for (final e in route.enemies) {
      if (slain.contains(e)) continue;
      final dx = foe(e) - x;
      final high = height(e);
      if ((y - high).abs() > 19) continue;
      if (e > 1100 && dx.abs() < 17 && vy > 40 && y < high - 4) {
        slain.add(e);
        vy = -236;
        grace = 0;
        ground = false;
        airStep = true;
        cool = 0;
        burst(x, y);
        sound('double_jump');
        continue;
      }
      if (dx.abs() < 17 && dash > 0 ||
          cutting &&
              dx.abs() < (chain == 2 ? 46 : 34) &&
              dx * dir >= 0 &&
              e != 180) {
        slain.add(e);
        burst(foe(e), high - 10.0);
        freeze = .055;
        sound('enemy_death');
        if (e == 180) say('A fox calls: The bell stole his voice!');
      } else if (dx.abs() < 13) {
        damage();
      }
    }
    if (chapter == 0 && !secret && x > 665 && x < 749 && y <= 70) {
      secret = true;
      sound('secret');
      say('Finn’s whistle! The low note breaks brass.');
      if (earned) TelemetryService.instance.logEvent('bell_secret_replay');
    }
    if (chapter == 0 && !rescue && (x - 610).abs() < 33 && y > 139 && cutting) {
      rescue = true;
      sound('chest_open');
      say('Pip: I’ll catch its first cry. Go!');
    }
    for (int i = 0; i < route.signals.length; i++) {
      final (sx, sy) = route.signals[i];
      if (lit.contains(i) || chapter == 4 && lit.length != i) continue;
      if ((x - sx).abs() < 22 &&
          (y - sy).abs() < 22 &&
          (chapter != 2 || cutting)) {
        lit.add(i);
        burst(sx.toDouble(), sy - 12.0);
        sound(gatesOpen ? 'secret' : 'coin');
        say(
          gatesOpen
              ? (fight
                    ? 'The seal breaks. Cross the lanterns.'
                    : 'Nell: Bring them to the far bank!')
              : route.objective,
        );
      }
    }
    final gate = fight ? 1045.0 : 1385.0;
    if (!gatesOpen && x > gate) {
      x = gate;
      vx = 0;
      if (notice <= 0) say(hint);
    }
    if (!fight) {
      if (x > 3200) complete();
      return;
    }
    if (!arena && x > 2860) {
      arena = true;
      AudioService.instance?.playMusic('boss_combat');
      hp = 5;
      boss = strength;
      if (chapter > 0) {
        say(
          chapter == 2
              ? 'Smith: Dash through my hammer!'
              : whistleSaved
              ? 'Finn: Your whistle cracked the choir!'
              : 'Finn: One more song. Stay with me.',
        );
      } else {
        say(
          rescue
              ? 'Pip: I’ve got the first wave!'
              : '“Mara, come closer.” Finn never said my name.',
        );
      }
    }
    if (!arena) return;
    if (tollTime > 0) {
      tollTime -= dt;
      if (tollTime <= 0) {
        sound('block');
        if ((x - tollX).abs() < 25) damage();
      }
    }
    final before = phase;

    clock += dt;
    if (phase < before) {
      if (rescue && !blocked) {
        blocked = true;
        sound('block');
        say('Pip: Now! Strike the mask.');
      } else {
        waveDir = x < bx ? -1 : 1;
        wave = bx;
        if (highPulse) aftershock = bx - waveDir * 84;
        sound('block');
      }
    }
    if (aftershock > 2500 && aftershock < 3550) {
      aftershock += waveDir * dt * 248;
      if ((x - aftershock).abs() < 12 && y > 121 && y < 157) {
        damage();
      }
    }
    if (wave > 1000) wave += waveDir * dt * (chapter == 4 ? 248 : 195);
    if ((x - wave).abs() < 23 && y > 143 && readyCut) {
      counterHit();
      wave = -100;
    } else if ((x - wave).abs() < 13 && y > 143) {
      damage();
    }
    if (y > 103 &&
        (x - bx).abs() < 40 &&
        flash <= 0 &&
        (dash > 0 || cutting && (bx - x) * dir >= -6)) {
      if (armored && !counter && dash <= 0 && chain < 2) {
        burst(bx, 140);
        sound('block');
        flash = .19;
        vx = -dir * 110;
        say('Armour! Dash or finish a three-cut combo.');
        return;
      }
      burst(bx, 135);
      boss = m.max(0, boss - (counter ? 2 : 1));
      counter = false;
      if (boss == 2 ||
          boss == 1 ||
          chapter == 2 ||
          chapter == 4 && boss.isOdd) {
        tollX = x;
        tollTime = .62;
        sound('swing3');
        if (boss == 2) say('Mara: Move out of the light!');
      }

      flash = chain == 2 && slam > .15 ? 0.49 : .68;
      freeze = .075;
      sound('enemy_hit');
      if (boss == 0) {
        if (chapter == 4) {
          AudioService.instance?.playMusic('map');
          dawn = true;
          arena = false;
          dir = -1;
          holds.clear();
          vx = 0;
          hurt = tollTime = dash = 0;
          sound('boss_death');
          say('Finn: Two rings, remember? Back to the west!');
        } else {
          complete();
        }
      }
    } else if ((x - bx).abs() < 22 && flash <= 0 && phase > cycle - .3) {
      damage();
    }
  }

  double foe(int e) => e + 13 * m.sin(time * 2 + e);
  void replay(bool asEcho) {
    checkpoint = 42;
    crests.clear();
    parry = boltV = launch = 0;
    reload = 1;
    counter = broken = false;
    AudioService.instance?.playMusic(chapter == 2 ? 'cave_combat' : 'combat');
    dawn = false;
    calls = 0;
    sunrise = 0;
    lit.clear();
    tide = -55;
    combo = sparks = strikeQueue = 0;
    echo = asEcho;
    won = arena = secret = rescue = paused = false;
    rescue = chapter > 0 && pipSaved;
    secret = chapter > 0 && whistleSaved;
    slain.clear();
    holds.clear();
    x = 42;
    y = 165;
    hp = 5;
    dir = 1;
    boss = 4;
    wave = aftershock = -100;
    tollTime = 0;
    blocked = false;
    vx = vy = clock = cam = queue = hurt = flash = cool = dash = slam = freeze =
        0;
    ground = true;
    if (chapter > 0) {
      say(route.opening);
      return;
    }
    say(
      echo
          ? 'Finn’s echo: Jump twice. Find my whistle.'
          : 'Pip: Try the branches above my cage.',
    );
  }

  void pause() {
    setState(() {
      paused = !paused;
      holds.clear();
    });
  }

  Widget control(String key, IconData icon) {
    final lit = holds.containsValue(key);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => press(e.pointer, key),
      onPointerUp: (e) => holds.remove(e.pointer),
      onPointerCancel: (e) => holds.remove(e.pointer),
      child: Container(
        width: 36,
        height: 34,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: lit ? const Color(0xff795444) : const Color(0xff26213d),
          border: Border.all(color: const Color(0xff50405d)),
        ),
        child: Icon(
          icon,
          size: 20,
          color: key == 'dash' && cool > 0
              ? Colors.grey
              : const Color(0xffffdf9e),
        ),
      ),
    );
  }

  Widget button(String text, VoidCallback action) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xffffd482),
      minimumSize: const Size(36, 27),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
    ),
    onPressed: action,
    child: Text(text),
  );
  @override
  Widget build(BuildContext context) {
    const keys = {
      KeyVerb.left: 'left',
      KeyVerb.right: 'right',
      KeyVerb.jump: 'jump',
      KeyVerb.attack: 'strike',
      KeyVerb.dash: 'dash',
    };
    return Scaffold(
      backgroundColor: const Color(0xff100e20),
      body: SafeArea(
        child: Focus(
          autofocus: true,
          onKeyEvent: (_, e) {
            if (e is KeyUpEvent) holds.remove(e.physicalKey);
            if (e is KeyDownEvent) {
              if (bindings.keyIs(KeyVerb.pause, e.logicalKey) &&
                  !won &&
                  !chart &&
                  !widget.gallery) {
                pause();
                return KeyEventResult.handled;
              }
              for (final entry in keys.entries) {
                if (bindings.keyIs(entry.key, e.logicalKey)) {
                  press(e.physicalKey, entry.value);
                  return KeyEventResult.handled;
                }
              }
            }
            return KeyEventResult.ignored;
          },
          child: SizedBox.expand(
            child: FittedBox(
              child: SizedBox(
                width: 400,
                height: 225,
                child: Stack(
                  children: [
                    Positioned.fill(child: CustomPaint(painter: _Grove(this))),
                    Positioned(
                      top: 0,
                      right: 4,
                      child: button(
                        widget.gallery
                            ? 'Close'
                            : chart || paused || won
                            ? 'Leave'
                            : 'Ⅱ',
                        () {
                          if (widget.gallery || chart || paused || won) {
                            Navigator.pop(context);
                          } else {
                            pause();
                          }
                        },
                      ),
                    ),
                    if (chart)
                      Positioned.fill(
                        child: ColoredBox(
                          color: const Color(0xff111128),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const SizedBox(width: 45),
                                  const Text(
                                    'THE HOLLOW TOLL',
                                    style: TextStyle(
                                      fontSize: 12,
                                      letterSpacing: 2,
                                      color: Color(0xffffcf87),
                                    ),
                                  ),
                                  button('Leave', () => Navigator.pop(context)),
                                ],
                              ),
                              for (int i = 0; i < routes.length; i++)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 1,
                                  ),
                                  child: SizedBox(
                                    width: 295,
                                    height: 28,
                                    child: TextButton(
                                      style: TextButton.styleFrom(
                                        backgroundColor: Color(
                                          i == cleared
                                              ? 0xff493052
                                              : 0xff23213c,
                                        ),
                                        foregroundColor: Color(
                                          routes[i].accent,
                                        ),
                                        disabledForegroundColor: Colors.white38,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                      ),
                                      onPressed: i > cleared
                                          ? null
                                          : () => enter(i),
                                      child: Row(
                                        children: [
                                          Icon(
                                            i < cleared
                                                ? Icons.check_circle
                                                : i == cleared
                                                ? Icons.play_arrow
                                                : Icons.lock,
                                            size: 12,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              routes[i].name,
                                              style: const TextStyle(
                                                fontSize: 10,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Text(
                                            i < cleared
                                                ? 'Replay  ${records[i]}/3'
                                                : i == cleared
                                                ? 'Continue'
                                                : '',
                                            style: const TextStyle(fontSize: 9),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              Text(
                                '${pipSaved ? "Pip freed" : "Pip waiting"}   ·   ${whistleSaved ? "Whistle found" : "Whistle missing"}    /    Replay I to change the ending',
                                style: const TextStyle(
                                  fontSize: 8,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (widget.gallery) ...[
                      const Positioned(
                        top: 20,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Text(
                            'BELLKEEPER   /   FITTING ROOM',
                            style: TextStyle(fontSize: 12, letterSpacing: 2),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 4,
                        left: 0,
                        right: 0,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            button('◀ Back', () {
                              look = (look + 3) % 4;
                              preview();
                            }),
                            button(
                              look > 1
                                  ? 'Preview only'
                                  : look == 1 && !earned
                                  ? 'Defeat the Hollow Toll'
                                  : 'Equip for chapter',
                              () {
                                if (look < 2 && (look == 0 || earned)) {
                                  prefs?.setInt('bell.look', look);
                                  Navigator.pop(context);
                                }
                              },
                            ),
                            button('Next ▶', () {
                              look = (look + 1) % 4;
                              preview();
                            }),
                          ],
                        ),
                      ),
                    ] else if (won || paused)
                      Center(
                        child: Container(
                          color: const Color(0xf2141027),
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                won
                                    ? (chapter == 0
                                          ? 'MOONWEAVE   /   EARNED'
                                          : chapter == 4
                                          ? 'THE GROVE   /   DAWN'
                                          : route.name)
                                    : 'THE HOLLOW TOLL',
                                style: const TextStyle(
                                  color: Color(0xffffcb79),
                                  fontSize: 13,
                                  letterSpacing: 2,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                won
                                    ? chapter == 4
                                          ? (pipSaved
                                                ? 'Pip led them out. Finn takes Mara’s hand.'
                                                : 'Finn’s echo leads the last family to safety.')
                                          : chapter > 0
                                          ? route.closing
                                          : (rescue
                                                ? 'Pip: I heard Finn under the roots. He’s alive.'
                                                : 'Pip, from the cage: You heard me too, Mara.')
                                    : 'Move   ← →    /    Dash   »    Cut   ϟ    Jump   ↑',
                                style: const TextStyle(fontSize: 10),
                              ),
                              Text(
                                won
                                    ? chapter == 4
                                          ? (whistleSaved
                                                ? 'His whistle answers hers. Two notes. Home.'
                                                : 'They hum the part they lost. Two notes. Home.')
                                          : chapter > 0
                                          ? routes[chapter + 1].opening
                                          : (secret
                                                ? 'His whistle answers. Three notes this time.'
                                                : 'A whistle glints in the branches above Pip.')
                                    : route.objective,
                                style: const TextStyle(fontSize: 9),
                              ),
                              if (won && reward > 0)
                                Text(
                                  '+$reward coins    ·    Ember Shop',
                                  style: const TextStyle(
                                    fontSize: 9,
                                    color: Color(0xffffc65b),
                                  ),
                                ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  button('Chapters', () {
                                    setState(() {
                                      chart = true;
                                      paused = false;
                                      holds.clear();
                                    });
                                  }),
                                  if (won && chapter < 4)
                                    button(
                                      'Continue →',
                                      () => enter(chapter + 1),
                                    ),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: won
                                    ? [
                                        button(
                                          'Replay · Mara',
                                          () => replay(false),
                                        ),
                                        button(
                                          'Echo · jump twice',
                                          () => replay(true),
                                        ),
                                      ]
                                    : [
                                        button('Resume', pause),
                                        if (earned)
                                          button(
                                            'Restart as Echo',
                                            () => replay(true),
                                          ),
                                      ],
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      if (notice > 0 && y >= 84)
                        Positioned(
                          top: 24,
                          left: 20,
                          right: 20,
                          child: GestureDetector(
                            onTap: () => notice = 0,
                            child: Center(
                              child: Container(
                                color: const Color(0xdd19162e),
                                padding: const EdgeInsets.all(4),
                                child: Text(
                                  '$line  ›',
                                  style: const TextStyle(
                                    fontSize: 9,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        left: 7,
                        right: 7,
                        bottom: 5,
                        child: Row(
                          children: [
                            control('left', Icons.arrow_back),
                            control('right', Icons.arrow_forward),
                            const Spacer(),
                            control('dash', Icons.double_arrow),
                            control('strike', Icons.flash_on),
                            control('jump', Icons.keyboard_double_arrow_up),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Grove extends CustomPainter {
  final _BellkeeperState g;
  _Grove(this.g);
  @override
  bool shouldRepaint(_Grove oldDelegate) => true;
  static const moth = [
    'a         a',
    'ab       ba',
    'abb  a  bba',
    ' bbabababb ',
    '   kwawk   ',
    '  bbaaabb  ',
    ' ab  b  ba ',
  ];
  static const crab = [
    '  a     a  ',
    '  babbbab  ',
    ' abbaaabba ',
    'abkwbbbwkba',
    'abbbbbbbbba',
    ' bkaaaaakb ',
    'a baaaaab a',
    'a bkbbbkb a',
    ' b       b ',
    'a         a',
  ];
  static const root = [
    'a    w    a',
    ' aa awa aa ',
    '  abwwwba  ',
    ' abbabwabba',
    '  wkwbwkw  ',
    '  abwwwba  ',
    ' a abwba a ',
    ' a  aba  a ',
    'a  a b a  a',
    '  a  w  a  ',
  ];
  static const hood = [
    '   aaa   ',
    '  aabaa  ',
    ' aabbbaa ',
    ' akkkkka ',
    ' akwkwwa ',
    '  kkkkk  ',
    ' aaaaabb ',
    '  bbbaa  ',
    '  bbbbb  ',
  ];
  static const fox = ['a    a', 'aabba a', 'aakakaa', ' waawa ', '  aaa  '];
  static const mask = [
    'a    a    a',
    'aa  aba  aa',
    ' aabbbbbaa ',
    '  abbbbba  ',
    '  wkbbbkw  ',
    '  wkkkkkw  ',
    '   wkbkw   ',
    '  aabbbaa  ',
    ' abbkkkbba ',
    'abbbwwwbbba',
  ];
  @override
  void paint(Canvas c, Size size) {
    c.clipRect(Offset.zero & size);
    final t = g.time;
    const gold = 0xffffc65b,
        cream = 0xffffefbe,
        ink = 0xff191428,
        ice = 0xff78ffea,
        red = 0xffff574c;
    final p = Paint();
    void r(num x, num y, num w, num h, int color) => c.drawRect(
      Rect.fromLTWH(
        x.roundToDouble(),
        y.roundToDouble(),
        w.toDouble(),
        h.toDouble(),
      ),
      p..color = Color(color),
    );
    void sprite(List<String> rows, num x, num y, num scale, int a, int b) {
      for (var j = 0; j < rows.length; j++) {
        for (var i = 0; i < rows[j].length; i++) {
          final ch = rows[j][i];
          if (ch == ' ') continue;
          r(x + i * scale, y + j * scale, scale, scale, switch (ch) {
            'a' => a,
            'b' => b,
            'k' => ink,
            _ => cream,
          });
        }
      }
    }

    void label(String s, num x, num y, [int color = cream]) {
      final text = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            color: Color(color),
            fontSize: 8,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(c, Offset(x - text.width / 2, y.toDouble()));
      text.dispose();
    }

    void glow(num x, num y, double radius, int color) {
      final pos = Offset(x.toDouble(), y.toDouble());
      c.drawCircle(
        pos,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [Color(color), Color(color & 0xffffff)],
          ).createShader(Rect.fromCircle(center: pos, radius: radius)),
      );
    }

    final brush = Paint()..filterQuality = FilterQuality.none;
    bool img(
      String key,
      num x,
      num y,
      num w,
      num h, {
      int frames = 1,
      int frame = 0,
      double opacity = 1,
    }) {
      final sheet = g.art[key];
      if (sheet == null) return false;
      final sw = sheet.width / frames;
      brush.color = Color.fromRGBO(255, 255, 255, opacity);
      c.drawImageRect(
        sheet,
        Rect.fromLTWH(sw * (frame % frames), 0, sw, sheet.height.toDouble()),
        Rect.fromLTWH(
          x.roundToDouble(),
          y.roundToDouble(),
          w.toDouble(),
          h.toDouble(),
        ),
        brush,
      );
      return true;
    }

    final camera = g.galleryMode ? 0.0 : g.cam;
    final sky = g.dawn
        ? Color.lerp(
            const Color(0xff804b9b),
            const Color(0xffffbf73),
            (g.sunrise / 6).clamp(0, 1),
          )!
        : Color.lerp(
            Color(g.route.sky),
            Color(g.chapter == 0 ? 0xff624482 : g.route.sky),
            camera / 2850,
          )!;
    c.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xff241839), sky],
        ).createShader(Offset.zero & size),
    );
    final accent = g.route.accent;
    glow(277, 83, 98, g.chapter == 0 ? 0xaaff9560 : accent);

    c.drawCircle(
      const Offset(277, 83),
      34,
      p..color = Color(g.chapter == 0 ? 0xffffce88 : accent),
    );
    final terrain = g.chapter == 2 || g.chapter == 3 ? 'cave' : 'forest';
    void layer(String name, double speed, double alpha) {
      final first = -(camera * speed) % 306;
      for (int i = -1; i <= 1; i++) {
        img(
          'bg/${terrain}_$name',
          first + i * 306,
          -8,
          306,
          180,
          opacity: alpha,
        );
      }
    }

    layer('back', .09, .29);
    layer('middle', .26, .55);
    if ((g.chapter == 0 || g.chapter == 4) && g.art.isEmpty) {
      for (int layer = 1; layer <= 3; layer++) {
        final shade = [0, 0x55543558, 0x99503352, 0xff271f3c][layer];
        for (int i = -1; i < 10; i++) {
          final x = i * 75 - (camera * layer * .12) % 75;
          final w = layer * 6 + i % 3 * 5;
          r(x, 0, w, 170, shade);
          for (int k = 0; k < 8; k++) {
            r(x + w + k * 4, 73 - i % 3 * 13 - k * 5, 5, 8, shade);
            r(x - k * 5, 120 - k * 4, 6, 6, shade);
          }
          r(x - 14, 0, w + 32, 12 + i % 4 * 6, shade);
          r(x - 12, 149, w + 24, 20, shade);
        }
      }
    }
    if (g.chapter > 0) {
      for (int i = -1; i < 10; i++) {
        final dx = i * 62 - (camera * .24) % 62;
        final depth = 45 + i % 3 * 16;
        if (g.chapter == 2) {
          r(dx, depth, 42, 160, 0xff491f3b);
          r(dx + 6, depth - 24, 12, 32, 0xff491f3b);
          for (int k = 0; k < 3; k++) {
            r(dx + 6 + k * 11, depth + 14, 6, 29, 0xffb55346);
            r(dx + 6 + k * 11, depth + 16, 4, 21, accent);
          }
          for (int j = 0; j < 5; j++) {
            r(
              dx + 8 + 6 * m.sin(t + j),
              depth - 24 - j * 8,
              9 + j * 3,
              8,
              0x44704867,
            );
          }
        } else if (g.chapter == 3) {
          r(dx, 66, 62, 10, 0xff272950);
          r(dx, 72, 12, 100, 0xff272950);
          for (int k = 0; k < 6; k++) {
            r(dx + 12 + k * 4, 76, 4, 23 - 4 * k, 0xff272950);
            r(dx + 58 - k * 4, 76, 4, 23 - 4 * k, 0xff272950);
          }
          r(dx + 14, 75, 10, 90, 0x5584fff9);
        } else if (g.chapter == 1) {
          for (int k = 0; k < 5; k++) {
            r(dx + k * 8, depth + 6 * k, 10, 116, 0x66274756);
          }
          r(dx, 0, 1, depth, 0xff19304c);
          glow(dx, depth, 14, 0x887affed);
          r(dx - 2, depth, 5, 8, accent);
        } else {
          for (int j = 0; j < 25; j++) {
            r(dx + 7 * m.sin(j * .45 + t), j * 6, 3, 7, 0xff513353);
            if (j % 4 == 0) {
              r(dx + 4 + 7 * m.sin(j * .45 + t), j * 6, 6, 3, accent);
            }
          }
        }
      }
      if (g.chapter == 1 || g.chapter == 3) {
        r(0, 133, 400, 32, 0xaa173457);
        for (int i = 0; i < 48; i++) {
          r(
            (i * 47.0 + t * 17) % 400,
            135 + i % 7 * 4,
            4 + i % 8,
            1,
            0x7751eedb,
          );
        }
      }
    }
    layer('front', .51, g.chapter == 0 ? .86 : .46);
    layer('lights', .54, .36 + .11 * m.sin(t * 2));
    for (int i = 0; i < 60; i++) {
      r(
        (i * 31 + t * 9 - camera * .45) % 400,
        160 - (i * 47 + t * (7 + i % 9)) % 160,
        1,
        2,
        i % 3 == 0 ? gold : 0x88ff8452,
      );
    }
    void hero(num x, num y, num scale, bool run) {
      final a = pigments[g.look];
      final step = run ? (m.sin(t * 24) * 2).round() : 0;
      c.save();
      c.translate(x.toDouble(), y.toDouble());
      c.scale(scale * g.dir.toDouble(), scale.toDouble());
      if (g.dash > 0) {
        c.skew(-.45, 0);
        c.scale(1.16, .83);
      } else if (!g.ground) {
        c.rotate(g.vy.clamp(-200, 200) * .0008);
      }
      if (g.land > 0) c.scale(1.15, .84);
      for (int i = 0; i < 9; i++) {
        r(-4 - i, -6 + m.sin(i * .6 + t * 10) * 1.6, 1, 2, a);
      }
      for (int side in [-1, 1]) {
        r(side * 2 - 1 + side * step, -3, 2, 3, ink);
      }
      sprite(
        hood,
        -4,
        -12 + (run ? step.abs() * .5 : m.sin(t * 4) * .45),
        1,
        a,
        g.echo ? ice : 0xff663759,
      );
      if (g.slam > .15) {
        c.save();
        c.translate(3, -5);
        c.rotate((g.slam - .235) * 17 * (g.chain == 1 ? 1 : -1));
        r(0, -1, g.chain == 2 ? 20 : 14, 2, g.chain == 2 ? gold : cream);
        r(0, -3, 1, 6, ice);
        c.restore();
      } else {
        r(4, -5, 6, 1, cream);
      }
      r(4, -6, 1, 3, gold);
      r(-2, -11, 4, 1, 0xffffbea0);
      r(-5, -7, 2, 2, 0xff413251);
      r(-1, -4, 4, 1, gold);
      if ((t % 3.8) > 3.67) r(1, -8, 2, 1, ink);
      if (g.echo) r(-3, -13, 3, 1, ice);

      if (g.slam > .15) {
        for (int i = 0; i < 15; i++) {
          final angle = i * .16 - 1.2 + (g.slam - .24) * 7;
          r(
            (g.chain == 2 ? 22 : 14) * m.cos(angle),
            -7 + 14 * m.sin(angle),
            3,
            2,
            cream,
          );
        }
      }
      c.restore();
    }

    r(0, 165, 400, 60, ink);
    r(0, 165, 400, 2, gold);
    if (g.galleryMode) {
      glow(200, 115, 85, 0x887cffed);
      hero(199, 157, 6, true);
      if (g.look >= 2) {
        sprite(fox, 240, 114 + m.sin(t * 5) * 6, 4, pigments[g.look], cream);
      }
      label(looks[g.look], 200, 174);
      return;
    }
    c.save();
    // Keep the feet of a high jumper at least 56px below the top.
    // Zoom around the player and the landing plane, keeping both visible.
    final zoom = (109 / (165 - g.y).clamp(109, 225)).clamp(.48, 1.0);
    c.clipRect(const Rect.fromLTWH(0, 20, 400, 162));
    c.translate(g.x - camera, 165);
    c.scale(zoom);
    c.translate(-g.x, -165);
    final viewLeft = g.x - (g.x - camera) / zoom;
    final viewRight = viewLeft + 400 / zoom;
    for (int i = (viewLeft / 16).floor(); i <= viewRight / 16; i++) {
      final x = i * 16;
      r(x, 167, 15, 6 + i % 3 * 3, 0xff583047);
      r(x + 2, 168, 9, 2, 0xff844451);
      if (!g.dawn && g.route.hazards.any((h) => x < h.$2 && x + 16 > h.$1)) {
        continue;
      }
      img('props/platform', x, 165, 16, 16);
      if (i % 13 == 5) img('props/bush', x - 14, 144, 35, 21);
      if (i % 13 == 9) img('props/shrooms', x, 150, 16, 15);
      if (i % 13 == 7) img('props/rock', x, 154, 21, 11);
    }
    for (final (l, h, y) in g.route.perches) {
      if (h < viewLeft || l > viewRight) continue;
      r(l, y, h - l, 9, ink);
      for (int x = l; x < h; x += 16) {
        img('props/platform', x, y, m.min(h - x, 16), 13);
        if (x % 3 == 1) r(x, y + 9, 2, 7 + x % 7, 0xff503043);
      }
      r(l, y, h - l, 1, g.chapter == 0 ? ice : accent);
      if (l > 1400 && g.springRoute && y >= 128) {
        r(h - 20, y - 4, 16, 4, ice);
        img(
          'props/spring',
          h - 20,
          y - 12,
          16,
          16,
          frames: 3,
          frame: g.launch > 0 ? 2 : 0,
        );
      }
    }
    if (g.dawn) {
      for (int i = 0; i < 42; i++) {
        final dx = i * 79;
        final roof = 103 + i % 3 * 12;
        r(dx, roof, 50, 165 - roof, 0xff512d48);
        for (int k = 0; k < 6; k++) {
          r(dx - 4 + k * 4, roof - k * 4, 58 - k * 8, 4, 0xff382239);
        }
        for (int j = 0; j < 3; j++) {
          r(dx + 7 + j * 14, roof + 9, 7, 11, dx > g.x ? gold : ink);
        }
      }
      for (final bell in [2270, 690]) {
        final rung = bell == 2270 ? g.calls >= 1 : g.calls == 2;
        glow(bell, 133, 36, rung ? 0xaa94fff2 : 0xaaffcb63);
        r(bell, 0, 2, 125, ink);
        for (int k = 0; k < 6; k++) {
          r(bell - 4 - k, 122 + k * 3, 9 + k * 2, 3, rung ? ice : gold);
        }
        r(bell - 12, 139, 25, 4, cream);
        r(bell - 2, 143, 5, 4, gold);
        if (!rung) label('Cut', bell, 104);
      }
      final follow = g.x + 30;
      sprite(
        hood,
        follow,
        g.y - 23 + m.sin(t * 5) * 2,
        2,
        0xffffbd52,
        0xff593d77,
      );
      if (g.pipSaved) {
        sprite(fox, g.x - 42, 152 + m.sin(t * 12) * 2, 2, red, gold);
      }
      if (!g.pipSaved && g.calls >= 1) {
        sprite(hood, g.x + 56, 153, 1, ice, ink);
        sprite(hood, g.x + 76, 141, 2, red, ink);
      }
      hero(g.x, g.y, 2, g.vx.abs() > 20);
      c.restore();
      r(0, 0, 400, 20, ink);
      label('DAWN   /   ${g.calls} OF 2', 192, 5);
      label(g.hint, 179, 197);
      return;
    }
    for (final (l, h) in g.route.hazards) {
      if (h < viewLeft || l > viewRight) continue;
      glow((l + h) / 2, 160, 34, 0xaaff441a);
      for (int i = l; i < h; i += 4) {
        r(i, 153 - g.surge + m.sin(t * 12 + i) * 4, 4, 15 + g.surge, red);
        r(i, 159 + m.sin(i + t * 11) * 2, 3, 7, gold);
        if ((i - l) % 16 == 0) {
          img(
            'fx/fire',
            i - 2,
            143 - g.surge,
            16,
            24,
            frames: 3,
            frame: (t * 11 + i).floor(),
            opacity: .84,
          );
        }
      }
    }
    for (int i = (viewLeft / 25).floor(); i < viewRight / 25 + 1; i++) {
      final x = i * 25;
      if (g.route.hazards.any((f) => x >= f.$1 - 8 && x < f.$2)) continue;
      for (int j = 0; j < 5; j++) {
        r(x + j * 3, 160 - j % 3 * 2, 2, 5 + j % 3 * 2, 0xff34233e);
        if ((i + j) % 8 == 0) r(x + j * 3, 158 - j % 3 * 2, 2, 2, ice);
      }
    }
    for (final x in [1050, 1120, 1390, 1440, 2850, 2920, 3190, 3240]) {
      r(x, 0, 3, 76 + x % 37, 0xff493046);
      final y = 76 + x % 37;
      glow(x, y, 23, 0x88ff9435);
      r(x - 5, y, 12, 12, gold);
      r(x - 2, y + 2, 5, 8, cream);
      r(x - 7, y + 12, 16, 3, ink);
    }
    if (g.chapter == 3 && g.tide > 0) {
      r(g.tide - 420, 52, 420, 113, 0xdd15658b);
      for (int k = 0; k < 19; k++) {
        r(g.tide + m.sin(t * 10 + k) * 3, 52 + k * 6, 5, 6, ice);
      }
    }
    for (int i = 0; i < g.route.signals.length; i++) {
      final (sx, sy) = g.route.signals[i];
      final done = g.lit.contains(i);
      final light = done ? ice : accent;
      final bob = sy - 20 + m.sin(t * 4 + i) * 3;
      glow(sx, bob, 21, done ? 0x5544ffd1 : 0xaaffd674);
      if (g.chapter == 1) {
        final flap = 3 + 4 * m.sin(t * 12).abs();
        r(sx - 8, bob - flap, 6, flap, light);
        r(sx + 2, bob - flap, 6, flap, light);
        r(sx - 1, bob - 4, 2, 8, cream);
      } else {
        r(sx - 2, sy - 18, 4, 18, ink);
        for (int k = -4; k <= 4; k++) {
          r(sx - 8 + 2 * k.abs(), bob + 2 * k, 18 - 4 * k.abs(), 2, light);
        }
      }
      label(
        done
            ? 'Lit'
            : g.chapter == 2
            ? 'Cut'
            : '${i + 1}',
        sx,
        bob - 21,
      );
    }
    for (final cp in [g.fight ? 1090 : 1420, 1980]) {
      glow(cp, 150, 19, 0x77ff9955);
      img('props/campfire_lit', cp - 8, 149, 16, 16);
    }
    for (int i = 0; i < 3; i++) {
      if (g.crests.contains(i)) continue;
      final (cx, cy) = g.crossing.crests[i];
      glow(cx, cy - 18, 16, 0x99ffd64a);
      final bob = cy - 20 + 2 * m.sin(t * 5 + i);
      r(cx - 2, bob - 5, 4, 10, gold);
      r(cx - 5, bob - 2, 10, 4, cream);
      r(cx - 1, bob - 1, 2, 2, gold);
    }
    if (!g.broken && !g.arena) {
      final sx = g.crossing.sentry;
      r(sx - 9, 137, 18, 28, ink);
      r(sx - 6, 139, 12, 21, 0xff8c4457);
      final charge = g.reload < .43;
      glow(sx, 151, charge ? 33 : 16, 0xccff631e);
      r(sx - 7, 148, 14, 6, charge ? cream : red);
      label('Cut to reflect', sx, 117);
      if (g.boltV != 0) {
        glow(g.boltX, g.boltY, 16, 0xffff6049);
        r(g.boltX - 4, g.boltY - 4, 8, 8, cream);
      }
    }
    if (g.parry > 0) label('COUNTER', g.x, g.y - 42, ice);
    if (!g.gatesOpen) {
      final gate = g.fight ? 1050 : 1390;
      r(gate, 47, 5, 118, accent);
      label('← ${g.missing + 1}', gate - 24, 87);
    } else if (!g.fight) {
      glow(3210, 131, 40, 0xccfff9cc);
      r(3210, 100, 4, 65, cream);
      label('Home', 3200, 86);
    }
    if (g.chapter == 0 && !g.slain.contains(180)) {
      label('Dash  »  through brass', 179, 114);
    }
    for (final e in g.route.enemies) {
      if (g.slain.contains(e)) continue;
      final x = g.foe(e), y = g.height(e);
      if (x < viewLeft - 30 || x > viewRight + 30) continue;
      if (e > 1100) {
        final (sheet, count) = switch (g.chapter) {
          1 => ('ashbat', 4),
          2 => ('slag_hound', 4),
          4 => ('pyre_wisp', 4),
          _ => ('soot_creeper', 6),
        };
        r(x - 9, y - 1, 18, 2, 0x66461836);
        if (img(
          'enemies/$sheet',
          x - 17,
          y - 26,
          34,
          30,
          frames: count,
          frame: (t * 9 + e).floor(),
        )) {
          continue;
        }
      }
      sprite(
        g.chapter == 1
            ? moth
            : g.chapter == 2
            ? crab
            : mask,
        x - 11,
        y - 21 + m.sin(t * 6) * 2,
        2,
        e == 180 ? gold : red,
        0xff934357,
      );
    }
    if (!g.arena && !g.dawn) {
      for (final (l, h) in g.route.hazards) {
        if (l < viewLeft - 70 || l > viewRight + 30) continue;
        for (int j = 0; j < 5; j++) {
          final x = l - 12 + (h - l + 24) * j / 4;
          final y = 136 - 28 * m.sin(j * m.pi / 4) + m.sin(t * 4 + j);
          r(x, y, 2, 2, 0xccffe4a3);
        }
      }
    }
    if (g.chapter == 0 && !g.secret) {
      glow(705, 51, 19, 0xee45fff5);
      r(697, 52, 16, 4, ice);
      r(700, 53, 3, 2, ink);
    }
    if (g.chapter == 0 && !g.rescue) {
      sprite(fox, 603, 153, 2, red, gold);
      for (int i = 0; i < 4; i++) {
        r(596 + i * 9, 140, 2, 25, 0xff887495);
      }
      r(595, 138, 32, 3, cream);
      label('Cut to free Pip', 610, 118);
    } else if (g.rescue) {
      sprite(fox, g.x - g.dir * 24, g.y - 30 + m.sin(t * 5) * 4, 2, red, gold);
    }
    final bx = g.bx;
    if (g.fight && g.x > 2680 && !g.won) {
      final hot = g.phase > g.cycle - .55;
      glow(bx, 132, 66, hot ? 0xccff4223 : 0x88ffc146);
      r(bx - 2, 0, 4, 115, ink);
      for (int i = 0; i < 6; i++) {
        r(
          bx - 24 - i * 4,
          119 - i * 4 + m.sin(t * 8) * 6,
          5,
          23 - i * 2,
          g.chapter == 4
              ? 0xff68baaa
              : g.chapter == 2
              ? 0xff793042
              : 0xffb44355,
        );
        r(
          bx + 20 + i * 4,
          119 - i * 4 + m.sin(t * 8) * 6,
          5,
          23 - i * 2,
          g.chapter == 4
              ? 0xff68baaa
              : g.chapter == 2
              ? 0xff793042
              : 0xffb44355,
        );
      }
      sprite(
        g.chapter == 2
            ? crab
            : g.chapter == 4
            ? root
            : mask,
        bx - 22,
        118 + m.sin(t * 4) * 4,
        4,
        g.flash > .5
            ? cream
            : hot
            ? red
            : gold,
        0xffa04a50,
      );
      if (g.chapter == 4) {
        for (int side in [-1, 1]) {
          for (int k = 0; k < 8; k++) {
            r(
              bx + side * (18 + k * 4),
              118 - k * 5 + m.sin(t * 7 + k) * 3,
              5,
              6,
              k.isEven ? ice : 0xff337e83,
            );
          }
        }
      } else if (g.chapter == 2) {
        for (int side in [-1, 1]) {
          final lift = hot ? 22 : 4 * m.sin(t * 6);
          r(bx + side * 38 - 4, 120 - lift, 8, 30, ink);
          r(bx + side * 38 - 10, 143 - lift, 20, 14, hot ? cream : accent);
        }
      }
      if (hot) {
        label(
          g.armored
              ? 'Dash!'
              : g.highPulse
              ? 'Double wave'
              : '!',
          bx,
          95,
        );
      }
      if (g.armored) {
        for (final side in [-1, 1]) {
          r(bx + side * 23, 121, 3, 34, cream);
          r(bx + side * 26, 130, 3, 14, accent);
        }
      }
      if (g.aftershock > 2500) {
        glow(g.aftershock, 119, 19, 0x88ffd14a);
        r(g.aftershock - 6, 110, 12, 17, gold);
        r(g.aftershock - 3, 112, 6, 14, cream);
      }
      if (g.tollTime > 0) {
        final left = g.tollX - 25;
        r(left, 20, 50, 145, 0x66ff3030);
        final fall = 145 - 124 * g.tollTime / .62;
        r(left, fall, 50, 5, cream);
        r(left, fall - 8, 50, 8, red);
        for (int k = 0; k < 5; k++) {
          r(left + k * 10, 161, 6, 4, red);
        }
      }
      if (g.wave > 2830) {
        r(g.wave - 5, 144, 10, 21, red);
        r(g.wave - 2, 143, 4, 22, cream);
      }
    }
    if (g.sparks > 0) {
      final spread = (.29 - g.sparks) * 100;
      for (int i = 0; i < 12; i++) {
        r(
          g.sparkX + spread * m.cos(i * .524),
          g.sparkY + spread * m.sin(i * .524),
          3,
          2,
          i.isEven ? cream : accent,
        );
      }
    }
    if (g.dash > 0) {
      for (int i = 1; i <= 3; i++) {
        sprite(
          hood,
          g.x - g.dir * i * 14 - 8,
          g.y - 24,
          2,
          0x6666ffdf,
          0x444abaaa,
        );
      }

      r(g.x - g.dir * 25 - 17, g.y - 14, 35, 7, ice);
    }
    if (g.land > 0) {
      for (int i in [-1, 1]) {
        r(g.x + i * (20 - g.land * 75), g.y - 4, 6, 2, cream);
      }
    }
    if (g.ground) r(g.x - 11, g.y - 1, 22, 3, 0x88100817);
    if (g.hurt > 0) {
      glow(g.x, g.y - 12, 25, 0x88ff8562);
    }
    hero(g.x, g.y, 2, g.vx.abs() > 20);
    if (g.hurt > 0 && (t * 12).floor().isEven) {
      r(g.x - 8, g.y - 26, 16, 2, cream);
    }
    c.restore();
    r(0, 0, 400, 20, ink);
    for (int i = 0; i < 5; i++) {
      r(10 + i * 11, 7, 8, 6, i < g.hp ? red : 0xff583047);
    }
    label(
      (g.arena
              ? g.route.guardian
              : g.beyond
              ? g.crossing.name
              : g.route.name)
          .toUpperCase(),
      g.arena ? 160 : 190,
      5,
    );
    if (!g.arena && !g.beyond && g.route.signals.isNotEmpty) {
      label('${g.lit.length}/${g.route.signals.length}', 288, 5);
    }
    if (g.arena) {
      for (int i = 0; i < g.boss; i++) {
        r(241 + i * 14, 7, 11, 6, gold);
      }
    }
    if (g.chapter == 3) {
      final distance = (g.x - g.tide).round();
      r(260, 8, 54, 4, 0xff503261);
      r(260, 8, (distance / 4).clamp(0, 54), 4, distance < 80 ? red : ice);
    }
    if (g.beyond) {
      for (int i = 0; i < 3; i++) {
        r(75 + i * 8, 7, 5, 6, g.crests.contains(i) ? gold : 0xff544458);
      }
    }
    if (g.combo > 0 && !g.won) {
      for (int i = 0; i < 3; i++) {
        r(157 + i * 16, 211, 13, 2, i <= g.chain ? gold : 0xff493a55);
      }
    }
    if (g.counter) label('2×', 109, 5, ice);
    if (g.secret) label('Whistle', 343, 4, ice);
    label(
      g.arena
          ? 'Dash or cut'
          : g.chapter == 0 && !g.beyond
          ? 'Dash  ·  Cut  ·  Jump'
          : g.hint,
      179,
      197,
    );
  }
}
