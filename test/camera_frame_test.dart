// Boss-arena camera framing (alpha.23): midpoint between player and boss,
// player never closer than `margin` to a frame edge.
import 'package:flutter_test/flutter_test.dart';
import 'package:pyregrove/game/camera_frame.dart';
import 'package:pyregrove/game/tuning.dart';

void main() {
  const view = 352.0;

  test('close boss: camera sits on the midpoint', () {
    final x = bossCameraTargetX(playerX: 100, bossX: 200, viewWidth: view);
    expect(x, 150);
  });

  test('both stay on screen while separation fits the frame', () {
    // 352 wide, margin 48 → the player may sit up to 128 px from center,
    // so a 256 px gap still frames both exactly at the margins.
    final x = bossCameraTargetX(playerX: 100, bossX: 356, viewWidth: view);
    expect(x, 228);
    expect((x - 100).abs(), lessThanOrEqualTo(view / 2 - 48));
    expect((356 - x).abs(), lessThanOrEqualTo(view / 2));
  });

  test('wide separation: player clamps to the margin, not off-screen', () {
    final x = bossCameraTargetX(playerX: 60, bossX: 500, viewWidth: view);
    expect(x, 60 + 128); // player 128 px left of center = 48 px from edge
    // Symmetric when the boss is on the left.
    final y = bossCameraTargetX(playerX: 500, bossX: 60, viewWidth: view);
    expect(y, 500 - 128);
  });

  test('degenerate view: falls back to the player', () {
    expect(bossCameraTargetX(playerX: 10, bossX: 90, viewWidth: 80), 10);
  });

  // P1-13-AK: the camera leads toward motion.
  group('P1-13 camera lead', () {
    const run = 118.0;

    test('pinned: idle lead, run lead, fall lead', () {
      expect(kCameraIdleLead, 16.0);
      expect(kCameraLookAhead, 40.0);
      expect(kCameraFallLead, 36.0);
      expect(kCameraFallLeadStart, 160.0);
    });

    test('standing: a small lead in the facing direction', () {
      expect(cameraLeadX(vx: 0, facing: 1, runSpeed: run), kCameraIdleLead);
      expect(cameraLeadX(vx: 0, facing: -1, runSpeed: run), -kCameraIdleLead);
    });

    test('running: the full look-ahead toward the motion, as before', () {
      expect(cameraLeadX(vx: run, facing: 1, runSpeed: run), kCameraLookAhead);
      expect(
          cameraLeadX(vx: -run, facing: -1, runSpeed: run), -kCameraLookAhead);
      // A dash or slide is faster than the run: never past the look-ahead.
      expect(cameraLeadX(vx: 300, facing: 1, runSpeed: run), kCameraLookAhead);
    });

    test('the lead follows speed smoothly, so a turn never snaps 80 px', () {
      // Half speed: halfway between idle and full lead.
      expect(cameraLeadX(vx: run / 2, facing: 1, runSpeed: run),
          closeTo((kCameraIdleLead + kCameraLookAhead) / 2, 1e-9));
      // Skidding back the other way: the lead passes through the idle
      // lead instead of jumping from +40 to -40.
      var prev = cameraLeadX(vx: run, facing: 1, runSpeed: run);
      for (var v = run; v >= -run; v -= 2) {
        final facing = v >= 0 ? 1 : -1;
        final l = cameraLeadX(vx: v, facing: facing, runSpeed: run);
        expect((l - prev).abs(), lessThan(2 * kCameraIdleLead + 2),
            reason: 'jump at vx=$v');
        prev = l;
      }
    });

    test('falling fast leads the camera down to the landing', () {
      expect(cameraLeadY(vy: -200, maxFallSpeed: 300), 0);
      expect(cameraLeadY(vy: 100, maxFallSpeed: 300), 0);
      expect(cameraLeadY(vy: 300, maxFallSpeed: 300), kCameraFallLead);
      expect(cameraLeadY(vy: 230, maxFallSpeed: 300),
          closeTo(kCameraFallLead / 2, 1e-9));
    });
  });
}
