import 'dart:math';

/// Metres throughout. A regulation ball is 57.15 mm across.
const double ballRadius = 0.028575;

/// Where a ball can end up: the ball number is its id. 0 is the cue ball.
const int cueBall = 0;

/// One cushion: a straight face between two pocket jaws.
class Cushion {
  const Cushion(this.axis, this.at, this.lo, this.hi, this.side);

  /// 0: the face runs along x (a long rail), 1: along y (a short rail).
  final int axis;

  /// Where the face is on the other axis.
  final double at;

  /// The stretch of the face, along its own axis.
  final double lo, hi;

  /// +1 when the table is on the positive side of the face, -1 on the negative.
  final int side;
}

/// A table: size, and how wide the pockets are. The playing surface runs from
/// cushion face to cushion face, `0..length` by `0..width`.
class TableSpec {
  const TableSpec(
      {this.length = 2.54,
      this.width = 1.27,
      this.cornerMouth = 0.118,
      this.sideMouth = 0.132});

  /// The three sizes people know, by the length of the table in feet.
  factory TableSpec.feet(int feet, {double mouths = 1}) {
    final (l, w) = switch (feet) {
      7 => (1.93, 0.97),
      8 => (2.24, 1.12),
      _ => (2.54, 1.27),
    };
    return TableSpec(
        length: l,
        width: w,
        cornerMouth: 0.118 * mouths,
        sideMouth: 0.132 * mouths);
  }

  final double length, width, cornerMouth, sideMouth;

  /// The same table with every pocket mouth [k] times as wide.
  TableSpec scaled(double k) => k == 1
      ? this
      : TableSpec(
          length: length,
          width: width,
          cornerMouth: cornerMouth * k,
          sideMouth: sideMouth * k);

  /// How far a corner pocket's jaws are from the corner along each rail.
  double get cornerTip => cornerMouth / sqrt2;

  /// Pocket centres: corners and the middle of each long rail, numbered
  /// 0 (0,0), 1 (middle, 0), 2 (length, 0), 3 (0, width), 4, 5.
  List<(double, double)> get pockets => [
        (0, 0),
        (length / 2, 0),
        (length, 0),
        (0, width),
        (length / 2, width),
        (length, width),
      ];

  /// Where the cue ball is placed for the break, and where the rack points.
  double get headString => length / 4;
  (double, double) get headSpot => (length / 4, width / 2);
  (double, double) get footSpot => (length * 3 / 4, width / 2);

  List<Cushion> get cushions {
    final a = cornerTip, h = sideMouth / 2, m = length / 2;
    return [
      Cushion(0, 0, a, m - h, 1),
      Cushion(0, 0, m + h, length - a, 1),
      Cushion(0, width, a, m - h, -1),
      Cushion(0, width, m + h, length - a, -1),
      Cushion(1, 0, a, width - a, 1),
      Cushion(1, length, a, width - a, -1),
    ];
  }

  /// The ends of every cushion face: a ball can strike these like posts.
  List<(double, double)> get jawTips {
    final a = cornerTip, h = sideMouth / 2, m = length / 2;
    return [
      for (final y in [0.0, width]) ...[
        (a, y), (m - h, y), (m + h, y), (length - a, y), //
      ],
      for (final x in [0.0, length]) ...[(x, a), (x, width - a)],
    ];
  }

  /// The pocket a ball centre at (x, y) has dropped into, or -1. A ball drops
  /// once its centre crosses the line between the jaws.
  int pocketAt(double x, double y) {
    final a = cornerTip;
    final dx = min(x, length - x), dy = min(y, width - y);
    if (dx + dy < a) {
      return (y < width / 2 ? 0 : 3) + (x < length / 2 ? 0 : 2);
    }
    if ((x - length / 2).abs() < sideMouth / 2) {
      if (y < 0) return 1;
      if (y > width) return 4;
    }
    return -1;
  }

  /// Whether a ball centre is somewhere a ball can rest.
  bool onCloth(double x, double y, [double margin = ballRadius]) =>
      x >= margin && x <= length - margin && y >= margin && y <= width - margin;
}
