import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:pool_room/pool_room.dart';

import 'common.dart';

/// Draws a cue with its tip at the origin and the butt towards -x, [length]
/// long. Every part of [CueSpec] shows: tip, ferrule, shaft wood, joint, the
/// butt's pattern, the wrap, inlays, bumper, the owner's name and a charm.
void paintCue(Canvas canvas, CueSpec cue, double length, {double thickness = 1}) {
  final tipR = length * 0.0052 * thickness + 0.3;
  double radiusAt(double t) {
    if (t < 0.007) return tipR * 0.95;
    if (t < 0.05) return tipR;
    if (t < 0.595) return tipR * (1.0 + 0.45 * ((t - 0.05) / 0.545));
    if (t < 0.93) return tipR * (1.5 + 0.85 * ((t - 0.595) / 0.335));
    return tipR * 2.35;
  }

  Offset at(double t, double dy) => Offset(-t * length, dy);

  // The outline, as one path to clip to.
  final outline = Path();
  const steps = 60;
  for (var i = 0; i <= steps; i++) {
    final t = i / steps, r = radiusAt(t);
    final o = at(t, -r);
    i == 0 ? outline.moveTo(o.dx, o.dy) : outline.lineTo(o.dx, o.dy);
  }
  for (var i = steps; i >= 0; i--) {
    final t = i / steps, r = radiusAt(t);
    outline.lineTo(at(t, r).dx, at(t, r).dy);
  }
  outline.close();

  void band(double t0, double t1, Paint p) {
    canvas.drawRect(Rect.fromPoints(at(t0, -tipR * 3), at(t1, tipR * 3)), p);
  }

  canvas.save();
  canvas.clipPath(outline);

  // Tip, ferrule, shaft.
  band(0, 0.007, Paint()..color = rgb(cue.tip));
  band(0.007, 0.05, Paint()..color = rgb(cue.ferrule));
  _shaft(canvas, cue, length, tipR, at);
  band(0.595, 0.61, Paint()..color = rgb(cue.joint));
  // Butt.
  _butt(canvas, cue, length, tipR, at, band);
  // Wrap.
  if (cue.wrap != 'none') {
    final c = rgb(cue.wrapColour);
    band(0.69, 0.83, Paint()..color = c);
    final line = Paint()
      ..color = lighter(c, .18).withValues(alpha: .55)
      ..strokeWidth = max(0.4, tipR * 0.16);
    switch (cue.wrap) {
      case 'linen':
        for (var t = 0.69; t < 0.83; t += 0.006) {
          canvas.drawLine(at(t, -tipR * 2.4), at(t + 0.004, tipR * 2.4), line);
        }
      case 'stitch':
        for (var t = 0.69; t < 0.83; t += 0.012) {
          canvas.drawLine(at(t, -tipR * .4), at(t + 0.006, -tipR * .4), line);
          canvas.drawLine(at(t, tipR * .4), at(t + 0.006, tipR * .4), line);
        }
      case 'leather':
        for (var i = 0; i < 40; i++) {
          canvas.drawCircle(at(0.69 + hash(i, 1) * 0.14, (hash(i, 2) - .5) * tipR * 4), tipR * .1,
              Paint()..color = darker(c, .35).withValues(alpha: .5));
        }
      default:
        for (var t = 0.69; t < 0.83; t += 0.016) {
          canvas.drawLine(at(t, -tipR * 2.4), at(t, tipR * 2.4), line);
        }
    }
    band(0.69, 0.693, Paint()..color = rgb(cue.accent));
    band(0.827, 0.83, Paint()..color = rgb(cue.accent));
  }
  _inlays(canvas, cue, tipR, at);
  band(0.93, 1.0, Paint()..color = rgb(cue.bumper));
  band(0.93, 0.936, Paint()..color = rgb(cue.accent));

  // Light from above: a bright upper edge, a dark lower one.
  final box = outline.getBounds();
  canvas.drawRect(box, Paint()
    ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: .38),
              Colors.white.withValues(alpha: .0),
              Colors.black.withValues(alpha: .0),
              Colors.black.withValues(alpha: .5)
            ],
            stops: const [0, .3, .55, 1])
        .createShader(box));
  canvas.restore();

  if (cue.name.isNotEmpty) {
    final tp = TextPainter(
      text: TextSpan(
          text: cue.name.toUpperCase(),
          style: TextStyle(
              color: rgb(cue.accent, .9),
              fontSize: max(3, tipR * 1.25),
              fontWeight: FontWeight.w800,
              letterSpacing: tipR * 0.25)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(-0.865 * length - tp.width / 2, -tp.height / 2));
  }
  if (cue.charm != 'none') _charm(canvas, cue, length, tipR);
}

