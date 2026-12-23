import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/core/save.dart';
import 'package:pyregrove/game/player/player_core.dart' show MoveStyle;
import 'package:pyregrove/meta/progress_state.dart';

import 'world1_levels_test.dart' as content;

void main() {
  test('bonus registry gates are complete and explain their real boss', () {
    expect(kBonusGates.length, kBonusLevels.length);
    final save = SaveData()..recordFor('w1_boss').finished = true;
    expect(isLevelUnlocked(save, 2, world: kBonusLevels), isTrue);
    expect(isLevelUnlocked(save, 3, world: kBonusLevels), isFalse);
    expect(bonusUnlockHint('w1_canopy'), contains('Grove Golem'));
    expect(bonusUnlockHint('w2_foundry'), contains('Kiln Golem'));
    expect(bonusUnlockHint('unknown'), 'Locked');
    expect(nextLevelId(save, 'w1_canopy'), isNull);
    expect(nextLevelId(save, 'w2_foundry'), isNull);
    expect(kCampaignOrder.length, 12, reason: 'existing saves keep their path');
  });

  for (final id in ['w1_canopy', 'w2_foundry']) {
    for (final style in MoveStyle.values) {
      test('$id exit is reachable with ${style.name}', () {
        expect(content.botCanFinish(id, style: style), isTrue);
      });
    }
  }
}
