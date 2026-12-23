import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Canvas, Color, Colors, MaskFilter, BlurStyle, Offset, Paint, PaintingStyle, Size;
import 'package:oss_pool/paint/balls.dart';
import 'package:oss_pool/paint/cue.dart';
import 'package:pool_room/pool_room.dart';

/// Draws the launcher icons. Run by tool/make_pool_icons.sh, which sets ICONS.
final dir = Platform.environment['ICONS'];

const _set = BallSet();

Future<void> _fonts() async {
  await (FontLoader('packages/table_kit/Manrope')..addFont(rootBundle.load('packages/table_kit/assets/fonts/Manrope.ttf'))).load();
}

/// The picture for [variant]: [full] fills the square with its background, and
/// otherwise only the artwork is drawn, small enough for an adaptive icon.
void art(Canvas c, double s, String variant, {required bool full}) {
  final ctr = Offset(s / 2, s / 2);
  if (full) {
    final bg = switch (variant) {
      'chalk' => const [Color(0xFFF7F1E3), Color(0xFFE2D8C0)],
      'felt' => const [Color(0xFF1F7A54), Color(0xFF0E4A32)],
      'neon' => const [Color(0xFF2A1260), Color(0xFF0B0716)],
      _ => const [Color(0xFF16261F), Color(0xFF070D0A)],
    };
    c.drawRect(Offset.zero & Size(s, s), Paint()
      ..shader = ui.Gradient.radial(ctr, s * .75, bg));
  }
  void ball(Offset at, double r, int id, {Color? glow}) {
    if (glow != null) {
      c.drawCircle(at, r * 1.28, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .11
        ..color = glow
        ..maskFilter = MaskFilter.blur(BlurStyle.solid, r * .08));
    }
    BallArt.paint(c, at, r, id, _set, BallArt.rest(id), numbers: true);
  }

  // Adaptive icons are cropped to a circle or squircle, so the artwork sits
  // well inside the square.
  final u = full ? 1.0 : 0.86;
  switch (variant) {
    case 'chalk':
      final r = s * .21 * u, at = ctr + Offset(-s * .06, s * .08) * u;
      c.save();
      c.translate(at.dx + r * .95, at.dy - r * .95);
      c.rotate(pi * .75);
      paintCue(c, const CueSpec(), s * 1.1, thickness: s / 120);
      c.restore();
      ball(at, r, 0);
    case 'felt':
      final r = s * .125 * u;
      final base = ctr + Offset(-s * .1, 0) * u;
      final ids = [1, 2, 3, 8, 5, 6];
      var i = 0;
      for (var row = 0; row < 3; row++) {
        for (var j = 0; j <= row; j++) {
          ball(base + Offset(row * r * 1.78, (j - row / 2) * r * 2.05), r, ids[i++ % ids.length]);
        }
      }
    case 'neon':
      ball(ctr, s * .25 * u, 8, glow: const Color(0xFFFF3DA5));
      c.drawCircle(ctr, s * .35 * u, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * .012
        ..color = const Color(0xFF00D9E8)
        ..maskFilter = MaskFilter.blur(BlurStyle.solid, s * .006));
    default:
      ball(ctr, s * .31 * u, 8);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('draws the launcher icons', () async {
    final out = dir;
    if (out == null) return;
    await _fonts();
    Future<void> write(String name, double s, void Function(Canvas) draw) async {
      final rec = ui.PictureRecorder();
      draw(Canvas(rec));
      final image = await rec.endRecording().toImage(s.round(), s.round());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    }

    for (final v in ['eight', 'chalk', 'felt', 'neon']) {
      await write('icon-$v', 1024, (c) => art(c, 1024, v, full: true));
      await write('fg-$v', 432, (c) => art(c, 432, v, full: false));
    }
    // The single-colour version the launcher may tint.
    await write('mono', 432, (c) {
      c.drawCircle(const Offset(216, 216), 432 * .31 * .86, Paint()..color = Colors.white);
    });
  });
}
