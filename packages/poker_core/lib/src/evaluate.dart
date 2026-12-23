import 'package:cards/cards.dart';

import 'rules.dart';

enum HandClass {
  highCard('High card'),
  pair('Pair'),
  twoPair('Two pair'),
  trips('Three of a kind'),
  straight('Straight'),
  flush('Flush'),
  fullHouse('Full house'),
  quads('Four of a kind'),
  straightFlush('Straight flush');

  const HandClass(this.label);
  final String label;
}

/// Short deck ranks a flush above a full house, so the packed category
/// differs from [HandClass.index] there.
const _shortOrder = [0, 1, 2, 3, 4, 6, 5, 7, 8];

int _straightTop(int mask, bool short) {
  for (var top = 12; top >= 4; top--) {
    final need = 31 << (top - 4);
    if (mask & need == need) return top;
  }
  // Wheel: A2345, or A6789 in short deck.
  if (short) {
    const w = 1 << 12 | 1 << 4 | 1 << 5 | 1 << 6 | 1 << 7;
    return mask & w == w ? 7 : -1;
  }
  const w = 1 << 12 | 15;
  return mask & w == w ? 3 : -1;
}

/// The highest [n] set ranks of [mask], packed four bits each into five slots.
int _top(int mask, int n) {
  var out = 0, left = n;
  for (var r = 12; r >= 0 && left > 0; r--) {
    if (mask >> r & 1 == 1) {
      out = out << 4 | r;
      left--;
    }
  }
  return out;
}

/// Strength of the best five of 5 to 7 [cards]. Higher wins, equal ties.
int evaluate(List<Card> cards, {bool shortDeck = false}) {
  var s0 = 0, s1 = 0, s2 = 0, s3 = 0;
  // once/twice/thrice/four: ranks seen at least that many times.
  var m1 = 0, m2 = 0, m3 = 0, m4 = 0;
  for (var i = 0; i < cards.length; i++) {
    final b = 1 << (cards[i] >> 2);
    switch (cards[i] & 3) {
      case 0:
        s0 |= b;
      case 1:
        s1 |= b;
      case 2:
        s2 |= b;
      default:
        s3 |= b;
    }
    m4 |= m3 & b;
    m3 |= m2 & b;
    m2 |= m1 & b;
    m1 |= b;
  }
  int pack(HandClass h, int k) =>
      (shortDeck ? _shortOrder[h.index] : h.index) << 20 | k;

  final fl = _five(s0)
      ? s0
      : _five(s1)
          ? s1
          : _five(s2)
              ? s2
              : _five(s3)
                  ? s3
                  : 0;
  if (fl != 0) {
    final t = _straightTop(fl, shortDeck);
    if (t >= 0) return pack(HandClass.straightFlush, t);
  }
  if (m4 != 0) {
    final q = m4.bitLength - 1;
    return pack(HandClass.quads, q << 4 | _top(m1 & ~(1 << q), 1));
  }
  int? boat;
  if (m3 != 0) {
    final t = m3.bitLength - 1;
    final p = m2 & ~(1 << t);
    if (p != 0) boat = pack(HandClass.fullHouse, t << 4 | (p.bitLength - 1));
  }
  final flush = fl != 0 ? pack(HandClass.flush, _top(fl, 5)) : null;
  if (boat != null || flush != null) {
    return (boat ?? 0) > (flush ?? 0) ? boat! : flush!;
  }
  final st = _straightTop(m1, shortDeck);
  if (st >= 0) return pack(HandClass.straight, st);
  if (m3 != 0) {
    final t = m3.bitLength - 1;
    return pack(HandClass.trips, t << 8 | _top(m1 & ~(1 << t), 2));
  }
  if (m2 != 0) {
    final a = m2.bitLength - 1;
    final rest = m2 & ~(1 << a);
    if (rest != 0) {
      final b = rest.bitLength - 1;
      return pack(HandClass.twoPair,
          a << 8 | b << 4 | _top(m1 & ~(1 << a) & ~(1 << b), 1));
    }
    return pack(HandClass.pair, a << 12 | _top(m1 & ~(1 << a), 3));
  }
  return pack(HandClass.highCard, _top(m1, 5));
}

bool _five(int m) {
  var n = 0;
  for (var x = m; x != 0; x &= x - 1) {
    n++;
  }
  return n >= 5;
}

HandClass classOf(int strength, {bool shortDeck = false}) {
  final c = strength >> 20;
  return HandClass.values[shortDeck ? _shortOrder[c] : c];
}

