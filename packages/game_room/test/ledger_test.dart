import 'dart:convert';
import 'dart:math';

import 'package:game_room/game_room.dart';
import 'package:test/test.dart';

final t0 = DateTime(2026, 1, 1, 20);
Played hand(int n, int net, int stack,
        {int risked = 20, int unit = 10, double seconds = 30, bool? won, int pot = 50}) =>
    Played(
        at: t0.add(Duration(minutes: n)),
        number: n,
        net: net,
        risked: risked,
        pot: pot,
        unit: unit,
        stack: stack,
        won: won ?? net > 0,
        seconds: seconds);

void check(Ledger l) {
  final profit = l.sessions.fold(0, (t, s) => t + s.profit);
  expect(l.worth, l.start + l.topUps + profit);
  for (final s in l.sessions) {
    expect(l.playsOf(s.id).fold(0, (t, p) => t + p.net), s.profit);
  }
}

void main() {
  test('a session by hand: buy in, win, lose, go broke, rebuy, leave', () {
    final l = Ledger();
    final s = l.buyIn(1000, game: 'Test', unit: 10, now: t0);
    expect((l.balance, l.atTable, l.worth), (9000, 1000, 10000));
    l.record(s.id, hand(1, 200, 1200));
    l.record(s.id, hand(2, -1200, 0));
    expect((s.bought, s.profit, l.balance), (1000, -1000, 9000));
    // The next hand starts with 1,000 again, so the table must have refilled.
    l.record(s.id, hand(3, 50, 1050));
    expect((s.bought, s.profit, l.balance), (2000, -950, 8000));
    // The table resets the stack to 1,000: 50 comes back.
    l.record(s.id, hand(4, -100, 900));
    expect((s.returned, s.profit), (50, -1050));
    l.rebuy(s.id, 100, now: t0);
    check(l);
    l.cashOut(s.id, now: t0.add(const Duration(hours: 1)));
    expect((l.balance, l.atTable), (8950, 0));
    expect((s.hands, s.seconds), (4, 120.0));
    check(l);
    expect(() => l.record(s.id, hand(5, 1, 1)), throwsStateError);
  });

  test('a short balance is refused, lent, or topped up', () {
    final l = Ledger(start: 500);
    expect(() => l.buyIn(800, game: 'T', unit: 10),
        throwsA(isA<NotEnoughChips>().having((e) => e.short, 'short', 300)));
    final s = l.buyIn(800, game: 'T', unit: 10, lend: true, now: t0);
    expect((l.topUps, l.balance), (300, 0));
    l.record(s.id, hand(1, -800, 0));
    l.record(s.id, hand(2, 10, 810)); // Rebought with an empty balance.
    expect((l.topUps, l.balance), (1100, 0));
    l.topUp(5000);
    expect(l.balance, 5000);
    check(l);
  });

  test('figures worked out by hand', () {
    final s = Stats([
      hand(1, 30, 1030, pot: 90),
      hand(2, -10, 1020, risked: 10),
      hand(3, -50, 970, risked: 50, pot: 110),
      hand(4, 50, 1020, risked: 20),
    ], bought: 1000);
    expect(s.net, 20);
    expect(s.series, [0, 30, 20, -30, 20]);
    expect(s.downswing, 60);
    expect(s.wonShare, .5);
    expect(s.returnOnRisk, closeTo(20 / 100, 1e-12));
    expect(s.roi, closeTo(.02, 1e-12));
    expect(s.perHour, closeTo(20 / 120 * 3600, 1e-9));
    expect((s.best!.number, s.worst!.number, s.biggestPot), (4, 3, 110));
    // In units: 3, -1, -5, 5. Mean .5; squares 6.25+2.25+30.25+20.25 = 59.
    expect(s.rate, closeTo(50, 1e-9));
    expect(s.rateError, closeTo(sqrt(59 / 3 / 4) * 100, 1e-9));
    expect(s.sure, isFalse);
    final none = Stats([]);
    expect((none.net, none.rate, none.wonShare), (0, null, null));
    expect(none.series, [0]);
  });

  test('a steady winner is beyond luck, a swingy one is not', () {
    final r = Random(1);
    Stats of(int mean, int swing, int n) => Stats([
          for (var i = 1; i <= n; i++) hand(i, mean + r.nextInt(2 * swing + 1) - swing, 1000)
        ]);
    expect(of(5, 20, 1000).sure, isTrue);
    expect(of(0, 200, 1000).range!.$1, lessThan(0));
    expect(of(5, 1, 10).sure, isFalse, reason: 'ten hands prove nothing');
  });

  test('replaying the saved events gives the same ledger; a crash is closed', () {
    final saved = <String>[];
    final l = Ledger(start: 3000)..sink = (e) => saved.add(jsonEncode(e));
    final r = Random(5);
    for (var k = 0; k < 6; k++) {
      final s = l.buyIn(500, game: 'T"$k', unit: 10, lend: true, now: t0);
      var stack = 500;
      for (var i = 1; i < 40; i++) {
        if (stack == 0 || r.nextInt(9) == 0) stack = 500;
        final net = max(-stack, r.nextInt(300) - 150);
        stack += net;
        l.record(s.id, hand(i, net, stack));
      }
      if (k < 5) l.cashOut(s.id);
      check(l);
    }
    final back = Ledger(start: 3000);
    for (final e in saved) {
      back.replay((jsonDecode(e) as Map).cast());
    }
    expect((back.balance, back.atTable, back.plays.length),
        (l.balance, l.atTable, l.plays.length));
    expect(back.sessions.first.open, isTrue);
    final worth = back.worth;
    back.closeLoose();
    expect((back.balance, back.atTable), (worth, 0));
    expect(back.sessions.first.end, t0.add(const Duration(minutes: 39)));
    check(back);
    final csv = l.csv().split('\n');
    expect(csv.length, l.plays.length + 1);
    expect(csv[1], contains('"T""0"'));
  });

  test('unseen hands and broke players are told apart from refills', () {
    final w = StackWatch();
    expect(w.begin(1, 1000), isNull);
    w.end(1200);
    expect(w.begin(2, 1200), isNull);
    w.end(900);
    expect(w.begin(5, 700), (net: -200, stack: 700));
    w.end(600);
    expect(w.begin(8, 1000), (net: -600, stack: 0), reason: 'broke, refilled');
    w.end(1100);
    expect(w.begin(9, 1000), isNull, reason: 'the table resets stacks');
    w.end(1100);
    expect(w.begin(12, 1000), isNull);
    final v = StackWatch()..begin(1, 1000);
    expect(v.begin(2, 940), (net: -60, stack: 940),
        reason: 'the end of hand 1 was never seen');
  });

  test('the clock skips pauses and long silences', () {
    var t = t0;
    final c = PlayClock(() => t);
    void after(int s, {bool paused = false}) {
      t = t.add(Duration(seconds: s));
      c.look(paused: paused);
    }

    after(0);
    after(10);
    after(5, paused: true);
    after(600, paused: false);
    after(4000);
    expect(c.take(), 10 + 5 + 180);
    expect(c.take(), 0);
  });
}
