import 'dart:math';

import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart';

import 'skin.dart';

/// A drawn portrait, small enough to send as text: style.seed.colour, for
/// example face.48213.E2B867. The colour is left out to take the seed's own.
class AvatarSpec {
  const AvatarSpec(this.style, this.seed, [this.colour = '']);
  final String style;
  final int seed;
  final String colour;

  static const styles = {
    'face': 'Person', 'animal': 'Animal', 'robot': 'Robot', 'letter': 'Letter' //
  };

  /// Reads what another device sent. Anything odd becomes a plain avatar.
  factory AvatarSpec.parse(String text, {int seed = 0}) {
    final p = text.split('.');
    final n = p.length > 1 ? int.tryParse(p[1]) : null;
    if (n == null || !styles.containsKey(p[0])) return AvatarSpec('face', seed);
    return AvatarSpec(p[0], n & 0x7FFFFFFF,
        p.length > 2 && readHex(p[2]) != null ? readHex(p[2])! : '');
  }

  AvatarSpec copy({String? style, int? seed, String? colour}) => AvatarSpec(
      style ?? this.style, seed ?? this.seed, colour ?? this.colour);

  @override
  String toString() =>
      '$style.$seed${colour.isEmpty ? '' : '.${colour.substring(1)}'}';
}

class Avatar extends StatelessWidget {
  const Avatar(this.spec, {super.key, required this.name, required this.size, this.ring});
  final AvatarSpec spec;

  /// Used for the letter style.
  final String name;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: ring ?? context.skin.line, width: ring == null ? 1 : 2.5),
          ),
          child: ClipOval(
              child: CustomPaint(
                  painter: _AvatarPainter(
                      spec, name, context.skin.display))),
        ),
      );
}

Color _hsl(double h, double s, double l) =>
    HSLColor.fromAHSL(1, h % 360, s, l).toColor();

class _AvatarPainter extends CustomPainter {
  _AvatarPainter(this.a, this.name, this.font);
  final AvatarSpec a;
  final String name, font;

  @override
  bool shouldRepaint(_AvatarPainter o) =>
      '${o.a}' != '$a' || o.name != name || o.font != font;

  @override
  void paint(Canvas c, Size z) {
    final d = Dice(a.seed);
    final hue = d.unit * 360;
    final back = a.colour.isEmpty ? _hsl(hue, .5, .62) : colourOf(a.colour);
    c
      ..save()
      ..scale(z.width, z.height)
      ..drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..color = back);
    switch (a.style) {
      case 'animal':
        _animal(c, d, hue);
      case 'robot':
        _robot(c, d, hue);
      case 'face':
        _face(c, d, hue);
    }
    c.restore();
    if (a.style == 'letter') {
      final t = TextPainter(
        text: TextSpan(
            text: name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase(),
            style: TextStyle(
                fontFamily: font,
                fontSize: z.width * .56,
                height: 1,
                fontWeight: FontWeight.w700,
                color: back.computeLuminance() > .35
                    ? const Color(0xE6000000)
                    : const Color(0xFFFFFFFF))),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(c, z.center(Offset.zero) - Offset(t.width / 2, t.height / 2));
    }
  }

