import 'dart:math';

import 'package:figgie_core/figgie_core.dart';

import 'traders.dart';

/// Plays one round on a simulated clock and returns it settled. Each trader
/// acts at random moments, on average every [reaction] seconds.
Round playRound(
  RoundRules rules,
  List<int> cash,
  List<TraderSettings> traders,
  Random random, {
  double seconds = 240,
  double reaction = 1.5,
  int oddFrom = 0,
}) {
  var r = Round.deal(rules, cash, random, oddFrom: oddFrom);
  final minds = [
    for (final t in traders) Mind.of(t, Random(random.nextInt(1 << 32)))
  ];
  double wait() => -log(1 - random.nextDouble()) * reaction;
  final next = [for (final _ in traders) wait()];
  while (true) {
    var i = 0;
    for (var k = 1; k < next.length; k++) {
      if (next[k] < next[i]) i = k;
    }
    final t = next[i];
    if (t >= seconds) return r.settle();
    next[i] = t + wait();
    final o = minds[i].decide(RoundView.of(r, i), t / seconds);
    if (o != null) r = r.apply(i, o, ms: (t * 1000).round());
  }
}

/// A running average with its 95% margin.
class Tally {
  int n = 0;
  double _sum = 0, _squares = 0;
  void add(num x) {
    n++;
    _sum += x;
    _squares += x * x;
  }

  double get mean => n == 0 ? 0 : _sum / n;
  double get margin => n < 2
      ? double.infinity
      : 1.96 * sqrt(max(0, _squares / n - mean * mean) / (n - 1));
  @override
  String toString() => '${mean >= 0 ? '+' : ''}${mean.toStringAsFixed(1)} '
      '±${margin.toStringAsFixed(1)}';
}
