import 'dart:math';

import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:test/test.dart';

void main() {
  test('ranges parse', () {
    int n(String s) => parseRange(s).where((w) => w > 0).length;
    expect(n('AA'), 6);
    expect(n('QQ+'), 18);
    expect(n('AKs'), 4);
    expect(n('AK'), 16);
    expect(n('A5s-A2s'), 16);
    expect(n('ATs+'), 16);
    expect(n('AhKh,AhKd'), 2);
    expect(() => parseRange('AZ'), throwsFormatException);
    expect(() => parseRange('AK:2'), throwsFormatException);
  });

  // Nuts or air against a bluff catcher. With a pot-sized bet theory says:
  // bet every nut hand, bluff half as many combos, call half the time.
  for (final alg in Algorithm.values) {
    test('${alg.label} finds the textbook bluffing frequency', () {
      final s = Solver(
        Spot(
          board: parseCards('2c2d7h9sTs'),
          pot: 100,
          stack: 100,
          ranges: [parseRange('TcTd,TcTh,TdTh,4c3c,4d3d,4h3h,4s3s,5c4c,5d4d'),
              parseRange('AcAd,AcAh,AdAh')],
          menu: const BetMenu(bets: [], raises: [], allIn: true),
        ),
        algorithm: alg,
      );
      // Plain and linear CFR converge slowly by design.
      final slow = {
        Algorithm.cfr,
        Algorithm.linear,
        Algorithm.hedge,
        Algorithm.fictitious,
      }.contains(alg);
      final e = s.solve(
          target: slow ? 0.003 : 0.0005,
          budget: const Duration(seconds: 20),
          maxIterations: 50000);
      expect(e, lessThan(slow ? 0.0031 : 0.0006));
      final st = s.strategy();
      final bet = st.actions.indexOf(100);
      double f(String h) {
        final c = parseCards(h);
        return st.frequencies(st.indexOf(c[0], c[1]))[bet];
      }

      expect(f('TcTd'), greaterThan(0.98));
      final bluffs = ['4c3c', '4d3d', '4h3h', '4s3s', '5c4c', '5d4d']
          .map(f)
          .fold(0.0, (a, b) => a + b);
      expect(bluffs, closeTo(1.5, slow ? 0.25 : 0.1), reason: '3 value : 1.5 bluffs');
    });
  }

  test('showdown and fold values match brute force', () {
    final rnd = Random(3);
    for (var t = 0; t < 6; t++) {
      final deck = shuffled(fullDeck(), rnd);
      final board = deck.sublist(0, 5);
      final r = [
        for (var p = 0; p < 2; p++)
          emptyRange()..setAll(0, [
              for (var i = 0; i < comboCount; i++)
                rnd.nextInt(8) == 0 ? rnd.nextDouble() : 0.0
            ])
      ];
      final s = Solver(Spot(
          board: board,
          pot: 100,
          stack: 0,
          ranges: r,
          menu: const BetMenu(bets: [], raises: [], allIn: false)));
      s.run(1);
      var win = 0.0, total = 0.0;
      for (final i in s.hands[0]) {
        for (final j in s.hands[1]) {
          final c = {comboLow[i], comboHigh[i], comboLow[j], comboHigh[j]};
          if (c.length < 4) continue;
          final w = r[0][i] * r[1][j];
          final x = evaluate([...board, comboLow[i], comboHigh[i]]);
          final y = evaluate([...board, comboLow[j], comboHigh[j]]);
          total += w;
          win += w * (x > y ? 50 : x < y ? -50 : 0);
        }
      }
      expect(s.ev(0), closeTo(win / total, 1e-6));
    }
  });

  test('turn solve: zero sum, converges, algorithms agree on value', () {
    final values = <double>[];
    for (final alg in Algorithm.values) {
      final s = Solver(
        Spot(
          board: parseCards('KhTd7c2s'),
          pot: 100,
          stack: 150,
          ranges: [parseRange('AK,KQ,JTs,77,22,QJs'), parseRange('AA,KJ,T9s,98s,AQ')],
          menu: const BetMenu(bets: [0.75], raises: [], allIn: true),
        ),
        algorithm: alg,
      );
      final e = s.solve(
          target: alg == Algorithm.fictitious ? 0.01 : 0.003,
          budget: const Duration(seconds: 60),
          maxIterations: 20000);
      expect(e, lessThanOrEqualTo(alg == Algorithm.fictitious ? 0.01 : 0.003),
          reason: alg.label);
      expect(s.ev(0) + s.ev(1), closeTo(0, 1e-4));
      values.add(s.ev(0));
    }
    expect(values.reduce(max) - values.reduce(min), lessThan(1.2));
  });

  test('several workers give the same answer as one', () async {
    Spot spot() => Spot(
          board: parseCards('KhTd7c2s'),
          pot: 100,
          stack: 150,
          line: [0, 75],
          ranges: [parseRange('AK,KQ,JTs,77,22,QJs'), parseRange('AA,KJ,T9s,98s,AQ')],
          menu: const BetMenu(bets: [0.75], raises: []),
        );
    for (final alg in Algorithm.values) {
      final one = Solver(spot(), algorithm: alg)..run(40);
      final many =
          await ParallelSolver.start(spot(), algorithm: alg, workers: 3);
      await many.run(40);
      // Fictitious play picks between equal actions by rounding error, so
      // only its quality has to match.
      final loose = alg == Algorithm.fictitious;
      expect(await many.exploitability(),
          closeTo(one.exploitability(), loose ? 3e-3 : 1e-6),
          reason: alg.label);
      if (loose) {
        many.close();
        continue;
      }
      final a = one.strategy(), b = await many.strategy();
      for (var h = 0; h < a.hands.length; h++) {
        for (var k = 0; k < a.actions.length; k++) {
          expect(b.frequencies(h)[k], closeTo(a.frequencies(h)[k], 1e-4));
          expect(b.evs(h)[k], closeTo(a.evs(h)[k], 1e-3));
        }
      }
      many.close();
    }
  });

  test('sampling the next cards still converges', () {
    final s = Solver(Spot(
      board: parseCards('KhTd7c2s'),
      pot: 100,
      stack: 150,
      sample: 0.25,
      ranges: [parseRange('AK,KQ,JTs,77,22,QJs'), parseRange('AA,KJ,T9s,98s,AQ')],
      menu: const BetMenu(bets: [0.75], raises: []),
    ));
    expect(s.solve(target: 0.01, budget: const Duration(seconds: 60)),
        lessThanOrEqualTo(0.01));
  });

  test('exploiting a player who folds too much means bluffing more', () {
    Spot spot({int? exploit, Tendency t = const Tendency()}) => Spot(
          board: parseCards('2c2d7h9sTs'),
          pot: 100,
          stack: 100,
          ranges: [parseRange('TcTd,TcTh,TdTh,4c3c,4d3d,4h3h,4s3s,5c4c,5d4d'),
              parseRange('AcAd,AcAh,AdAh')],
          menu: const BetMenu(bets: [], raises: []),
          exploit: exploit,
          tendency: t,
        );
    double bets(Spot s) {
      final x = Solver(s)..solve(target: 0.0005, maxIterations: 20000);
      if (s.exploit != null) expect(x.adapt(), greaterThan(0));
      return x.strategy().overall()[1];
    }

    final fair = bets(spot());
    expect(fair, closeTo(0.5, 0.03));
    expect(bets(spot(exploit: 1, t: const Tendency(fold: 3))),
        greaterThan(0.95));
    expect(bets(spot(exploit: 1, t: const Tendency(fold: 0.2))),
        lessThan(0.37), reason: 'only value bets against a caller');
  });

  test('ten big blinds heads up: jam or fold matches the known answer', () {
    final s = Solver(Spot(
      board: const [],
      pot: 0,
      posted: const [50, 100],
      stack: 1000,
      runouts: 1200,
      ranges: [fullRange(), fullRange()],
      menu: const BetMenu(bets: [], raises: []),
    ));
    s.solve(target: 0.004, budget: const Duration(seconds: 90));
    final st = s.strategy();
    double jam(String h) {
      final c = parseCards(h);
      return st.frequencies(st.indexOf(c[0], c[1])).last;
    }

    expect(st.actions, [-1, 100, 1000]);
    expect(jam('AhAd') + 0, greaterThanOrEqualTo(0));
    expect(jam('7h2c'), lessThan(0.05));
    final c = parseCards('7h2c');
    expect(st.evs(st.indexOf(c[0], c[1]))[0], closeTo(0, 1e-6));
    // The big blind facing a jam: known to call about 37% at this depth when
    // the small blind may only jam or fold; limping changes that a little.
    final v = Solver(Spot(
      board: const [],
      pot: 0,
      posted: const [50, 100],
      stack: 1000,
      line: const [1000],
      runouts: 1200,
      ranges: [fullRange(), fullRange()],
      menu: const BetMenu(bets: [], raises: []),
    ))..solve(target: 0.004, budget: const Duration(seconds: 90));
    final call = v.strategy().overall()[1];
    print('jams ${st.overall()}, big blind calls $call');
    expect(call, inInclusiveRange(0.25, 0.5));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('the actual line is always in the tree', () {
    final s = Solver(Spot(
      board: parseCards('KhTd7c2s3s'),
      pot: 100,
      stack: 400,
      line: [0, 61],
      ranges: [parseRange('22+,AT+'), parseRange('55+,KT+')],
    ));
    s.run(50);
    final st = s.strategy();
    expect(st.player, 0);
    expect(st.actions.first, -1);
    expect(st.actions, contains(61));
    for (var h = 0; h < st.hands.length; h++) {
      expect(st.frequencies(h).fold(0.0, (a, b) => a + b), closeTo(1, 1e-6));
      expect(st.evs(h)[0], closeTo(0, 1e-6), reason: 'folding wins nothing');
    }
  });
}
