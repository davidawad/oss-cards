import 'dart:io';

import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';

const oop =
    '22+,A2s+,K5s+,Q8s+,J8s+,T7s+,97s+,86s+,75s+,65s,54s,A8o+,KTo+,QTo+,JTo';
const ip = '22-QQ,A2s-AQs,K8s+,Q9s+,J9s+,T8s+,97s+,87s,76s,65s,ATo-AQo,KJo+,QJo';

Future<void> main(List<String> args) async {
  final cores = Platform.numberOfProcessors;
  const lean = BetMenu(bets: [0.66], raises: [], maxRaises: 2);
  for (final (name, board, runouts, menu) in [
    ('river', 'KhTd7c2s3s', 0, const BetMenu()),
    ('turn lean', 'Kh7d2c5s', 0, lean),
    ('turn full', 'Kh7d2c5s', 0, const BetMenu()),
    ('flop estimate', 'Kh7d2c', 80, const BetMenu()),
  ]) {
    for (final workers in {1, 4, cores - 2}) {
      if (name == 'river' && workers > 1) continue;
      final spot = Spot(
        board: parseCards(board),
        pot: 1000,
        stack: 3500,
        ranges: [parseRange(oop), parseRange(ip)],
        runouts: runouts,
        menu: menu,
      );
      final clock = Stopwatch()..start();
      final s = await ParallelSolver.start(spot, workers: workers);
      final marks = <String>[];
      final goals = [0.01, 0.005, 0.003];
      await s.solve(
        target: 0,
        budget: const Duration(seconds: 60),
        onProgress: (n, e) {
          while (goals.isNotEmpty && e <= goals.first) {
            marks.add('${goals.removeAt(0) * 100}%: '
                '${clock.elapsedMilliseconds} ms ($n it)');
          }
          return goals.isNotEmpty;
        },
      );
      print('$name, $workers workers, ${s.nodes} nodes | ${marks.join(' | ')}');
      s.close();
    }
  }
}
