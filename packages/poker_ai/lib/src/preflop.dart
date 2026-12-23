import 'dart:typed_data';

import 'package:poker_core/poker_core.dart';

import 'combos.dart';
import 'preflop_table.g.dart';

/// Each combo's rank before the flop: 0 is the best hand, 1 the worst.
/// Blends equity against one and against three random hands.
Float64List preflopRank(Variant v) => v.isShort ? _short : _full;

final Float64List _full = _rank(holdemTable, 0);
final Float64List _short = _rank(shortDeckTable, 4);

Float64List _rank(Map<String, (double, double)> table, int lowRank) {
  final score = Float64List(comboCount);
  final order = <int>[];
  for (var i = 0; i < comboCount; i++) {
    if (rankOf(comboLow[i]) < lowRank) continue;
    final (one, three) = table[handClassOf(i)]!;
    score[i] = one + 1.5 * three;
    order.add(i);
  }
  order.sort((a, b) => score[b].compareTo(score[a]));
  final out = Float64List(comboCount)..fillRange(0, comboCount, 1);
  // Combos of one class share a rank, so suits never change a decision.
  for (var i = 0; i < order.length;) {
    var j = i;
    while (j < order.length && score[order[j]] == score[order[i]]) {
      j++;
    }
    for (var k = i; k < j; k++) {
      out[order[k]] = (i + j) / 2 / order.length;
    }
    i = j;
  }
  return out;
}
