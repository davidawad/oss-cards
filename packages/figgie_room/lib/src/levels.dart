import 'package:game_room/game_room.dart';

double _in(Dice d, double lo, double hi) =>
    double.parse((lo + d.unit * (hi - lo)).toStringAsFixed(2));

/// A CPU trader made up from a number. Which styles count as hard comes from
/// playing them against each other (see the arena results in the README).
Map<String, Object?> madeFiggieCpu(int seed, String level) {
  final d = Dice(seed ^ 0x2C9277);
  final at = levelFor(seed, level);
  final (traders, reaction, mistakes) = switch (at) {
    'easy' => (
        const ['copycat', 'trend', 'noise', 'fundamentalist'],
        _in(d, 2.8, 4.8),
        _in(d, .08, .2)
      ),
    'medium' => (
        const ['fundamentalist', 'maker', 'collector', 'trend'],
        _in(d, 1.8, 3),
        _in(d, .02, .08)
      ),
    'hard' => (
        const ['maker', 'collector', 'counter', 'sniper'],
        _in(d, 1.2, 2),
        _in(d, 0, .02)
      ),
    _ => (const ['reader', 'counter', 'sniper'], _in(d, .8, 1.4), 0.0),
  };
  return {
    'cpu.trader': d.pick(traders),
    'cpu.reaction': reaction,
    'cpu.mistakes': mistakes,
    'cpu.boldness': _in(d, .3, .7),
    'cpu.spread': _in(d, 2, 5),
    'cpu.edge': _in(d, .5, 2.5),
  };
}
