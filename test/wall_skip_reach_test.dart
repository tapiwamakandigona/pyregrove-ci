// P1-05-AK reachability pass: wall slide and climbing work on every wall
// from the start (owner decision 4), so any wall of any height can now be
// climbed. Every shipped level is re-checked with the same over-
// approximating model as the 8-way dash pass (test/support/move_reach.dart,
// now with free rises beside any real wall tile): no secret chest may
// become reachable without breaking its cracked wall, no campfire section
// may be routed around, and the exit may not become reachable without a
// cracked wall it needed. Checked against both the P1-04 budget (8-way
// dash) and the game before P1-04 (flat dash).
import 'package:flutter_test/flutter_test.dart';

import 'support/move_reach.dart';

void main() {
  group('model sanity', () {
    // A secret chest on top of a 12-tile pillar: out of reach of jump +
    // double jump + up-dash (8.8 tiles), within reach of a wall climb.
    final pillar = ReachGrid([
      '..............................',
      '..............X...............',
      '.............###..............',
      for (var i = 0; i < 11; i++) '.............###..............',
      '.P..........................E.',
      '##############################',
    ]);

    test('the model sees a climb that no jump or dash makes', () {
      final r = skipPassGrid('pillar', pillar, MoveBudget.eightWayDash,
          MoveBudget.wallClimbing);
      expect(r.secretsOpened, isNotEmpty, reason: r.toString());
    });

    test('without climbing the pillar top stays out of reach', () {
      final r = skipPassGrid('pillar', pillar, MoveBudget.horizontalDash,
          MoveBudget.eightWayDash);
      expect(r.clean, isTrue, reason: r.toString());
    });
  });

  for (final id in allLevels) {
    test('$id: wall climbing skips no secret, section or exit', () {
      final vsDash =
          skipPass(id, MoveBudget.eightWayDash, MoveBudget.wallClimbing);
      expect(vsDash.clean, isTrue, reason: vsDash.toString());
      final vsOld =
          skipPass(id, MoveBudget.horizontalDash, MoveBudget.wallClimbing);
      expect(vsOld.clean, isTrue, reason: vsOld.toString());
    });
  }
}
