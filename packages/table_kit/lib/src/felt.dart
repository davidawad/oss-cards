import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'card.dart' show suitPath;
import 'skin.dart';

/// The table itself, in the theme's style: plain felt, or felt inside a
/// padded or wooden rim.
class TableFelt extends StatelessWidget {
  const TableFelt(this.skin, {super.key, this.child, this.scale = 1});
  final Skin skin;
  final Widget? child;

  /// Shrinks rims and lines for a small picture of a table.
  final double scale;

  @override
  Widget build(BuildContext context) => CustomPaint(
      painter: skin.table == 'none' ? null : _FeltPainter(skin, scale),
      child: child ?? const SizedBox.expand());
}

class _FeltPainter extends CustomPainter {
  _FeltPainter(this.s, this.k);
  final Skin s;
  final double k;

  @override
  bool shouldRepaint(_FeltPainter o) => !identical(o.s, s) || o.k != k;

  @override
  void paint(Canvas c, Size z) {
    final box = Offset.zero & z;
    final style = s.table;
    final rim = style == 'rail' || style == 'wood';
    final round = style == 'oval' || rim
        ? z.shortestSide / 2
        : s.radius * 2.4 * k;
    final outer = RRect.fromRectAndRadius(box, Radius.circular(round));
    final felt = s.color('felt'), edge = s.color('feltEdge');
    final border = s.size('feltBorder') * k;

    if (style == 'flat') {
      c.drawRRect(
          outer.deflate(border / 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = max(.5, border)
            ..color = edge);
      _mark(c, outer.deflate(border));
      return;
    }

    final width = rim ? (9 * k + border * 1.5) : border;
    final inner = outer.deflate(width);
    if (rim) {
      c.drawRRect(
          outer.shift(Offset(0, 5 * k)),
          Paint()
            ..color = const Color(0x66000000)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 9 * k));
      style == 'rail' ? _padded(c, outer, width) : _wood(c, outer, width);
    } else if (width > 0) {
      c.drawRRect(outer, Paint()..color = edge);
    }
    c.drawRRect(
        inner,
        Paint()
          ..shader = RadialGradient(radius: .9, colors: [
            felt,
            Color.lerp(felt, s.bg, s.size('feltFade'))!,
          ]).createShader(box));
    if (rim) {
      // The rim stands above the cloth, so it throws a shade onto it.
      c
        ..save()
        ..clipRRect(inner)
        ..drawRRect(
            inner.inflate(3 * k),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 12 * k
              ..color = const Color(0x73000000)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, 7 * k))
        ..restore()
        ..drawRRect(
            inner,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6 * k
              ..color = s.color('win').withValues(alpha: .55));
    }
    _mark(c, inner);
  }

  /// Leather: dark at the edges, lit along the top of the curve, stitched.
  void _padded(Canvas c, RRect outer, double w) {
    final rail = s.color('rail');
    const white = Color(0xFFFFFFFF), black = Color(0xFF000000);
    c.drawRRect(
        outer,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(rail, white, .12)!,
                rail,
                Color.lerp(rail, black, .35)!,
              ]).createShader(outer.outerRect));
    c.drawRRect(
        outer.deflate(w * .42),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .3
          ..color = white.withValues(alpha: .1)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .16));
    final stitch = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(.6, w * .06)
      ..color = Color.lerp(rail, white, .42)!.withValues(alpha: .75);
    final path = Path()..addRRect(outer.deflate(w * .78));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += w * .5) {
        c.drawPath(m.extractPath(d, d + w * .28), stitch);
      }
    }
  }

  /// Wood: the grain runs round the table.
  void _wood(Canvas c, RRect outer, double w) {
    final wood = s.color('wood');
    const white = Color(0xFFFFFFFF), black = Color(0xFF000000);
    c.drawRRect(
        outer,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(wood, white, .16)!,
                wood,
                Color.lerp(wood, black, .28)!,
                Color.lerp(wood, white, .06)!,
              ],
              stops: const [0, .35, .75, 1]).createShader(outer.outerRect));
    for (var i = 1; i < 7; i++) {
      c.drawRRect(
          outer.deflate(w * i / 7),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * (i.isEven ? .05 : .025)
            ..color = (i % 3 == 0 ? white : black)
                .withValues(alpha: i % 3 == 0 ? .08 : .16));
    }
  }

  void _mark(Canvas c, RRect felt) {
    final ink = Color.lerp(s.color('felt'), s.text, .4)!;
    switch (s.choice('feltMark')) {
      case 'line':
        c.drawRRect(
            felt.deflate(felt.shortestSide * .13),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4 * k
              ..color = ink.withValues(alpha: .4));
      case 'suit':
        final d = felt.shortestSide * .52;
        c
          ..save()
          ..translate(felt.center.dx - d / 2, felt.center.dy - d / 2)
          ..scale(d)
          ..drawPath(suitPath(3), Paint()..color = ink.withValues(alpha: .1))
          ..restore();
    }
  }
}

/// Small pictures of every table style, to choose from.
class TableStyles extends StatelessWidget {
  const TableStyles(
      {super.key,
      required this.skin,
      required this.own,
      required this.now,
      required this.onPick});
  final Skin skin;

  /// The table that comes with the theme.
  final String own;

  /// The style in use, or "theme" to follow the theme.
  final String now;
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Wrap(spacing: 10, runSpacing: 12, children: [
      for (final e in {'theme': 'Theme', ...tableStyles}.entries)
        Semantics(
          button: true,
          selected: now == e.key,
          label: 'Table style ${e.value}',
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () => onPick(e.key),
            child: SizedBox(
              width: 100,
              child: Column(children: [
                Container(
                  height: 70,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: skin.bg,
                    borderRadius: BorderRadius.circular(s.radius),
                    border: Border.all(
                        color: now == e.key ? s.accent : s.line,
                        width: now == e.key ? 2.5 : 1),
                  ),
                  child: TableFelt(
                      skin.tuned(table: e.key == 'theme' ? own : e.key),
                      scale: .5),
                ),
                const SizedBox(height: 5),
                Text(e.value, style: TextStyle(color: s.dim, fontSize: 13)),
              ]),
            ),
          ),
        ),
    ]);
  }
}

/// A pile of face-down cards, thinner as it is dealt.
class DeckPile extends StatelessWidget {
  const DeckPile(this.count, {super.key, required this.child, required this.width});
  final int count;

  /// One card back, drawn for every layer.
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    final layers = (count / 8).ceil().clamp(0, 7);
    if (layers == 0) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: SizedBox(
        width: width + layers * .9,
        height: width * context.skin.cardRatio + layers * 1.1,
        child: Stack(children: [
          for (var i = 0; i < layers; i++)
            Positioned(
                left: i * .9, top: (layers - 1 - i) * 1.1, child: child),
        ]),
      ),
    );
  }
}
