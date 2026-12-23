// core/save.dart — save schema v2 + atomic persistence.
// Write .tmp → back up readable live data → rename over the live file.
// Field-tolerant reads (every field has a default). Base directory is
// injectable so tests never touch path_provider.

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

const int saveSchemaVersion = 2;
const String _fileName = 'pyregrove_save.json';

class LevelRecord {
  bool finished;
  bool allChests;
  bool lowDamage; // took <= 1 hit
  int chestsOpened;
  int secretsFound;
  int bestTimeMs; // 0 = none
  bool hardCleared; // finished on Hard at least once (alpha.23 replay mark)

  LevelRecord({
    this.finished = false,
    this.allChests = false,
    this.lowDamage = false,
    this.chestsOpened = 0,
    this.secretsFound = 0,
    this.bestTimeMs = 0,
    this.hardCleared = false,
  });

  int get medals =>
      (finished ? 1 : 0) + (allChests ? 1 : 0) + (lowDamage ? 1 : 0);

  Map<String, Object> toJson() => {
    'finished': finished,
    'allChests': allChests,
    'lowDamage': lowDamage,
    'chestsOpened': chestsOpened,
    'secretsFound': secretsFound,
    'bestTimeMs': bestTimeMs,
    'hardCleared': hardCleared,
  };

  factory LevelRecord.fromJson(Map<String, dynamic> j) => LevelRecord(
    finished: j['finished'] as bool? ?? false,
    allChests: j['allChests'] as bool? ?? false,
    lowDamage: j['lowDamage'] as bool? ?? false,
    chestsOpened: (j['chestsOpened'] as num?)?.toInt() ?? 0,
    secretsFound: (j['secretsFound'] as num?)?.toInt() ?? 0,
    bestTimeMs: (j['bestTimeMs'] as num?)?.toInt() ?? 0,
    hardCleared: j['hardCleared'] as bool? ?? false,
  );
}

/// Movement styles a save can hold (P1-02-AK). Kept as strings so the save
/// stays plain JSON; the game maps them onto `MoveStyle`.
const kMoveStyles = {'classic', 'forgiving', 'steady'};

/// Style a brand-new save starts in. P1-03-AK (owner decision 2,
/// 2026-10-07): new players start in Steady. Existing saves keep the style
/// they play now: [SaveData.fromJson] always passes the legacy
/// `forgivingJumps` value, so this default only reaches fresh saves.
const kDefaultMoveStyle = 'steady';

String? validMoveStyle(Object? v) =>
    v is String && kMoveStyles.contains(v) ? v : null;

class SaveData {
  int coins;
  int feathers;
  Set<String> ownedWeapons;
  String equippedWeapon;
  Set<String> ownedSkins;
  Map<String, int> skinKills; // skin id -> lifetime kills (drives skin level)
  String equippedSkin;
  Set<String> ownedAbilities;
  Set<String> ownedSpells; // AKP-4d spell slot (owner-confirmed 2026-07-25)
  String equippedSpell; // '' = no spell equipped
  String difficulty; // 'easy' | 'medium' | 'hard' (Stage 2, 2026-07-25)
  /// 'classic' | 'forgiving' | 'steady'. Saves written before Steady carry
  /// only the `forgivingJumps` bool; they load as Forgiving or Classic.
  String moveStyle;

  /// Any assisted style (full-height taps); Classic is the opt-out. Kept for
  /// older callers and older readers of the JSON.
  bool get forgivingJumps => moveStyle != 'classic';
  set forgivingJumps(bool value) {
    if (!value) {
      moveStyle = 'classic';
    } else if (moveStyle == 'classic') {
      moveStyle = 'forgiving';
    }
  }

  Map<String, LevelRecord> levels; // level id (e.g. 'w1_l1') -> record
  bool tutorialSeen;

  /// P1-12-AK: tutorial popups learned for good (TutorialVerb names).
  /// Older builds ignore the key; a save without it starts empty.
  Set<String> tipsSeen;
  bool legacyBonusGranted; // one-time coin gift for v1 dice-save owners
  List<int> bellSparks = List.filled(5, 0);
  int bellChapters;
  bool bellPip, bellWhistle;
  String dailyBestDate; // dailyKey of the recorded daily best ('' = none)
  int dailyBestTimeMs; // best Daily Delve time for dailyBestDate (0 = none)

  SaveData({
    this.coins = 0,
    this.feathers = 0,
    Set<String>? ownedWeapons,
    this.equippedWeapon = 'squire_blade',
    Set<String>? ownedSkins,
    Map<String, int>? skinKills,
    this.equippedSkin = 'red',
    Set<String>? ownedAbilities,
    Set<String>? ownedSpells,
    this.equippedSpell = '',
    this.difficulty = 'medium',
    bool? forgivingJumps,
    String? moveStyle,
    Map<String, LevelRecord>? levels,
    this.tutorialSeen = false,
    Set<String>? tipsSeen,
    this.legacyBonusGranted = false,
    this.bellChapters = 0,
    this.bellPip = false,
    this.bellWhistle = false,
    this.dailyBestDate = '',
    this.dailyBestTimeMs = 0,
  }) : moveStyle =
           validMoveStyle(moveStyle) ??
           switch (forgivingJumps) {
             null => kDefaultMoveStyle,
             true => 'forgiving',
             false => 'classic',
           },
       ownedWeapons = ownedWeapons ?? {'squire_blade'},
       ownedSkins = ownedSkins ?? {'red'},
       skinKills = skinKills ?? {},
       ownedAbilities = ownedAbilities ?? {},
       ownedSpells = ownedSpells ?? {},
       levels = levels ?? {},
       tipsSeen = tipsSeen ?? {};

