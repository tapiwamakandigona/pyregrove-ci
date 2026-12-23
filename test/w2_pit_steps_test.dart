// P1-05b-AK tuning: in Ashen Gate (w2_l1) and Magma Gallery (w2_l4) every
// 2-wide lava pit in the main floor has a one-tile step on its near lip.
// With the gentler fall of Steady and Forgiving, a player who walks off the
// lip of a 2-wide pit drops in before reaching the far side; the step reads
// as "jump here" and stops the walk-off. Before this, the casual probe bot
// wiped on both levels in Steady and Forgiving (docs/ak-upgrade/
// steady-probe-20261007.md); now it clears them in every style.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

List<String> grid(String id) => File('assets/levels/$id.txt')
    .readAsLinesSync()
    .where((l) => !l.startsWith('meta:') && l.trim().isNotEmpty)
    .toList();

void main() {
  for (final id in ['w2_l1', 'w2_l4']) {
    test('$id: every 2-wide lava pit has a step on its near lip', () {
      final g = grid(id);
      const floor = 16; // the main floor row
      final row = g[floor], lava = g[floor + 1], stand = g[floor - 1];
      var pits = 0;
      for (var x = 1; x + 1 < row.length; x++) {
        final isPit = row[x] == '.' &&
            row[x + 1] == '.' &&
            row[x - 1] == '#' &&
            (x + 2 >= row.length || row[x + 2] == '#') &&
            lava[x] == '~' &&
            lava[x + 1] == '~';
        if (!isPit) continue;
        pits++;
        expect(stand[x - 1], '#',
            reason: '$id pit at col $x needs a step at (${x - 1}, ${floor - 1})');
      }
      expect(pits, greaterThan(0));
    });
  }
}
