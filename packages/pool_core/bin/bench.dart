import 'dart:math';

import 'package:pool_core/pool_core.dart';

/// How long shots take to work out. Run with `dart run bin/bench.dart`.
void main() {
  const spec = TableSpec();
  final rng = Random(1);
  var total = Stopwatch()..start();
  var sims = 0, seconds = 0.0;
  for (var i = 0; i < 300; i++) {
    final g = PoolGame(spec, Variant.eight, seed: i);
    g.placeCue(spec.headSpot.$1, spec.headSpot.$2);
    final c = g.copy();
    final o = c.shoot(Shot((rng.nextDouble() - .5) * .1, 1));
    seconds += o.duration;
    sims++;
  }
  print('breaks: ${(total.elapsedMicroseconds / sims / 1000).toStringAsFixed(1)} ms each, '
      '${(seconds / sims).toStringAsFixed(1)} s of play each');
  total = Stopwatch()..start();
  sims = 0;
  seconds = 0;
  final g = PoolGame(spec, Variant.eight, seed: 3);
  g.placeCue(0.6, 0.6);
  g.shoot(const Shot(0, 1));
  for (var i = 0; i < 500; i++) {
    final c = g.copy();
    if (c.inHand) {
      final (x, y) = c.nearestPlace(1, 0.6);
      c.placeCue(x, y);
    }
    final o = c.shoot(Shot(rng.nextDouble() * 6.28, 0.2 + rng.nextDouble() * 0.6));
    seconds += o.duration;
    sims++;
  }
  print('open table: ${(total.elapsedMicroseconds / sims / 1000).toStringAsFixed(2)} ms each, '
      '${(seconds / sims).toStringAsFixed(1)} s of play each');
}
