import 'package:material_ui/material_ui.dart';

import 'skin.dart';

/// One line of a [LineChart]. Points run from 0 to 1 both ways.
class ChartLine {
  const ChartLine(this.color, this.points, {this.label = '', this.fill = false, this.dashed = false});
  final Color color;
  final List<Offset> points;
  final String label;
  final bool fill, dashed;
}

/// Lines over time or steps, with a legend when they have names.
class LineChart extends StatelessWidget {
  const LineChart(
      {super.key,
      required this.lines,
      required this.top,
      this.below = const [],
      this.dots = false,
      this.steps = false,
      this.height = 190,
      this.empty = ''});
  final List<ChartLine> lines;

  /// What the highest point stands for.
  final String top, empty;

  /// Labels along the bottom, spread evenly.
  final List<String> below;
  final bool dots, steps;
  final double height;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    if (lines.every((l) => l.points.isEmpty)) {
      return SizedBox(
          height: 90,
          child: Center(child: Text(empty, style: TextStyle(color: s.dim))));
    }
    final small = TextStyle(color: s.dim, fontSize: 11.5);
    final named = [for (final l in lines) if (l.label.isNotEmpty) l];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(children: [
          Positioned.fill(
              child: CustomPaint(
                  painter: _ChartPainter(lines, s.line, dots, steps))),
          Text(top, style: small),
        ]),
      ),
      if (below.isNotEmpty) ...[
        const SizedBox(height: 4),
        Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [for (final b in below) Text(b, style: small)]),
      ],
      if (named.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 9),
          child: Wrap(spacing: 16, runSpacing: 5, children: [
            for (final l in named)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 14, height: 3, color: l.color),
                const SizedBox(width: 6),
                Text(l.label, style: small.copyWith(fontSize: 12.5)),
              ]),
          ]),
        ),
    ]);
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.lines, this.grid, this.dots, this.steps);
  final List<ChartLine> lines;
  final Color grid;
  final bool dots, steps;

  @override
  void paint(Canvas c, Size z) {
    final faint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final y in const [0.0, .5, 1.0]) {
      c.drawLine(Offset(0, z.height * y), Offset(z.width, z.height * y), faint);
    }
    Offset at(Offset p) =>
        Offset(4 + p.dx * (z.width - 8), z.height - 4 - p.dy * (z.height - 8));
    for (final l in lines) {
      if (l.points.isEmpty) continue;
      final path = Path()..moveTo(at(l.points.first).dx, at(l.points.first).dy);
      for (var i = 1; i < l.points.length; i++) {
        final p = at(l.points[i]);
        if (steps) path.lineTo(p.dx, at(l.points[i - 1]).dy);
        path.lineTo(p.dx, p.dy);
      }
      if (l.fill) {
        c.drawPath(
            Path.from(path)
              ..lineTo(at(l.points.last).dx, z.height - 4)
              ..lineTo(at(l.points.first).dx, z.height - 4)
              ..close(),
            Paint()..color = l.color.withValues(alpha: .14));
      }
      final pen = Paint()
        ..color = l.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round;
      if (l.dashed) {
        for (final m in path.computeMetrics()) {
          for (var d = 0.0; d < m.length; d += 9) {
            c.drawPath(m.extractPath(d, d + 5), pen);
          }
        }
      } else {
        c.drawPath(path, pen);
      }
      if (dots) {
        for (final p in l.points) {
          c.drawCircle(at(p), 3.6, Paint()..color = l.color);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPainter o) => true;
}
