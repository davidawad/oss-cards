import 'dart:math';

import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:test/test.dart';

/// Plays [line] from fresh stacks and returns the view of the seat to act.
(HandView, List<HandEvent>) at(List<int> stacks, String hole, String board,
    List<Act> line, {Rules rules = const Rules(smallBlind: 5, bigBlind: 10), int button = 0, required int seat}) {
  final n = stacks.length, k = rules.variant.holeCards;
  final order = [for (var i = 1; i <= n; i++) (button + i) % n];
  final mine = parseCards(hole), b = parseCards(board);
  final rest = shuffled(
      fullDeck(lowRank: rules.variant.lowRank)
          .where((c) => !mine.contains(c) && !b.contains(c))
          .toList(),
      Random(4));
  final holes = {
    for (final i in order)
      i: i == seat ? mine : [for (var c = 0; c < k; c++) rest.removeLast()]
  };
  final deck = [
    for (var c = 0; c < k; c++)
      for (final i in order) holes[i]![c],
    ...b,
    ...rest,
  ];
  final log = <HandEvent>[];
  var (:hand, :events) = Hand.start(rules, stacks, button, deck);
  log.addAll(events);
  for (final a in line) {
    (:hand, :events) = hand.apply(a);
    log.addAll(events);
  }
  expect(hand.toAct, seat);
  return (HandView.of(hand, seat), log);
}

double share(SampleResult r, bool Function(int) f) => [
      for (final (i, a) in r.actions.indexed)
        if (f(a)) r.frequency[i]
    ].fold(0.0, (a, b) => a + b);

