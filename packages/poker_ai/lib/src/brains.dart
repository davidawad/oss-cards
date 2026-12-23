import 'dart:math';

import 'package:poker_core/poker_core.dart';

import 'analyst.dart';
import 'solver.dart' show Tendency;

/// How a CPU seat decides. Each seat picks its own.
enum Brain {
  solver('Solver', 'Solves two-player spots, learns the rest by self-play'),
  hunter('Hunter', 'Watches how you play and goes after your habits'),
  selfPlay('Self-play', 'Monte Carlo CFR on every decision'),
  search('Searcher', 'Tree search on every decision'),
  rollout('Simulator', 'Plays each option out thousands of times'),
  odds('Odds', 'Plays win odds against the hands you likely hold'),
  character('Character', 'Looseness, aggression and bluffing you can set'),
  station('Calling station', 'Hates folding, rarely raises'),
  random('Random', 'Any legal move');

  const Brain(this.label, this.doc);
  final String label, doc;
}

/// One CPU player's dials.
class BrainSettings {
  const BrainSettings({
    this.brain = Brain.odds,
    this.looseness = 0.5,
    this.aggression = 0.5,
    this.bluffing = 0.3,
    this.mistakes = 0,
    this.study = const StudySettings(seconds: 2, samples: 1500),
  });
  final Brain brain;

  /// 0 to 1 each; 0.5 leaves the underlying strategy unchanged.
  final double looseness, aggression, bluffing;

  /// Chance of ignoring the plan and playing a random option.
  final double mistakes;
  final StudySettings study;
}

/// [habits] is what this CPU has noticed about each seat.
Future<Act> think(HandView v, List<HandEvent> log, BrainSettings b,
    {Random? random, List<Tendency> habits = const []}) async {
  final l = v.legal!;
  final rnd = random ?? Random();
  if (b.brain == Brain.random || rnd.nextDouble() < b.mistakes) {
    return l.coerce(switch (rnd.nextInt(6)) {
      0 => const Act.fold(),
      1 when l.canRaise => Act.raiseTo(potRaise(v, l, 0.5 + rnd.nextDouble())),
      _ => const Act.call(),
    });
  }
  final engine = switch (b.brain) {
    Brain.solver || Brain.hunter => Engine.auto,
    Brain.selfPlay => Engine.mccfr,
    Brain.search => Engine.search,
    Brain.rollout => Engine.rollout,
    _ => Engine.odds,
  };
  final a = engine == Engine.odds
      ? quickAnalysis(v, log, samples: b.study.samples, random: rnd)
      : await analyse(v, log,
          settings: b.study.using(engine,
              against: b.brain == Brain.hunter ? _rival(v, habits) : null),
          random: rnd);
  final weights = [for (final o in a.options) o.frequency];
  if (b.brain == Brain.character || b.brain == Brain.station) {
    final station = b.brain == Brain.station;
    final loose = station ? 0.95 : b.looseness;
    final push = station ? 0.12 : b.aggression;
    for (final (i, o) in a.options.indexed) {
      weights[i] *= switch (o.act.kind) {
        ActKind.fold => pow(8, (0.5 - loose) * 2),
        ActKind.raise => pow(6, (push - 0.5) * 2),
        _ => 1,
      };
    }
    final r = a.options.indexWhere((o) => o.act.kind == ActKind.raise);
    if (!station && r >= 0 && a.equity < 0.35) {
      weights[r] += b.bluffing * 0.35;
    }
  }
  return a.options[_draw(weights, rnd)].act;
}

/// The habits of the one opponent left, or the average of several.
Tendency _rival(HandView v, List<Tendency> habits) {
  final t = [
    for (final (i, s) in v.seats.indexed)
      if (i != v.me && s.live && i < habits.length) habits[i]
  ];
  if (t.isEmpty) return const Tendency();
  double mean(double Function(Tendency) f) =>
      t.fold(0.0, (a, x) => a + f(x)) / t.length;
  return Tendency(
      fold: mean((x) => x.fold),
      call: mean((x) => x.call),
      raise: mean((x) => x.raise));
}

int _draw(List<double> w, Random rnd) {
  var x = rnd.nextDouble() * w.fold(0.0, (a, b) => a + b);
  for (var i = 0; i < w.length; i++) {
    if ((x -= w[i]) < 0) return i;
  }
  return w.length - 1;
}
