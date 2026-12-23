import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oss_pool/pages/home_page.dart';
import 'package:oss_pool/paint/balls.dart';
import 'package:oss_pool/paint/cue.dart';
import 'package:oss_pool/paint/table.dart';
import 'package:pool_room/pool_room.dart';

void paintOn(Size size, void Function(Canvas, Size) draw) {
  final rec = ui.PictureRecorder();
  draw(Canvas(rec), size);
  rec.endRecording().dispose();
}

void main() {
  test('every cue, table and ball set paints at every size, quickly', () {
    final sw = Stopwatch()..start();
    for (final name in cuePresets.keys) {
      final cue = CueSpec.parse(name);
      for (final size in const [Size(300, 40), Size(64, 64), Size(900, 120)]) {
        paintOn(size, (c, s) {
          c.translate(s.width * .9, s.height / 2);
          paintCue(c, cue, s.width * .85, thickness: 1.5);
        });
      }
    }
    for (final name in tablePresets.keys) {
      final look = TableLook.parse(name);
      for (final size in const [Size(60, 30), Size(300, 160), Size(1000, 500), Size(20, 10), Size(9, 9)]) {
        paintOn(size, (c, s) => HeroPainter(look, const BallSet(), const CueSpec()).paint(c, s));
      }
      paintOn(const Size(500, 260), (c, s) => FloorPainter(look).paint(c, s));
    }
    for (final name in ballPresets.keys) {
      final set = BallSet.parse(name);
      paintOn(const Size(300, 300), (c, s) {
        for (var i = 0; i <= 15; i++) {
          BallArt.paint(c, Offset(20.0 + i * 16, 40), 14, i, set, BallArt.rest(i));
        }
      });
    }
    expect(sw.elapsed.inSeconds, lessThan(30));
  });
}
