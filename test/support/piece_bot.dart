// test/support/piece_bot.dart — the runner bot for the phase 2 fixture
// levels (P2-AK). It is world1_levels_test's runner (steer toward the door,
// hold Jump, jump when blocked, double jump on the way down, god-mode
// hearts) taught the level pieces:
//   * ladders (P2-01): when the door is above, walk to the nearest ladder,
//     let go of the stick and hold Jump; on the rungs, climb to the top.
// Springs (P2-02) need nothing extra: the runner walks into them.
//   * push blocks (P2-03): a block that can slide is pushed, not jumped.
//   * moving platforms (P2-05): wait at a gap a platform crosses, step on
//     when it is alongside, ride it until there is floor straight ahead.
//   * crumbling platforms (P2-06): floors to run across without stopping.
import 'dart:io';

import 'package:pyregrove/game/core_loadout.dart';
import 'package:pyregrove/game/input_intent.dart';
import 'package:pyregrove/game/level/level_data.dart';
import 'package:pyregrove/game/physics.dart';
import 'package:pyregrove/game/player/player_core.dart' show MoveStyle;
import 'package:pyregrove/game/session.dart';
import 'package:pyregrove/game/tuning.dart';

LevelData loadFixture(String path) =>
    LevelData.parse(File(path).readAsStringSync());

double _col(int tx) => tx * kTileSize + kTileSize / 2;

/// True when the bot reaches the door of the level at [path] within
/// [seconds] of simulated time.
bool pieceBotCanFinish(
  String path, {
  MoveStyle style = MoveStyle.classic,
  double seconds = 60,
  void Function(LevelSession s, int frame)? onFrame,
}) {
  final l = loadFixture(path);
  final s = LevelSession(l, Loadout.starter(style: style), seed: 11);
  final ladders = <int>{
    for (var y = 0; y < l.height; y++)
      for (var x = 0; x < l.width; x++)
        if (l.tiles[y][x] == TileKind.ladder) x,
  };
  // P2-05-AK: every cell a moving platform passes through.
  final sweeps = <(int, int)>{for (final m in l.movers) ...m.sweptCells()};
  const dt = 1 / 120;
  final i = InputIntent();
  var airJumped = false;
  bool solidish(TileKind t) =>
      t == TileKind.solid ||
      t == TileKind.platform ||
      t == TileKind.crumble || // P2-06-AK: the runner just runs across
      t == TileKind.crackedWall ||
      t == TileKind.pushBlock;
  for (var f = 0; f < seconds / dt; f++) {
    final b = s.player.body;
    i.clearEdges();
    s.player.hearts = 3; // geometry-only check
    final doorAbove = s.exitY < b.bottom - 1;
    double targetX = s.exitX;
    if (doorAbove && ladders.isNotEmpty) {
      final near = ladders.reduce(
        (a, c) =>
            (_col(a) - b.centerX).abs() <= (_col(c) - b.centerX).abs() ? a : c,
      );
      targetX = _col(near);
    }
    final dx = targetX - b.centerX;
    final onRungs = ladderColumn(b, s.tileAt) != null;
    final ladderMode =
        ladders.isNotEmpty &&
        ((doorAbove && dx.abs() < 2) || (s.player.climbing && onRungs));
    if (ladderMode) {
      i
        ..dirX = 0
        ..jumpHeld = true;
    } else {
      final dir = dx.abs() < 2 ? 0.0 : dx.sign;
      i
        ..dirX = dir
        ..jumpHeld = ladders.isEmpty;
      if (ladders.isEmpty && dir != 0) {
        // The plain runner: jump at walls and gaps, double jump falling.
        if (b.onGround) {
          airJumped = false;
          final tx = dir > 0
              ? ((b.right + 6) / kTileSize).floor()
              : ((b.left - 6) / kTileSize).floor();
          final footTy = ((b.bottom + 1) / kTileSize).floor();
          final gapAhead =
              !solidish(s.tileAt(tx, footTy)) &&
              !solidish(s.tileAt(tx, footTy + 1));
          final wallAhead =
              solidish(s.tileAt(tx, ((b.top + 2) / kTileSize).floor())) ||
              solidish(s.tileAt(tx, ((b.bottom - 2) / kTileSize).floor()));
          // P2-03-AK: a block at foot height that can slide is pushed,
          // not jumped; one that can't move is a step to jump onto.
          final footRow = ((b.bottom - 0.5) / kTileSize).floor();
          final pushable =
              s.tileAt(tx, footRow) == TileKind.pushBlock &&
              s.tileAt(tx + dir.toInt(), footRow) == TileKind.empty &&
              s.tileAt(tx, footRow - 1) != TileKind.pushBlock;
          // P2-05-AK: a gap a moving platform crosses is waited at and
          // stepped onto when the platform is alongside; on a platform the
          // bot rides, still, until there is floor straight ahead.
          final frontX = dir > 0 ? b.right + 4 : b.left - 4;
          final moverGap = gapAhead && sweeps.contains((tx, footTy));
          final alongside = s.movers.any(
            (m) =>
                frontX > m.box.x &&
                frontX < m.box.x + m.box.w &&
                (m.box.y - b.bottom).abs() < 2,
          );
          final floorAhead = solidish(s.tileAt(tx, footTy)) && !wallAhead;
          if (s.riding != null) {
            if (!floorAhead && !alongside) i.dirX = 0;
          } else if (moverGap) {
            if (!alongside) i.dirX = 0;
          } else if ((gapAhead || wallAhead) && !pushable) {
            i.jumpPressed = true;
          }
        } else if (b.vy > 30 && !airJumped) {
          i.jumpPressed = true;
          airJumped = true;
        }
      }
    }
    s.update(dt, i);
    onFrame?.call(s, f);
    if (s.completed) return true;
    if (s.failed) return false;
  }
  return false;
}
