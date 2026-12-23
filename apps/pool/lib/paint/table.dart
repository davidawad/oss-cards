import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:pool_core/pool_core.dart';
import 'package:pool_room/pool_room.dart';

import 'common.dart';

/// The room behind the table: floor and lamp, filling the whole screen.
class FloorPainter extends CustomPainter {
  const FloorPainter(this.look);
  final TableLook look;
  @override
  void paint(Canvas canvas, Size size) {
    final p = TablePainter(look, const TableSpec());
    p._floor(canvas, size);
    p._lamp(canvas, size, TableView.fit(const TableSpec(), size));
  }

  @override
  bool shouldRepaint(FloorPainter old) => old.look != look;
}

/// Draws the room, the table and everything about it that never moves: floor,
/// rails, cushions, cloth, sights, pockets and trim. All of it from a
/// [TableLook], so any table in the shop is just a different code.
class TablePainter extends CustomPainter {
  const TablePainter(this.look, this.spec, {this.pad = 0, this.bare = false});
  final TableLook look;
  final TableSpec spec;
  final double pad;

  /// Only the table, with no room around it.
  final bool bare;

  @override
  void paint(Canvas canvas, Size size) {
    final v = TableView.fit(spec, size, pad: pad);
    if (!bare) _floor(canvas, size);
    _rails(canvas, v);
    _cushions(canvas, v);
    _cloth(canvas, v);
    _sights(canvas, v);
    _pockets(canvas, v);
    _trim(canvas, v);
    _lamp(canvas, size, v);
  }

  Color get _cloth1 => rgb(look.cloth);
  Color get _cloth2 => rgb(look.cloth2);

  // ---- the room ----------------------------------------------------------------

