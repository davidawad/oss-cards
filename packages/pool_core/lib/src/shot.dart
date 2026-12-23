import 'dart:math';

import 'ball.dart';
import 'geometry.dart';

/// One stroke of the cue: where it points, how hard, and where on the cue
/// ball it strikes.
class Shot {
  const Shot(this.angle, this.power,
      {this.side = 0, this.top = 0, this.boost = 1, this.reach = 1});

  /// Direction in radians, 0 along +x, turning towards +y.
  final double angle;

  /// 0 to 1 of the hardest stroke.
  final double power;

  /// Where the tip meets the ball: -1 to 1 across (right is +) and up (top
  /// spin is +). A stroke at the edge of the circle is [maxOffset] of the
  /// radius from the centre.
  final double side, top;

  /// A power-up's multiplier on top of [power], and on how far off centre the
  /// tip may go. 1 is none.
  final double boost, reach;

  /// The fastest the cue ball leaves the tip, in metres per second.
  static const hardest = 7.5;

  /// How far off centre the tip may be, as a share of the ball's radius.
  static const maxOffset = 0.55;

  /// The cue ball's speed from this stroke.
  double get speed => hardest * power.clamp(0.0, 1.0) * boost;

  /// Gives [b] the speed and spin of this stroke.
  void strike(Ball b) {
    final v = speed;
    final dx = cos(angle), dy = sin(angle);
    b.vx = dx * v;
    b.vy = dy * v;
    // A tip at height h above the centre gives 2.5 v h / R² of spin: 0.4 R
    // up is a natural roll.
    final k = 2.5 * v / (ballRadius * ballRadius);
    final h = top * maxOffset * reach * ballRadius,
        a = side * maxOffset * reach * ballRadius;
    // Top spin turns the ball about the axis across its path, side spin about
    // the vertical one.
    b.wx = -dy * k * h;
    b.wy = dx * k * h;
    b.wz = k * a;
    // Striking right of centre pushes the ball a little left (squirt): the
    // more English, the more.
    final squirt = 0.04 * side * maxOffset * reach;
    final c = cos(squirt), s = sin(squirt);
    final vx = b.vx * c - b.vy * s, vy = b.vx * s + b.vy * c;
    b.vx = vx;
    b.vy = vy;
  }

  Map<String, Object?> toJson() => {
        'angle': angle,
        'power': power,
        'side': side,
        'top': top,
        if (boost != 1) 'boost': boost,
        if (reach != 1) 'reach': reach,
      };
  factory Shot.fromJson(Map<String, Object?> j) => Shot(
      (j['angle'] as num).toDouble(), (j['power'] as num).toDouble(),
      side: (j['side'] as num? ?? 0).toDouble(),
      top: (j['top'] as num? ?? 0).toDouble(),
      boost: (j['boost'] as num? ?? 1).toDouble(),
      reach: (j['reach'] as num? ?? 1).toDouble());
}
