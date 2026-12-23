// P1-07-AK reachability pass: the ground slide (and the crawl under a
// ceiling) lets the body pass a one-tile-tall gap it could never enter
// standing. Every shipped level is re-checked with the over-approximating
// model in test/support/move_reach.dart, now with ground moves through
// one-tile gaps: no secret chest may become reachable without breaking its
// cracked wall, no campfire section may be routed around, and the exit may
// not become reachable without a cracked wall it needed. Checked against
// the game as it stands (8-way dash + wall climbing) and against the game
// before P1-04 (flat dash, no climbing).
import 'package:flutter_test/flutter_test.dart';

import 'support/move_reach.dart';

void main() {
  group('model sanity', () {
    // A secret chest at the end of a one-tile-tall tunnel, sealed by solid
    // rock and no cracked wall: only a slide gets in.
    final tunnel = ReachGrid([
      '..............................',
      '..........##########..........',
      '.P............X.............E.',
      '##############################',
    ]);

    test('the model sees a slide through a one-tile gap', () {
      final r = skipPassGrid(
        'tunnel',
        tunnel,
        MoveBudget.wallClimbing,
        MoveBudget.sliding,
      );
      expect(r.secretsOpened, isNotEmpty, reason: r.toString());
    });

    test('standing, the tunnel stays shut', () {
      final r = skipPassGrid(
        'tunnel',
        tunnel,
        MoveBudget.horizontalDash,
        MoveBudget.wallClimbing,
      );
      expect(r.clean, isTrue, reason: r.toString());
    });
  });

  for (final id in allLevels) {
    test('$id: the slide skips no secret, section or exit', () {
      final vsNow = skipPass(id, MoveBudget.wallClimbing, MoveBudget.sliding);
      expect(vsNow.clean, isTrue, reason: vsNow.toString());
      final vsOld = skipPass(
        id,
        MoveBudget.horizontalDash,
        MoveBudget.horizontalDashSliding,
      );
      expect(vsOld.clean, isTrue, reason: vsOld.toString());
    });
  }
}
