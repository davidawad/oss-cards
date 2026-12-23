import 'package:pool_ai/pool_ai.dart';
import 'package:pool_core/pool_core.dart';

/// Which level beats which? `dart run bin/arena.dart [games]`
void main(List<String> args) {
  final games = args.isEmpty ? 40 : int.parse(args.first);
  const spec = TableSpec();
  const levels = ['easy', 'medium', 'hard', 'expert'];
  for (final variant in [Variant.eight, Variant.nine]) {
    print(variant.label);
    for (var i = 0; i + 1 < levels.length; i++) {
      var weak = 0, strong = 0, none = 0, shots = 0;
      for (var s = 0; s < games; s++) {
        final strongFirst = s.isEven;
        final brains = [
          Brain(skillFor(strongFirst ? levels[i + 1] : levels[i], s), seed: s),
          Brain(skillFor(strongFirst ? levels[i] : levels[i + 1], s + 7), seed: s + 1),
        ];
        final g = PoolGame(spec, variant, seed: s);
        var n = 0;
        for (; n < 300 && g.winner < 0; n++) {
          final d = brains[g.turn].decide(g);
          if (d.place != null) g.placeCue(d.place!.$1, d.place!.$2);
          g.shoot(d.shot, call: d.call);
        }
        shots += n;
        if (g.winner < 0) {
          none++;
        } else if ((g.winner == 0) == strongFirst) {
          strong++;
        } else {
          weak++;
        }
      }
      print('  ${levels[i + 1]} v ${levels[i]}: $strong to $weak'
          '${none > 0 ? ', $none unfinished' : ''}, ${(shots / games).round()} shots a game');
    }
  }
}
