import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:pool_core/pool_core.dart';

Color rgb(int c, [double a = 1]) => Color(0xFF000000 | c).withValues(alpha: a);

Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
Color lighter(Color c, double t) => mix(c, Colors.white, t);
Color darker(Color c, double t) => mix(c, Colors.black, t);

/// Where the table is on the screen: pixels per metre and the corner. Table
/// y runs up, the screen's runs down, so the mapping flips it.
class TableView {
  const TableView(this.spec, this.origin, this.scale);
  final TableSpec spec;

  /// Screen position of the table's (0, 0) corner, the lower left.
  final Offset origin;
  final double scale;

  /// How far the rail and cushion reach beyond the cloth.
  static const cushion = 0.045, rail = 0.115;
  static const margin = cushion + rail;

  /// Fits a table into [size], leaving room for rails.
  factory TableView.fit(TableSpec spec, Size size, {double pad = 0}) {
    final w = spec.length + 2 * margin, h = spec.width + 2 * margin;
    final k = min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h);
    final ox = (size.width - w * k) / 2 + margin * k;
    final oy = (size.height - h * k) / 2 + (margin + spec.width) * k;
    return TableView(spec, Offset(ox, oy), k);
  }

  Offset toScreen(double x, double y) => Offset(origin.dx + x * scale, origin.dy - y * scale);
  (double, double) toTable(Offset p) =>
      ((p.dx - origin.dx) / scale, (origin.dy - p.dy) / scale);

  Rect get cloth => Rect.fromPoints(toScreen(0, spec.width), toScreen(spec.length, 0));
  Rect get outer => cloth.inflate(margin * scale);
  double get ball => ballRadius * scale;
}

/// A cheap repeatable noise in 0..1.
double hash(int a, [int b = 0, int c = 0]) {
  var h = (a * 374761393 + b * 668265263 + c * 2147483647) & 0x7fffffff;
  h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
  return ((h ^ (h >> 16)) & 0xffff) / 0xffff;
}

Path starPath(Offset c, double r, [int points = 5]) {
  final p = Path();
  for (var i = 0; i < points * 2; i++) {
    final a = -pi / 2 + i * pi / points;
    final rr = i.isEven ? r : r * 0.42;
    final o = c + Offset(cos(a) * rr, sin(a) * rr);
    i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
  }
  return p..close();
}

Path diamondPath(Offset c, double w, double h) => Path()
  ..moveTo(c.dx, c.dy - h)
  ..lineTo(c.dx + w, c.dy)
  ..lineTo(c.dx, c.dy + h)
  ..lineTo(c.dx - w, c.dy)
  ..close();

Path heartPath(Offset c, double r) {
  final p = Path()..moveTo(c.dx, c.dy + r * 0.9);
  p.cubicTo(c.dx - r * 1.5, c.dy - r * 0.1, c.dx - r * 0.7, c.dy - r * 1.1, c.dx, c.dy - r * 0.35);
  p.cubicTo(c.dx + r * 0.7, c.dy - r * 1.1, c.dx + r * 1.5, c.dy - r * 0.1, c.dx, c.dy + r * 0.9);
  return p;
}
