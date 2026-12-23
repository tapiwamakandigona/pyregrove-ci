// P1-03-AK: new players start in Steady (owner decision 2, 2026-10-07);
// existing saves keep the style they play now. The save format stays
// backward compatible: same schema version, `forgivingJumps` still written.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/game/core_loadout.dart';
import 'package:pyregrove/game/player/player_core.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('steady_default'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<SaveData> loadFrom(Map<String, Object?> json) async {
    File('${dir.path}/pyregrove_save.json').writeAsStringSync(jsonEncode(json));
    return SaveStore(baseDirOverride: dir).load();
  }

  test('a brand-new save starts in Steady', () async {
    expect(kDefaultMoveStyle, 'steady');
    expect(SaveData().moveStyle, 'steady');
    // First launch: no file on disk.
    final fresh = await SaveStore(baseDirOverride: dir).load();
    expect(fresh.moveStyle, 'steady');
    expect(Loadout.fromSave(fresh).style, MoveStyle.steady);
  });

  test('existing saves keep their style (migration)', () async {
    final base = SaveData().toJson()
      ..remove('moveStyle'); // a save written before Steady existed
    expect(
      (await loadFrom({...base, 'forgivingJumps': true})).moveStyle,
      'forgiving',
    );
    expect(
      (await loadFrom({...base, 'forgivingJumps': false})).moveStyle,
      'classic',
    );
    expect(
      (await loadFrom({...base}..remove('forgivingJumps'))).moveStyle,
      'forgiving',
      reason: 'pre-preference saves played Forgiving, the old default',
    );
  });

  test('progress survives the migration untouched', () async {
    final old = SaveData(forgivingJumps: false)
      ..coins = 321
      ..recordFor('w1_l3').finished = true;
    final json = old.toJson()..remove('moveStyle');
    final back = await loadFrom(json);
    expect(back.moveStyle, 'classic');
    expect(back.coins, 321);
    expect(back.recordFor('w1_l3').finished, isTrue);
  });

  test('the save format stays backward compatible', () async {
    final json = SaveData().toJson();
    expect(json['version'], saveSchemaVersion);
    expect(json['forgivingJumps'], isTrue,
        reason: 'older builds read a Steady save as Forgiving');
    final store = SaveStore(baseDirOverride: dir);
    await store.save(SaveData(moveStyle: 'classic'));
    expect((await store.load()).moveStyle, 'classic',
        reason: 'a chosen style is never reset to the new default');
  });
}
