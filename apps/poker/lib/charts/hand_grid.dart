import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Card, Key;
import 'package:table_kit/table_kit.dart';

import 'preflop.dart';

/// One square of the 13 by 13 grid of starting hands.
class GridCell {
  const GridCell(this.parts, {this.weight = 1, this.lines = const []});

  /// Colours side by side, each with its share of the width.
  final List<(Color, double)> parts;

  /// How full the square is: how often this hand is held.
  final double weight;

  /// Small print, shown when the squares are large enough.
  final List<(String, String)> lines;
}

/// The colour that reads best on [under]: the theme's own two when either is
/// clear enough, else plain black or white.
Color inkOn(Skin s, Color under) {
  final own =
      contrast(s.text, under) >= contrast(s.bg, under) ? s.text : s.bg;
  if (contrast(own, under) >= 4.5) return own;
  return contrast(Colors.white, under) >= contrast(Colors.black, under)
      ? Colors.white
      : Colors.black;
}

/// Every starting hand: pairs on the diagonal, suited above, offsuit below.
class HandGrid extends StatelessWidget {
  const HandGrid(
      {super.key,
      required this.cells,
      required this.onTap,
      this.held,
      this.selected,
      this.describe});
  final Map<String, GridCell> cells;
  final ValueChanged<String> onTap;
  final String? held, selected;

  /// A sentence about one hand, for screen readers.
  final String Function(String hand)? describe;

