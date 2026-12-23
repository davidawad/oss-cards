import 'dart:math';
import 'dart:typed_data';

import 'package:poker_core/poker_core.dart';

import 'combos.dart';
import 'preflop.dart';

/// What a table watcher would believe about every seat's cards, from public
/// actions alone. A model, not a fact: solver answers depend on it.
class Beliefs {
  Beliefs(this.variant, int seats)
      : ranges = [for (var i = 0; i < seats; i++) _start(variant)];

  /// Replays the public log of a hand.
  factory Beliefs.fromLog(HandView v, List<HandEvent> log) {
    final b = Beliefs(v.rules.variant, v.seats.length);
    if (v.rules.variant.holeCards != 2) return b;
    var board = <Card>[];
    var pot = 0, top = 0, raises = 0;
    final bets = List.filled(v.seats.length, 0);
    for (final e in log) {
      final i = e.seat ?? -1;
      switch (e.type) {
        case 'ante':
          pot += e.amount;
        case 'smallBlind' || 'bigBlind' || 'straddle':
          pot += e.amount;
          bets[i] = e.amount;
          top = max(top, e.amount);
        case 'board':
          board = [...board, ...e.cards];
          bets.fillRange(0, bets.length, 0);
          top = raises = 0;
          b._removeCards(e.cards);
        case 'check':
          b._update(i, board, _Move.check, 0, raises);
        case 'call':
          b._update(i, board, _Move.call, e.amount / max(1, pot), raises);
          bets[i] += e.amount;
          pot += e.amount;
        case 'bet' || 'raise':
          final add = e.amount - bets[i];
          b._update(i, board, _Move.raise,
              (e.amount - top) / max(1, pot + top - bets[i]), raises);
          raises++;
          bets[i] = e.amount;
          pot += add;
          top = e.amount;
      }
    }
    return b;
  }

  final Variant variant;
  final List<Range> ranges;

  static Range _start(Variant v) {
    final r = fullRange();
    if (v.isShort) {
      for (var i = 0; i < comboCount; i++) {
        if (rankOf(comboLow[i]) < v.lowRank) r[i] = 0;
      }
    }
    return r;
  }

  void _removeCards(List<Card> cards) {
    for (final r in ranges) {
      for (var i = 0; i < comboCount; i++) {
        if (cards.contains(comboLow[i]) || cards.contains(comboHigh[i])) {
          r[i] = 0;
        }
      }
    }
  }

  void _update(
      int seat, List<Card> board, _Move move, double size, int raises) {
    final r = ranges[seat];
    if (board.isEmpty) {
      final rank = preflopRank(variant);
      // Share of hands that make this move, tighter after each raise.
      final (top, bottom) = switch (move) {
        _Move.raise => (0.0, const [0.28, 0.10, 0.045][min(raises, 2)]),
        _Move.call => (
            const [0.10, 0.04, 0.015][min(raises, 2)],
            const [0.55, 0.28, 0.10][min(raises, 2)]
          ),
        _Move.check => (0.10, 1.0),
      };
      for (var i = 0; i < comboCount; i++) {
        final x = rank[i];
        final inside = _soft((bottom - x) / 0.04) *
            (top == 0 ? 1 : 0.2 + 0.8 * _soft((x - top) / 0.03));
        r[i] *= max(0.002, inside);
      }
      _normalise(r);
      return;
    }
    final q = _quality(r, board);
    final press = min(1.5, size);
    for (var i = 0; i < comboCount; i++) {
      if (r[i] == 0) continue;
      final x = q[i];
      r[i] *= switch (move) {
        // Strong hands, plus some of the weakest as bluffs.
        _Move.raise => 0.06 +
            _soft((x - (0.62 + 0.12 * press + 0.08 * raises)) / 0.07) +
            0.22 * _soft((0.25 - x) / 0.06),
        _Move.call =>
          0.03 + _soft((x - (0.30 + 0.22 * press)) / 0.08) *
              (1 - 0.55 * _soft((x - 0.93) / 0.03)),
        _Move.check => 1 - 0.55 * _soft((x - 0.75) / 0.08),
      };
    }
    _normalise(r);
  }

  /// Each combo's standing inside the range on this board, 0 to 1, with
  /// some credit for draws.
  Float64List _quality(Range r, List<Card> board) {
    final idx = [for (var i = 0; i < comboCount; i++) if (r[i] > 0) i];
    final score = Float64List(comboCount);
    for (final i in idx) {
      final cards = [...board, comboLow[i], comboHigh[i]];
      score[i] = evaluate(cards, shortDeck: variant.isShort).toDouble();
    }
    idx.sort((a, b) => score[a].compareTo(score[b]));
    final total = idx.fold(0.0, (s, i) => s + r[i]);
    final out = Float64List(comboCount);
    var below = 0.0;
    for (var i = 0; i < idx.length;) {
      var j = i;
      var same = 0.0;
      while (j < idx.length && score[idx[j]] == score[idx[i]]) {
        same += r[idx[j++]];
      }
      for (var k = i; k < j; k++) {
        out[idx[k]] = (below + same / 2) / total;
      }
      below += same;
      i = j;
    }
    if (board.length < 5) {
      for (final i in idx) {
        final d = _draw(board, comboLow[i], comboHigh[i]);
        out[i] = max(out[i], d * (board.length == 3 ? 1.0 : 0.8));
      }
    }
    return out;
  }

  static double _draw(List<Card> board, Card a, Card b) {
    final suits = List.filled(4, 0);
    var ranks = 0;
    for (final c in [...board, a, b]) {
      suits[suitOf(c)]++;
      ranks |= 1 << rankOf(c);
    }
    final flush = suits[suitOf(a)] == 4 || suits[suitOf(b)] == 4;
    final wheel = ranks << 1 | ranks >> 12 & 1;
    var straight = false;
    for (var s = 0; s <= 9; s++) {
      final w = wheel >> s & 31;
      straight |= w == 30 || w == 15;
    }
    return flush && straight
        ? 0.85
        : flush
            ? 0.72
            : straight
                ? 0.62
                : 0;
  }

  static void _normalise(Range r) {
    var top = 0.0;
    for (final x in r) {
      top = max(top, x);
    }
    if (top <= 0) return;
    for (var i = 0; i < r.length; i++) {
      r[i] /= top;
      if (r[i] < 0.004) r[i] = 0;
    }
  }

  static double _soft(double x) => 1 / (1 + exp(-x));
}

enum _Move { check, call, raise }
