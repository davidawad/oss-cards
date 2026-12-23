import 'dart:math';

import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:test/test.dart';

/// Plays [hands] hands and returns each seat's net chips, seats rotating.
Future<List<int>> play(List<BrainSettings> brains, int hands, int seed,
    {Rules rules = const Rules(smallBlind: 5, bigBlind: 10)}) async {
  final rnd = Random(seed);
  final net = List.filled(brains.length, 0);
  for (var g = 0; g < hands; g++) {
    final deck = shuffled(fullDeck(lowRank: rules.variant.lowRank), rnd);
    final log = <HandEvent>[];
    var (:hand, :events) = Hand.start(rules,
        List.filled(brains.length, 1000), g % brains.length, deck);
    log.addAll(events);
    while (!hand.over) {
      final v = HandView.of(hand, hand.toAct);
      final a = await think(v, log, brains[hand.toAct], random: rnd);
      (:hand, :events) = hand.apply(a); // throws if illegal
      log.addAll(events);
    }
    for (var i = 0; i < net.length; i++) {
      net[i] += hand.seats[i].stack - 1000;
    }
  }
  return net;
}

void main() {
  test('equity matches known match-ups', () {
    double eq(String a, String b) => equity(
          variant: Variant.holdem,
          hole: parseCards(a),
          board: const [],
          opponents: [parseRange(b)],
          random: Random(5),
          samples: 60000,
        );
    expect(eq('AhAd', 'KK'), closeTo(0.82, 0.01));
    expect(eq('AhKh', 'QQ'), closeTo(0.46, 0.01));
    expect(eq('7h2c', 'AA'), closeTo(0.12, 0.012));
  });

  test('preflop order is sane', () {
    final r = preflopRank(Variant.holdem);
    double of(String s) {
      final c = parseCards(s);
      return r[comboOf(c[0], c[1])];
    }

    expect(of('AhAd'), lessThan(of('KhKd')));
    expect(of('AhKh'), lessThan(of('AhKd')));
    expect(of('AhKd'), lessThan(0.06));
    expect(of('7h2c'), greaterThan(0.9));
  });

  test('beliefs tighten with aggression and respect the board', () {
    var h = Hand.start(const Rules(smallBlind: 5, bigBlind: 10),
        [1000, 1000], 0, shuffled(fullDeck(), Random(2)));
    final log = [...h.events];
    for (final a in [
      const Act.raiseTo(25),
      const Act.raiseTo(80),
      const Act.call()
    ]) {
      h = h.hand.apply(a);
      log.addAll(h.events);
    }
    final b = Beliefs.fromLog(HandView.of(h.hand, h.hand.toAct), log);
    double total(int i) => b.ranges[i].fold(0.0, (x, y) => x + y);
    expect(total(1), lessThan(260));
    expect(total(1), greaterThan(20));
    for (final c in h.hand.board) {
      for (var i = 0; i < comboCount; i++) {
        if (comboLow[i] == c || comboHigh[i] == c) {
          expect(b.ranges[0][i], 0);
        }
      }
    }
  });

  test('every brain plays every variant legally', () async {
    for (final v in Variant.values) {
      for (final bet in Betting.values) {
        await play([
          for (final b in Brain.values)
            BrainSettings(
                brain: b,
                study: const StudySettings(
                    seconds: 0.05, samples: 60, workers: 1, runouts: 10))
        ], 6, 11,
            rules: Rules(
                variant: v, betting: bet, smallBlind: 5, bigBlind: 10));
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('odds beats random and the calling station', () async {
    const quick = StudySettings(samples: 300);
    for (final weak in [Brain.random, Brain.station]) {
      final net = await play([
        const BrainSettings(brain: Brain.odds, study: quick),
        BrainSettings(brain: weak, study: quick)
      ], 3000, 21);
      print('odds vs ${weak.name}: ${net[0] / 3000 / 10 * 100} bb/100');
      expect(net[0], greaterThan(0));
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
