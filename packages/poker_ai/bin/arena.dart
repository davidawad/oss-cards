// Ranks the CPU brains. Heads-up, every deal is played twice with the seats
// swapped, so card luck mostly cancels.
//   dart run bin/arena.dart [deals per pair] [seconds per decision] [brains] [against]
// ARENA_CORES limits how many cores it uses.
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';

const rules = Rules(smallBlind: 5, bigBlind: 10);

Future<double> _pair(Brain a, Brain b, int seed, double seconds) async {
  final rnd = Random(seed);
  final deck = shuffled(fullDeck(), rnd);
  var net = 0.0;
  for (final flip in [false, true]) {
    final who = flip ? [b, a] : [a, b];
    final log = <HandEvent>[];
    var (:hand, :events) = Hand.start(rules, [1000, 1000], 0, deck);
    log.addAll(events);
    while (!hand.over) {
      final act = await think(
        HandView.of(hand, hand.toAct),
        log,
        BrainSettings(
          brain: who[hand.toAct],
          study: StudySettings(
              seconds: seconds, target: .01, samples: 800, workers: 1,
              runouts: 40),
        ),
        random: rnd,
      );
      (:hand, :events) = hand.apply(act);
      log.addAll(events);
    }
    net += hand.seats[flip ? 1 : 0].stack - 1000;
  }
  return net / 2;
}

Future<void> main(List<String> args) async {
  final deals = args.isEmpty ? 200 : int.parse(args[0]);
  final seconds = args.length < 2 ? .15 : double.parse(args[1]);
  final brains = args.length < 3
      ? Brain.values.where((b) => b != Brain.hunter).toList()
      : [for (final n in args[2].split(',')) Brain.values.byName(n)];
  final cores = int.tryParse(Platform.environment['ARENA_CORES'] ?? '') ??
      max(1, Platform.numberOfProcessors ~/ 3);
  final field = args.length < 4
      ? null
      : [for (final n in args[3].split(',')) Brain.values.byName(n)];
  final total = {for (final b in brains) b: 0.0};
  final games = {for (final b in brains) b: 0};
  for (var i = 0; i < brains.length; i++) {
    for (final b in field ?? brains.sublist(i + 1)) {
      final a = brains[i];
      if (a == b) continue;
      final parts = await Future.wait([
        for (var c = 0; c < cores; c++)
          Isolate.run(() async => [
                for (var d = c; d < deals; d += cores)
                  await _pair(a, b, d * 7 + 1, seconds)
              ])
      ]);
      final x = parts.expand((p) => p).toList();
      final mean = x.fold(0.0, (s, v) => s + v) / x.length;
      final sd = sqrt(x.fold(0.0, (s, v) => s + pow(v - mean, 2)) / x.length);
      final per100 = mean / rules.bigBlind * 100;
      final se = sd / sqrt(x.length) / rules.bigBlind * 100;
      total[a] = total[a]! + per100;
      games[a] = games[a]! + 1;
      if (field == null) {
        total[b] = total[b]! - per100;
        games[b] = games[b]! + 1;
      }
      print('${a.label} v ${b.label}: ${per100.toStringAsFixed(0)} '
          '+/- ${se.toStringAsFixed(0)} bb/100 over ${x.length * 2} hands');
    }
  }
  final rank = total.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  print('');
  for (final e in rank) {
    print('${e.key.label.padRight(18)} '
        '${(e.value / max(1, games[e.key]!)).toStringAsFixed(0)} bb/100 on average');
  }
}
