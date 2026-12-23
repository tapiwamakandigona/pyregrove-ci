import 'tuning.dart';

/// Pure camera-target helpers for EmberGame._followCamera.
///
/// Boss arenas: once a boss is awake the camera frames the midpoint between
/// player and boss instead of chasing the player with look-ahead, so a
/// retreating player never loses sight of what is throwing shockwaves at
/// them (alpha.20 observation: golem off-camera during the opener). The
/// player is always kept at least [margin] px inside the frame, so a very
/// wide separation degrades to "player near the edge, boss just off" rather
/// than "player off-screen".
double bossCameraTargetX({
  required double playerX,
  required double bossX,
  required double viewWidth,
  double margin = 48,
}) {
  final mid = (playerX + bossX) / 2;
  final reach = viewWidth / 2 - margin;
  if (reach <= 0) return playerX;
  return mid.clamp(playerX - reach, playerX + reach);
}

/// P1-13-AK: horizontal camera lead toward motion. At rest the camera leads
/// [idleLead] px in the facing direction; moving, the lead blends toward
/// [lookAhead] px in the direction of travel, reaching it at [runSpeed].
double cameraLeadX({
  required double vx,
  required int facing,
  required double runSpeed,
  double lookAhead = kCameraLookAhead,
  double idleLead = kCameraIdleLead,
}) {
  if (runSpeed <= 0) return facing * idleLead;
  final m = (vx.abs() / runSpeed).clamp(0.0, 1.0);
  return facing * idleLead * (1 - m) + vx.sign * lookAhead * m;
}

/// P1-13-AK: vertical camera lead while falling: none until the fall passes
/// [start] px/s, then growing to [lead] px down at [maxFallSpeed].
double cameraLeadY({
  required double vy,
  required double maxFallSpeed,
  double start = kCameraFallLeadStart,
  double lead = kCameraFallLead,
}) {
  if (vy <= start || maxFallSpeed <= start) return 0;
  return lead * ((vy - start) / (maxFallSpeed - start)).clamp(0.0, 1.0);
}
