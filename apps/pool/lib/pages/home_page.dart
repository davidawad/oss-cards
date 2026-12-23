import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:pool_core/pool_core.dart';
import 'package:pool_room/pool_room.dart';
import 'package:table_kit/table_kit.dart';

import '../app.dart';
import '../paint/balls.dart';
import '../paint/common.dart';
import '../paint/cue.dart';
import '../paint/table.dart';

class HomePage extends StatelessWidget {
  const HomePage(this.app, {super.key});
  final App app;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: app, builder: (context, _) => GameHome(app, picture: _Hero(app)));
}

/// A rack on a table, and the cue about to break it: the whole game in one
/// picture, in whatever the player has chosen to play with.
class _Hero extends StatelessWidget {
  const _Hero(this.app);
  final App app;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final size = Size(min(box.maxWidth, box.maxHeight * 1.9), min(box.maxHeight, box.maxWidth / 1.9));
          return Center(
            child: SizedBox.fromSize(
              size: size,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(context.skin.radius),
                child: CustomPaint(painter: HeroPainter(app.tableLook, app.ballSet, app.cue)),
              ),
            ),
          );
        },
      );
}

/// The table with a racked triangle and a cue lined up on the cue ball.
class HeroPainter extends CustomPainter {
  const HeroPainter(this.look, this.set, this.cue, {this.rack = true});
  final TableLook look;
  final BallSet set;
  final CueSpec cue;
  final bool rack;
  @override
  void paint(Canvas canvas, Size size) {
    const spec = TableSpec();
    TablePainter(look, spec, pad: 4).paint(canvas, size);
    final v = TableView.fit(spec, size, pad: 4);
    final balls = rackBalls(spec, Variant.eight, 3);
    for (final b in balls) {
      if (b.id == 0 || !rack) continue;
      BallArt.paint(canvas, v.toScreen(b.x, b.y), v.ball, b.id, set, BallArt.rest(b.id));
    }
    final c = v.toScreen(0.7, spec.width / 2 - 0.02);
    BallArt.paint(canvas, c, v.ball, 0, set, BallArt.rest(0));
    canvas.save();
    canvas.translate(c.dx - v.ball - v.scale * 0.05, c.dy + v.scale * 0.003);
    canvas.rotate(0.0);
    paintCue(canvas, cue, 1.42 * v.scale * cue.length, thickness: 1.7);
    canvas.restore();
  }

  @override
  bool shouldRepaint(HeroPainter o) => o.look != look || o.set != set || o.cue != cue;
}