/// Strength of [hole] with [board] under [variant]. Omaha uses exactly two
/// hole cards and three board cards.
int strengthOf(Variant variant, List<Card> hole, List<Card> board) {
  if (!variant.exactlyTwo) {
    return evaluate([...hole, ...board], shortDeck: variant.isShort);
  }
  var best = 0;
  final five = List.filled(5, 0);
  for (var a = 0; a < hole.length; a++) {
    for (var b = a + 1; b < hole.length; b++) {
      five[0] = hole[a];
      five[1] = hole[b];
      for (var i = 0; i < board.length; i++) {
        for (var j = i + 1; j < board.length; j++) {
          for (var k = j + 1; k < board.length; k++) {
            five[2] = board[i];
            five[3] = board[j];
            five[4] = board[k];
            final v = evaluate(five);
            if (v > best) best = v;
          }
        }
      }
    }
  }
  return best;
}

/// The five cards that make the best hand, the ones that matter most first.
/// [board] needs at least three cards.
List<Card> bestFive(Variant variant, List<Card> hole, List<Card> board) {
  final short = variant.isShort, goal = strengthOf(variant, hole, board);
  Iterable<List<Card>> pick(List<Card> from, int n, [int start = 0]) sync* {
    if (n == 0) {
      yield const [];
      return;
    }
    for (var i = start; i <= from.length - n; i++) {
      for (final rest in pick(from, n - 1, i + 1)) {
        yield [from[i], ...rest];
      }
    }
  }

  final all = variant.exactlyTwo
      ? [
          for (final h in pick(hole, 2))
            for (final b in pick(board, 3)) [...h, ...b]
        ]
      : pick([...hole, ...board], 5);
  final five = all.firstWhere((c) => evaluate(c, shortDeck: short) == goal);
  final count = <int, int>{};
  for (final c in five) {
    count[rankOf(c)] = (count[rankOf(c)] ?? 0) + 1;
  }
  final low = _lowAce(five, goal, short);
  int place(Card c) => low && rankOf(c) == 12 ? -1 : rankOf(c);
  return five
    ..sort((a, b) {
      final n = count[rankOf(b)]! - count[rankOf(a)]!;
      return n != 0 ? n : place(b) - place(a);
    });
}

bool _lowAce(List<Card> five, int strength, bool short) {
  final c = classOf(strength, shortDeck: short);
  return (c == HandClass.straight || c == HandClass.straightFlush) &&
      strength & 0xFFFFF < 12 &&
      five.any((x) => rankOf(x) == 12);
}

const _ranks = [
  'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', //
  'jack', 'queen', 'king', 'ace',
];
String _many(int r) => _ranks[r] == 'six' ? 'sixes' : '${_ranks[r]}s';

/// A strength in words: "Full house, kings over eights".
String describeHand(int strength, {bool shortDeck = false}) {
  final k = strength & 0xFFFFF;
  int at(int slot) => k >> 4 * slot & 15;
  return switch (classOf(strength, shortDeck: shortDeck)) {
    HandClass.straightFlush =>
      k == 12 ? 'Royal flush' : 'Straight flush to the ${_ranks[k]}',
    HandClass.quads => 'Four ${_many(at(1))}',
    HandClass.fullHouse => 'Full house, ${_many(at(1))} over ${_many(at(0))}',
    HandClass.flush => 'Flush, ${_ranks[at(4)]} high',
    HandClass.straight => 'Straight to the ${_ranks[k]}',
    HandClass.trips => 'Three ${_many(at(2))}',
    HandClass.twoPair => 'Two pair, ${_many(at(2))} and ${_many(at(1))}',
    HandClass.pair => 'Pair of ${_many(at(3))}',
    HandClass.highCard =>
      '${_ranks[at(4)][0].toUpperCase()}${_ranks[at(4)].substring(1)} high',
  };
}

/// Two starting cards in words: "Ace-king suited", "Pocket nines".
String describeStart(List<Card> hole) {
  if (hole.length != 2) return '';
  final a = rankOf(hole[0]), b = rankOf(hole[1]);
  if (a == b) return 'Pocket ${_many(a)}';
  final hi = a > b ? a : b, lo = a > b ? b : a;
  return '${_ranks[hi][0].toUpperCase()}${_ranks[hi].substring(1)}-${_ranks[lo]} '
      '${suitOf(hole[0]) == suitOf(hole[1]) ? 'suited' : 'offsuit'}';
}
