import 'package:game_room/game_room.dart';

double _in(Dice d, double lo, double hi) =>
    double.parse((lo + d.unit * (hi - lo)).toStringAsFixed(2));

/// A CPU player made up from a number: its brain, temperament, slips and
/// thinking time all vary, within what [level] allows.
Map<String, Object?> madePokerCpu(int seed, String level) {
  final d = Dice(seed ^ 0x2C9277);
  final at = levelFor(seed, level);
  final (brains, mistakes, seconds) = switch (at) {
    'easy' => (
        const ['character', 'character', 'station', 'character'],
        _in(d, .12, .28),
        _in(d, .3, .8)
      ),
    'medium' => (
        const ['character', 'character', 'odds'],
        _in(d, .03, .1),
        _in(d, .4, 1.2)
      ),
    'hard' => (
        const ['odds', 'rollout', 'search', 'selfPlay'],
        _in(d, 0, .03),
        _in(d, .6, 1.4)
      ),
    _ => (const ['selfPlay', 'solver', 'hunter'], 0.0, _in(d, 1.5, 3)),
  };
  final wild = at == 'easy' ? .45 : .3;
  return {
    'cpu.brain': d.pick(brains),
    'cpu.looseness': _in(d, .5 - wild * .6, .5 + wild),
    'cpu.aggression': _in(d, .5 - wild, .5 + wild),
    'cpu.bluffing': _in(d, .05, .3 + wild),
    'cpu.mistakes': mistakes,
    'cpu.seconds': seconds,
  };
}
