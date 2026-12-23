// Does the market feel shared? Three made-up CPUs and one player who only
// watches, as when a person is thinking. Reports how much of the time every
// offer on screen comes from one seat, and which styles are to blame.
//   dart run bin/quotes.dart [rounds] [level]
import 'dart:math';

import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:game_config/game_config.dart';

void main(List<String> args) {
  final rounds = args.isEmpty ? 400 : int.parse(args[0]);
  final levels = args.length < 2 ? ['mixed', 'easy', 'medium', 'hard', 'expert'] : [args[1]];
  final config = Config(figgieSchema);
  for (final level in levels) {
    var shown = 0.0, alone = 0.0, bidShown = 0.0, bidAlone = 0.0;
    var filled = 0.0, trades = 0;
    final share = <double>[], hog = <Trader, int>{}, seen = <Trader, int>{};
    for (var g = 0; g < rounds; g++) {
      final rnd = Random(g * 101 + 7);
      final own = [for (var i = 0; i < 3; i++) madeFiggieCpu(rnd.nextInt(1 << 30), level)];
      final dials = [for (final o in own) config.traderFor(o)];
      final minds = [for (final d in dials) Mind.of(d, Random(rnd.nextInt(1 << 30)))];
      final pace = [for (final o in own) config.reactionFor(o)];
      double wait(int i) => -log(1 - rnd.nextDouble()) * pace[i];
      final next = [for (var i = 0; i < 3; i++) wait(i)];
      var r = Round.deal(const RoundRules(), List.filled(4, 350), rnd);
      var now = 0.0;
      final time = List.filled(4, 0.0);
      while (true) {
        final i = [0, 1, 2].reduce((a, b) => next[b] < next[a] ? b : a);
        final until = min(240.0, next[i]);
        for (final (quotes, isAsk) in [(r.offers, true), (r.bids, false)]) {
          final who = [for (final q in quotes.nonNulls) q.seat];
          if (isAsk) {
            filled += who.length * (until - now);
            for (final w in who) {
              time[w] += until - now;
            }
          }
          if (who.length < 2) continue;
          final one = who.toSet().length == 1;
          if (isAsk) {
            shown += until - now;
            if (one) alone += until - now;
          } else {
            bidShown += until - now;
            if (one) bidAlone += until - now;
          }
        }
        now = until;
        if (next[i] >= 240) break;
        next[i] += wait(i);
        final o = minds[i].decide(RoundView.of(r, i + 1), now / 240);
        if (o != null) r = r.apply(i + 1, o, ms: (now * 1000).round());
      }
      trades += r.tape.where((e) => e.kind == EventKind.trade).length;
      final all = time.reduce((a, b) => a + b);
      if (all > 0) {
        final top = time.reduce(max) / all;
        share.add(top);
        final who = dials[time.indexOf(time.reduce(max)) - 1].trader;
        if (top > .6) hog[who] = (hog[who] ?? 0) + 1;
      }
      for (final d in dials) {
        seen[d.trader] = (seen[d.trader] ?? 0) + 1;
      }
    }
    String pc(double a, double b) => '${(100 * a / max(1e-9, b)).round()}%';
    final worst = hog.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    print('$level: all offers from one seat ${pc(alone, shown)} of the time, all bids '
        '${pc(bidAlone, bidShown)}; busiest seller holds '
        '${pc(share.fold(0, (a, b) => a + b), share.length.toDouble())} of offers; '
        '${(filled / rounds / 240).toStringAsFixed(1)} suits on offer, '
        '${(trades / rounds).round()} trades');
    print('   over 60%: ${worst.take(4).map((e) => '${e.key.label} ${e.value}/${seen[e.key]}').join(', ')}');
  }
}
