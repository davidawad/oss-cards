import 'dart:async';
import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:test/test.dart';

void main() {
  test('a replay ends exactly where the hand did, at every table', () async {
    final rnd = Random(4);
    var hands = 0;
    for (final variant in ['holdem', 'omaha', 'shortDeck']) {
      for (final (seats, ante, straddle) in [(2, 0, false), (4, 3, true), (6, 0, false)]) {
        final table = Table(
            Config(pokerSchema, user: {
              'motion.speed': 20.0, 'cpu.brain': 'random', 'table.variant': variant,
              'table.seats': seats, 'table.stack': 300, 'table.ante': ante, //
              'table.straddle': straddle, 'table.seed': 5 + rnd.nextInt(99),
            }),
            thinkInline: true)
          ..fill();
        final history = HandHistory();
        final seen = <int, List<TableState>>{};
        final sub = table.changes.listen((_) {
          final s = table.stateFor(0);
          history.see(s);
          (seen[s.handNumber] ??= []).add(s);
        });
        await table.run(hands: 40);
        await Future<void>.delayed(Duration.zero);
        for (final h in history.hands) {
          final v = h.view!, steps = history.replayOf(h);
          if (!h.settled) continue;
          hands++;
          final end = steps.last.view!;
          expect(end.board, v.board);
          expect(end.payouts, v.payouts);
          for (var i = 0; i < seats; i++) {
            expect(end.seats[i].stack, v.seats[i].stack, reason: '$variant seat $i');
            expect(end.seats[i].committed, v.seats[i].committed);
            expect(end.seats[i].folded, v.seats[i].folded);
          }
          final total = [for (final x in steps.first.view!.seats) x.stack + x.committed]
              .fold(0, (a, b) => a + b);
          for (final f in steps) {
            final w = f.view!;
            expect(w.seats.every((x) => x.stack >= 0 && x.bet >= 0), isTrue);
            if (!f.settled) {
              expect([for (final x in w.seats) x.stack + x.committed].fold(0, (a, b) => a + b),
                  total);
            }
          }
          // Whoever was about to act live is about to act in the replay.
          final live = [
            for (final s in seen[h.handNumber]!)
              if (s.phase == Phase.playing) s.view!.toAct
          ];
          final again = [for (final f in steps) if (f.view!.toAct >= 0) f.view!.toAct];
          expect(live, containsAllInOrder(again));
        }
        await sub.cancel();
        table.close();
      }
    }
    expect(hands, greaterThan(150));
  });

  test('a shared device never keeps cards nobody showed', () async {
    final table = Table(
        Config(pokerSchema, user: {
          'motion.speed': 20.0, 'cpu.brain': 'random', 'table.seats': 3 //
        }),
        thinkInline: true)
      ..fill();
    final history = HandHistory()..shared = true;
    table.changes.listen((_) => history.see(table.stateFor(1)));
    await table.run(hands: 15);
    await Future<void>.delayed(Duration.zero);
    for (final h in history.hands) {
      final shown = {for (final e in h.log) if (e.type == 'show') e.seat};
      for (final f in history.replayOf(h)) {
        for (final (i, x) in f.view!.seats.indexed) {
          if (!shown.contains(i)) expect(x.hole, isNull);
        }
      }
    }
    table.close();
  });

  test('stats count what happened', () {
    HandEvent e(String t, int s, [int a = 0]) => HandEvent(t, seat: s, amount: a);
    TableState hand(int n, List<HandEvent> log) => TableState(
          version: n, phase: Phase.between, handNumber: n, me: 0, turn: 0, //
          seats: const [
            SeatInfo('A', SeatKind.human, 0, ''), SeatInfo('B', SeatKind.cpu, 0, '') //
          ],
          view: HandView(
              rules: const Rules(), me: 0, button: 0, board: const [], street: Street.done,
              toAct: -1, currentBet: 0, pot: 0, pots: const [], payouts: const [0, 0], legal: null,
              seats: const [
                SeatView(stack: 100, bet: 0, committed: 2, folded: false, dealt: true, hole: null),
                SeatView(stack: 100, bet: 0, committed: 2, folded: false, dealt: true, hole: null),
              ]),
          log: log, boardShown: 0, settled: true, paused: false,
        );
    final h = HandHistory()
      ..see(hand(1, [
        e('smallBlind', 0, 1), e('bigBlind', 1, 2), e('raise', 0, 6), e('call', 1, 4), //
        const HandEvent('board', cards: [0, 1, 2], label: 'flop'),
        e('bet', 1, 5), e('raise', 0, 15), e('call', 1, 10),
      ]))
      ..see(hand(2, [e('smallBlind', 1, 1), e('bigBlind', 0, 2), e('fold', 1)]));
    final a = h.statsOf(0, 'A'), b = h.statsOf(1, 'B');
    expect((a.hands, a.played, a.raised, a.bets, a.calls), (2, 1, 1, 1, 0));
    expect((b.hands, b.played, b.raised, b.bets, b.calls), (2, 1, 0, 1, 1));
    expect(b.aggression, 1);
    expect(h.statsOf(1, 'Someone else').hands, 0);
  });

  test('decisions come back exactly as they were faced', () async {
    var checked = 0;
    for (final (variant, seats, ante) in [('holdem', 3, 2), ('omaha', 4, 0), ('holdem', 2, 0)]) {
      final table = Table(
          Config(pokerSchema, user: {
            'motion.speed': 20.0, 'cpu.brain': 'random', 'table.variant': variant, //
            'table.seats': seats, 'table.stack': 400, 'table.ante': ante, 'table.seed': 8,
          }),
          thinkInline: true)
        ..fill();
      final live = <int, List<TableState>>{}, history = HandHistory();
      table.changes.listen((_) {
        final s = table.stateFor(1);
        history.see(s);
        if (s.myTurn) {
          final at = live[s.handNumber] ??= [];
          // The table announces a turn twice; the log tells decisions apart.
          if (at.isEmpty || at.last.log.length != s.log.length) at.add(s);
        }
      });
      await table.run(hands: 40);
      await Future<void>.delayed(Duration.zero);
      for (final h in history.hands.where((h) => h.settled)) {
        final faced = live[h.handNumber] ?? const [];
        final got = decisionsOf(TableState.fromJson(h.toJson()), 1);
        expect(got.length, faced.length, reason: '$variant hand ${h.handNumber}');
        for (final (k, d) in got.indexed) {
          final was = faced[k].view!;
          expect(d.view.toJson(), was.toJson());
          expect(d.log.map((e) => e.toJson()), faced[k].log.map((e) => e.toJson()));
          checked++;
        }
        if (h.handNumber % 8 == 0 && got.isNotEmpty) {
          final a = analyseHand(h, 1, samples: 200);
          expect(a.decisions.length, got.length);
          for (final j in a.decisions) {
            expect(j.agreement, inInclusiveRange(0, 1.0001));
            expect(j.quick.equity, inInclusiveRange(0, 1));
          }
          for (final o in a.odds) {
            if (o.truth case final t?) expect(t, inInclusiveRange(0, 1));
          }
        }
      }
      table.close();
    }
    expect(checked, greaterThan(100));
  });
}
