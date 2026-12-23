// Which trader earns most? Random tables, then each trader alone against
// three card counters. Chips per round, ante included.
//   dart run figgie_ai:arena [rounds] [seed]
import 'dart:math';

import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';

void main(List<String> args) {
  final rounds = args.isEmpty ? 4000 : int.parse(args[0]);
  final seed = args.length < 2 ? 1 : int.parse(args[1]);
  final random = Random(seed);
  final mixed = {for (final t in Trader.values) t: Tally()};
  final goal = {for (final t in Trader.values) t: Tally()};
  final trades = Tally();
  final clock = Stopwatch()..start();
  for (var g = 0; g < rounds; g++) {
    // Four different traders, in random seats.
    final four = ([...Trader.values]..shuffle(random)).sublist(0, 4);
    final r = playRound(const RoundRules(), List.filled(4, 350),
        [for (final t in four) TraderSettings(trader: t)], random,
        oddFrom: g % 4);
    trades.add(r.tape.where((e) => e.kind == EventKind.trade).length);
    for (final (i, t) in four.indexed) {
      mixed[t]!.add(r.cash[i] - 350);
      goal[t]!.add(r.settlement!.goalCards[i]);
    }
  }
  final alone = {for (final t in Trader.values) t: Tally()};
  final each = rounds ~/ Trader.values.length;
  for (final t in Trader.values) {
    for (var g = 0; g < each; g++) {
      final seat = g % 4;
      final r = playRound(
          const RoundRules(),
          List.filled(4, 350),
          [
            for (var i = 0; i < 4; i++)
              TraderSettings(trader: i == seat ? t : Trader.counter)
          ],
          random,
          oddFrom: g % 4);
      alone[t]!.add(r.cash[seat] - 350);
    }
  }
  print('$rounds mixed rounds, $each per trader against three counters, '
      'seed $seed, ${clock.elapsed.inSeconds} s, '
      '${trades.mean.toStringAsFixed(0)} trades a round');
  print('${'trader'.padRight(16)}${'mixed tables'.padRight(16)}'
      '${'n'.padRight(7)}${'goal cards'.padRight(14)}vs 3 counters');
  for (final t in [...Trader.values]
    ..sort((a, b) => mixed[b]!.mean.compareTo(mixed[a]!.mean))) {
    print('${t.label.padRight(16)}${'${mixed[t]}'.padRight(16)}'
        '${'${mixed[t]!.n}'.padRight(7)}'
        '${goal[t]!.mean.toStringAsFixed(2).padRight(14)}${alone[t]}');
  }
}
