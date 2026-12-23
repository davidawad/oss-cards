import 'package:material_ui/material_ui.dart';
import 'package:pool_core/pool_core.dart';
import 'package:pool_room/pool_room.dart';
import 'package:table_kit/table_kit.dart';

import '../paint/balls.dart';
import '../paint/common.dart';
import '../paint/table.dart';

/// A small table with a few balls, to show an idea on.
class _Picture extends StatelessWidget {
  const _Picture(this.draw);
  final void Function(Canvas, Size, TableView) draw;
  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1.9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(context.skin.radius),
          child: CustomPaint(painter: _P(draw)),
        ),
      );
}

class _P extends CustomPainter {
  _P(this.draw);
  final void Function(Canvas, Size, TableView) draw;
  @override
  void paint(Canvas canvas, Size size) {
    const spec = TableSpec();
    TablePainter(const TableLook(), spec, pad: 4).paint(canvas, size);
    draw(canvas, size, TableView.fit(spec, size, pad: 4));
  }

  @override
  bool shouldRepaint(_P o) => false;
}

void _ball(Canvas c, TableView v, double x, double y, int id) =>
    BallArt.paint(c, v.toScreen(x, y), v.ball, id, const BallSet(), BallArt.rest(id));

void _line(Canvas c, TableView v, double x1, double y1, double x2, double y2, {Color col = Colors.white}) {
  c.drawLine(v.toScreen(x1, y1), v.toScreen(x2, y2), Paint()
    ..color = col.withValues(alpha: .85)
    ..strokeWidth = 2);
}

List<Lesson> poolLessons() => [
      Lesson('Welcome to the table', 'Pool is simple to start and takes a lifetime to finish. Hit the white ball so that it knocks another ball into a pocket.',
          (context, done) => _Picture((c, s, v) {
                _ball(c, v, 0.7, 0.635, 0);
                _ball(c, v, 1.5, 0.635, 5);
                _line(c, v, 0.75, 0.635, 1.44, 0.635);
              })),
      Lesson('Aim with the ghost ball', 'To send a ball into a pocket, aim the white ball at the spot where it would have to be, touching the ball, to push it that way. '
          'The ring on the guide line is that spot.',
          (context, done) => _Picture((c, s, v) {
                _ball(c, v, 0.6, 0.35, 0);
                _ball(c, v, 1.4, 0.8, 3);
                _line(c, v, 1.4, 0.8, 2.54, 1.27, col: const Color(0xFFFFD23F));
                c.drawCircle(v.toScreen(1.32, 0.76), v.ball, Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 2
                  ..color = Colors.white);
                _line(c, v, 0.65, 0.37, 1.31, 0.75);
              })),
      Lesson('Spin changes everything', 'Hit the white ball above its middle for follow, below it for draw, and to either side for English. '
          'Set it with the ball on the left. Follow makes it run on after the hit, draw makes it come back.',
          (context, done) => _Picture((c, s, v) {
                _ball(c, v, 0.6, 0.635, 0);
                _ball(c, v, 1.4, 0.635, 1);
                _line(c, v, 0.66, 0.635, 1.34, 0.635);
                _line(c, v, 1.4, 0.635, 1.9, 0.635, col: const Color(0xFFFFD23F));
                _line(c, v, 1.32, 0.635, 1.9, 0.635, col: const Color(0xFF6EA8FF));
                _line(c, v, 1.32, 0.64, 0.9, 0.64, col: const Color(0xFFFF7A9C));
              })),
      Lesson('Eight ball', 'Pot all of your group, solids or stripes, then the eight. Pot a ball and you shoot again; miss, and it is your opponent\'s turn.',
          (context, done) => _Picture((c, s, v) {
                const a = [1, 2, 3, 4, 5, 6, 7], b = [9, 10, 11, 12, 13, 14, 15];
                for (var i = 0; i < 7; i++) {
                  _ball(c, v, 0.5 + i * 0.12, 0.45, a[i]);
                  _ball(c, v, 0.5 + i * 0.12, 0.82, b[i]);
                }
                _ball(c, v, 1.9, 0.635, 8);
              })),
      Lesson('Fouls', 'Scratch the white ball, hit the wrong ball first, or leave every ball away from a cushion, and it is a foul. The other player gets the white ball in hand.',
          (context, done) => _Picture((c, s, v) {
                _ball(c, v, 0.8, 0.8, 0);
                _ball(c, v, 1.2, 0.5, 11);
                _line(c, v, 0.85, 0.77, 0.04, 0.04, col: const Color(0xFFFF6B6B));
                final p = v.toScreen(0.0, 0.0);
                c.drawCircle(p, v.ball * 2.4, Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 3
                  ..color = const Color(0xFFFF6B6B));
              })),
      Lesson('Make it yours', 'The locker is where you choose your cue, your table and your balls. The cue, the cloth, the rails, the lights: change any of it and it changes nothing about how the game plays. '
          'Powerups are off unless you turn them on.',
          (context, done) => _Picture((c, s, v) {
                _ball(c, v, 0.8, 0.635, 0);
                for (var i = 0; i < 6; i++) {
                  _ball(c, v, 1.4 + (i % 3) * .07, 0.57 + (i ~/ 3) * .13, i + 1);
                }
              })),
    ];
