import 'dart:io';
import 'dart:math';

import 'package:poker_core/poker_core.dart';

import 'beliefs.dart';
import 'combos.dart';
import 'equity.dart';
import 'preflop.dart';
import 'sampling.dart';
import 'solver.dart';

/// Which method answers. Every one works offline.
enum Engine {
  auto('Automatic', 'The most exact method that fits the spot'),
  solver('Exact solver', 'Two players: solves the whole betting tree'),
  mccfr('Monte Carlo CFR', 'Any game, any number of players, by self-play'),
  search('Tree search', 'Any game: digs deeper into promising lines'),
  rollout('Rollouts', 'Any game: plays each option out thousands of times'),
  odds('Win odds', 'Instant: compares your odds with the price');

  const Engine(this.label, this.doc);
  final String label, doc;
}

/// How an answer was reached. Always shown next to it.
enum Method {
  solved('Solved', 'Exact for these ranges and bet sizes, up to that error'),
  sampled('Estimated',
      'This street is solved; betting on later streets is left out'),
  preflop('Estimated',
      'Betting before the flop is solved; later betting is left out'),
  selfPlay('Estimated', 'Learned by playing this spot against itself'),
  search('Estimated', 'Found by searching the most promising lines'),
  rollout('Estimated', 'Averaged from playing each option out many times'),
  equity('Estimated', 'Win odds against the likely hands, not a solution'),
  chart('Rule of thumb', 'Starting-hand strength, position and price');

  const Method(this.label, this.doc);
  final String label, doc;
}

/// Everything that shapes an analysis.
class StudySettings {
  const StudySettings({
    this.engine = Engine.auto,
    this.algorithm = Algorithm.dcfr,
    this.sampleCards = 1,
    this.preflopRaises = const [0.6, 1.0],
    this.buckets = 16,
    this.exploit = false,
    this.tendency = const Tendency(),
    this.discount = const Discount(),
    this.bets = const [0.33, 0.75],
    this.turnBets = const [0.66],
    this.raises = const [0.75],
    this.turnRaises = const [],
    this.allIn = true,
    this.maxRaises = 3,
    this.target = 0.005,
    this.seconds = 4,
    this.workers = 4,
    this.runouts = 80,
    this.samples = 4000,
  });
  final Engine engine;
  final Algorithm algorithm;

  /// Share of the next cards each solver round looks at.
  final double sampleCards;
  final List<double> preflopRaises;

  /// How finely self-play and search tell hands apart.
  final int buckets;

  /// Take advantage of [tendency] instead of playing balanced.
  final bool exploit;
  final Tendency tendency;
  final Discount discount;
  final List<double> bets, turnBets, raises, turnRaises;
  final bool allIn;
  final int maxRaises, workers, runouts, samples;

  /// Stop at this error, as a fraction of the pot, or after [seconds].
  final double target, seconds;

  /// The same settings and [engine], playing nobody in particular.
  StudySettings balanced(Engine engine) =>
      using(engine, against: const Tendency());

  /// The same settings with another engine, and optionally a rival to exploit.
  StudySettings using(Engine engine, {Tendency? against}) => StudySettings(
        engine: engine,
        algorithm: algorithm,
        discount: discount,
        sampleCards: sampleCards,
        preflopRaises: preflopRaises,
        buckets: buckets,
        exploit: exploit || against != null,
        tendency: against ?? tendency,
        bets: bets,
        turnBets: turnBets,
        raises: raises,
        turnRaises: turnRaises,
        allIn: allIn,
        maxRaises: maxRaises,
        target: target,
        seconds: seconds,
        workers: workers,
        runouts: runouts,
        samples: samples,
      );
}

class Option {
  const Option(this.act, this.frequency, this.ev);
  final Act act;

  /// How often to take it, 0 to 1.
  final double frequency;

  /// Chips expected from here on, or null when not known.
  final double? ev;
  Map<String, Object?> toJson() =>
      {'act': act.toJson(), 'frequency': frequency, 'ev': ev};
}

class Analysis {
  const Analysis({
    required this.method,
    required this.options,
    required this.equity,
    this.error,
    this.gain,
    this.iterations = 0,
    this.nodes = 0,
    this.strategy,
    this.myRange,
    this.theirRange,
  });
  final Method method;
  final List<Option> options;

  /// Share of the pot at showdown against the hands others likely hold.
  final double equity;

  /// Fraction of the pot a perfect opponent could gain. Null if not measured.
  final double? error;

  /// What exploiting the modelled opponent wins over balanced play, as a
  /// fraction of the pot.
  final double? gain;
  final int iterations, nodes;