  /// Squares this wide have room for the small print.
  static const roomy = 52.0;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(builder: (context, box) {
          final n = box.maxWidth / 13;
          return Semantics(
            label: [
              'Grid of starting hands.',
              if (held != null) describe?.call(held!) ?? 'You hold $held.',
            ].join(' '),
            child: GestureDetector(
              onTapUp: (d) => onTap(handAt((d.localPosition.dx ~/ n).clamp(0, 12),
                  (d.localPosition.dy ~/ n).clamp(0, 12))),
              child: CustomPaint(
                  size: Size.square(box.maxWidth),
                  painter: _GridPainter(cells, context.skin, held, selected)),
            ),
          );
        }),
      );
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.cells, this.s, this.held, this.selected);
  final Map<String, GridCell> cells;
  final Skin s;
  final String? held, selected;

  void _write(Canvas c, String text, Offset at, double size, Color ink,
      {double? right, bool centre = false, FontWeight weight = FontWeight.w700}) {
    final t = TextPainter(
      text: TextSpan(
          text: text,
          style: s.number.copyWith(
              fontSize: size, height: 1, color: ink, fontWeight: weight)),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(
        c,
        centre
            ? at - Offset(t.width / 2, t.height / 2)
            : right != null
                ? Offset(right - t.width, at.dy)
                : at);
    t.dispose();
  }

  /// Where the small print goes: each line's top, and the height of one.
  (List<double>, double) _lines(Rect r, GridCell cell) {
    final n = r.width;
    if (n < HandGrid.roomy - 2 || cell.lines.isEmpty) return (const [], 0);
    final size = min(n * .155, 11.0), step = size * 1.2;
    final fit = min(cell.lines.length, ((n * .67) / step).floor());
    return ([for (var i = 0; i < fit; i++) r.bottom - n * .05 - step * (fit - i)], size);
  }

  /// The top of the fill, moved off any lettering it would cut through.
  double _top(Rect r, GridCell cell, double weight) {
    final top = r.bottom - r.height * max(.1, weight), n = r.width;
    final (lines, size) = _lines(r, cell);
    final bands = lines.isEmpty
        ? [(r.center.dy - n * .2, r.center.dy + n * .2)]
        : [
            (r.top + n * .05, r.top + n * .28),
            for (final y in lines) (y - 1, y + size + .5),
          ];
    for (final (from, to) in bands) {
      if (top > from && top < to) return top - from < to - top ? from : to;
    }
    return top;
  }

  void _label(Canvas c, Rect r, String name, GridCell cell, Color ink) {
    final n = r.width;
    final (lines, size) = _lines(r, cell);
    if (lines.isEmpty) {
      return _write(c, name, r.center, n * .35, ink, centre: true);
    }
    _write(c, name, r.topLeft + Offset(n * .07, n * .07), n * .2, ink);
    for (final (i, y) in lines.indexed) {
      final at = Offset(r.left + n * .07, y);
      _write(c, cell.lines[i].$1, at, size, ink, weight: FontWeight.w500);
      _write(c, cell.lines[i].$2, at, size, ink,
          right: r.right - n * .07, weight: FontWeight.w600);
    }
  }

  @override
  void paint(Canvas c, Size z) {
    final n = z.width / 13;
    final corner = Radius.circular(min(n * .14, s.radius * .3));
    final empty = Color.alphaBlend(s.raised, s.surface);
    for (var y = 0; y < 13; y++) {
      for (var x = 0; x < 13; x++) {
        final name = handAt(x, y), cell = cells[name];
        final r = Rect.fromLTWH(x * n, y * n, n, n).deflate(n > 40 ? 1 : .7);
        final shape = RRect.fromRectAndRadius(r, corner);
        c.drawRRect(shape, Paint()..color = empty);
        final w = (cell?.weight ?? 0).clamp(0.0, 1.0);
        if (cell == null || w <= .003 || cell.parts.isEmpty) {
          _write(c, name, r.center, n * .34, s.dim.withValues(alpha: .75),
              centre: true);
        } else {
          final top = _top(r, cell, w);
          var left = r.left;
          final areas = [
            if (top > r.top) (Rect.fromLTRB(r.left, r.top, r.right, top), empty),
            for (final (i, (colour, share)) in cell.parts.indexed)
              (
                Rect.fromLTRB(left, top,
                    left = i == cell.parts.length - 1 ? r.right : left + r.width * share, r.bottom),
                Color.alphaBlend(colour, s.surface)
              )
          ];
          c
            ..save()
            ..clipRRect(shape);
          // The label is drawn once per area, each time in the ink that reads
          // there, so it stays legible where a letter crosses an edge.
          for (final (area, colour) in areas) {
            c
              ..save()
              ..clipRect(area, doAntiAlias: false)
              ..drawRect(area, Paint()..color = colour);
            _label(c, r, name, cell, inkOn(s, colour));
            c.restore();
          }
          c.restore();
        }
        if (name == held || name == selected) {
          c.drawRRect(
              shape.deflate(.5),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = name == held ? 3 : 2
                ..color = name == held ? s.accent : s.text);
          // A second line keeps the outline visible on any fill.
          c.drawRRect(
              shape.deflate(name == held ? 2.5 : 2),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1
                ..color = s.bg);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter o) =>
      !identical(o.cells, cells) ||
      o.s != s ||
      o.held != held ||
      o.selected != selected;
}

/// How a range splits: one combined bar, then each play with its hands.
class SplitBar extends StatelessWidget {
  const SplitBar(this.rows, {super.key});

  /// Label, colour, hands, share of the whole.
  final List<(String, Color, double, double)> rows;

  static String hands(double n) =>
      n >= 100 || n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final shown = [for (final r in rows) if (r.$3 > .05) r];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(min(s.radius * .4, 6)),
        child: SizedBox(
          height: 12,
          child: ColoredBox(
            color: s.raised,
            child: Row(children: [
              for (final (_, colour, _, share) in shown)
                Expanded(
                    flex: max(1, (share * 10000).round()),
                    child: ColoredBox(
                        color: colour, child: const SizedBox.expand())),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 22, runSpacing: 12, children: [
        for (final (label, colour, n, share) in shown)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(right: 9),
              decoration: BoxDecoration(
                  color: colour,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: s.line)),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: TextStyle(
                      color: s.text, fontWeight: FontWeight.w600, fontSize: 13.5)),
              Text('${(share * 100).toStringAsFixed(1)}%  ${hands(n)} hands',
                  style: s.number.copyWith(
                      color: s.dim, fontSize: 12.5, fontWeight: FontWeight.w500)),
            ]),
          ]),
      ]),
    ]);
  }
}
