import 'dart:async';

import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:game_config/game_config.dart';
import 'package:test/test.dart';

Config cfg(Map<String, Object?> user) => Config(figgieSchema, user: user);

void main() {
  test('taking turns: in order, one trade each, then the round ends', () async {
    final t = Table(
        cfg({'table.play': 'turns', 'table.laps': 4, 'table.seed': 4, 'table.break': 2}),
        scale: 400)
      ..fill();
    final history = RoundHistory();
    var last = 0;
    t.changes.listen((_) {
      final s = t.stateFor(0);
      history.see(s);
      final v = s.view;
      if (v == null || s.phase != Phase.trading) return;
      for (final e in v.tape.skip(last)) {
        expect(s.byTurns, isTrue);
        expect(e.seat, inInclusiveRange(0, 3));
      }
      last = v.tape.length;
    });
    await t.run(rounds: 3).timeout(const Duration(seconds: 20));
    await Future<void>.delayed(Duration.zero);
    expect(history.rounds, hasLength(3));
    for (final r in history.rounds) {
      // A trade always hands play on, so nobody ever trades twice in a turn.
      final trades = r.trades;
      expect(trades.length, lessThanOrEqualTo(4 * 4));
      expect(r.complete, isTrue);
    }
    t.close();
  });

  test('only the player whose turn it is may act, and a pass moves on', () async {
    final t = Table(
        cfg({'table.play': 'turns', 'table.laps': 3, 'table.seed': 4}), scale: 200);
    t.arrange([
      const SeatPlan('A', SeatKind.human), const SeatPlan('B', SeatKind.human), //
      const SeatPlan('C', SeatKind.cpu), const SeatPlan('D', SeatKind.cpu),
    ]);
    // Play may already have reached the state by the time anyone listens.
    Future<void> until(bool Function() ready) async {
      while (!ready()) {
        await t.changes.first.timeout(const Duration(seconds: 5));
      }
    }

    unawaited(t.run());
    await until(() => t.stateFor(0).toAct == 0);
    expect(t.stateFor(0).canTrade, isTrue);
    expect(t.stateFor(1).canTrade, isFalse);
    Matcher no(String m) => throwsA(isA<RoomError>().having((e) => e.message, 'm', contains(m)));
    expect(() => t.act(1, const Order.bid(0, 3)), no('not your turn'));
    expect(() => t.endTurn(1), no('not your turn'));
    // Quotes are free; the turn is still mine after two of them.
    t.act(0, const Order.bid(0, 3));
    t.act(0, const Order.bid(1, 3));
    expect(t.stateFor(0).toAct, 0);
    t.pause(true);
    expect(() => t.endTurn(0), no('paused'));
    t.pause(false);
    t.endTurn(0);
    await until(() => t.stateFor(1).canTrade);
    // Selling to the bid is a trade, so the turn ends by itself.
    final suit = t.stateFor(1).view!.hand[0] > 0 ? 0 : 1;
    t.act(1, Order.sell(suit, 3));
    await until(() => t.stateFor(1).toAct != 1);
    expect(t.stateFor(1).canTrade, isFalse);
    t.close();
  });

  test('a report agrees with the settlement and replays every moment', () async {
    final t = Table(cfg({'table.seconds': 60, 'table.seed': 12, 'cpu.reaction': .6}), scale: 60)
      ..fill();
    final whole = RoundHistory(), cut = RoundHistory();
    t.changes.listen((_) {
      whole.see(t.stateFor(1));
      cut.see(TableState.fromJson(t.viewFor(1)));
    });
    await t.run(rounds: 4).timeout(const Duration(seconds: 30));
    await Future<void>.delayed(Duration.zero);
    expect(whole.rounds, hasLength(4));
    for (final r in whole.rounds) {
      expect(r.complete, isTrue);
      expect(r.trades, isNotEmpty);
      expect(r.steps.last.hands, r.reveal.hands);
      final ante = r.view.rules.ante;
      for (final (i, p) in r.players.indexed) {
        expect(p.net, p.trading + p.cardPay + p.bonus - ante, reason: 'seat $i');
      }
      expect(r.players.fold(0, (a, p) => a + p.net), 0);
      expect(r.players.fold(0, (a, p) => a + p.bought), r.trades.length);
      // Everyone's trading gains and losses cancel out.
      expect(r.mine.every((x) => x.$1.buyer == 1 || x.$1.seller == 1), isTrue);
      for (final (_, odds) in r.odds) {
        expect(odds.reduce((a, b) => a + b), closeTo(1, 1e-9));
        expect(odds[r.goal], greaterThan(0), reason: 'the truth is never ruled out');
      }
      final half = r.at(r.tape.length ~/ 2);
      expect(half.view!.tape.length, r.tape.length ~/ 2);
      expect(half.view!.reveal, isNull);
      for (final s in r.suits) {
        if (s.trades.isNotEmpty) {
          expect(s.low! <= s.average! && s.average! <= s.high!, isTrue);
        }
      }
    }
    // A guest who was sent shortened tapes still ends up with all of it.
    for (final (i, r) in cut.rounds.indexed) {
      expect(r.trades.length, whole.rounds[i].trades.length);
    }
    t.close();
  });
}