void _shaft(Canvas canvas, CueSpec cue, double length, double tipR, Offset Function(double, double) at) {
  final c = rgb(cue.shaftColour);
  final rect = Rect.fromPoints(at(0.05, -tipR * 2), at(0.595, tipR * 2));
  switch (cue.shaft) {
    case 'carbon':
      canvas.drawRect(rect, Paint()..color = c);
      final p = Paint()
        ..color = lighter(c, .18)
        ..strokeWidth = max(0.4, tipR * .18);
      for (var t = 0.05; t < 0.595; t += 0.012) {
        canvas.drawLine(at(t, -tipR * 2), at(t - 0.008, tipR * 2), p);
      }
    case 'glass':
      canvas.drawRect(rect, Paint()..color = c.withValues(alpha: .7));
      canvas.drawLine(at(0.05, -tipR * .2), at(0.595, -tipR * .35), Paint()
        ..color = Colors.white.withValues(alpha: .8)
        ..strokeWidth = max(.5, tipR * .22));
    case 'gold':
      canvas.drawRect(rect, Paint()
        ..shader = LinearGradient(colors: [lighter(c, .5), c, darker(c, .25), lighter(c, .35)]).createShader(rect));
    case 'bamboo':
      canvas.drawRect(rect, Paint()..color = c);
      for (var t = 0.12; t < 0.595; t += 0.115) {
        canvas.drawRect(Rect.fromPoints(at(t, -tipR * 2), at(t + 0.008, tipR * 2)), Paint()..color = darker(c, .3));
      }
    default:
      canvas.drawRect(rect, Paint()..color = c);
      final grain = Paint()..strokeWidth = max(0.3, tipR * .1);
      for (var i = 0; i < 26; i++) {
        final dy = (hash(i, 5) - .5) * tipR * 2.4;
        canvas.drawLine(at(0.05 + hash(i, 1) * 0.1, dy), at(0.3 + hash(i, 2) * 0.3, dy),
            grain..color = (cue.shaft == 'ebony' ? lighter(c, .12) : darker(c, .15)).withValues(alpha: .4));
      }
  }
}

