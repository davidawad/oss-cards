import 'dart:async';

import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:game_config/game_config.dart';
import 'package:test/test.dart';

TableState stateOf(Round r) => TableState(
    version: 1,
    phase: r.over ? Phase.reveal : Phase.trading,
    round: 1,
    rounds: 0,
    me: 0,
    seats: const [null, null, null, null],
    view: RoundView.of(r, 0),
    length: const Duration(minutes: 4),
    left: Duration.zero,
    paused: false);

void main() {
  test('a round read by hand', () {
    // Spades 12 and hearts 8, so clubs are the goal.
    var r = Round.fixed(
            const RoundRules(),
            List.filled(4, 350),
            allDecks.firstWhere((d) => d.twelve == 3 && d.eight == 2),
            const [
          [4, 2, 1, 3], [3, 2, 2, 3], [3, 3, 2, 2], [0, 3, 3, 4] //
        ])
        .apply(1, const Order.offer(3, 9))
        .apply(0, const Order.buy(3, 9))
        .apply(2, const Order.bid(1, 4))
        .apply(0, const Order.sell(1, 4));
    final t = RoundTracker();
    expect(t.feed(stateOf(r)), isEmpty);
    final live = RoundTracker(seat: 0)..feed(stateOf(r));
    final gone = live.quit().single;
    expect((gone.net, gone.facts['left']), (-50 - 9 + 4, 1));
    r = r.settle();
    final p = t.feed(stateOf(r)).single;
    final end = r.settlement!;
    expect(p.net, -50 - 9 + 4 + end.total(0));
    expect((p.risked, p.pot, p.unit, p.stack), (59, 200, 50, r.cash[0]));
    expect((p.facts['bought'], p.facts['sold'], p.facts['traded']), (1, 1, -5));
    expect(p.facts['goalCards'], end.goalCards[0]);
    expect(p.won, end.bonus[0] > 0);
    expect(t.feed(stateOf(r)), isEmpty, reason: 'each round counts once');
    expect(t.quit(), isEmpty);
    expect(figgieStats([p]).first.rows.first.value, '2.0');
  });

  test('the ledger matches the table over several rounds', () async {
    final t = Table(
        Config(figgieSchema, user: {
          'table.seconds': 20, 'table.rounds': 6, 'table.seed': 5, //
          'table.cash': 60, 'table.break': 2,
        }),
        scale: 60)
      ..fill();
    final tracker = RoundTracker(seat: 0), l = Ledger();
    final s = l.buyIn(60, game: 'Figgie', unit: 50);
    t.changes.listen((_) {
      for (final p in tracker.feed(t.stateFor(-1))) {
        l.record(s.id, p);
      }
    });
    await t.run();
    await Future<void>.delayed(Duration.zero);
    expect([for (final p in l.plays) p.net],
        [for (final h in t.history) (h['net'] as List)[0]]);
    expect(l.plays.length, 6);
    expect(l.plays.fold(0, (a, p) => a + p.net), s.profit);
    expect(l.worth, 10000 + l.topUps + s.profit);
    t.close();
  });
}
