/// Counts how often each hand is made by the river, and prints the table in
/// lib/src/hand_odds.g.dart. Hold'em and short deck are counted in full;
/// Omaha is dealt at random, since it has too many deals to count.
///
///   dart compile exe bin/gen_hand_odds.dart -o /tmp/gen && /tmp/gen > lib/src/hand_odds.g.dart
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:poker_core/poker_core.dart';

const deals = 24000000;

/// Every seven-card hand whose highest card is [top].
List<int> _count(int low, int top, bool short) {
  final n = List.filled(HandClass.values.length, 0);
  final h = List.filled(7, 0)..[0] = top;
  void pick(int k, int below) {
    if (k == 7) {
      n[classOf(evaluate(h, shortDeck: short), shortDeck: short).index]++;
      return;
    }
    for (var c = low + 6 - k; c < below; c++) {
      h[k] = c;
      pick(k + 1, c);
    }
  }

  pick(1, top);
  return n;
}

List<int> _deal(Variant v, int count, int seed) {
  final random = Random(seed), n = List.filled(HandClass.values.length, 0);
  final deck = fullDeck(), need = v.holeCards + 5;
  for (var i = 0; i < count; i++) {
    for (var k = 0; k < need; k++) {
      final j = k + random.nextInt(52 - k), c = deck[k];
      deck[k] = deck[j];
      deck[j] = c;
    }
    n[classOf(strengthOf(v, deck.sublist(0, v.holeCards),
            deck.sublist(v.holeCards, need)))
        .index]++;
  }
  return n;
}

List<int> _sum(Iterable<List<int>> xs) =>
    xs.reduce((a, b) => [for (var i = 0; i < a.length; i++) a[i] + b[i]]);

Future<void> main() async {
  print('// Written by bin/gen_hand_odds.dart. Do not edit.');
  print("import 'package:poker_core/poker_core.dart';\n");
  print('/// Deals ending in each [HandClass], worst first, with the best five by');
  print("/// the river. Hold'em and short deck are every possible deal; Omaha is");
  print('/// $deals random deals.');
  print('const handCounts = <Variant, List<int>>{');
  final cores = max(1, Platform.numberOfProcessors ~/ 3);
  for (final v in Variant.values) {
    final jobs = v.exactlyTwo
        ? [
            for (var s = 0; s < 48; s++)
              () => _deal(v, deals ~/ 48, 1000 * v.index + s)
          ]
        : [
            for (var t = 51; t >= v.lowRank * 4 + 6; t--)
              () => _count(v.lowRank * 4, t, v.isShort)
          ];
    final parts = <List<int>>[];
    var next = 0;
    await Future.wait([
      for (var c = 0; c < cores; c++)
        () async {
          while (next < jobs.length) {
            final job = jobs[next++];
            parts.add(await Isolate.run(job));
          }
        }()
    ]);
    print('  $v: ${_sum(parts)},');
    stderr.writeln('$v done');
  }
  print('};');
}
