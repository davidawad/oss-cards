// Are the difficulty levels in order? Heads-up, each deal played twice with
// the seats swapped, every CPU made up afresh.
//   dart run bin/levels.dart [deals per pair] [share of normal thinking time]
import 'dart:isolate';
import 'dart:io';
import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';

Future<double> _pair(String a, String b, int seed, double share) async {
  final rnd = Random(seed), deck = shuffled(fullDeck(), rnd);
  BrainSettings made(String level, int salt) {
    final own = madePokerCpu(seed * 31 + salt, level);
    return Config(pokerSchema, user: {
      'study.workers': 1, 'cpu.samples': 600, 'study.runouts': 40 //
    }).brainFor({
      ...own,
      'cpu.seconds': max(.1, (own['cpu.seconds'] as double) * share),
    });
  }

  final x = made(a, 1), y = made(b, 2);
  var net = 0.0;
  for (final flip in [false, true]) {
    final who = flip ? [y, x] : [x, y];
    final log = <HandEvent>[];
    var (:hand, :events) = Hand.start(
        const Rules(smallBlind: 5, bigBlind: 10), [1000, 1000], 0, deck);
    log.addAll(events);
    while (!hand.over) {
      final act = await think(
          HandView.of(hand, hand.toAct), log, who[hand.toAct], random: rnd);
      (:hand, :events) = hand.apply(act);
      log.addAll(events);
    }
    net += hand.seats[flip ? 1 : 0].stack - 1000;
  }
  return net / 2;
}

Future<void> main(List<String> args) async {
  final deals = args.isEmpty ? 400 : int.parse(args[0]);
  final share = args.length < 2 ? .15 : double.parse(args[1]);
  final cores = int.tryParse(Platform.environment['ARENA_CORES'] ?? '') ?? 6;
  for (final (a, b) in const [
    ('medium', 'easy'), ('hard', 'medium'), ('expert', 'hard'), ('expert', 'easy') //
  ]) {
    final parts = await Future.wait([
      for (var c = 0; c < cores; c++)
        Isolate.run(() async => [
              for (var d = c; d < deals; d += cores)
                await _pair(a, b, d * 7 + 1, share)
            ])
    ]);
    final x = parts.expand((p) => p).toList();
    final mean = x.reduce((s, v) => s + v) / x.length;
    final sd = sqrt(x.fold(0.0, (s, v) => s + pow(v - mean, 2)) / x.length);
    print('$a v $b: ${(mean * 10).toStringAsFixed(0)} '
        '+/- ${(sd / sqrt(x.length) * 10).toStringAsFixed(0)} bb/100 '
        'over ${x.length * 2} hands');
  }
}
