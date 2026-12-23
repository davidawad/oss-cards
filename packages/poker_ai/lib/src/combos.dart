import 'dart:typed_data';

import 'package:poker_core/poker_core.dart';

/// The 1326 two-card hands. A range is a weight (0..1) per combo.
typedef Range = Float64List;

const comboCount = 1326;

final List<int> comboLow = _build((a, b) => a);
final List<int> comboHigh = _build((a, b) => b);

List<int> _build(int Function(int, int) pick) => Uint8List.fromList([
      for (var b = 1; b < 52; b++)
        for (var a = 0; a < b; a++) pick(a, b)
    ]);

/// Index of the combo holding cards [x] and [y], in either order.
int comboOf(Card x, Card y) =>
    x < y ? y * (y - 1) ~/ 2 + x : x * (x - 1) ~/ 2 + y;

/// "AKs", "77", "T9o": one of 169 starting hands.
String handClassOf(int combo) {
  final a = comboHigh[combo], b = comboLow[combo];
  final r = '${rankChars[rankOf(a)]}${rankChars[rankOf(b)]}';
  if (rankOf(a) == rankOf(b)) return r;
  return '$r${suitOf(a) == suitOf(b) ? 's' : 'o'}';
}

Range emptyRange() => Float64List(comboCount);
Range fullRange() => Float64List(comboCount)..fillRange(0, comboCount, 1);

/// Parses "QQ+,AKs,A5s-A2s,KQo:0.5,AhKh".
Range parseRange(String text) {
  final out = emptyRange();
  final names = [for (var i = 0; i < comboCount; i++) handClassOf(i)];
  for (final raw in text.split(',')) {
    final t = raw.trim();
    if (t.isEmpty) continue;
    final parts = t.split(':');
    final weight = parts.length == 2 ? double.tryParse(parts[1]) : 1.0;
    if (parts.length > 2 || weight == null || weight < 0 || weight > 1) {
      throw FormatException('bad weight in "$t"');
    }
    final spec = parts[0];
    if (RegExp(r'^[2-9TJQKA][cdhs][2-9TJQKA][cdhs]$').hasMatch(spec)) {
      final c = parseCards(spec);
      out[comboOf(c[0], c[1])] = weight;
      continue;
    }
    final want = _expand(spec);
    for (var i = 0; i < comboCount; i++) {
      if (want.contains(names[i])) out[i] = weight;
    }
  }
  return out;
}

Set<String> _expand(String spec) {
  final m = RegExp(r'^([2-9TJQKA])([2-9TJQKA])([so]?)(\+|-([2-9TJQKA])([2-9TJQKA])\3)?$')
      .firstMatch(spec);
  if (m == null) throw FormatException('bad range part "$spec"');
  var hi = rankChars.indexOf(m[1]!), lo = rankChars.indexOf(m[2]!);
  if (lo > hi) (hi, lo) = (lo, hi);
  final pair = hi == lo;
  final suits = m[3]!.isEmpty ? (pair ? [''] : ['s', 'o']) : [m[3]!];
  if (pair && m[3]!.isNotEmpty) throw FormatException('bad range part "$spec"');
  var end = lo;
  if (m[4] == '+') {
    end = pair ? 12 : hi - 1;
  } else if (m[4] != null) {
    final h2 = rankChars.indexOf(m[5]!), l2 = rankChars.indexOf(m[6]!);
    if (pair ? h2 != l2 : h2 != hi || l2 >= hi) {
      throw FormatException('bad range part "$spec"');
    }
    end = l2;
  }
  if (end < lo) (lo, end) = (end, lo);
  return {
    for (var r = lo; r <= end; r++)
      for (final s in suits)
        pair ? '${rankChars[r]}${rankChars[r]}' : '${rankChars[hi]}${rankChars[r]}$s'
  };
}