  /// The full strategy, when solved: every hand, not only the one held.
  final Strategy? strategy;
  final Range? myRange, theirRange;

  Option get best => options.reduce((a, b) => switch ((a.ev, b.ev)) {
        (final x?, final y?) => y > x ? b : a,
        _ => b.frequency > a.frequency ? b : a,
      });

  Map<String, Object?> toJson() => {
        'method': method.name,
        'label': method.label,
        'note': method.doc,
        'errorFractionOfPot': error,
        'gainFractionOfPot': gain,
        'equity': equity,
        'options': [for (final o in options) o.toJson()],
        'iterations': iterations,
        'nodes': nodes,
      };
}

/// Answers "what now?" for the seat to act, from that seat's view only.
Future<Analysis> analyse(
  HandView v,
  List<HandEvent> log, {
  StudySettings settings = const StudySettings(),
  Random? random,
  bool Function(int iterations, double error)? onProgress,
}) async {
  final legal = v.legal;
  if (legal == null) throw StateError('it is not this seat\'s turn');
  final rnd = random ?? Random();
  final twoCards = v.rules.variant.holeCards == 2;
  if (settings.engine == Engine.odds) {
    return quickAnalysis(v, log, samples: settings.samples, random: rnd);
  }
  final beliefs = Beliefs.fromLog(v, log);
  final rivals = [
    for (final (i, s) in v.seats.indexed)
      if (i != v.me && s.live) i
  ];
  final eq = equity(
    variant: v.rules.variant,
    hole: v.hole,
    board: v.board,
    opponents: [for (final i in rivals) twoCards ? beliefs.ranges[i] : null],
    random: rnd,
    samples: settings.samples,
  );
  final my = beliefs.ranges[v.me];
  final their = rivals.length == 1 && twoCards ? beliefs.ranges[rivals[0]] : null;

  final fits = settings.engine == Engine.auto || settings.engine == Engine.solver;
  final spot = fits && rivals.length == 1 && twoCards
      ? spotOf(v, log, beliefs, settings)
      : null;
  if (spot == null) {
    final how = switch (settings.engine) {
      Engine.search => Sampler.search,
      Engine.rollout => Sampler.rollout,
      _ => Sampler.mccfr,
    };
    final preflop = v.street == Street.preflop;
    final r = await sample(
      v,
      log,
      SampleSettings(
        sampler: how,
        bets: preflop ? settings.preflopRaises : settings.bets,
        raises: preflop ? settings.preflopRaises : settings.raises,
        allIn: settings.allIn,
        maxRaises: min(settings.maxRaises, 3),
        buckets: settings.buckets,
        seconds: settings.seconds,
        workers: settings.workers,
        tendency: settings.exploit ? settings.tendency : const Tendency(),
      ),
      rnd.nextInt(1 << 32),
    );
    // Self-play ranks moves well before its chip values settle, which takes
    // longest with many players and all the cards to come.
    final trust = how == Sampler.rollout ||
        !preflop && rivals.length <= 2 && twoCards;
    return Analysis(
      method: switch (how) {
        Sampler.mccfr => Method.selfPlay,
        Sampler.search => Method.search,
        Sampler.rollout => Method.rollout,
      },
      options: _merge(legal, v.currentBet, [
        for (final (i, to) in r.actions.indexed)
          (to, r.frequency[i], trust ? r.ev[i] : null)
      ]),
      equity: eq,
      iterations: r.rounds,
      nodes: r.positions,
      myRange: twoCards ? my : null,
      theirRange: their,
    );
  }
  // Phones mix fast and slow cores, and every round waits for the slowest: on a
  // Pixel 10 Pro four cores took twice as long as one for a flop estimate.
  final phone = Platform.isAndroid || Platform.isIOS;
  final solver = await ParallelSolver.start(spot,
      algorithm: settings.algorithm,
      discount: settings.discount,
      workers: phone ? 1 : settings.workers);
  try {
    final error = await solver.solve(
      target: settings.target,
      budget: Duration(milliseconds: (settings.seconds * 1000).round()),
      onProgress: onProgress,
    );
    final gain = spot.exploit == null ? null : await solver.adapt();
    final s = await solver.strategy();
    final h = s.indexOf(v.hole[0], v.hole[1]);
    final f = s.frequencies(h), ev = s.evs(h);
    return Analysis(
      method: v.board.isEmpty
          ? Method.preflop
          : spot.runouts > 0
              ? Method.sampled
              : Method.solved,
      options: _merge(legal, v.currentBet,
          [for (final (a, to) in s.actions.indexed) (to, f[a], ev[a])]),
      equity: eq,
      error: error,
      gain: gain,
      iterations: solver.iterations,
      nodes: solver.nodes,
      strategy: s,
      myRange: my,
      theirRange: their,
    );
  } finally {
    solver.close();
  }
}

