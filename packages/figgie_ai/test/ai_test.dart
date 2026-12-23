import 'dart:math';

import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';
import 'package:test/test.dart';

RoundView viewOf(Round r, int me) => RoundView.of(r, me);

/// Rounds in progress, reached by noisy trading.
Iterable<Round> midRounds(int n, int players, int seed) sync* {
  final rnd = Random(seed);
  for (var t = 0; t < n; t++) {
    var r = Round.deal(
        RoundRules(players: players), List.filled(players, 350), rnd);
    for (var k = 0; k < 40; k++) {
      try {
        r = r.apply(rnd.nextInt(players),
            Order(OrderKind.values[rnd.nextInt(4)], rnd.nextInt(4), 1 + rnd.nextInt(20)));
      } on IllegalOrder {
        continue;
      }
    }
    yield r;
  }
}

void main() {
  test('deck odds match a simulation with the same facts', () {
    // Rejection sampling: deal until the hand and the proven floors both fit.
    for (final players in [4, 5]) {
      final size = 40 ~/ players;
      final mine = players == 4 ? [2, 3, 3, 2] : [2, 2, 2, 2];
      final floors = [
        [2, 0, 1, 0],
        [0, 1, 0, 0],
        [0, 0, 0, 3],
        if (players == 5) [1, 0, 0, 0],
      ];
      final odds = deckOdds(Facts(size, mine, floors));
      expect(odds.fold(0.0, (a, b) => a + b), closeTo(1, 1e-9));
      final rnd = Random(4);
      final hits = List.filled(12, 0);
      var kept = 0;
      while (kept < 20000) {
        final i = rnd.nextInt(12);
        // Deal my hand directly, weighted by how likely this deck gives it.
        var w = 1.0;
        for (var s = 0; s < 4; s++) {
          for (var k = 0; k < mine[s]; k++) {
            w *= (allDecks[i].count(s) - k) / 12;
          }
        }
        if (rnd.nextDouble() > w) continue;
        final rest = [
          for (var s = 0; s < 4; s++)
            for (var k = mine[s]; k < allDecks[i].count(s); k++) s
        ]..shuffle(rnd);
        var ok = true;
        for (var p = 0; p < floors.length && ok; p++) {
          final h = List.filled(4, 0);
          for (final s in rest.sublist(p * size, (p + 1) * size)) {
            h[s]++;
          }
          for (var s = 0; s < 4; s++) {
            ok &= h[s] >= floors[p][s];
          }
        }
        if (!ok) continue;
        kept++;
        hits[i]++;
      }
      for (var i = 0; i < 12; i++) {
        expect(hits[i] / kept, closeTo(odds[i], .015), reason: 'deck $i');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('odds are calibrated: 30% things happen 30% of the time', () {
    final said = List.filled(10, 0.0), was = List.filled(10, 0);
    final n = List.filled(10, 0);
    // Fresh deals: once trading starts, what players do not offer is evidence
    // too, and the counter leaves that out on purpose.
    final rnd = Random(8);
    for (var t = 0; t < 20000; t++) {
      final r = Round.deal(const RoundRules(), List.filled(4, 350), rnd);
      final g = goalOdds(deckOdds(Facts.of(viewOf(r, 0))));
      for (var s = 0; s < 4; s++) {
        final b = min(9, (g[s] * 10).floor());
        n[b]++;
        said[b] += g[s];
        if (r.deck.goal == s) was[b]++;
      }
    }
    for (var b = 0; b < 10; b++) {
      if (n[b] < 1500) continue;
      expect(was[b] / n[b], closeTo(said[b] / n[b], .025), reason: 'bin $b');
    }
  });

  test('twelve of a suit in sight settles it', () {
    final o = goalOdds(deckOdds(Facts(10, [0, 0, 0, 10], [
      [0, 0, 0, 1], [0, 0, 0, 1], [0, 0, 0, 0] //
    ])));
    expect(o[0], closeTo(1, 1e-9), reason: 'spades have 12, so clubs pay');
  });

  test('splits: exact ones add up and the quick ones are close', () {
    for (final players in [4, 5]) {
      var worst = 0.0;
      for (final r in midRounds(12, players, 3)) {
        final v = viewOf(r, 1);
        final decks = deckOdds(Facts.of(v));
        for (var i = 0; i < 12; i++) {
          if (decks[i] < 1e-6) continue;
          final x = exactSplits(v, i);
          expect(x.fold(0.0, (a, b) => a + b.chance), closeTo(1, 1e-9));
          final s = allDecks[i].goal;
          for (final y in x) {
            expect(y.held.fold(0, (a, b) => a + b),
                allDecks[i].count(s) - v.hand[s]);
          }
        }
        final exact = Worth(v, decks, exact: true), quick = Worth(v, decks);
        for (var s = 0; s < 4; s++) {
          worst = max(worst, (exact.buy(s) - quick.buy(s)).abs());
        }
      }
      expect(worst, lessThan(3), reason: 'chips, $players players');
    }
  });

  test('worth is the average payout over deals with the same facts', () {
    // From the deal alone: what seat 0's holdings pay if nobody trades.
    final rnd = Random(12);
    final v = viewOf(
        Round.fixed(const RoundRules(), List.filled(4, 350), allDecks[11],
            const [[4, 2, 1, 3], [3, 2, 2, 3], [3, 3, 2, 2], [0, 3, 3, 4]]),
        0);
    final study = Study.of(v);
    final paid = Tally();
    while (paid.n < 4000) {
      final r = Round.deal(const RoundRules(), List.filled(4, 350), rnd);
      for (var p = 0; p < 4; p++) {
        if (List.generate(4, (s) => r.hands[p][s] == v.dealt[s])
            .every((x) => x)) {
          paid.add(r.settle().settlement!.total(p));
        }
      }
    }
    expect(paid.mean, closeTo(study.standing, paid.margin * 1.6));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('every trader only ever sends orders the market accepts', () {
    final rnd = Random(2);
    for (final players in [4, 5]) {
      for (final t in Trader.values) {
        for (var g = 0; g < 6; g++) {
          final cash = [for (var i = 0; i < players; i++) 50 + rnd.nextInt(200)];
          final r = playRound(RoundRules(players: players), cash, [
            for (var i = 0; i < players; i++)
              TraderSettings(
                  trader: i.isEven ? t : Trader.values[rnd.nextInt(9)],
                  mistakes: g == 0 ? .3 : 0)
          ], rnd, seconds: 60);
          expect(r.cash.fold(0, (a, b) => a + b), cash.fold(0, (a, b) => a + b));
        }
      }
    }
  });

  test('counting cards beats noise', () {
    final rnd = Random(6);
    final x = Tally();
    for (var g = 0; g < 300; g++) {
      final r = playRound(const RoundRules(), List.filled(4, 350), [
        for (var i = 0; i < 4; i++)
          TraderSettings(trader: i == g % 4 ? Trader.counter : Trader.noise)
      ], rnd);
      x.add(r.cash[g % 4] - 350);
    }
    expect(x.mean - x.margin, greaterThan(0));
  });
}