void main() {
  test('the fast simulator matches the rules engine', () {
    final rnd = Random(9);
    for (var t = 0; t < 8000; t++) {
      final v = Variant.values[rnd.nextInt(4)];
      final n = 2 + rnd.nextInt(min(6, v.maxSeats - 1));
      final stacks = [for (var i = 0; i < n; i++) 1 + rnd.nextInt(300)];
      final total = stacks.fold(0, (a, b) => a + b);
      final rules = Rules(
          variant: v,
          betting: Betting.values[rnd.nextInt(3)],
          smallBlind: 2,
          bigBlind: 6,
          ante: rnd.nextInt(3));
      var h = Hand.start(rules, stacks, rnd.nextInt(n),
          shuffled(fullDeck(lowRank: v.lowRank), rnd)).hand;
      if (h.over) continue;
      final s = Sim.of(HandView.of(h, h.toAct))
        ..lastRaise = 6
        ..raises = 1;
      while (!h.over) {
        expect(s.toAct, h.toAct);
        expect(s.street, h.street.index);
        final l = h.legal;
        expect(s.canCheck, l.canCheck);
        expect(s.callCost, l.callCost);
        expect(s.raiseRange, (l.minRaiseTo, l.maxRaiseTo));
        final a = l.coerce(switch (rnd.nextInt(5)) {
          0 => const Act.fold(),
          1 || 2 => const Act.call(),
          _ => Act.raiseTo(rnd.nextInt(300)),
        });
        s.play(switch (a.kind) {
          ActKind.fold => -1,
          ActKind.raise => a.to,
          _ => s.currentBet,
        });
        h = h.apply(a).hand;
      }
      expect(s.over, isTrue);
      final strength = [
        for (final x in h.seats)
          x.live && h.board.length == 5 ? strengthOf(v, x.hole, h.board) : 0
      ];
      var paid = 0.0;
      for (var i = 0; i < n; i++) {
        final back = s.payout(i, strength);
        paid += back;
        // Odd chips differ by at most one per pot.
        expect(s.stack(i) + back, closeTo(h.seats[i].stack, n.toDouble()));
      }
      expect(paid + [for (var i = 0; i < n; i++) s.stack(i)].fold(0, (a, b) => a + b),
          closeTo(total, 1e-6));
    }
  });

  for (final how in Sampler.values) {
    test('${how.label}: obvious decisions come out right', () async {
      final s = SampleSettings(
          sampler: how,
          seconds: 60,
          maxRounds: how == Sampler.mccfr ? 6000 : 60000,
          workers: 1);
      // Six players, first to act.
      var (v, log) = at([1000, 1000, 1000, 1000, 1000, 1000], 'AhAd', '',
          const [], seat: 3);
      var r = await sample(v, log, s, 1);
      print('${how.name} AA first in: ${r.actions} ${r.frequency.map((x) => x.toStringAsFixed(2)).toList()} ev ${r.ev.map((x) => x.toStringAsFixed(1)).toList()} rounds ${r.rounds} positions ${r.positions}');
      expect(share(r, (a) => a < 0), lessThan(0.05));
      if (how == Sampler.rollout) {
        expect(r.ev.reduce(max), inInclusiveRange(5, 250),
            reason: 'aces are good, not magic');
      }
      (v, log) = at([1000, 1000, 1000, 1000, 1000, 1000], '7h2c', '',
          const [], seat: 3);
      r = await sample(v, log, s, 1);
      print('${how.name} 72o first in: ${r.actions} ${r.frequency.map((x) => x.toStringAsFixed(2)).toList()} ev ${r.ev.map((x) => x.toStringAsFixed(1)).toList()}');
      expect(share(r, (a) => a < 0), greaterThan(0.75));
      // Three to the river with the nuts, then with nothing, facing a bet.
      const line = [
        Act.call(), Act.call(), Act.check(), //
        Act.check(), Act.check(), Act.check(),
        Act.check(), Act.check(), Act.check(),
        Act.raiseTo(30),
      ];
      (v, log) = at([500, 500, 500], 'AhKh', 'QhJhTh2c3d', line, seat: 2);
      r = await sample(v, log, s, 1);
      print('${how.name} nuts: ${r.actions} ${r.frequency.map((x) => x.toStringAsFixed(2)).toList()} ev ${r.ev.map((x) => x.toStringAsFixed(1)).toList()}');
      expect(share(r, (a) => a > 30), greaterThan(0.6), reason: 'raise nuts');
      (v, log) = at([500, 500, 500], '5c4c', 'QhJhTh2d8s', line, seat: 2);
      r = await sample(v, log, s, 1);
      expect(share(r, (a) => a == 30), lessThan(0.15), reason: 'never call');
    }, timeout: const Timeout(Duration(minutes: 5)));
  }

  test('Omaha, five-card Omaha, short deck and fixed limit all run', () async {
    for (final (variant, hole) in [
      (Variant.omaha, 'AhAdKhKd'),
      (Variant.omaha5, 'AhAdKhKd9c'),
      (Variant.shortDeck, 'AhAd')
    ]) {
      for (final how in Sampler.values) {
        final (v, log) = at([800, 800, 800, 800], hole, '', const [],
            rules: Rules(
                variant: variant,
                betting: Betting.potLimit,
                smallBlind: 5,
                bigBlind: 10),
            seat: 3);
        final r = await sample(
            v, log, SampleSettings(
                sampler: how,
                seconds: 60,
                maxRounds: how == Sampler.mccfr ? 1500 : 20000,
                workers: 1), 2);
        print('${variant.name} ${how.name}: ${r.actions} ${r.frequency.map((x) => x.toStringAsFixed(2)).toList()} ev ${r.ev.map((x) => x.toStringAsFixed(1)).toList()}');
        if (how != Sampler.search) {
          expect(share(r, (a) => a < 0), lessThan(0.25),
              reason: '${variant.name} ${how.name}');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('on random rivers, self-play and search stay near the exact solver',
      () async {
    final rnd = Random(5);
    final loss = {Sampler.mccfr: 0.0, Sampler.search: 0.0};
    const spots = 12;
    for (var t = 0; t < spots; t++) {
      var (:hand, :events) = Hand.start(
          const Rules(smallBlind: 5, bigBlind: 10),
          [400, 400], 0, shuffled(fullDeck(), rnd));
      final log = [...events];
      void go(Act a) {
        (:hand, :events) = hand.apply(a);
        log.addAll(events);
      }

      go(const Act.raiseTo(25));
      go(const Act.call());
      while (hand.street != Street.river) {
        go(const Act.check());
      }
      if (t.isOdd) go(const Act.raiseTo(35));
      final v = HandView.of(hand, hand.toAct);
      final exact = Solver(spotOf(
          v,
          log,
          Beliefs.fromLog(v, log),
          const StudySettings(
              bets: [0.5, 1.0], raises: [1.0], maxRaises: 2))!)
        ..solve(target: 0.002);
      final st = exact.strategy();
      final ev = st.evs(st.indexOf(v.hole[0], v.hole[1]));
      for (final how in loss.keys.toList()) {
        final r = await sample(
            v,
            log,
            SampleSettings(
                sampler: how,
                bets: const [0.5, 1.0],
                raises: const [1.0],
                laterBets: const [1.0],
                workers: 1,
                seconds: 60,
                maxRounds: how == Sampler.mccfr ? 12000 : 150000),
            3);
        var got = 0.0;
        for (final (i, a) in r.actions.indexed) {
          got += r.frequency[i] * ev[st.actions.indexOf(a)];
        }
        loss[how] = loss[how]! + (ev.reduce(max) - got) / v.pot / spots;
      }
    }
    print('average loss, share of the pot: $loss');
    expect(loss.values.reduce(max), lessThan(0.03));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('heads up before the flop, the solver fits the hand', () async {
    for (final line in [
      const <Act>[],
      const [Act.call()],
      const [Act.raiseTo(25)],
      const [Act.raiseTo(25), Act.raiseTo(80)],
    ]) {
      final seat = line.length.isEven ? 0 : 1;
      final (v, log) = at([300, 300], 'AhAd', '', line, seat: seat);
      final a = await analyse(v, log,
          settings: const StudySettings(
              seconds: 20, target: 0.02, workers: 1, runouts: 40));
      expect(a.method, Method.preflop);
      expect(a.best.act.kind, isNot(ActKind.fold));
      expect(a.options.every((o) => o.ev != null), isTrue);
      expect(a.options.fold(0.0, (s, o) => s + o.frequency), closeTo(1, 1e-6));
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('notes learn habits, and hunting them pays', () async {
    final notes = Notes();
    for (var i = 0; i < 80; i++) {
      notes.learn(const [
        HandEvent('bigBlind', seat: 0, amount: 10),
        HandEvent('raise', seat: 0, amount: 30),
        HandEvent('fold', seat: 1),
      ]);
    }
    final t = notes.tendencyOf(1);
    expect(t.fold, greaterThan(1.5));
    expect(notes.tendencyOf(3).balanced, isTrue);
    final (v, log) = at([400, 400], '9c8c', 'KsTd4d2s3h', const [
      Act.call(), Act.check(), Act.check(), Act.check(), //
      Act.check(), Act.check(),
    ], seat: 1);
    final settings = const StudySettings(target: 0.002, workers: 1);
    final a = await analyse(v, log,
        settings: settings.using(Engine.auto, against: t));
    expect(a.gain, greaterThan(0));
  });
}