/// Turns tree moves into legal acts, joining any that become the same.
List<Option> _merge(
    Legal legal, int currentBet, List<(int, double, double?)> raw) {
  final out = <String, Option>{};
  for (final (to, f, ev) in raw) {
    final act = legal.coerce(to < 0
        ? const Act.fold()
        : to <= currentBet
            ? const Act.call()
            : Act.raiseTo(to));
    final old = out['$act'];
    out['$act'] = Option(
        act,
        f + (old?.frequency ?? 0),
        ev == null || old?.ev == null ? ev ?? old?.ev : max(ev, old!.ev!));
  }
  return out.values.toList();
}

/// The instant answer: starting-hand chart or win odds, never the solver.
Analysis quickAnalysis(HandView v, List<HandEvent> log,
    {int samples = 1500, Random? random}) {
  final beliefs = Beliefs.fromLog(v, log);
  final twoCards = v.rules.variant.holeCards == 2;
  final rivals = [
    for (final (i, s) in v.seats.indexed)
      if (i != v.me && s.live) twoCards ? beliefs.ranges[i] : null
  ];
  final eq = equity(
    variant: v.rules.variant,
    hole: v.hole,
    board: v.board,
    opponents: rivals,
    random: random ?? Random(),
    samples: samples,
  );
  return _quick(v, log, v.legal!, eq, beliefs, rivals.length);
}

Analysis _quick(HandView v, List<HandEvent> log, Legal legal, double eq,
    Beliefs beliefs, int rivals) {
  final twoCards = v.rules.variant.holeCards == 2;
  final chart = v.street == Street.preflop && twoCards;
  final rival = [
    for (final (i, s) in v.seats.indexed)
      if (i != v.me && s.live) i
  ];
  return Analysis(
    method: chart ? Method.chart : Method.equity,
    options: chart ? _chart(v, legal, log) : _byEquity(v, legal, eq, rivals),
    equity: eq,
    myRange: twoCards ? beliefs.ranges[v.me] : null,
    theirRange:
        twoCards && rival.length == 1 ? beliefs.ranges[rival[0]] : null,
  );
}

/// The solver spot for a heads-up postflop view, or null when the hand does
/// not fit one: before the flop, or when a third seat acted this street.
Spot? spotOf(
    HandView v, List<HandEvent> log, Beliefs beliefs, StudySettings s) {
  final rival = [
    for (final (i, x) in v.seats.indexed)
      if (i != v.me && x.live) i
  ].single;
  final from = log.lastIndexWhere((e) => e.type == 'board') + 1;
  final street = [
    for (final e in log.sublist(from))
      if (const {'check', 'call', 'bet', 'raise'}.contains(e.type)) e
  ];
  final preflop = v.board.isEmpty;
  // Before the flop only a hand dealt to exactly two players fits.
  if (preflop && v.seats.where((s) => s.dealt).length != 2) return null;
  if (street.any((e) => e.seat != v.me && e.seat != rival)) return null;
  var first = v.me;
  // After the flop the button acts last; before it, heads up, first.
  for (var k = preflop ? 0 : 1; k <= v.seats.length; k++) {
    final i = (v.button + k) % v.seats.length;
    if (i == v.me || i == rival) {
      first = i;
      break;
    }
  }
  final second = first == v.me ? rival : v.me;
  final a = v.seats[v.me], b = v.seats[rival];
  final stack = min(a.stack + a.bet, b.stack + b.bet);
  if (stack == 0) return null;
  final posted = [0, 0];
  var top = 0;
  if (preflop) {
    for (final e in log) {
      if (e.type == 'smallBlind' || e.type == 'bigBlind') {
        posted[e.seat == first ? 0 : 1] = e.amount;
        top = max(top, e.amount);
      }
    }
    if (stack <= top) return null;
  }
  final mine = Range.fromList(beliefs.ranges[v.me]);
  final held = comboOf(v.hole[0], v.hole[1]);
  mine[held] = max(mine[held], 0.05);
  final river = v.board.length == 5, flop = v.board.length == 3;
  final turn = v.board.length == 4;
  return Spot(
    board: v.board,
    pot: max(preflop ? 0 : 1, v.pot - a.bet - b.bet),
    posted: posted,
    stack: stack,
    ranges: [
      first == v.me ? mine : beliefs.ranges[first],
      second == v.me ? mine : beliefs.ranges[second],
    ],
    line: [
      for (final e in street)
        e.type == 'bet' || e.type == 'raise'
            ? top = min(e.amount, stack)
            : top
    ],
    menu: BetMenu(
      bets: turn ? s.turnBets : s.bets,
      raises: preflop
          ? s.preflopRaises
          : turn
              ? s.turnRaises
              : s.raises,
      allIn: s.allIn,
      maxRaises: preflop ? s.maxRaises + 1 : s.maxRaises,
    ),
    shortDeck: v.rules.variant.isShort,
    runouts: preflop
        ? s.runouts * 4
        : river || !flop
            ? 0
            : s.runouts,
    sample: s.sampleCards,
    exploit: s.exploit && !s.tendency.balanced ? (first == rival ? 0 : 1) : null,
    tendency: s.tendency,
  );
}

