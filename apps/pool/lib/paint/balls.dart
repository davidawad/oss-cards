import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pool_room/pool_room.dart';

/// Draws pool balls as spheres that turn as they roll. Each is a mesh in its
/// own frame (poles for the stripe, rings for the band) rotated by the ball's
/// orientation, shaded by a lamp above and to the left.
///
/// The mesh is built once; each frame only rotates it.
class BallArt {
  static const _rings = 10, _slices = 36;

  /// Unit vertices of the lat-long mesh in the ball's frame, with the ring
  /// each belongs to. Poles lie along +z.
  static final List<(double, double, double)> _grid = () {
    final out = <(double, double, double)>[];
    for (var r = 0; r <= _rings; r++) {
      final lat = pi / 2 - pi * r / _rings;
      for (var s = 0; s < _slices; s++) {
        final lon = 2 * pi * s / _slices;
        out.add((cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat)));
      }
    }
    return out;
  }();

  static const _light = (-0.42, -0.55, 0.72);

  /// Draws ball [id] at [c] with radius [r]. [q] is its orientation as
  /// (w, x, y, z), in table coordinates; [flip] mirrors y for a screen whose
  /// y points down.
  static void paint(Canvas canvas, Offset c, double r, int id, BallSet set,
      List<double> q,
      {bool numbers = true, bool shine = true, bool shadow = true, bool lit = false}) {
    if (shadow) {
      canvas.drawCircle(c + Offset(r * 0.22, r * 0.3), r * 1.02,
          Paint()..color = const Color(0x55000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.35));
    }
    final base = Color(0xFF000000 | (id == 0 ? set.cue : set.colourOf(id)));
    final white = Color(0xFF000000 | set.cue);
    final stripe = id >= 9;
    final (w, x, y, z) = (q[0], q[1], q[2], q[3]);
    // Rotation matrix of the quaternion, with y flipped for the screen.
    final r00 = 1 - 2 * (y * y + z * z), r01 = 2 * (x * y - z * w), r02 = 2 * (x * z + y * w);
    final r10 = 2 * (x * y + z * w), r11 = 1 - 2 * (x * x + z * z), r12 = 2 * (y * z - x * w);
    final r20 = 2 * (x * z - y * w), r21 = 2 * (y * z + x * w), r22 = 1 - 2 * (x * x + y * y);

    ({double sx, double sy, double sz}) rot(double a, double b, double d) => (
          sx: r00 * a + r01 * b + r02 * d,
          sy: -(r10 * a + r11 * b + r12 * d),
          sz: r20 * a + r21 * b + r22 * d,
        );

    // Which ring band is the stripe's colour. Rings 3..6 of 10 are the band.
    bool band(int ring) => ring >= 3 && ring <= 6;
    final solid = id == 0 || !stripe;

    final verts = <double>[];
    final colours = <int>[];
    int shade(Color col, double nx, double ny, double nz) {
      final d = max(0.0, nx * _light.$1 + ny * _light.$2 + nz * _light.$3);
      final f = shine ? 0.45 + 0.65 * d : 0.9;
      int ch(double v) => (v * f).clamp(0, 255).round();
      return 0xFF000000 | (ch(col.r * 255) << 16) | (ch(col.g * 255) << 8) | ch(col.b * 255);
    }

    void tri(int ring, (double, double, double) a, (double, double, double) b, (double, double, double) d) {
      final ra = rot(a.$1, a.$2, a.$3), rb = rot(b.$1, b.$2, b.$3), rd = rot(d.$1, d.$2, d.$3);
      // Skip what faces away.
      if (ra.sz + rb.sz + rd.sz < -0.05) return;
      final col = solid ? base : (band(ring) ? base : white);
      for (final v in [ra, rb, rd]) {
        verts..add(c.dx + v.sx * r)..add(c.dy + v.sy * r);
        colours.add(shade(col, v.sx, v.sy, v.sz));
      }
    }

    for (var ring = 0; ring < _rings; ring++) {
      for (var s = 0; s < _slices; s++) {
        final s2 = (s + 1) % _slices;
        final a = _grid[ring * _slices + s], b = _grid[ring * _slices + s2];
        final d = _grid[(ring + 1) * _slices + s], e = _grid[(ring + 1) * _slices + s2];
        tri(ring, a, d, b);
        tri(ring, b, d, e);
      }
    }
    if (verts.isNotEmpty) {
      final v = ui.Vertices.raw(ui.VertexMode.triangles, Float32List.fromList(verts),
          colors: Int32List.fromList(colours));
      canvas.drawVertices(v, BlendMode.src, Paint());
    }
    // Anything the mesh missed at the very edge.
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.6, r * 0.04)
      ..color = const Color(0x33000000));

    // Number discs, on the equator at +x and -x, turned with the ball.
    if (numbers && id != 0 && set.numbers != 'plain') {
      for (final sign in const [1.0, -1.0]) {
        final n = rot(sign, 0, 0);
        if (n.sz < 0.18) continue;
        // Tangent axes of the disc, mapped to the screen.
        final u = rot(0, sign, 0), v2 = rot(0, 0, 1);
        final k = (set.numbers == 'bold' ? 0.52 : set.numbers == 'retro' ? 0.4 : 0.46) * r / 10;
        final m = Matrix4.identity()
          ..setEntry(0, 0, u.sx * k)
          ..setEntry(1, 0, u.sy * k)
          ..setEntry(0, 1, -v2.sx * k)
          ..setEntry(1, 1, -v2.sy * k);
        canvas.save();
        canvas.translate(c.dx + n.sx * r, c.dy + n.sy * r);
        canvas.transform(m.storage);
        canvas.drawCircle(Offset.zero, 10, Paint()..color = white.withValues(alpha: (n.sz * 1.6).clamp(0.0, 1.0)));
        final tp = _digits(id, set.numbers);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }
    }
    if (set.spots && id == 0) {
      for (final (a, b, d) in const [(1.0, 0.0, 0.0), (-1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), (0.0, 0.0, -1.0)]) {
        final n = rot(a, b, d);
        if (n.sz < 0.2) continue;
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(c.dx + n.sx * r, c.dy + n.sy * r),
                width: r * 0.26,
                height: r * 0.26 * n.sz),
            Paint()..color = const Color(0xCCD0342C));
      }
    }
    if (shine && set.finish != 'matte') {
      final gloss = set.finish == 'gloss' ? 0.6 : set.finish == 'pearl' ? 0.45 : 0.25;
      canvas.drawOval(
          Rect.fromCenter(center: c + Offset(-r * 0.34, -r * 0.4), width: r * 0.55, height: r * 0.3),
          Paint()
            ..color = Colors.white.withValues(alpha: gloss)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.08));
    }
    if (lit) {
      canvas.drawCircle(c, r * 1.25, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.14
        ..color = const Color(0xCCFFFFFF));
    }
  }

  static final Map<String, TextPainter> _cache = {};

  static TextPainter _digits(int id, String style) {
    final key = '$id/$style';
    return _cache[key] ??= TextPainter(
      text: TextSpan(
          text: '$id',
          style: TextStyle(
              color: const Color(0xFF111111),
              fontSize: 9.5,
              height: 1,
              fontWeight: style == 'classic' ? FontWeight.w600 : FontWeight.w900,
              fontFamily: style == 'retro' ? 'packages/table_kit/Plex Mono' : 'packages/table_kit/Manrope',
              letterSpacing: -0.4)),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  /// A ball at rest: its number towards the viewer, turned a little about the
  /// line of sight so no two are alike.
  static List<double> rest(int id) {
    const w = 0.5, x = -0.5, y = -0.5, z = -0.5;
    final a = (id * 2.399963) % (2 * pi) / 2;
    final qw = cos(a), qz = sin(a);
    // (qw, 0, 0, qz) turned about the vertical, times the face-up quaternion.
    return [qw * w - qz * z, qw * x - qz * y, qw * y + qz * x, qw * z + qz * w];
  }
}