  LevelRecord recordFor(String levelId) =>
      levels.putIfAbsent(levelId, LevelRecord.new);

  Map<String, Object> toJson() => {
    'version': saveSchemaVersion,
    'coins': coins,
    'feathers': feathers,
    'ownedWeapons': ownedWeapons.toList(),
    'equippedWeapon': equippedWeapon,
    'ownedSkins': ownedSkins.toList(),
    'skinKills': skinKills,
    'equippedSkin': equippedSkin,
    'ownedAbilities': ownedAbilities.toList(),
    'ownedSpells': ownedSpells.toList(),
    'equippedSpell': equippedSpell,
    'difficulty': difficulty,
    'forgivingJumps': forgivingJumps,
    'moveStyle': moveStyle,
    'levels': levels.map((k, v) => MapEntry(k, v.toJson())),
    'tutorialSeen': tutorialSeen,
    'tipsSeen': tipsSeen.toList(),
    'legacyBonusGranted': legacyBonusGranted,
    if (bellChapters > 0) ...{
      'bellChapters': bellChapters,
      'bellSparks': bellSparks,
      'bellPip': bellPip,
      'bellWhistle': bellWhistle,
    },
    'dailyBestDate': dailyBestDate,
    'dailyBestTimeMs': dailyBestTimeMs,
  };

  factory SaveData.fromJson(Map<String, dynamic> j) {
    final version = (j['version'] as num?)?.toInt() ?? 1;
    if (version < 2) {
      // v1 = dice-era save. Nothing carries over mechanically; grant a small
      // thank-you bonus to returning testers exactly once.
      return SaveData(coins: 250, legacyBonusGranted: true);
    }
    return SaveData(
        coins: (j['coins'] as num?)?.toInt() ?? 0,
        feathers: (j['feathers'] as num?)?.toInt() ?? 0,
        ownedWeapons:
            ((j['ownedWeapons'] as List?)?.cast<String>() ?? ['squire_blade'])
                .toSet(),
        equippedWeapon: j['equippedWeapon'] as String? ?? 'squire_blade',
        ownedSkins: ((j['ownedSkins'] as List?)?.cast<String>() ?? ['red'])
            .toSet(),
        skinKills:
            (j['skinKills'] as Map?)?.map(
              (k, v) => MapEntry(k as String, (v as num).toInt()),
            ) ??
            {},
        equippedSkin: j['equippedSkin'] as String? ?? 'red',
        ownedAbilities: ((j['ownedAbilities'] as List?)?.cast<String>() ?? [])
            .toSet(),
        ownedSpells: ((j['ownedSpells'] as List?)?.cast<String>() ?? [])
            .toSet(),
        equippedSpell: j['equippedSpell'] as String? ?? '',
        difficulty: j['difficulty'] as String? ?? 'medium',
        // A save from before Steady keeps the style it was playing.
        forgivingJumps: j['forgivingJumps'] is bool
            ? j['forgivingJumps'] as bool
            : true,
        moveStyle: validMoveStyle(j['moveStyle']),
        levels:
            (j['levels'] as Map?)?.map(
              (k, v) => MapEntry(
                k as String,
                LevelRecord.fromJson((v as Map).cast<String, dynamic>()),
              ),
            ) ??
            {},
        tutorialSeen: j['tutorialSeen'] as bool? ?? false,
        tipsSeen: {
          for (final v in (j['tipsSeen'] as List?) ?? const [])
            if (v is String) v,
        },
        legacyBonusGranted: j['legacyBonusGranted'] as bool? ?? false,
        bellChapters: ((j['bellChapters'] as num?)?.toInt() ?? 0).clamp(0, 5),
        bellPip: j['bellPip'] == true,
        bellWhistle: j['bellWhistle'] == true,
        dailyBestDate: j['dailyBestDate'] as String? ?? '',
        dailyBestTimeMs: (j['dailyBestTimeMs'] as num?)?.toInt() ?? 0,
      )
      ..bellSparks = List.generate(5, (i) {
        final counts = j['bellSparks'];
        if (counts is List && i < counts.length && counts[i] is int) {
          return (counts[i] as int).clamp(0, 3);
        }
        return 0;
      });
  }
}

class SaveStore {
  /// Injectable for tests; defaults to app documents dir at first use.
  final Directory? baseDirOverride;
  SaveStore({this.baseDirOverride});

  Future<Directory> _dir() async =>
      baseDirOverride ?? await getApplicationDocumentsDirectory();

  Future<File> _file() async => File('${(await _dir()).path}/$_fileName');
  Future<File> _bak() async => File('${(await _dir()).path}/$_fileName.bak');
  Future<File> _tmp() async => File('${(await _dir()).path}/$_fileName.tmp');

  static SaveData _decode(String contents) =>
      SaveData.fromJson(jsonDecode(contents) as Map<String, dynamic>);

  Future<SaveData> load() async {
    for (final f in [await _file(), await _bak()]) {
      try {
        if (!await f.exists()) continue;
        return _decode(await f.readAsString());
      } catch (_) {
        // Corrupt file → try backup; corrupt backup → fresh save.
      }
    }
    return SaveData();
  }

  Future<void> save(SaveData data) async {
    final live = await _file();
    final tmp = await _tmp();
    await tmp.writeAsString(jsonEncode(data.toJson()), flush: true);
    if (await live.exists()) {
      try {
        // Recovery may have loaded .bak while the live file is still damaged.
        // Only rotate data that the loader can read, never corrupt the backup.
        _decode(await live.readAsString());
        await live.copy((await _bak()).path);
      } catch (_) {}
    }
    await tmp.rename(live.path);
  }
}