int potRaise(HandView v, Legal l, double fraction) {
  final after = v.pot + l.callCost;
  return (v.currentBet + after * fraction)
      .round()
      .clamp(l.minRaiseTo, max(l.minRaiseTo, l.maxRaiseTo));
}

List<Option> _norm(List<(Act, double)> raw, Legal l) {
  final sum = raw.fold(0.0, (s, o) => s + max(0, o.$2));
  final out = <String, Option>{};
  for (final (a, w) in raw) {
    final act = l.coerce(a);
    final f = (sum > 0 ? max(0.0, w) / sum : 1 / raw.length) +
        (out['$act']?.frequency ?? 0);
    out['$act'] = Option(act, f, null);
  }
  return out.values.toList();
}

double _soft(double x) => 1 / (1 + exp(-x));

List<Option> _chart(HandView v, Legal l, List<HandEvent> log) {
  final rank = preflopRank(v.rules.variant)[comboOf(v.hole[0], v.hole[1])];
  final raises = log.where((e) => e.type == 'raise' || e.type == 'bet').length;
  final players = v.seats.where((s) => s.dealt).length;
  // Seats still to act behind, from the button's point of view.
  final n = v.seats.length;
  var behind = 0;
  for (var k = 1; k < n; k++) {
    final i = (v.me + k) % n;
    if (v.seats[i].live) behind++;
    if (i == v.button) break;
  }
  if (v.me == v.button) behind = 0;
  final late = 1 - behind / max(1, players - 1);
  final wide = players == 2 ? 0.75 : 0.16 + 0.32 * late;
  final price = l.callCost / max(1, v.pot + l.callCost);
  final (raise, call) = switch (raises) {
    0 => (wide, l.canCheck ? 1.0 : wide * 1.15),
    1 => (0.07 + 0.05 * late + (players == 2 ? 0.08 : 0),
        (players == 2 ? 0.62 : 0.24) + 0.5 * max(0.0, 0.3 - price)),
    2 => (0.03, 0.10),
    _ => (0.018, 0.045),
  };
  final r = l.canRaise ? _soft((raise - rank) / 0.015) : 0.0;
  final c = (1 - r) * _soft((call - rank) / 0.02);
  final f = max(0.0, 1 - r - c);
  final to = raises == 0
      ? (v.currentBet * 2.5).round()
      : (v.currentBet * 3).round();
  return _norm([
    if (!l.canCheck) (const Act.fold(), f),
    (l.canCheck ? const Act.check() : const Act.call(),
        l.canCheck ? c + f : c),
    if (l.canRaise) (Act.raiseTo(to), r),
  ], l);
}

List<Option> _byEquity(HandView v, Legal l, double eq, int rivals) {
  final fair = 1 / (rivals + 1);
  final edge = (eq - fair) / (1 - fair);
  if (l.canCheck) {
    final bet = l.canRaise ? _soft((edge - 0.22) / 0.06) + 0.06 : 0.0;
    return _norm([
      (const Act.check(), max(0.0, 1 - bet)),
      if (l.canRaise) (Act.raiseTo(potRaise(v, l, 0.6)), bet),
    ], l);
  }
  final need = l.callCost / (v.pot + l.callCost);
  final raise = l.canRaise ? _soft((edge - 0.55) / 0.05) * 0.8 : 0.0;
  final call = (1 - raise) * _soft((eq - need - 0.02) / 0.025);
  return _norm([
    (const Act.fold(), 1 - raise - call),
    (const Act.call(), call),
    if (l.canRaise) (Act.raiseTo(potRaise(v, l, 0.8)), raise),
  ], l);
}