void _butt(Canvas canvas, CueSpec cue, double length, double tipR, Offset Function(double, double) at,
    void Function(double, double, Paint) band) {
  final base = rgb(cue.buttColour), acc = rgb(cue.accent), acc2 = rgb(cue.accent2);
  const t0 = 0.61, t1 = 0.93;
  final rect = Rect.fromPoints(at(t0, -tipR * 3), at(t1, tipR * 3));
  band(t0, t1, Paint()..color = base);
  Paint f(Color c) => Paint()..color = c;
  final w = t1 - t0;
  switch (cue.butt) {
    case 'stripes':
      for (var i = 0; i < 6; i++) {
        band(t0 + w * (i * 2 + 1) / 13, t0 + w * (i * 2 + 2) / 13, f(i.isEven ? acc : acc2));
      }
    case 'rings':
      for (var i = 0; i < 9; i++) {
        band(t0 + w * (i + .35) / 9, t0 + w * (i + .5) / 9, f(acc));
        band(t0 + w * (i + .6) / 9, t0 + w * (i + .65) / 9, f(acc2));
      }
    case 'diamonds':
      for (var i = 0; i < 8; i++) {
        final c = at(t0 + w * (i + .5) / 8, 0);
        canvas.drawPath(diamondPath(c, tipR * 1.6, tipR * 1.7), f(i.isEven ? acc : acc2));
      }
    case 'flames':
      for (var i = 0; i < 7; i++) {
        final x = t1 - w * 0.02, a = (i - 3) * tipR * .55;
        final len = w * (0.45 + 0.5 * hash(i, 4));
        final p = Path()
          ..moveTo(at(t1, a - tipR * .4).dx, at(t1, a - tipR * .4).dy)
          ..quadraticBezierTo(at(t1 - len * .5, a - tipR * .5).dx, at(t1 - len * .5, a - tipR * .3).dy, at(t1 - len, a).dx, at(t1 - len, a + (hash(i, 6) - .5) * tipR).dy)
          ..quadraticBezierTo(at(t1 - len * .5, a + tipR * .4).dx, at(t1 - len * .5, a + tipR * .6).dy, at(x, a + tipR * .4).dx, at(x, a + tipR * .4).dy)
          ..close();
        canvas.drawPath(p, f(acc));
        final base = at(t1, a);
        final m = Matrix4.identity()
          ..translateByDouble(base.dx, base.dy, 0, 1)
          ..scaleByDouble(.62, .5, 1, 1)
          ..translateByDouble(-base.dx, -base.dy, 0, 1);
        canvas.drawPath(p.transform(m.storage), f(acc2));
      }
    case 'camo':
      for (var i = 0; i < 28; i++) {
        canvas.drawOval(
            Rect.fromCenter(
                center: at(t0 + hash(i, 1) * w, (hash(i, 2) - .5) * tipR * 4),
                width: tipR * (1.5 + hash(i, 3) * 3),
                height: tipR * (1 + hash(i, 4) * 1.8)),
            f(i.isEven ? acc : acc2));
      }
    case 'stars':
      for (var i = 0; i < 12; i++) {
        canvas.drawPath(starPath(at(t0 + w * (i + .5) / 12, (hash(i, 2) - .5) * tipR * 2.4), tipR * (.5 + hash(i, 3) * .6)), f(i.isEven ? acc : acc2));
      }
    case 'spiral':
      final p = Paint()
        ..color = acc
        ..strokeWidth = tipR * .9;
      for (var t = t0 - 0.1; t < t1; t += 0.035) {
        canvas.drawLine(at(t, -tipR * 3), at(t + 0.07, tipR * 3), p);
      }
    case 'carbon':
      final p = Paint()
        ..color = lighter(base, .14)
        ..strokeWidth = max(0.4, tipR * .22);
      for (var t = t0 - 0.05; t < t1; t += 0.012) {
        canvas.drawLine(at(t, -tipR * 3), at(t + 0.015, tipR * 3), p);
        canvas.drawLine(at(t + 0.015, -tipR * 3), at(t, tipR * 3), p..color = darker(base, .25));
      }
    case 'fade':
      canvas.drawRect(rect, Paint()
        ..shader = LinearGradient(colors: [acc, base]).createShader(Rect.fromPoints(at(t1, 0), at(t0, 0))));
    case 'checks':
      final n = 14;
      for (var i = 0; i < n; i++) {
        for (var j = 0; j < 4; j++) {
          if ((i + j).isEven) continue;
          canvas.drawRect(Rect.fromPoints(at(t0 + w * i / n, -tipR * 3 + j * tipR * 1.5), at(t0 + w * (i + 1) / n, -tipR * 3 + (j + 1) * tipR * 1.5)), f(acc));
        }
      }
    case 'waves':
      for (var k = -1; k <= 1; k++) {
        final p = Path();
        for (var i = 0; i <= 40; i++) {
          final t = t0 + w * i / 40;
          final o = at(t, k * tipR * 1.1 + sin(i * .7) * tipR * .5);
          i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
        }
        canvas.drawPath(p, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = tipR * .5
          ..color = k.isEven ? acc : acc2);
      }
    case 'dragon':
      for (var i = 0; i < 16; i++) {
        for (var j = -2; j <= 2; j++) {
          final c = at(t0 + w * (i + (j.isOdd ? .5 : 0)) / 16, j * tipR * .9);
          canvas.drawArc(Rect.fromCenter(center: c, width: tipR * 1.5, height: tipR * 1.6), 0, pi, false, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = max(.4, tipR * .22)
            ..color = (i + j).isEven ? acc : acc2);
        }
      }
    case 'galaxy':
      canvas.drawRect(rect, Paint()
        ..shader = LinearGradient(colors: [base, mix(acc, base, .55), mix(acc2, base, .5), base]).createShader(rect));
      for (var i = 0; i < 40; i++) {
        canvas.drawCircle(at(t0 + hash(i, 1) * w, (hash(i, 2) - .5) * tipR * 4.6), max(.25, tipR * .12 * (1 + hash(i, 3))),
            f(Colors.white.withValues(alpha: .5 + hash(i, 4) * .5)));
      }
  }
}

void _inlays(Canvas canvas, CueSpec cue, double tipR, Offset Function(double, double) at) {
  if (cue.inlay == 'none') return;
  final c = rgb(cue.inlayColour);
  final p = Paint()..color = c;
  for (var i = 0; i < 4; i++) {
    final t = 0.625 + i * 0.016;
    switch (cue.inlay) {
      case 'diamonds':
        for (final s in [-1.0, 1.0]) {
          canvas.drawPath(diamondPath(at(t + .006, s * tipR * 1.0), tipR * .5, tipR * .75), p);
        }
        break;
      case 'dots':
        canvas.drawCircle(at(t, tipR * (i.isEven ? .55 : -.55)), tipR * .28, p);
      case 'stars':
        if (i.isEven) canvas.drawPath(starPath(at(t + .004, 0), tipR * .9), p);
      case 'lines':
        canvas.drawLine(at(0.62, tipR * (i - 1.5) * .6), at(0.66, tipR * (i - 1.5) * .6), p..strokeWidth = max(.4, tipR * .18));
      case 'hearts':
        if (i.isEven) canvas.drawPath(heartPath(at(t + .004, 0), tipR * .7), p);
    }
  }
}

