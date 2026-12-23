import 'dart:convert';
import 'dart:math';

import 'package:cards/cards.dart';
import 'package:figgie_core/figgie_core.dart';
import 'package:test/test.dart';

const c = 0, d = 1, h = 2, s = 3;
Deck deck(int twelve, int eight) =>
    allDecks.firstWhere((x) => x.twelve == twelve && x.eight == eight);

/// Spades 12, hearts 8: clubs are the goal with 10 cards, bonus 100.
Round clubsGoal({List<int> cash = const [350, 350, 350, 350], int odd = 0}) =>
    Round.fixed(
        const RoundRules(),
        cash,
        deck(s, h),
        const [
          [4, 2, 1, 3],
          [3, 2, 2, 3],
          [3, 3, 2, 2],
          [0, 3, 3, 4],
        ],
        oddFrom: odd);

Matcher refused(String why) => throwsA(isA<IllegalOrder>()
    .having((e) => e.message, 'message', contains(why)));

void main() {
  group('decks', () {
    test('exactly the twelve official decks and bonuses', () {
      // From figgie.com: spades, clubs, hearts, diamonds, bonus.
      const official = {
        '12,10,10,8,100', '12,10,8,10,100', '12,8,10,10,120', //
        '8,12,10,10,120', '10,12,10,8,100', '10,12,8,10,100',
        '10,8,12,10,100', '8,10,12,10,100', '10,10,12,8,120',
        '10,10,8,12,120', '10,8,10,12,100', '8,10,10,12,100',
      };
      const r = RoundRules();
      expect({
        for (final x in allDecks)
          '${x.count(s)},${x.count(c)},${x.count(h)},${x.count(d)},${r.bonus(x)}'
      }, official);
      for (final x in allDecks) {
        expect(x.counts.fold(0, (a, b) => a + b), 40);
        expect(x.goal, isNot(x.twelve));
        expect(x.count(x.goal), anyOf(8, 10));
      }
    });
    test('deals are even, complete and every deck is equally likely', () {
      final random = Random(5);
      final seen = List.filled(12, 0);
      for (var t = 0; t < 24000; t++) {
        final n = t.isEven ? 4 : 5;
        final r = Round.deal(RoundRules(players: n), List.filled(n, 350), random);
        seen[allDecks.indexOf(r.deck)]++;
        expect(r.hands.every((x) => x.fold(0, (a, b) => a + b) == 40 ~/ n), isTrue);
      }
      for (final x in seen) {
        expect(x, closeTo(2000, 200));
      }
    });
    test('ante: 50 each for four, 40 each for five, both a pot of 200', () {
      expect(const RoundRules().ante, 50);
      expect(const RoundRules(players: 5).ante, 40);
      expect(clubsGoal().cash, [300, 300, 300, 300]);
    });
    test('suits parse', () {
      expect(parseSuit('Spade'), s);
      expect(parseSuit('h'), h);
      expect(() => parseSuit('stars'), throwsFormatException);
    });
  });

  group('market', () {
    test('quotes must improve; crossing trades at the resting price', () {
      var r = clubsGoal().apply(0, const Order.bid(c, 5));
      expect(() => r.apply(1, const Order.bid(c, 5)), refused('beat 5'));
      r = r.apply(1, const Order.bid(c, 6)).apply(2, const Order.offer(c, 12));
      expect(() => r.apply(1, const Order.offer(c, 12)), refused('under 12'));
      final t = r.apply(0, const Order.bid(c, 50));
      expect(t.cash, [288, 300, 312, 300]);
      expect(t.hands[0][c], 5);
      expect(t.hands[2][c], 2);
    });
    test('a trade cancels every quote in every suit', () {
      var r = clubsGoal()
          .apply(0, const Order.bid(c, 5))
          .apply(1, const Order.offer(d, 9))
          .apply(2, const Order.bid(h, 3))
          .apply(3, const Order.offer(s, 4));
      r = r.apply(2, const Order.buy(s, 4));
      expect([...r.bids, ...r.offers], everyElement(isNull));
      expect(() => r.apply(1, const Order.sell(c, 5)), refused('nobody'));
    });
    test('no trading with yourself', () {
      final r = clubsGoal()
          .apply(0, const Order.offer(c, 9))
          .apply(0, const Order.bid(c, 5));
      expect(() => r.apply(0, const Order.buy(c, 9)), refused('own offer'));
      expect(() => r.apply(0, const Order.sell(c, 5)), refused('own bid'));
      expect(() => r.apply(0, const Order.bid(c, 9)), refused('yourself'));
      expect(() => r.apply(0, const Order.offer(c, 5)), refused('yourself'));
    });
    test('no cards you lack, no money you lack', () {
      final r = clubsGoal(cash: [60, 350, 350, 350]);
      expect(() => r.apply(3, const Order.offer(c, 9)), refused('no clubs'));
      expect(() => r.apply(0, const Order.bid(c, 11)), refused('only 10'));
      final q = r.apply(1, const Order.bid(c, 5)).apply(1, const Order.offer(d, 20));
      expect(() => q.apply(3, const Order.sell(c, 5)), refused('no clubs'));
      expect(() => q.apply(0, const Order.buy(d, 20)), refused('only 10'));
      expect(() => r.apply(0, const Order.bid(c, 0)), refused('prices run'));
      expect(() => r.apply(9, const Order.bid(c, 1)), refused('no such seat'));
    });
    test('a late tap never pays a worse price than it saw', () {
      final r = clubsGoal().apply(1, const Order.offer(c, 12));
      expect(() => r.apply(0, const Order.buy(c, 9)), refused('moved to 12'));
      final b = clubsGoal().apply(1, const Order.bid(c, 4));
      expect(() => b.apply(0, const Order.sell(c, 7)), refused('moved to 4'));
      expect(b.apply(0, const Order.sell(c, 3)).cash[0], 304);
    });
    test('cancel only your own quote', () {
      final r = clubsGoal().apply(1, const Order.bid(c, 4));
      expect(() => r.apply(0, const Order(OrderKind.cancelBid, c)),
          refused('no bid'));
      expect(r.apply(1, const Order(OrderKind.cancelBid, c)).bids[c], isNull);
    });
    test('the floor is what trades and offers prove about the deal', () {
      var r = clubsGoal().apply(1, const Order.offer(c, 4));
      expect(r.floor[1][c], 1);
      r = r.apply(0, const Order.buy(c, 4)).apply(1, const Order.offer(c, 4));
      expect(r.floor[1][c], 2, reason: 'sold one and still has one');
      // Seat 0 sells back a card it bought: that proves nothing new.
      r = r.apply(1, const Order(OrderKind.cancelOffer, c));
      r = r.apply(1, const Order.bid(c, 3)).apply(0, const Order.sell(c, 3));
      expect(r.floor[0][c], 0);
    });
  });

  group('settlement', () {
    test('ten a card and the rest to the leader', () {
      final r = clubsGoal().settle();
      expect(r.settlement!.goalCards, [4, 3, 3, 0]);
      expect(r.cash, [300 + 40 + 100, 330, 330, 300]);
    });
    test('an eight-card goal suit leaves 120', () {
      final r = Round.fixed(const RoundRules(), List.filled(4, 350), deck(s, c),
          const [
            [5, 1, 1, 3], [1, 3, 3, 3], [1, 3, 3, 3], [1, 3, 3, 3] //
          ]).settle();
      expect(r.settlement!.bonus, [120, 0, 0, 0]);
      expect(r.cash[0], 300 + 50 + 120);
    });
    test('ties split; odd chips go round from the marked seat', () {
      for (var odd = 0; odd < 4; odd++) {
        final r = Round.fixed(const RoundRules(), List.filled(4, 350),
            deck(s, h), const [
              [3, 2, 2, 3], [3, 2, 2, 3], [3, 2, 2, 3], [1, 4, 2, 3] //
            ],
            oddFrom: odd).settle();
        final lucky = odd == 3 ? 0 : odd;
        expect(r.settlement!.bonus,
            [for (var i = 0; i < 3; i++) i == lucky ? 34 : 33, 0]);
        expect(r.cash.fold(0, (a, b) => a + b), 1400);
      }
    });
    test('nothing happens after the end', () {
      final r = clubsGoal().settle();
      expect(() => r.apply(0, const Order.bid(c, 1)), refused('over'));
      expect(r.settle, refused('already'));
    });
    test('a small pot still covers every card', () {
      const r = RoundRules(pot: 60, cardPay: 10);
      expect(r.cardPay, 6);
      for (final x in allDecks) {
        expect(r.bonus(x), greaterThanOrEqualTo(0));
      }
    });
  });

  test('random trading: money and cards conserved, nothing leaks', () {
    final rnd = Random(9);
    var trades = 0;
    for (var t = 0; t < 3000; t++) {
      final n = 4 + rnd.nextInt(2);
      final cash = [for (var i = 0; i < n; i++) 50 + rnd.nextInt(300)];
      final total = cash.fold(0, (a, b) => a + b);
      var r = Round.deal(
          RoundRules(players: n), cash, rnd, oddFrom: rnd.nextInt(n));
      final counts = r.deck.counts;
      for (var k = 0; k < 120; k++) {
        final seat = rnd.nextInt(n);
        final o = Order(OrderKind.values[rnd.nextInt(6)], rnd.nextInt(4),
            rnd.nextInt(40));
        final before = r;
        try {
          r = r.apply(seat, o, ms: k);
        } on IllegalOrder {
          continue;
        }
        if (r.tape.last.kind == EventKind.trade) {
          trades++;
          expect(r.tape.last.buyer, isNot(r.tape.last.seller));
          final moved = r.tape.last.card!;
          expect(suitOf(moved), r.tape.last.suit);
          expect(before.holding[r.tape.last.seller], contains(moved));
          expect(r.holding[r.tape.last.buyer], contains(moved));
          expect([...r.bids, ...r.offers], everyElement(isNull));
        }
        expect(r.cash.fold(0, (a, b) => a + b) + r.rules.pot, total);
        expect(r.cash.every((x) => x >= 0), isTrue);
        expect(r.hands.every((x) => x.every((y) => y >= 0)), isTrue);
        for (var x = 0; x < 4; x++) {
          expect(r.hands.fold(0, (a, b) => a + b[x]), counts[x]);
          for (var p = 0; p < n; p++) {
            expect(r.floor[p][x], lessThanOrEqualTo(r.dealt[p][x]));
          }
        }
        expect({for (final h in r.holding) ...h}, hasLength(40));
        for (var p = 0; p < n; p++) {
          for (var x = 0; x < 4; x++) {
            expect(r.holding[p].where((c) => suitOf(c) == x),
                hasLength(r.hands[p][x]));
          }
        }
        expect(before.tape.length, r.tape.length - 1);
      }
      // The numbers shown in trades prove no more than the counts: a player
      // has parted with exactly as many of their own cards as they were ever
      // short of what they were dealt.
      for (var p = 0; p < n; p++) {
        for (var x = 0; x < 4; x++) {
          final bought = <Card>{}, own = <Card>{};
          var net = 0, low = 0;
          for (final e in r.tape) {
            if (e.kind != EventKind.trade || e.suit != x) continue;
            if (e.buyer == p) {
              net++;
              bought.add(e.card!);
            } else if (e.seller == p) {
              net--;
              low = min(low, net);
              if (!bought.remove(e.card!)) own.add(e.card!);
            }
          }
          expect(own.length, lessThanOrEqualTo(-low));
        }
      }
      for (var me = -1; me < n; me++) {
        final v = RoundView.of(r, me);
        expect(v.reveal, isNull);
        final text = jsonEncode(v);
        expect(text, isNot(contains('goal')));
        expect(text, isNot(contains('twelve')));
        expect(jsonEncode(RoundView.fromJson(jsonDecode(text))), text);
      }
      // The same public story with other hidden cards looks the same.
      r = r.settle();
      expect(r.cash.fold(0, (a, b) => a + b), total);
      final open = jsonEncode(RoundView.of(r, 0));
      expect(jsonEncode(RoundView.fromJson(jsonDecode(open))), open);
    }
    expect(trades, greaterThan(5000));
  });

  test('card numbers say nothing about how long a suit is', () {
    final rnd = Random(3);
    // Average rank in the first hand, by whether the suit has 8 or 12 cards.
    final sum = {8: 0, 12: 0}, n = {8: 0, 12: 0}, top = {8: 0, 12: 0};
    for (var t = 0; t < 20000; t++) {
      final r = Round.deal(const RoundRules(), List.filled(4, 350), rnd);
      for (final c in r.holding[0]) {
        final len = r.deck.count(suitOf(c));
        if (len == 10) continue;
        sum[len] = sum[len]! + rankOf(c);
        n[len] = n[len]! + 1;
        if (rankOf(c) == 12) top[len] = top[len]! + 1;
      }
    }
    for (final len in const [8, 12]) {
      expect(sum[len]! / n[len]!, closeTo(6, .08));
      expect(top[len]! / n[len]!, closeTo(1 / 13, .006));
    }
  });

  test('a view does not depend on anything hidden', () {
    // Same hand for seat 0, different deck and other hands: identical views.
    Round make(Deck x, List<List<int>> hands) =>
        Round.fixed(const RoundRules(), List.filled(4, 350), x, hands)
            .apply(1, const Order.offer(d, 7))
            .apply(0, const Order.bid(c, 5));
    final a = make(deck(s, h), const [
      [4, 2, 1, 3], [3, 2, 2, 3], [3, 3, 2, 2], [0, 3, 3, 4] //
    ]);
    final b = make(deck(h, c), const [
      [4, 2, 1, 3], [2, 2, 4, 2], [1, 3, 4, 2], [1, 3, 3, 3] //
    ]);
    expect(jsonEncode(RoundView.of(a, 0)), jsonEncode(RoundView.of(b, 0)));
    expect(jsonEncode(RoundView.of(a, -1)), jsonEncode(RoundView.of(b, -1)));
  });
}
