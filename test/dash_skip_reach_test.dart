// P1-04-AK reachability pass: the 8-way dash adds reach (an up-dash after a
// double jump lifts the feet ~8.7 tiles in Classic/Forgiving, ~8.3 in
// Steady), so every shipped level is re-checked: no secret chest may become
// reachable without breaking its cracked wall, no campfire section may be
// routed around, and the exit may not become reachable without the cracked
// wall it needed. Model: test/support/move_reach.dart (over-approximates
// the player, so "unreachable" there is unreachable in the game).
import 'package:flutter_test/flutter_test.dart';

import 'support/move_reach.dart';

void main() {
  group('model sanity', () {
    // A sealed vault room (cracked walls both sides) under a roof, with a
    // corridor above it that only an up-dash reaches, and a hole in the
    // roof. The 8-way budget must flag it; the flat-dash budget must not.
    final leaky = ReachGrid([
      '##############################',
      '..............................',
      '..............................',
      '..............................',
      '..........######...####.......',
      '..........#..............=====',
      '..........#...................',
      '..........#...................',
      '..........B.......X......B....',
      '.P........B..............B...E',
      '##############################',
    ]);

    test('the model sees an up-dash skip that a flat dash cannot make', () {
      final r = skipPassGrid(
          'fixture', leaky, MoveBudget.horizontalDash, MoveBudget.eightWayDash);
      expect(r.secretsOpened, isNotEmpty, reason: r.toString());
      expect(r.clean, isFalse);
    });

    test('same budget on both sides finds nothing new', () {
      final r = skipPassGrid(
          'fixture', leaky, MoveBudget.eightWayDash, MoveBudget.eightWayDash);
      expect(r.clean, isTrue, reason: r.toString());
    });
  });

  for (final id in allLevels) {
    test('$id: the 8-way dash skips no secret, section or exit', () {
      final r =
          skipPass(id, MoveBudget.horizontalDash, MoveBudget.eightWayDash);
      // ignore: avoid_print
      print(r);
      expect(r.clean, isTrue, reason: r.toString());
    });
  }
}