  static const _ink = Color(0xFF26201D);
  static Paint _fill(Color c) => Paint()..color = c;
  static Paint _line(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = w;
  static Rect _oval(double x, double y, double w, double h) =>
      Rect.fromCenter(center: Offset(x, y), width: w, height: h);

  void _face(Canvas c, Dice d, double hue) {
    final skin = d.pick(const [
      Color(0xFFF6D3B8), Color(0xFFEBB98F), Color(0xFFD49A6A), //
      Color(0xFFB57A4C), Color(0xFF8A5A3A), Color(0xFF5F3D2A),
    ]);
    final shade = Color.lerp(skin, _ink, .18)!;
    final hair = d.pick(const [
      Color(0xFF1F1A1A), Color(0xFF3B2A20), Color(0xFF6A4326), //
      Color(0xFFB0713A), Color(0xFFE0B566), Color(0xFFB9B4AE),
      Color(0xFFB5452C), Color(0xFF4A5FA5),
    ]);
    final cloth = _hsl(hue + 150 + d.roll(60), .5, .38);
    final style = d.roll(7), eyes = d.roll(5), mouth = d.roll(4);
    final beard = d.roll(6);

    if (style == 1 || style == 4) {
      // Long hair falls behind the shoulders.
      c.drawRRect(
          RRect.fromRectAndRadius(
              const Rect.fromLTRB(.2, .24, .8, .86), const Radius.circular(.26)),
          _fill(hair));
    }
    c
      ..drawOval(_oval(.5, 1.04, .86, .5), _fill(cloth))
      ..drawRRect(
          RRect.fromRectAndRadius(
              const Rect.fromLTRB(.41, .62, .59, .86), const Radius.circular(.08)),
          _fill(shade))
      ..drawOval(_oval(.245, .5, .1, .14), _fill(shade))
      ..drawOval(_oval(.755, .5, .1, .14), _fill(shade))
      ..drawOval(_oval(.5, .48, .5, .58), _fill(skin));
    final cap = Path()
      ..moveTo(.24, .46)
      ..cubicTo(.2, .1, .8, .1, .76, .46)
      ..cubicTo(.7, .3, .6, .27, .5, .29)
      ..cubicTo(.4, .27, .3, .3, .24, .46);
    switch (style) {
      case 0:
        c.drawPath(cap, _fill(hair));
      case 1:
        c.drawPath(
            Path()
              ..moveTo(.23, .52)
              ..cubicTo(.16, .08, .84, .08, .77, .52)
              ..cubicTo(.74, .36, .62, .3, .42, .27)
              ..cubicTo(.34, .32, .27, .4, .23, .52),
            _fill(hair));
      case 2:
        for (final (x, y) in const [
          (.27, .34), (.34, .24), (.44, .18), (.56, .18), (.66, .24), (.73, .34), (.5, .25) //
        ]) {
          c.drawCircle(Offset(x, y), .095, _fill(hair));
        }
      case 3:
        c
          ..drawCircle(const Offset(.5, .12), .1, _fill(hair))
          ..drawPath(cap, _fill(hair));
      case 4:
        c.drawPath(
            Path()
              ..moveTo(.24, .5)
              ..cubicTo(.18, .1, .82, .1, .76, .5)
              ..lineTo(.72, .37)
              ..lineTo(.28, .37)
              ..close(),
            _fill(hair));
      case 5:
        // A hat: crown, band and brim.
        final felt = _hsl(hue + 200, .3, .26);
        c
          ..drawRRect(
              RRect.fromRectAndRadius(const Rect.fromLTRB(.29, .06, .71, .32),
                  const Radius.circular(.09)),
              _fill(felt))
          ..drawRect(const Rect.fromLTRB(.29, .24, .71, .29), _fill(cloth))
          ..drawOval(_oval(.5, .31, .72, .09), _fill(felt));
    }
    final brow = _line(style == 6 ? _ink : hair, .026);
    c
      ..drawLine(const Offset(.35, .4), const Offset(.44, .39), brow)
      ..drawLine(const Offset(.56, .39), const Offset(.65, .4), brow);
    final dark = _fill(_ink);
    void dots() => c
      ..drawCircle(const Offset(.4, .48), .032, dark)
      ..drawCircle(const Offset(.6, .48), .032, dark);
    switch (eyes) {
      case 1:
        c
          ..drawCircle(const Offset(.4, .48), .032, dark)
          ..drawLine(const Offset(.555, .485), const Offset(.645, .485), _line(_ink, .028));
      case 2:
        dots();
        final wire = _line(_ink, .02);
        c
          ..drawCircle(const Offset(.4, .48), .085, wire)
          ..drawCircle(const Offset(.6, .48), .085, wire)
          ..drawLine(const Offset(.485, .47), const Offset(.515, .47), wire);
      case 3:
        c
          ..drawRRect(
              RRect.fromRectAndRadius(const Rect.fromLTRB(.29, .42, .485, .55),
                  const Radius.circular(.05)),
              dark)
          ..drawRRect(
              RRect.fromRectAndRadius(const Rect.fromLTRB(.515, .42, .71, .55),
                  const Radius.circular(.05)),
              dark)
          ..drawLine(const Offset(.27, .45), const Offset(.73, .45), _line(_ink, .025));
      default:
        dots();
    }
    c.drawLine(const Offset(.5, .5), const Offset(.485, .575), _line(shade, .024));
    if (beard == 1) {
      c.drawPath(
          Path()
            ..moveTo(.27, .55)
            ..cubicTo(.3, .86, .7, .86, .73, .55)
            ..cubicTo(.66, .62, .6, .6, .5, .6)
            ..cubicTo(.4, .6, .34, .62, .27, .55),
          _fill(hair));
    } else if (beard == 2) {
      c.drawPath(
          Path()
            ..moveTo(.5, .6)
            ..cubicTo(.42, .575, .38, .63, .34, .62)
            ..cubicTo(.4, .69, .47, .66, .5, .63)
            ..cubicTo(.53, .66, .6, .69, .66, .62)
            ..cubicTo(.62, .63, .58, .575, .5, .6),
          _fill(hair));
    }
    final lip = _line(beard == 1 ? skin : const Color(0xFF8C3B32), .026);
    switch (mouth) {
      case 0:
        c.drawArc(_oval(.5, .62, .2, .14), .35, pi - .7, false, lip);
      case 1:
        c.drawLine(const Offset(.43, .68), const Offset(.57, .68), lip);
      case 2:
        c.drawPath(
            Path()
              ..moveTo(.43, .68)
              ..quadraticBezierTo(.53, .71, .59, .65),
            lip);
      default:
        c.drawArc(_oval(.5, .65, .19, .15), 0, pi, true, _fill(const Color(0xFFFFFFFF)));
        c.drawArc(_oval(.5, .65, .19, .15), 0, pi, true, _line(const Color(0xFF8C3B32), .02));
    }
  }

  void _animal(Canvas c, Dice d, double hue) {
    final kind = d.roll(5);
    final coat = d.pick(const [
      Color(0xFFD98B45), Color(0xFF8D6B52), Color(0xFFE9DCC6), //
      Color(0xFF6D727B), Color(0xFF3A3634), Color(0xFFC9A26B),
    ]);
    final light = Color.lerp(coat, const Color(0xFFFFFFFF), .6)!;
    final inner = const Color(0xFFE6A5A0);
    void ears(void Function(double side) one) {
      one(-1);
      one(1);
    }

    switch (kind) {
      case 0: // Cat
      case 1: // Fox
        ears((s) {
          Path tri(double k) => Path()
            ..moveTo(.5 + s * .36 * k - s * .02, .1 + (1 - k) * .1)
            ..lineTo(.5 + s * .38, .46)
            ..lineTo(.5 + s * .08, .3)
            ..close();
          c
            ..drawPath(tri(1), _fill(coat))
            ..drawPath(tri(.82), _fill(inner));
        });
      case 2: // Bear
        ears((s) => c
          ..drawCircle(Offset(.5 + s * .27, .26), .13, _fill(coat))
          ..drawCircle(Offset(.5 + s * .27, .26), .07, _fill(inner)));
      case 3: // Rabbit
        ears((s) => c
          ..drawOval(_oval(.5 + s * .15, .2, .15, .46), _fill(coat))
          ..drawOval(_oval(.5 + s * .15, .21, .07, .34), _fill(inner)));
      default: // Owl
        ears((s) => c.drawPath(
            Path()
              ..moveTo(.5 + s * .34, .12)
              ..lineTo(.5 + s * .32, .42)
              ..lineTo(.5 + s * .08, .26)
              ..close(),
            _fill(coat)));
    }
    c.drawOval(_oval(.5, .57, .7, .66), _fill(coat));
    final dark = _fill(_ink);
    if (kind == 4) {
      for (final s in const [-1, 1]) {
        c
          ..drawCircle(Offset(.5 + s * .16, .5), .15, _fill(light))
          ..drawCircle(Offset(.5 + s * .16, .5), .075, dark)
          ..drawCircle(Offset(.5 + s * .16 + .02, .475), .022,
              _fill(const Color(0xFFFFFFFF)));
      }
      c.drawPath(
          Path()
            ..moveTo(.44, .58)
            ..lineTo(.56, .58)
            ..lineTo(.5, .7)
            ..close(),
          _fill(const Color(0xFFE8A33C)));
      return;
    }
    if (kind == 1) {
      c.drawPath(
          Path()
            ..moveTo(.17, .62)
            ..quadraticBezierTo(.38, .56, .5, .7)
            ..quadraticBezierTo(.62, .56, .83, .62)
            ..quadraticBezierTo(.74, .9, .5, .9)
            ..quadraticBezierTo(.26, .9, .17, .62),
          _fill(light));
    } else {
      c.drawOval(_oval(.5, .7, .36, .27), _fill(light));
    }
    final sleepy = d.roll(4) == 0;
    for (final s in const [-1, 1]) {
      sleepy
          ? c.drawArc(_oval(.5 + s * .16, .5, .12, .08), 0, pi, false,
              _line(_ink, .026))
          : c.drawCircle(Offset(.5 + s * .16, .51), .042, dark);
    }
    c
      ..drawOval(_oval(.5, .645, .1, .07), dark)
      ..drawArc(_oval(.455, .7, .09, .08), .1, pi - .4, false, _line(_ink, .02))
      ..drawArc(_oval(.545, .7, .09, .08), .3, pi - .4, false, _line(_ink, .02));
    if (kind == 0) {
      for (final s in const [-1, 1]) {
        for (final y in const [.66, .72]) {
          c.drawLine(Offset(.5 + s * .2, y), Offset(.5 + s * .4, y - .02 + (y - .66)),
              _line(_ink.withValues(alpha: .5), .012));
        }
      }
    }
  }

  void _robot(Canvas c, Dice d, double hue) {
    final metal = _hsl(hue + 180, .12, .78), edge = _hsl(hue + 180, .15, .45);
    final glow = _hsl(hue + 30 + d.roll(120), .85, .62);
    final head = RRect.fromRectAndRadius(const Rect.fromLTRB(.2, .28, .8, .8),
        Radius.circular(d.pick(const [.06, .14, .24])));
    c
      ..drawLine(const Offset(.5, .28), const Offset(.5, .16), _line(edge, .03))
      ..drawCircle(const Offset(.5, .13), .05, _fill(glow))
      ..drawRect(const Rect.fromLTRB(.13, .46, .2, .62), _fill(edge))
      ..drawRect(const Rect.fromLTRB(.8, .46, .87, .62), _fill(edge))
      ..drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(.3, .84, .7, 1.1),
              const Radius.circular(.05)),
          _fill(edge))
      ..drawRRect(head, _fill(metal));
    const dark = Color(0xFF22262B);
    switch (d.roll(3)) {
      case 0:
        for (final x in const [.37, .63]) {
          c
            ..drawCircle(Offset(x, .48), .09, _fill(dark))
            ..drawCircle(Offset(x, .48), .05, _fill(glow));
        }
      case 1:
        c
          ..drawRRect(
              RRect.fromRectAndRadius(const Rect.fromLTRB(.27, .4, .73, .56),
                  const Radius.circular(.08)),
              _fill(dark))
          ..drawCircle(const Offset(.4, .48), .04, _fill(glow))
          ..drawCircle(const Offset(.6, .48), .04, _fill(glow));
      default:
        for (final x in const [.36, .64]) {
          c
            ..drawRect(_oval(x, .48, .16, .13), _fill(dark))
            ..drawRect(_oval(x, .48, .1, .035), _fill(glow));
        }
    }
    switch (d.roll(3)) {
      case 0:
        for (var i = 0; i < 4; i++) {
          c.drawRect(Rect.fromLTWH(.36 + i * .075, .65, .05, .07), _fill(dark));
        }
      case 1:
        c.drawArc(_oval(.5, .64, .24, .14), .3, pi - .6, false, _line(dark, .028));
      default:
        c.drawLine(const Offset(.39, .69), const Offset(.61, .69), _line(dark, .035));
    }
  }
}
