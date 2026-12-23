import 'dart:math';

import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:test/test.dart';

void main() {
  test('exact tables cover every seven-card deal', () {
    int sum(Variant v) => handCounts[v]!.fold(0, (a, b) => a + b);
    expect(sum(Variant.holdem), 133784560); // 52 choose 7
    expect(sum(Variant.shortDeck), 8347680); // 36 choose 7
  });

  for (final v in Variant.values) {
    test('random ${v.label} deals agree with the table', () {
      const deals = 60000;
      final random = Random(7), seen = List.filled(9, 0);
      for (var i = 0; i < deals; i++) {
        final d = shuffled(fullDeck(lowRank: v.lowRank), random);
        final s = strengthOf(v, d.sublist(0, v.holeCards),
            d.sublist(v.holeCards, v.holeCards + 5));
        seen[classOf(s, shortDeck: v.isShort).index]++;
      }
      final t = handCounts[v]!, total = t.fold(0, (a, b) => a + b);
      for (final h in HandClass.values) {
        final p = t[h.index] / total;
        expect(seen[h.index] / deals,
            closeTo(p, 5 * sqrt(p * (1 - p) / deals) + 1e-4),
            reason: h.label);
      }
    });
  }
}
