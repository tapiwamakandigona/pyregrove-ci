import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/meta/companions.dart';
import 'package:pyregrove/meta/progress_state.dart';
import 'package:pyregrove/ui/app_state.dart';
import 'package:pyregrove/ui/level_select_screen.dart';

void main() {
  test('trails start free, chain separately and grant pets', () {
    final save = SaveData();
    expect(kAllLevels.map((l) => l.id).toSet().length, 40);
    for (final t in kTrails) {
      for (int i = 0; i < t.stages.length; i++) {
        final id = t.stages[i].id;
        expect(isLevelUnlocked(save, i, world: t.stages), true);
        expect(nextLevelId(save, id), isNull);
        save.levels[id] = LevelRecord(finished: true);
        expect(nextLevelId(save, id), i == 5 ? null : t.stages[i + 1].id);
      }
    }
    expect(Familiar.buzz.available(save, {}), true);
    expect(Familiar.luna.available(save, {}), true);
    expect(Familiar.mist.available(save, {}), false);
    expect(Familiar.spark.available(save, {'pyregrove_mist'}), false);
    expect(Familiar.mist.available(save, {'pyregrove_mist'}), true);
    expect(isWorld2Unlocked(save), false);
  });
  testWidgets('phone can browse routes and equip a free pet offline', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 320);
    addTearDown(tester.view.reset);
    AppState.init(store: SaveStore(), save: SaveData());
    await tester.pumpWidget(
      MaterialApp(theme: ThemeData.dark(), home: const LevelSelectScreen()),
    );
    await tester.tap(find.textContaining('Wild Trails'));
    await tester.pumpAndSettle();
    expect(find.text('Pollen Run'), findsOneWidget);
    await tester.tap(find.text('Moonfen'));
    await tester.pumpAndSettle();
    expect(find.text('Mirror Pond'), findsOneWidget);
    await tester.tap(find.text('Companions'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Equip'));
    await tester.pump();
    expect(companions.selected, Familiar.pip);
    await tester.pumpWidget(const SizedBox());
  });
}