  void _floor(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final base = rgb(look.floor);
    canvas.drawRect(r, Paint()..color = base);
    final dark = darker(base, 0.35), light = lighter(base, 0.12);
    switch (look.floorStyle) {
      case 'wood':
        final h = max(18.0, size.shortestSide / 14);
        for (var y = 0.0, i = 0; y < size.height; y += h, i++) {
          final off = hash(i) * 120;
          for (var x = -off; x < size.width; x += 150 + hash(i, 3) * 90) {
            final w = 150 + hash(i, 3) * 90;
            canvas.drawRect(Rect.fromLTWH(x, y, w, h),
                Paint()..color = mix(dark, light, hash(i, x.floor())).withValues(alpha: .55));
            canvas.drawRect(Rect.fromLTWH(x, y, w, h), Paint()
              ..style = PaintingStyle.stroke
              ..color = Colors.black.withValues(alpha: .3));
          }
        }
      case 'carpet':
        for (var i = 0; i < size.width * size.height / 60; i++) {
          final x = hash(i, 1) * size.width, y = hash(i, 2) * size.height;
          canvas.drawRect(Rect.fromLTWH(x, y, 2, 2),
              Paint()..color = (hash(i, 3) > .5 ? light : dark).withValues(alpha: .35));
        }
      case 'grid':
        final p = Paint()
          ..color = lighter(base, 0.25).withValues(alpha: .35)
          ..strokeWidth = 1;
        final g = size.shortestSide / 12;
        for (var x = 0.0; x < size.width; x += g) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
        }
        for (var y = 0.0; y < size.height; y += g) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
        }
      case 'stars':
        for (var i = 0; i < 90; i++) {
          canvas.drawCircle(Offset(hash(i, 1) * size.width, hash(i, 2) * size.height),
              0.4 + hash(i, 3) * 1.4, Paint()..color = Colors.white.withValues(alpha: .25 + hash(i, 4) * .6));
        }
      case 'fade':
        canvas.drawRect(r, Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [lighter(base, .12), darker(base, .35)])
              .createShader(r));
      case 'tiles':
        final g = size.shortestSide / 9;
        for (var y = 0.0, j = 0; y < size.height; y += g, j++) {
          for (var x = 0.0, i = 0; x < size.width; x += g, i++) {
            canvas.drawRect(Rect.fromLTWH(x, y, g, g),
                Paint()..color = ((i + j).isEven ? light : dark).withValues(alpha: .5));
          }
        }
      default:
        canvas.drawRect(r, Paint()
          ..shader = RadialGradient(colors: [lighter(base, .06), darker(base, .4)], radius: .9)
              .createShader(r));
    }
  }

  // ---- rails ---------------------------------------------------------------------

  void _rails(Canvas canvas, TableView v) {
    final k = v.scale;
    final outer = RRect.fromRectAndRadius(v.outer, Radius.circular(0.05 * k));
    // Shadow on the floor.
    canvas.drawRRect(outer.shift(Offset(0.03 * k, 0.05 * k)), Paint()
      ..color = Colors.black.withValues(alpha: .45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.05 * k));
    final wood = rgb(look.rail);
    final box = v.outer;
    switch (look.railStyle) {
      case 'chrome':
        canvas.drawRRect(outer, Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [lighter(wood, .75), mix(wood, Colors.grey, .4), lighter(wood, .55), darker(wood, .3), lighter(wood, .6)],
                  stops: const [0, .3, .5, .75, 1])
              .createShader(box));
      case 'neon':
        canvas.drawRRect(outer, Paint()..color = wood);
        final glow = rgb(look.sightColour);
        canvas.drawRRect(outer.deflate(0.012 * k), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.014 * k
          ..color = glow.withValues(alpha: .9)
          ..maskFilter = MaskFilter.blur(BlurStyle.solid, 0.01 * k));
        canvas.drawRRect(outer.deflate(0.06 * k), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.006 * k
          ..color = rgb(look.trim).withValues(alpha: .8));
      case 'carbon':
        canvas.drawRRect(outer, Paint()..color = wood);
        canvas.save();
        canvas.clipRRect(outer);
        final p = Paint()
          ..color = lighter(wood, .12)
          ..strokeWidth = 0.012 * k;
        for (var d = -box.height; d < box.width + box.height; d += 0.024 * k) {
          canvas.drawLine(Offset(box.left + d, box.top), Offset(box.left + d + box.height, box.bottom), p);
        }
        canvas.restore();
      case 'marble':
        canvas.drawRRect(outer, Paint()..color = wood);
        canvas.save();
        canvas.clipRRect(outer);
        for (var i = 0; i < 26; i++) {
          final path = Path()..moveTo(box.left + hash(i, 1) * box.width, box.top);
          var x = path.getBounds().left, y = box.top;
          while (y < box.bottom) {
            x += (hash(i, y.floor()) - .5) * 0.07 * k;
            y += 0.04 * k;
            path.lineTo(x, y);
          }
          canvas.drawPath(path, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.002 * k * (1 + hash(i, 9) * 2)
            ..color = darker(wood, .5).withValues(alpha: .25));
        }
        canvas.restore();
      case 'padded':
        canvas.drawRRect(outer, Paint()..color = wood);
        canvas.save();
        canvas.clipRRect(outer);
        final p = Paint()
          ..color = darker(wood, .35)
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke;
        final step = 0.07 * k;
        for (var d = -box.height; d < box.width + box.height; d += step) {
          canvas.drawLine(Offset(box.left + d, box.top), Offset(box.left + d + box.height, box.bottom), p);
          canvas.drawLine(Offset(box.left + d + box.height, box.top), Offset(box.left + d, box.bottom), p);
        }
        canvas.restore();
      case 'gloss':
        canvas.drawRRect(outer, Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [lighter(wood, .35), wood, darker(wood, .35)])
              .createShader(box));
      case 'matte':
        canvas.drawRRect(outer, Paint()..color = wood);
      default:
        // Oak: boards with grain.
        canvas.drawRRect(outer, Paint()..color = wood);
        canvas.save();
        canvas.clipRRect(outer);
        for (var i = 0; i < 90; i++) {
          final y = box.top + hash(i, 1) * box.height;
          canvas.drawLine(Offset(box.left, y), Offset(box.right, y + (hash(i, 2) - .5) * 0.03 * k), Paint()
            ..strokeWidth = 0.003 * k * (1 + hash(i, 3))
            ..color = (hash(i, 4) > .5 ? lighter(wood, .12) : darker(wood, .3)).withValues(alpha: .35));
        }
        canvas.restore();
    }
    // A bevel on the outer edge and on the inside lip.
    canvas.drawRRect(outer.deflate(0.006 * k), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.012 * k
      ..color = Colors.white.withValues(alpha: .1));
    canvas.drawRRect(outer, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.black.withValues(alpha: .45));
  }

  void _cushions(Canvas canvas, TableView v) {
    final k = v.scale;
    final rect = v.cloth.inflate(TableView.cushion * k);
    final c = rgb(look.cushion);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(0.012 * k)), Paint()
      ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [lighter(c, .12), darker(c, .25)])
          .createShader(rect));
  }

  // ---- the cloth -------------------------------------------------------------------

  void _cloth(Canvas canvas, TableView v) {
    final r = v.cloth, k = v.scale;
    final c1 = _cloth1, c2 = _cloth2;
    canvas.drawRect(r, Paint()
      ..shader = RadialGradient(colors: [c1, mix(c1, c2, .7), c2], stops: const [0, .65, 1], radius: .85).createShader(r));
    canvas.save();
    canvas.clipRect(r);
    final line = Paint()
      ..strokeWidth = max(0.8, 0.003 * k)
      ..style = PaintingStyle.stroke;
    switch (look.clothStyle) {
      case 'weave':
        line.color = Colors.black.withValues(alpha: .10);
        final g = 0.012 * k;
        for (var x = r.left; x < r.right; x += g) {
          canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), line);
        }
        for (var y = r.top; y < r.bottom; y += g) {
          canvas.drawLine(Offset(r.left, y), Offset(r.right, y), line..color = Colors.white.withValues(alpha: .04));
        }
      case 'stripes':
        final g = 0.13 * k;
        for (var x = r.left, i = 0; x < r.right; x += g, i++) {
          if (i.isEven) canvas.drawRect(Rect.fromLTWH(x, r.top, g, r.height), Paint()..color = Colors.black.withValues(alpha: .08));
        }
      case 'checks':
        final g = 0.16 * k;
        for (var y = r.top, j = 0; y < r.bottom; y += g, j++) {
          for (var x = r.left, i = 0; x < r.right; x += g, i++) {
            if ((i + j).isEven) canvas.drawRect(Rect.fromLTWH(x, y, g, g), Paint()..color = Colors.black.withValues(alpha: .09));
          }
        }
      case 'hex':
        line.color = lighter(c1, .35).withValues(alpha: .18);
        final h = 0.07 * k, w = h * sqrt(3);
        for (var row = 0; row * h * 1.5 < r.height + h; row++) {
          for (var col = 0; col * w < r.width + w; col++) {
            final cx = r.left + col * w + (row.isOdd ? w / 2 : 0), cy = r.top + row * h * 1.5;
            final p = Path();
            for (var i = 0; i < 6; i++) {
              final a = pi / 6 + i * pi / 3;
              final o = Offset(cx + cos(a) * h, cy + sin(a) * h);
              i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
            }
            canvas.drawPath(p..close(), line);
          }
        }
      case 'dots':
        final g = 0.09 * k;
        for (var y = r.top + g / 2, j = 0; y < r.bottom; y += g, j++) {
          for (var x = r.left + (j.isOdd ? g / 2 : 0); x < r.right; x += g) {
            canvas.drawCircle(Offset(x, y), 0.012 * k, Paint()..color = lighter(c1, .3).withValues(alpha: .18));
          }
        }
      case 'camo':
        for (var i = 0; i < 46; i++) {
          final cx = r.left + hash(i, 1) * r.width, cy = r.top + hash(i, 2) * r.height;
          final p = Path();
          for (var a = 0; a < 9; a++) {
            final ang = a * 2 * pi / 9, rr = (0.07 + hash(i, a) * 0.1) * k;
            final o = Offset(cx + cos(ang) * rr * 1.6, cy + sin(ang) * rr);
            a == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
          }
          canvas.drawPath(p..close(), Paint()..color = (hash(i, 7) > .5 ? darker(c1, .3) : lighter(c1, .18)).withValues(alpha: .4));
        }
      case 'waves':
        line.color = lighter(c1, .3).withValues(alpha: .18);
        for (var y = r.top; y < r.bottom + 0.1 * k; y += 0.05 * k) {
          final p = Path()..moveTo(r.left, y);
          for (var x = r.left; x <= r.right; x += 6) {
            p.lineTo(x, y + sin((x - r.left) / (0.07 * k)) * 0.012 * k);
          }
          canvas.drawPath(p, line);
        }
      case 'stars':
        for (var i = 0; i < 60; i++) {
          canvas.drawPath(
              starPath(Offset(r.left + hash(i, 1) * r.width, r.top + hash(i, 2) * r.height), (0.008 + hash(i, 3) * 0.012) * k),
              Paint()..color = lighter(c1, .5).withValues(alpha: .18 + hash(i, 4) * .2));
        }
    }
    // The logo in the middle of the cloth.
    if (look.logo.isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(
            text: look.logo.toUpperCase(),
            style: TextStyle(
                color: rgb(look.logoColour, .85),
                fontSize: 0.15 * k,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.02 * k)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: r.width * .8);
      tp.paint(canvas, r.center - Offset(tp.width / 2, tp.height / 2));
    }
    // The head string and spots, faint, as on a real table.
    final spot = Paint()..color = Colors.white.withValues(alpha: .35);
    final (hx, _) = spec.headSpot;
    final (fx, fy) = spec.footSpot;
    final head = v.toScreen(hx, 0), headEnd = v.toScreen(hx, spec.width);
    canvas.drawLine(head, headEnd, Paint()
      ..color = Colors.white.withValues(alpha: .13)
      ..strokeWidth = max(1, 0.002 * k));
    canvas.drawCircle(v.toScreen(spec.headSpot.$1, spec.headSpot.$2), 0.006 * k, spot);
    canvas.drawCircle(v.toScreen(fx, fy), 0.006 * k, spot);
    canvas.drawCircle(v.toScreen(spec.length / 2, spec.width / 2), 0.006 * k, spot);
    canvas.restore();
  }

  void _sights(Canvas canvas, TableView v) {
    if (look.sights == 'none') return;
    final k = v.scale, c = rgb(look.sightColour);
    final p = Paint()..color = c;
    final inset = (TableView.cushion + TableView.rail * .5) * k;
    void at(Offset o, {bool vertical = false}) {
      switch (look.sights) {
        case 'dots':
          canvas.drawCircle(o, 0.009 * k, p);
        case 'lines':
          canvas.drawRect(Rect.fromCenter(center: o, width: vertical ? 0.004 * k : 0.026 * k, height: vertical ? 0.026 * k : 0.004 * k), p);
        default:
          canvas.drawPath(diamondPath(o, 0.011 * k, 0.015 * k), p);
      }
    }

    final r = v.cloth;
    for (var i = 1; i < 8; i++) {
      if (i == 4) continue;
      final x = r.left + r.width * i / 8;
      at(Offset(x, r.top - inset + TableView.cushion * k * .3));
      at(Offset(x, r.bottom + inset - TableView.cushion * k * .3));
    }
    for (var i = 1; i < 4; i++) {
      if (i == 2) continue;
      final y = r.top + r.height * i / 4;
      at(Offset(r.left - inset + TableView.cushion * k * .3, y), vertical: true);
      at(Offset(r.right + inset - TableView.cushion * k * .3, y), vertical: true);
    }
  }

  void _pockets(Canvas canvas, TableView v) {
    final k = v.scale, jaw = rgb(look.pocketColour);
    for (var i = 0; i < 6; i++) {
      final (px, py) = spec.pockets[i];
      final side = i == 1 || i == 4;
      final out = side ? 0.0 : 0.012;
      final c = v.toScreen(px + (px == 0 ? -out : px == spec.length ? out : 0), py + (py == 0 ? -out : py == spec.width ? out : 0));
      final rr = (side ? 0.052 : 0.062) * k;
      // The leather or steel lip.
      canvas.drawCircle(c, rr * 1.22, Paint()..color = look.pocket == 'steel' ? const Color(0xFF8C969F) : darker(rgb(look.rail), .55));
      canvas.drawCircle(c, rr, Paint()
        ..shader = RadialGradient(colors: [Colors.black, jaw, darker(jaw, .3)], stops: const [0, .75, 1]).createShader(Rect.fromCircle(center: c, radius: rr)));
      if (look.pocket == 'net') {
        final p = Paint()
          ..color = Colors.white.withValues(alpha: .18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8;
        for (var j = 1; j < 4; j++) {
          canvas.drawCircle(c, rr * j / 4, p);
        }
        for (var j = 0; j < 8; j++) {
          canvas.drawLine(c, c + Offset(cos(j * pi / 4), sin(j * pi / 4)) * rr, p);
        }
      }
    }
  }

  void _trim(Canvas canvas, TableView v) {
    final k = v.scale, t = rgb(look.trim);
    final p = Paint()
      ..shader = LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [lighter(t, .45), t, darker(t, .35)])
          .createShader(v.outer);
    // Plates on the corners and rail midpoints.
    final o = v.outer;
    for (final c in [o.topLeft, o.topRight, o.bottomLeft, o.bottomRight]) {
      final sx = c.dx < o.center.dx ? 1.0 : -1.0, sy = c.dy < o.center.dy ? 1.0 : -1.0;
      final path = Path()
        ..moveTo(c.dx + sx * 0.012 * k, c.dy + sy * 0.012 * k)
        ..lineTo(c.dx + sx * 0.092 * k, c.dy + sy * 0.012 * k)
        ..lineTo(c.dx + sx * 0.012 * k, c.dy + sy * 0.092 * k)
        ..close();
      canvas.drawPath(path, p);
    }
    for (final x in [o.center.dx]) {
      for (final y in [o.top + 0.045 * k, o.bottom - 0.045 * k]) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, y), width: 0.17 * k, height: 0.014 * k), Radius.circular(0.007 * k)), p);
      }
    }
  }

  /// A lamp over the table: the corners of the room go dark.
  void _lamp(Canvas canvas, Size size, TableView v) {
    if (look.light <= 0 || bare) return;
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()
      ..shader = RadialGradient(
              center: Alignment.center,
              radius: 0.95,
              colors: [Colors.transparent, Colors.black.withValues(alpha: .55 * look.light)],
              stops: const [0.55, 1])
          .createShader(r));
  }

  @override
  bool shouldRepaint(TablePainter old) =>
      old.look != look || old.spec.length != spec.length || old.spec.width != spec.width || old.pad != pad || old.bare != bare ||
      old.spec.cornerMouth != spec.cornerMouth;
}
