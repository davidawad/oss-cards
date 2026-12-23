import 'dart:convert';
import 'dart:math';

import 'package:poker_core/poker_core.dart';
import 'package:test/test.dart';

int ev(String s, {bool short = false}) =>
    evaluate(parseCards(s), shortDeck: short);
HandClass cl(String s, {bool short = false}) =>
    classOf(ev(s, short: short), shortDeck: short);

/// A deck that deals [holes] (seat order starting left of the button).
List<int> stacked(List<String> holes, String board) {
  final h = holes.map(parseCards).toList();
  final k = h.first.length;
  final top = [
    for (var c = 0; c < k; c++)
      for (final x in h) x[c],
    ...parseCards(board),
  ];
  return [...top, ...fullDeck().where((c) => !top.contains(c))];
}

void main() {
  group('evaluate', () {
    test('five-card category counts match the known 2,598,960 hands', () {
      final n = List.filled(9, 0);
      final h = List.filled(5, 0);
      for (h[0] = 0; h[0] < 48; h[0]++) {
        for (h[1] = h[0] + 1; h[1] < 49; h[1]++) {
          for (h[2] = h[1] + 1; h[2] < 50; h[2]++) {
            for (h[3] = h[2] + 1; h[3] < 51; h[3]++) {
              for (h[4] = h[3] + 1; h[4] < 52; h[4]++) {
                n[evaluate(h) >> 20]++;
              }
            }
          }
        }
      }
      expect(n, [
        1302540, 1098240, 123552, 54912, 10200, 5108, 3744, 624, 40 //
      ]);
    });
    test('seven cards equal the best of all 21 five-card hands', () {
      final r = Random(1);
      for (var t = 0; t < 20000; t++) {
        final short = t.isOdd;
        final c = shuffled(fullDeck(lowRank: short ? 4 : 0), r).sublist(0, 7);
        var best = 0;
        for (var a = 0; a < 7; a++) {
          for (var b = a + 1; b < 7; b++) {
            best = max(
                best,
                evaluate([for (var i = 0; i < 7; i++) if (i != a && i != b) c[i]],
                    shortDeck: short));
          }
        }
        expect(evaluate(c, shortDeck: short), best, reason: cardNames(c));
      }
    });
    test('straights and kickers', () {
      expect(cl('Ah2c3d4s5h'), HandClass.straight);
      expect(ev('2h3c4d5s6h'), greaterThan(ev('Ah2c3d4s5h')));
      expect(ev('AhAcKd3s2h'), greaterThan(ev('AsAdQd3h2c')));
    });
    test('short deck: A6789 plays and a flush beats a full house', () {
      expect(cl('Ah6c7d8s9h', short: true), HandClass.straight);
      expect(ev('Ah9h8h7h6h'.replaceAll('8h', 'Th'), short: true),
          greaterThan(ev('AcAdAsKcKd', short: true)));
    });
    test('omaha uses exactly two hole cards', () {
      final s = strengthOf(Variant.omaha, parseCards('AhKcQd2s'),
          parseCards('3h4h5h6h9c'));
      expect(classOf(s), isNot(HandClass.flush));
    });
  });

  group('betting', () {
    const r = Rules(smallBlind: 5, bigBlind: 10);
    test('heads up: the button posts small and acts first', () {
      final h = Hand.start(r, [100, 100], 0, fullDeck()).hand;
      expect(h.seats[0].bet, 5);
      expect(h.toAct, 0);
      final f = h.apply(const Act.call()).hand;
      expect(f.toAct, 1, reason: 'big blind keeps the option');
      expect(f.apply(const Act.check()).hand.toAct, 1);
    });
    test('a short all-in does not reopen raising', () {
      // Button 0; seat 3 opens to 30, seat 0 is all in for 40.
      var h = Hand.start(r, [40, 500, 500, 500], 0, fullDeck()).hand;
      h = h.apply(const Act.raiseTo(30)).hand;
      h = h.apply(const Act.raiseTo(40)).hand;
      h = h.apply(const Act.fold()).hand;
      expect(h.legal.canRaise, isTrue, reason: 'big blind has not acted');
      h = h.apply(const Act.call()).hand;
      expect(h.toAct, 3);
      expect(h.legal.canRaise, isFalse);
    });
    test('side pots pay the right seats', () {
      final d = stacked(['KhKd', 'QhQd', 'AhAd'], '2c7s9dJc3h');
      // Seat 1 kings 100, seat 2 queens 200, seat 0 aces 50.
      var h = Hand.start(r, [50, 100, 200], 0, d).hand;
      h = h.apply(const Act.raiseTo(50)).hand;
      h = h.apply(const Act.raiseTo(100)).hand;
      h = h.apply(const Act.call()).hand;
      expect(h.over, isTrue);
      expect([for (final s in h.seats) s.stack], [150, 100, 100]);
    });
    test('odd chip goes left of the button', () {
      final d = stacked(['AhKd', 'AcKs', '2h3d'], 'QcJsTd4c4h');
      var h = Hand.start(const Rules(smallBlind: 1, bigBlind: 3),
          [100, 100, 100], 0, d).hand;
      h = h.apply(const Act.raiseTo(7)).hand;
      h = h.apply(const Act.call()).hand;
      h = h.apply(const Act.call()).hand;
      while (!h.over) {
        h = h.apply(h.toAct == 0 ? const Act.fold() : const Act.check()).hand;
      }
      expect(h.payouts, [0, 11, 10]);
    });
    test('pot limit opening raise is 3.5 big blinds', () {
      final h = Hand.start(
              const Rules(
                  betting: Betting.potLimit, smallBlind: 5, bigBlind: 10),
              [1000, 1000, 1000], 0, fullDeck())
          .hand;
      expect(h.legal.maxRaiseTo, 35);
    });
    test('a big blind too short to post does not stall the hand', () {
      final h = Hand.start(r, [100, 3], 0, fullDeck()).hand;
      expect(h.over, isTrue);
      expect(h.seats[0].stack + h.seats[1].stack, 103);
    });
  });

  test('random play: chips conserved, views safe, JSON round-trips', () {
    final rnd = Random(7);
    for (var t = 0; t < 20000; t++) {
      final v = Variant.values[rnd.nextInt(4)];
      final n = 2 + rnd.nextInt(v.maxSeats - 1);
      final stacks = [for (var i = 0; i < n; i++) rnd.nextInt(300)];
      final alive = [for (var i = 0; i < n; i++) if (stacks[i] > 0) i];
      if (alive.length < 2) continue;
      final total = stacks.fold(0, (a, b) => a + b);
      final rules = Rules(
        variant: v,
        betting: Betting.values[rnd.nextInt(3)],
        smallBlind: 1 + rnd.nextInt(5),
        bigBlind: 6 + rnd.nextInt(6),
        ante: rnd.nextInt(3),
        straddle: rnd.nextBool(),
      );
      var h = Hand.start(rules, stacks, alive[rnd.nextInt(alive.length)],
          shuffled(fullDeck(lowRank: v.lowRank), rnd)).hand;
      var steps = 0;
      while (!h.over) {
        expect(++steps, lessThan(500));
        expect(h.seats.fold(0, (s, p) => s + p.stack + p.committed), total);
        final l = h.legal;
        for (var i = 0; i < n; i++) {
          final view = HandView.of(h, i);
          for (var j = 0; j < n; j++) {
            if (j != i) expect(view.seats[j].hole, isNull);
          }
        }
        final view = HandView.of(h, h.toAct);
        expect(jsonEncode(HandView.fromJson(jsonDecode(jsonEncode(view)))),
            jsonEncode(view));
        final a = l.coerce(switch (rnd.nextInt(5)) {
          0 => const Act.fold(),
          1 || 2 => const Act.call(),
          _ => Act.raiseTo(rnd.nextInt(400)),
        });
        h = h.apply(a).hand;
      }
      expect(h.seats.fold(0, (s, p) => s + p.stack), total);
      expect(h.seats.every((s) => s.stack >= 0), isTrue);
    }
  });

  test('hands in words, and the five cards that make them', () {
    for (final (cards, words, five) in const [
      ('AsKsQsJsTs2d3c', 'Royal flush', 'AsKsQsJsTs'),
      ('5h4h3h2hAhKdKc', 'Straight flush to the five', '5h4h3h2hAh'),
      ('QsQhQdQc7s7dAc', 'Four queens', 'QsQhQdQcAc'),
      ('KsKhKd8c8s8dAc', 'Full house, kings over eights', 'KsKhKd8c8s'),
      ('AdJd9d7d6d5d2c', 'Flush, ace high', 'AdJd9d7d6d'),
      ('TsJd9h8c7s2d2c', 'Straight to the jack', 'JdTs9h8c7s'),
      ('As2d3h4c5sKdKc', 'Straight to the five', '5s4c3h2dAs'),
      ('6s6h6dKcQs2d3c', 'Three sixes', '6s6h6dKcQs'),
      ('AsAh8d8cKs2d2c', 'Two pair, aces and eights', 'AsAh8d8cKs'),
      ('JsJhAd9c7s2d3c', 'Pair of jacks', 'JsJhAd9c7s'),
      ('AsQh9d8c6s2d3c', 'Ace high', 'AsQh9d8c6s'),
    ]) {
      final x = parseCards(cards);
      final hole = x.sublist(0, 2), board = x.sublist(2);
      final got = bestFive(Variant.holdem, hole, board);
      expect(describeHand(strengthOf(Variant.holdem, hole, board)), words);
      final want = parseCards(five);
      expect(got.map(rankOf), want.map(rankOf), reason: words);
    }
    expect(describeStart(parseCards('AsKs')), 'Ace-king suited');
    expect(describeStart(parseCards('7d2c')), 'Seven-two offsuit');
    expect(describeStart(parseCards('6d6c')), 'Pocket sixes');
    // Every variant: five cards from the right places, worth the same.
    final rnd = Random(2);
    for (final v in Variant.values) {
      for (var t = 0; t < 400; t++) {
        final d = shuffled(fullDeck(lowRank: v.lowRank), rnd);
        final hole = d.sublist(0, v.holeCards), board = d.sublist(20, 25);
        final five = bestFive(v, hole, board);
        expect(five.toSet(), hasLength(5));
        expect(evaluate(five, shortDeck: v.isShort), strengthOf(v, hole, board));
        if (v.exactlyTwo) expect(five.where(hole.contains), hasLength(2));
      }
    }
  });
}
