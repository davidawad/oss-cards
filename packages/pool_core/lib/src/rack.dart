import 'dart:math';

import 'ball.dart';
import 'geometry.dart';

/// Which game is on the table.
enum Variant {
  eight('Eight ball', 'Fifteen balls: solids against stripes, then the eight.'),
  nine('Nine ball', 'Hit the lowest ball first. Pocket the nine to win.'),
  free('Free play', 'No rules. Just a table, a rack and a cue.');

  const Variant(this.label, this.doc);
  final String label, doc;

  /// Balls on the table, by number.
  List<int> get numbers => switch (this) {
        Variant.eight || Variant.free => [for (var i = 1; i <= 15; i++) i],
        Variant.nine => [for (var i = 1; i <= 9; i++) i],
      };
}

const _gap = 1e-4;

/// The balls set up for a break: racked at the foot spot, with the cue ball
/// on the head spot. [seed] shuffles the rack the way a person would, but
/// the same number always makes the same rack.
List<Ball> rackBalls(TableSpec spec, Variant v, int seed) {
  final rng = Random(seed);
  final (fx, fy) = spec.footSpot;
  final (hx, hy) = spec.headSpot;
  final row = sqrt(3) * ballRadius + _gap;
  final step = 2 * ballRadius + _gap;
  final spots = <(double, double)>[];
  if (v == Variant.nine) {
    // A diamond: 1 row, 2, 3, 2, 1.
    for (final (r, n) in [(0, 1), (1, 2), (2, 3), (3, 2), (4, 1)]) {
      for (var i = 0; i < n; i++) {
        spots.add((fx + r * row, fy + (i - (n - 1) / 2) * step));
      }
    }
  } else {
    for (var r = 0; r < 5; r++) {
      for (var i = 0; i <= r; i++) {
        spots.add((fx + r * row, fy + (i - r / 2) * step));
      }
    }
  }
  final ids = v.numbers.toList();
  final at = List<int>.filled(spots.length, 0);
  if (v == Variant.nine) {
    // The 1 at the head of the diamond, the 9 in the middle.
    final rest = [for (final n in ids) if (n != 1 && n != 9) n]..shuffle(rng);
    at[0] = 1;
    at[4] = 9;
    var k = 0;
    for (var i = 0; i < at.length; i++) {
      if (at[i] == 0) at[i] = rest[k++];
    }
  } else {
    // The 8 in the middle of the third row; a solid and a stripe in the two
    // back corners; the rest shuffled.
    final corners = [10, 14];
    final solid = (List.of([for (var i = 1; i <= 7; i++) i])..shuffle(rng)).first;
    final stripe = (List.of([for (var i = 9; i <= 15; i++) i])..shuffle(rng)).first;
    corners
      ..clear()
      ..addAll(rng.nextBool() ? [solid, stripe] : [stripe, solid]);
    final rest = [
      for (final n in ids)
        if (n != 8 && n != solid && n != stripe) n
    ]..shuffle(rng);
    at[10] = corners[0];
    at[14] = corners[1];
    at[4] = 8;
    var k = 0;
    for (var i = 0; i < at.length; i++) {
      if (at[i] == 0) at[i] = rest[k++];
    }
  }
  return [
    Ball(cueBall, hx, hy),
    for (var i = 0; i < spots.length; i++) Ball(at[i], spots[i].$1, spots[i].$2),
  ]..sort((a, b) => a.id.compareTo(b.id));
}