void _charm(Canvas canvas, CueSpec cue, double length, double tipR) {
  final start = Offset(-length - tipR * .5, 0);
  final end = start + Offset(-tipR * 3.2, tipR * 2.2);
  canvas.drawLine(start, end, Paint()
    ..color = rgb(cue.accent)
    ..strokeWidth = max(.5, tipR * .2));
  final c = end + Offset(-tipR * .6, tipR * .9);
  final r = tipR * 1.5;
  switch (cue.charm) {
    case 'dice':
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: r * 1.7, height: r * 1.7), Radius.circular(r * .3)), Paint()..color = Colors.white);
      for (final o in const [Offset(-.4, -.4), Offset(.4, .4), Offset(0, 0), Offset(.4, -.4), Offset(-.4, .4)]) {
        canvas.drawCircle(c + o * r, r * .14, Paint()..color = Colors.black);
      }
    case 'star':
      canvas.drawPath(starPath(c, r), Paint()..color = const Color(0xFFFFD23F));
    case 'heart':
      canvas.drawPath(heartPath(c, r * .9), Paint()..color = const Color(0xFFE8456B));
    case 'ball':
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFF111111));
      canvas.drawCircle(c, r * .5, Paint()..color = Colors.white);
    case 'key':
      canvas.drawCircle(c + Offset(-r * .3, -r * .3), r * .45, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .22
        ..color = const Color(0xFFC9A24A));
      canvas.drawLine(c, c + Offset(r * .9, r * .9), Paint()
        ..strokeWidth = r * .22
        ..color = const Color(0xFFC9A24A));
    case 'clover':
      for (final o in const [Offset(0, -.5), Offset(0, .5), Offset(-.5, 0), Offset(.5, 0)]) {
        canvas.drawCircle(c + o * r, r * .5, Paint()..color = const Color(0xFF3DA35D));
      }
    case 'moon':
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFFF2E8C0));
      canvas.drawCircle(c + Offset(r * .45, -r * .2), r * .85, Paint()..color = darker(rgb(cue.buttColour), .1));
  }
}

/// A cue drawn level, for previews: its tip on the right.
class CuePicture extends StatelessWidget {
  const CuePicture(this.cue, {super.key, this.height = 36, this.angle = 0, this.showCharm = true});
  final CueSpec cue;
  final double height;
  final double angle;
  final bool showCharm;
  @override
  Widget build(BuildContext context) => CustomPaint(
      painter: _PreviewPainter(cue, angle, showCharm), size: Size.infinite, child: SizedBox(height: height, width: double.infinity));
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.cue, this.angle, this.showCharm);
  final CueSpec cue;
  final double angle;
  final bool showCharm;
  @override
  void paint(Canvas canvas, Size size) {
    final len = size.width * (showCharm ? .9 : .96) * cue.length.clamp(.85, 1.15) / 1.15;
    canvas.save();
    canvas.translate(size.width * .02 + len, size.height / 2);
    if (angle != 0) canvas.rotate(angle);
    // A preview is fatter than a real cue so the patterns can be seen.
    final butt = min(size.height * 0.42, len * 0.05);
    paintCue(canvas, showCharm ? cue : cue.copy(charm: 'none'), len, thickness: butt / 2 / 2.35 / (len * 0.0052));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PreviewPainter o) => o.cue != cue || o.angle != angle || o.showCharm != showCharm;
}

/// A small round picture of a cue on a slant, for lists and chairs.
class CueBadge extends StatelessWidget {
  const CueBadge(this.cue, {super.key, this.size = 40});
  final CueSpec cue;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _BadgePainter(cue)));
}

class _BadgePainter extends CustomPainter {
  _BadgePainter(this.cue);
  final CueSpec cue;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width * .96, size.height * .1);
    canvas.rotate(pi * .75);
    canvas.scale(1, 1);
    final len = size.width * 1.2;
    canvas.translate(0, 0);
    paintCue(canvas, cue.copy(charm: 'none', name: ''), len, thickness: size.height * 0.14 / (len * 0.0052));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BadgePainter o) => o.cue != cue;
}
