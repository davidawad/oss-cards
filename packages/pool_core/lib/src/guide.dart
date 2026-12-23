import 'dart:math';

import 'ball.dart';
import 'geometry.dart';

/// Where the cue ball would go if struck dead straight along an angle: the
/// line to the first ball it meets, and the way the two balls part from there.
class Guide {
  const Guide(this.from, this.contact, this.hit, this.objectEnd, this.cueEnd,
      this.railFirst);

  /// The cue ball's centre now, and where it is when it touches something.
  final (double, double) from, contact;

  /// The ball it meets, or null when it reaches a cushion first.
  final int? hit;

  /// How far the struck ball runs on its line, and the cue ball's short run
  /// after the hit (the tangent line).
  final (double, double)? objectEnd, cueEnd;
  final bool railFirst;

  /// The angle the struck ball leaves at, when there is one.
  double? get objectAngle => hit == null
      ? null
      : atan2(objectEnd!.$2 - contact.$2, objectEnd!.$1 - contact.$1);
}

/// Aims the cue ball along [angle] on a table with [balls], ignoring spin.
Guide aimGuide(TableSpec spec, List<Ball> balls, double angle,
    {double objectLength = 0.9, double cueLength = 0.3}) {
  final cue = balls[cueBall];
  final dx = cos(angle), dy = sin(angle);
  // Where the centre meets a cushion.
  var tWall = double.infinity;
  if (dx > 1e-9) tWall = min(tWall, (spec.length - ballRadius - cue.x) / dx);
  if (dx < -1e-9) tWall = min(tWall, (ballRadius - cue.x) / dx);
  if (dy > 1e-9) tWall = min(tWall, (spec.width - ballRadius - cue.y) / dy);
  if (dy < -1e-9) tWall = min(tWall, (ballRadius - cue.y) / dy);
  var t = tWall;
  Ball? target;
  for (final b in balls) {
    if (b.id == cueBall || !b.live) continue;
    final px = b.x - cue.x, py = b.y - cue.y;
    final along = px * dx + py * dy;
    if (along <= 0) continue;
    final across2 = px * px + py * py - along * along;
    final r2 = 4 * ballRadius * ballRadius;
    if (across2 >= r2) continue;
    final hit = along - sqrt(r2 - across2);
    if (hit >= 0 && hit < t) {
      t = hit;
      target = b;
    }
  }
  final cx = cue.x + dx * t, cy = cue.y + dy * t;
  if (target == null) {
    return Guide((cue.x, cue.y), (cx, cy), null, null, null, true);
  }
  var nx = target.x - cx, ny = target.y - cy;
  final nl = sqrt(nx * nx + ny * ny);
  nx /= nl;
  ny /= nl;
  // The cue ball leaves along the tangent line, with a share of its speed
  // that falls as the cut gets thinner.
  final dot = dx * nx + dy * ny;
  var tx = dx - dot * nx, ty = dy - dot * ny;
  final tl = sqrt(tx * tx + ty * ty);
  (double, double)? cueEnd;
  if (tl > 1e-6) {
    tx /= tl;
    ty /= tl;
    final len = cueLength * (1 - dot.abs() * 0.8);
    cueEnd = (cx + tx * len, cy + ty * len);
  } else {
    cueEnd = (cx, cy);
  }
  return Guide((cue.x, cue.y), (cx, cy), target.id,
      (target.x + nx * objectLength, target.y + ny * objectLength), cueEnd, false);
}
