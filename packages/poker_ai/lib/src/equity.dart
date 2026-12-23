import 'dart:math';

import 'package:poker_core/poker_core.dart';

import 'combos.dart';

/// Share of the pot [hole] wins at showdown against [opponents], by sampling.
/// An opponent's entry is a range, or null for any hand. Ranges apply to
/// two-card games; other variants always sample any hand.
double equity({
  required Variant variant,
  required List<Card> hole,
  required List<Card> board,
  required List<Range?> opponents,
  required Random random,
  int samples = 2000,
}) {
  final known = {...hole, ...board};
  final deck = fullDeck(lowRank: variant.lowRank)
      .where((c) => !known.contains(c))
      .toList();
  final k = variant.holeCards;
  final pickers = [
    for (final r in opponents)
      r == null || k != 2 ? null : _Picker(r, known, variant.lowRank)
  ];
  final used = List.filled(52, false);
  final taken = <Card>[];
  void take(Card c) {
    used[c] = true;
    taken.add(c);
  }

  Card draw() {
    Card c;
    do {
      c = deck[random.nextInt(deck.length)];
    } while (used[c]);
    take(c);
    return c;
  }

  var won = 0.0, done = 0;
  for (var s = 0; s < samples; s++) {
    final hands = <List<Card>>[];
    var ok = true;
    for (final p in pickers) {
      if (p == null) {
        hands.add([for (var i = 0; i < k; i++) draw()]);
        continue;
      }
      var combo = -1;
      for (var tries = 0; tries < 20 && combo < 0; tries++) {
        final c = p.pick(random);
        if (c >= 0 && !used[comboLow[c]] && !used[comboHigh[c]]) combo = c;
      }
      if (combo < 0) {
        ok = false;
        break;
      }
      take(comboLow[combo]);
      take(comboHigh[combo]);
      hands.add([comboLow[combo], comboHigh[combo]]);
    }
    if (ok) {
      final full = [...board];
      while (full.length < 5) {
        full.add(draw());
      }
      final mine = strengthOf(variant, hole, full);
      var ties = 1, beaten = false;
      for (final h in hands) {
        final v = strengthOf(variant, h, full);
        if (v > mine) {
          beaten = true;
          break;
        }
        if (v == mine) ties++;
      }
      if (!beaten) won += 1 / ties;
      done++;
    }
    for (final c in taken) {
      used[c] = false;
    }
    taken.clear();
  }
  return done == 0 ? 0.5 : won / done;
}

class _Picker {
  _Picker(Range r, Set<Card> known, int lowRank) {
    var sum = 0.0;
    for (var i = 0; i < comboCount; i++) {
      if (r[i] <= 0 ||
          rankOf(comboLow[i]) < lowRank ||
          known.contains(comboLow[i]) ||
          known.contains(comboHigh[i])) {
        continue;
      }
      sum += r[i];
      _combo.add(i);
      _sum.add(sum);
    }
  }
  final List<int> _combo = [];
  final List<double> _sum = [];

  int pick(Random random) {
    if (_sum.isEmpty) return -1;
    final x = random.nextDouble() * _sum.last;
    var lo = 0, hi = _sum.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      _sum[mid] <= x ? lo = mid + 1 : hi = mid;
    }
    return _combo[lo];
  }
}
