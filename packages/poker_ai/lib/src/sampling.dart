import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:poker_core/poker_core.dart';

import 'beliefs.dart';
import 'combos.dart';
import 'preflop.dart';
import 'sim.dart';
import 'solver.dart' show Tendency;

/// Methods that learn by dealing hands at random. They work for every variant
/// and any number of players, and always give an estimate.
enum Sampler {
  mccfr('Monte Carlo CFR', 'Self-play that learns from regret, hand by hand'),
  search('Tree search', 'Smooth UCT: explores promising lines more deeply'),
  rollout('Rollouts', 'Plays each option out many times with quick habits');

  const Sampler(this.label, this.doc);
  final String label, doc;
}

class SampleSettings {
  const SampleSettings({
    this.sampler = Sampler.mccfr,
    this.bets = const [0.5, 1.0],
    this.raises = const [1.0],
    this.laterBets = const [0.75],
    this.allIn = true,
    this.maxRaises = 2,
    this.buckets = 16,
    this.seconds = 3,
    this.workers = 4,
    this.maxRounds = 1 << 30,
    this.tendency = const Tendency(),
  });
  final Sampler sampler;

  /// Fractions of the pot: first bets and raises now, and on later streets.
  final List<double> bets, raises, laterBets;
  final bool allIn;
  final int maxRaises, buckets, workers, maxRounds;
  final double seconds;

  /// How the other players stray in [Sampler.rollout].
  final Tendency tendency;
}

class SampleResult {
  SampleResult(this.actions, this.frequency, this.ev, this.noise, this.rounds,
      this.positions);

  /// -1 folds; otherwise the total street bet.
  final List<int> actions;
  final List<double> frequency, ev;

  /// How far independent runs disagree about each EV, in chips.
  final List<double> noise;
  final int rounds, positions;
}

/// Runs [s.workers] independent searches and averages them. Their spread is
/// the reported noise.
Future<SampleResult> sample(
    HandView v, List<HandEvent> log, SampleSettings s, int seed) async {
  final jobs = [
    for (var w = 0; w < max(1, s.workers); w++)
      s.workers <= 1
          ? Future(() => _Search(v, log, s, seed).run())
          : _away(v, log, s, seed + w * 104729)
  ];
  final runs = await Future.wait(jobs);
  final k = runs.first.actions.length;
  final total = runs.fold(0, (t, r) => t + r.rounds);
  List<double> mean(List<double> Function(SampleResult) f) => [
        for (var a = 0; a < k; a++)
          runs.fold(0.0, (t, r) => t + f(r)[a] * r.rounds) / total
      ];
  final ev = mean((r) => r.ev);
  return SampleResult(
    runs.first.actions,
    mean((r) => r.frequency),
    ev,
    [
      for (var a = 0; a < k; a++)
        runs.length < 2
            ? runs.first.noise[a]
            : sqrt(runs.fold(0.0, (t, r) => t + pow(r.ev[a] - ev[a], 2)) /
                (runs.length - 1) /
                runs.length)
    ],
    total,
    runs.fold(0, (t, r) => t + r.positions),
  );
}

Future<SampleResult> _away(
        HandView v, List<HandEvent> log, SampleSettings s, int seed) =>
    Isolate.run(() => _Search(v, log, s, seed).run());

/// One position: a row of numbers per bucket of hands.
class _Block {
  _Block(this.k, int buckets)
      : regret = Float64List(k * buckets),
        average = Float64List(k * buckets),
        value = Float64List(k * buckets),
        visits = Float64List(k * buckets);
  final int k;

  /// CFR uses regret and average; tree search uses value, visits and average.
  final Float64List regret, average, value, visits;
}

/// Every hand the search considers, with its strength and bucket on a board.
class _Board {
  _Board(this.mask, this.strength, this.bucket);
  final int mask;
  final Int32List strength;
  final List<Uint8List> bucket;
}

class _Search {
  _Search(this.v, List<HandEvent> log, this.s, int seed)
      : random = Random(seed),
        root = Sim.of(v),
        me = v.me,
        n = v.seats.length,
        variant = v.rules.variant {
    // The view does not carry these three; the public log does.
    final from = log.lastIndexWhere((e) => e.type == 'board') + 1;
    var top = 0;
    var full = v.rules.bigBlind *
        (v.rules.betting == Betting.fixedLimit && v.street.index >= 2 ? 2 : 1);
    var raises = v.street == Street.preflop ? 1 : 0;
    for (final e in log.sublist(from)) {
      switch (e.type) {
        case 'bigBlind':
          top = max(top, v.rules.bigBlind);
        case 'straddle':
          top = v.rules.bigBlind * 2;
          full = top;
        case 'bet' || 'raise':
          full = max(full, e.amount - top);
          top = e.amount;
          raises++;
          root.markActed(e.seat!);
        case 'check' || 'call' || 'fold':
          root.markActed(e.seat!);
      }
    }
    root
      ..lastRaise = full
      ..raises = raises;
    _live = [for (var i = 0; i < n; i++) if (root.live(i)) i];
    _stack = [for (var d = 0; d < 90; d++) Sim(v.rules, n)];
    actions = _menu(root, true);
    _makePool(Beliefs.fromLog(v, log));
    _count = v.board.length == 5
        ? 1
        : variant.exactlyTwo
            ? 80
            : 240;
  }

  final HandView v;
  final SampleSettings s;
  final Random random;
  final Sim root;
  final int me, n;
  final Variant variant;
  late final List<int> actions, _live;
  late final List<Sim> _stack;

  // The pool of hands. Two-card games hold every combo; Omaha holds a sample.
  final List<List<Card>> _hands = [];
  final List<int> _masks = [];
  late final int _actual;
  final Map<int, _Picker> _ranges = {};
  late final Uint8List _firstBucket;
  late final List<double> _firstQuality;

  late final int _count;
  int _oldest = 0;
  int get _refresh => s.sampler == Sampler.mccfr ? 2 : 60;
  final List<_Board> _boards = [];
  final Map<int, _Block> _table = {};
  int _positions = 0;

  static int _maskOf(Iterable<Card> cs) => cs.fold(0, (m, c) => m | 1 << c);

  void _makePool(Beliefs beliefs) {
    final dead = _maskOf(v.board);
    final weights = {for (final i in _live) i: <double>[]};
    if (variant.holeCards == 2) {
      for (var c = 0; c < comboCount; c++) {
        final h = [comboLow[c], comboHigh[c]];
        if (rankOf(h[0]) < variant.lowRank || _maskOf(h) & dead != 0) continue;
        _hands.add(h);
        for (final i in _live) {
          weights[i]!.add(beliefs.ranges[i][c]);
        }
      }
    } else {
      final deck = fullDeck().where((c) => dead >> c & 1 == 0).toList();
      for (var k = 0; k < 700; k++) {
        final h = <Card>[];
        while (h.length < variant.holeCards) {
          final c = deck[random.nextInt(deck.length)];
          if (!h.contains(c)) h.add(c);
        }
        _hands.add(h);
      }
      for (final i in _live) {
        weights[i]!.addAll(List.filled(_hands.length, 1));
      }
    }
    final mine = _maskOf(v.hole);
    var at = _hands.indexWhere((h) => _maskOf(h) == mine);
    if (at < 0) {
      at = _hands.length;
      _hands.add(v.hole);
      for (final i in _live) {
        weights[i]!.add(0);
      }
    }
    _actual = at;
    _masks.addAll(_hands.map(_maskOf));
    for (final i in _live) {
      _ranges[i] = _Picker(weights[i]!);
    }
    // Before the flop a two-card hand is its own bucket: one of 169.
    if (variant.holeCards == 2) {
      final rank = preflopRank(variant);
      final levels = ({for (final h in _hands) rank[comboOf(h[0], h[1])]}
              .toList()
            ..sort())
          .toList();
      _firstBucket = Uint8List.fromList([
        for (final h in _hands) levels.indexOf(rank[comboOf(h[0], h[1])])
      ]);
      _firstQuality = [for (final r in levels) 1 - r];
    } else {
      _firstBucket =
          Uint8List.fromList([for (final h in _hands) _omahaBucket(h)]);
      _firstQuality = [for (var b = 0; b < 24; b++) b / 23];
    }
  }

  int _bucketsOn(int street) => switch (street) {
        0 => _firstQuality.length,
        3 => s.buckets * 2,
        _ => s.buckets * 3,
      };

  /// How good a bucket is, 0 to 1.
  double _quality(int street, int b) => switch (street) {
        0 => _firstQuality[b],
        3 => b / (s.buckets * 2 - 1),
        _ => max(b ~/ 3 / (s.buckets - 1), const [0.0, .5, .62][b % 3]),
      };

  /// Choices at a decision. Later streets get fewer, to go deeper.
  List<int> _menu(Sim x, bool now) {
    final cur = x.currentBet;
    final out = <int>[if (!x.canCheck) -1, cur];
    final (lo, hi) = x.raiseRange;
    final limit = x.street == 0 ? s.maxRaises + 1 : s.maxRaises;
    if (hi > 0 && x.raises < limit + (now ? 1 : 0)) {
      final first = x.raises == (x.street == 0 ? 1 : 0);
      final pot = x.pot + x.callCost;
      for (final f in now ? (first ? s.bets : s.raises) : s.laterBets) {
        var to = (cur + pot * f).round();
        if (to < lo) to = lo;
        if (to > hi || v.rules.betting == Betting.noLimit && to > hi * .8) {
          if (!s.allIn) continue;
          to = hi;
        }
        if (!out.contains(to)) out.add(to);
      }
      // Shoving many times the pot is never the plan, and sampling noise
      // would sometimes recommend it.
      final near = hi - cur <= pot * 10;
      if (s.allIn && near && (now || !first) && !out.contains(hi)) out.add(hi);
    }
    return out..sort();
  }

  _Board _makeBoard() {
    final full = [...v.board];
    final gone = {...v.board, ...v.hole};
    final deck = fullDeck(lowRank: variant.lowRank)
        .where((c) => !gone.contains(c))
        .toList();
    while (full.length < 5) {
      full.add(deck.removeAt(random.nextInt(deck.length)));
    }
    final mask = _maskOf(full);
    final size = _hands.length;
    final strength = Int32List(size);
    final buckets = [
      _firstBucket,
      for (var st = 1; st <= 3; st++) Uint8List(size)
    ];
    for (var st = max(1, root.street); st <= 3; st++) {
      final b = full.sublist(0, st + 2);
      final bm = _maskOf(b);
      final x = Int32List(size);
      final ok = <int>[];
      for (var h = 0; h < size; h++) {
        if (_masks[h] & bm != 0) continue;
        x[h] = strengthOf(variant, _hands[h], b);
        ok.add(h);
      }
      if (st == 3) strength.setAll(0, x);
      ok.sort((a, c) => x[a].compareTo(x[c]));
      for (var i = 0; i < ok.length;) {
        var j = i;
        while (j < ok.length && x[ok[j]] == x[ok[i]]) {
          j++;
        }
        final q = (i + j) / 2 / ok.length;
        // Finer steps near the top, where most money goes in.
        final steps = st == 3 ? s.buckets * 2 : s.buckets;
        final made = min(steps - 1, (q * q * .5 + q * .5) * steps).floor();
        for (; i < j; i++) {
          buckets[st][ok[i]] =
              st == 3 ? made : made * 3 + _draw(_hands[ok[i]], b);
        }
      }
    }
    return _Board(mask, strength, buckets);
  }

  static int _omahaBucket(List<Card> h) {
    var suited = 0, pairs = 0, high = 0, close = 0;
    for (var i = 0; i < h.length; i++) {
      if (rankOf(h[i]) >= 8) high++;
      for (var j = i + 1; j < h.length; j++) {
        if (suitOf(h[i]) == suitOf(h[j])) suited++;
        final d = (rankOf(h[i]) - rankOf(h[j])).abs();
        if (d == 0) pairs += rankOf(h[i]) >= 9 ? 3 : 1;
        if (d > 0 && d <= 2) close++;
      }
    }
    final int score = min<int>(suited, 2) * 2 +
        min<int>(pairs, 6) * 2 +
        high +
        min<int>(close, 4);
    return min(23, score);
  }

  static int _draw(List<Card> hole, List<Card> board) {
    var ranks = 0, mine = 0;
    for (final c in board) {
      ranks |= 1 << rankOf(c);
    }
    for (var su = 0; su < 4; su++) {
      var b = 0, h = 0;
      for (final c in board) {
        if (suitOf(c) == su) b++;
      }
      for (final c in hole) {
        if (suitOf(c) == su) h++;
      }
      if (b == 2 && h >= 2 || b == 3 && h == 1 && hole.length == 2) return 2;
    }
    for (final c in hole) {
      mine |= 1 << rankOf(c);
    }
    final all = (ranks | mine) << 1 | (ranks | mine) >> 12 & 1;
    for (var t = 0; t <= 9; t++) {
      final w = all >> t & 31;
      if ((w == 15 && t < 9 || w == 30) && (mine << 1 >> t & 31) != 0) return 1;
    }
    return 0;
  }

  // The current deal: a pool index per seat.
  late final Int32List _held = Int32List(n);
  late _Board _b;
  int _used = 0;

  /// Deals a hand to every live seat except [skip]. With [real], this player
  /// holds their actual cards.
  bool _deal(bool real, int skip, [int mine = -1]) {
    _used = _b.mask;
    final fixed = real ? _actual : mine;
    if (fixed >= 0) {
      _held[me] = fixed;
      _used |= _masks[fixed];
    }
    final from = random.nextInt(_live.length);
    for (var k = 0; k < _live.length; k++) {
      final i = _live[(from + k) % _live.length];
      if (i == skip || fixed >= 0 && i == me) continue;
      final h = _ranges[i]!.pick(random, _masks, _used);
      if (h < 0) return false;
      _held[i] = h;
      _used |= _masks[h];
    }
    return true;
  }

  final List<int> _likely = List.filled(24, 0);

  /// Chooses the first move at random, then a hand that would plausibly make
  /// it. Everyone then learns to answer every move at full strength, against
  /// the hands it really represents.
  int _handFor(int move) {
    final block = _block(_begin, _stack[0]..copyFrom(root), actions);
    final k = actions.length;
    final bucket = _b.bucket[root.street];
    final play = Float64List(k);
    var sum = 0.0, chosen = -1;
    for (var t = 0; t < _likely.length; t++) {
      final h = _ranges[me]!.pick(random, _masks, _b.mask);
      if (h < 0) return -1;
      final at = bucket[h] * k;
      _match(block.regret, at, k, play, 0);
      for (var a = 0; a < k; a++) {
        block.average[at + a] += _weight * play[a];
      }
      final w = play[move] + .002;
      sum += w;
      if (random.nextDouble() * sum < w) chosen = h;
    }
    return chosen;
  }

  /// Names a position. Two players keep the exact betting so far; with more,
  /// situations that call for the same thinking share one entry, or nothing
  /// would be visited often enough to learn from.
  _Block _block(int history, Sim x, List<int> menu) {
    final seat = x.toAct, street = x.street;
    int h;
    if (_live.length == 2) {
      h = history ^ (seat + 1) * 0x9E3779B1;
    } else {
      var behind = 0, most = 0;
      for (var k = 1; k < n; k++) {
        final j = (seat + k) % n;
        if (x.canAct(j) && x.bet(j) < max(1, x.currentBet)) behind++;
        if (x.live(j)) most = max(most, x.stack(j));
      }
      final pot = x.pot;
      final price = x.callCost * 8 ~/ (pot + x.callCost);
      final depth = (log(1 + min(x.stack(seat), most) / pot) * 2.5).round();
      h = min<int>(x.raises, 4) +
          5 * min<int>(x.livePlayers, 4) +
          25 * min<int>(behind, 3) +
          100 * price +
          900 * depth +
          36000 * menu.length +
          500000 * (x.canCheck ? 1 : 0) +
          1000000 * (seat == me ? 1 : 0);
    }
    final key = h * 4 + street;
    final old = _table[key];
    if (old != null) return old;
    final k = menu.length, count = _bucketsOn(street);
    final b = _table[key] = _Block(k, count);
    _positions += count;
    // Start from the quick player's habits, not from random play, so rarely
    // visited lines still make sense.
    final row = Float64List(k);
    final scale = _weight * (x.pot + x.callCost) * .5;
    for (var c = 0; c < count; c++) {
      _prior(x, menu, _quality(street, c), row);
      for (var a = 0; a < k; a++) {
        b.regret[c * k + a] = row[a] * scale;
        b.average[c * k + a] = row[a] * _weight;
      }
    }
    return b;
  }

  static int _extend(int history, int action) =>
      ((history ^ action + 11) * 0x100000001B3 ^ history >>> 31) &
      0x0FFFFFFFFFFFFFFF;

  late final Float64List _rootRegret = Float64List(actions.length);
  late final Float64List _rootAverage = Float64List(actions.length);
  late final Float64List _rootValue = Float64List(actions.length);
  late final Float64List _rootSquare = Float64List(actions.length);
  late final Float64List _rootVisits = Float64List(actions.length);
  double _weight = 1;
  int _round = 0;
  bool _settledIn = false;
  static const _begin = 0x3BF29CE484222325 & 0x0FFFFFFFFFFFFFFF;

  SampleResult run() {
    final clock = Stopwatch()..start();
    final limit = (s.seconds * 1e6).round();
    var rounds = 0;
    while (rounds < 50 || clock.elapsedMicroseconds < limit) {
      if (rounds >= s.maxRounds) break;
      // Values from the first quarter, before anyone has learned, are dropped.
      _settledIn = rounds * 4 > s.maxRounds ||
          clock.elapsedMicroseconds * 4 > limit;
      // Boards are replaced all the time: a fixed set would teach hands that
      // happen to hit it that they are strong.
      if (_boards.length < _count) {
        if (rounds % 2 == 0) _boards.add(_makeBoard());
      } else if (_count > 1 && rounds % _refresh == 0) {
        _boards[_oldest++ % _count] = _makeBoard();
      }
      _b = _boards[random.nextInt(_boards.length)];
      _round = ++rounds;
      switch (s.sampler) {
        case Sampler.mccfr:
          _weight = rounds.toDouble();
          for (final p in _live) {
            final move = p == me ? -1 : random.nextInt(actions.length);
            final mine = p == me ? -1 : _handFor(move);
            if (p != me && mine < 0 || !_deal(false, p, mine)) continue;
            _spread(p);
            _stack[0].copyFrom(root);
            _cfr(0, _begin, p, false, move);
          }
          if (_deal(true, -1)) {
            _wide
              ..clear()
              ..add(_actual);
            _stack[0].copyFrom(root);
            _cfr(0, _begin, me, true, -1);
          }
        case Sampler.search:
          for (final real in const [false, true]) {
            if (!_deal(real, -1)) continue;
            _stack[0].copyFrom(root);
            _uct(0, _begin, real, Float64List(n));
          }
        case Sampler.rollout:
          if (!_deal(true, -1)) continue;
          for (var a = 0; a < actions.length; a++) {
            final x = _stack[0]
              ..copyFrom(root)
              ..play(actions[a]);
            while (!x.over) {
              _habit(x);
            }
            _note(a, x.payout(me, _strengths()) - (x.put(me) - root.put(me)), 1);
          }
      }
    }
    return _result(rounds);
  }

  final List<int> _strengthRow = [];
  List<int> _strengths() {
    _strengthRow
      ..clear()
      ..addAll([for (var i = 0; i < n; i++) _b.strength[_held[i]]]);
    return _strengthRow;
  }

  void _note(int a, double value, double w) {
    _rootVisits[a] += w;
    _rootValue[a] += value * w;
    _rootSquare[a] += value * value * w;
  }

  SampleResult _result(int rounds) {
    final k = actions.length;
    final ev = [
      for (var a = 0; a < k; a++)
        _rootVisits[a] > 0 ? _rootValue[a] / _rootVisits[a] : 0.0
    ];
    var freq = List<double>.of(_rootAverage);
    if (s.sampler == Sampler.rollout) {
      // The best option, softened by how close the others are.
      final top = ev.reduce(max);
      final scale = max(1.0, root.pot * .02);
      freq = [for (final e in ev) exp((e - top) / scale)];
    }
    final sum = freq.fold(0.0, (a, b) => a + b);
    return SampleResult(
      actions,
      [for (final f in freq) sum > 0 ? f / sum : 1 / k],
      ev,
      [
        for (var a = 0; a < k; a++)
          sqrt(max(0, _rootSquare[a] / max(1, _rootVisits[a]) - ev[a] * ev[a]) /
              max(1, rounds))
      ],
      rounds,
      _positions,
    );
  }

  static void _match(Float64List r, int at, int k, Float64List out, int to) {
    var sum = 0.0;
    for (var a = 0; a < k; a++) {
      final x = r[at + a];
      sum += out[to + a] = x > 0 ? x : 0;
    }
    for (var a = 0; a < k; a++) {
      out[to + a] = sum > 0 ? out[to + a] / sum : 1 / k;
    }
  }

  /// The settled strategy: the average, without the traces left by noise.
  static void _steady(Float64List avg, int at, int k, Float64List out, int to) {
    var sum = 0.0;
    for (var a = 0; a < k; a++) {
      sum += avg[at + a];
    }
    var kept = 0.0;
    for (var a = 0; a < k; a++) {
      final x = sum > 0 ? avg[at + a] / sum : 1 / k;
      kept += out[to + a] = x < .06 ? 0 : x;
    }
    for (var a = 0; a < k; a++) {
      out[to + a] /= kept;
    }
  }

  int _pick(Float64List p, int k) {
    var x = random.nextDouble();
    for (var a = 0; a < k - 1; a++) {
      if ((x -= p[a]) < 0) return a;
    }
    return k - 1;
  }

  /// The learner's possible hands this round. Learning from many at once is
  /// what keeps the noise down.
  final List<int> _wide = [];
  void _spread(int p) {
    _wide.clear();
    final r = _ranges[p]!;
    for (var i = 0; i < 240; i++) {
      final h = r.pick(random, _masks, _used);
      if (h >= 0) _wide.add(h);
    }
  }

  /// What each of [p]'s hands gets back when the hand is over.
  Float64List _paid(Sim x, int p) {
    final out = Float64List(_wide.length);
    final spent = (x.put(p) - root.put(p)).toDouble();
    if (!x.live(p)) return out..fillRange(0, out.length, -spent);
    if (x.livePlayers == 1) {
      return out..fillRange(0, out.length, x.pot - spent);
    }
    final row = _strengths();
    // Only the order against the others matters, so few cases are distinct.
    final others = [
      for (final i in _live)
        if (i != p && x.live(i)) row[i]
    ];
    final seen = <int, double>{};
    for (var i = 0; i < _wide.length; i++) {
      final mine = _b.strength[_wide[i]];
      var code = 0;
      for (final o in others) {
        code = code * 3 + (mine > o ? 2 : mine == o ? 1 : 0);
      }
      out[i] = seen[code] ??= () {
        row[p] = mine;
        return x.payout(p, row) - spent;
      }();
    }
    return out;
  }

  /// Monte Carlo CFR with linear weights: [p] tries every option with many
  /// hands at once, while everyone else plays one line from their strategy.
  Float64List _cfr(int d, int history, int p, bool real, int move) {
    final x = _stack[d];
    if (x.over || !x.live(p)) return _paid(x, p);
    final i = x.toAct, st = x.street;
    final menu = d == 0 ? actions : _menu(x, false);
    final k = menu.length;
    final y = _stack[d + 1];
    final own = real && d == 0;
    if (i != p) {
      final int a;
      if (d == 0) {
        a = move;
      } else {
        final block = _block(history, x, menu);
        final play = Float64List(k);
        final at = _b.bucket[st][_held[i]] * k;
        if (real) {
          _steady(block.average, at, k, play, 0);
        } else {
          _match(block.regret, at, k, play, 0);
          for (var c = 0; c < k; c++) {
            block.average[at + c] += _weight * play[c];
          }
        }
        a = _pick(play, k);
      }
      y
        ..copyFrom(x)
        ..play(menu[a]);
      return _cfr(d + 1, _extend(history, a), p, real, move);
    }
    final m = _wide.length;
    final out = Float64List(m);
    final values = <Float64List>[];
    for (var a = 0; a < k; a++) {
      y
        ..copyFrom(x)
        ..play(menu[a]);
      values.add(_cfr(d + 1, _extend(history, a), p, real, move));
    }
    if (own) {
      final play = Float64List(k);
      _match(_rootRegret, 0, k, play, 0);
      for (var a = 0; a < k; a++) {
        out[0] += play[a] * values[a][0];
      }
      for (var a = 0; a < k; a++) {
        _rootRegret[a] += _weight * (values[a][0] - out[0]);
        _rootAverage[a] += _weight * play[a];
        if (_settledIn) _note(a, values[a][0], _weight);
      }
      return out;
    }
    final block = _block(history, x, menu);
    final bucket = _b.bucket[st];
    final play = Float64List(block.regret.length);
    for (var at = 0; at < play.length; at += k) {
      if (real) {
        _steady(block.average, at, k, play, at);
      } else {
        _match(block.regret, at, k, play, at);
      }
    }
    for (var h = 0; h < m; h++) {
      final at = bucket[_wide[h]] * k;
      for (var a = 0; a < k; a++) {
        out[h] += play[at + a] * values[a][h];
      }
    }
    // Past the first decision the real hand must not teach the shared
    // strategy, which stands for everything this seat could hold.
    if (!real) {
      final w = _weight / m * 40;
      for (var h = 0; h < m; h++) {
        final at = bucket[_wide[h]] * k;
        for (var a = 0; a < k; a++) {
          block.regret[at + a] += w * (values[a][h] - out[h]);
        }
      }
    }
    return out;
  }

  /// Smooth UCT: mixes the average strategy with optimistic exploration.
  void _uct(int d, int history, bool real, Float64List paid) {
    final x = _stack[d];
    if (x.over) {
      final row = _strengths();
      for (final i in _live) {
        paid[i] = x.payout(i, row) - (x.put(i) - root.put(i));
      }
      return;
    }
    final i = x.toAct;
    final menu = d == 0 ? actions : _menu(x, false);
    final k = menu.length;
    final own = real && d == 0;
    final block = own ? null : _block(history, x, menu);
    final at = own ? 0 : _b.bucket[x.street][_held[i]] * k;
    final visits = own ? _rootVisits : block!.visits;
    final value = own ? _rootValue : block!.value;
    final average = own ? _rootAverage : block!.average;
    var total = 0.0, played = 0.0;
    for (var a = 0; a < k; a++) {
      total += visits[at + a];
      played += average[at + a];
    }
    final int choice;
    final greedy = max(.1, .9 / (1 + .001 * sqrt(total)));
    // A new position follows habit until there is something to learn from.
    if (played > 0 && (!own && total < 12 || random.nextDouble() > greedy)) {
      var r = random.nextDouble() * played, c = 0;
      while (c < k - 1 && (r -= average[at + c]) >= 0) {
        c++;
      }
      choice = c;
    } else {
      final c = (x.pot + x.callCost) * 1.5;
      var best = double.negativeInfinity, top = 0;
      for (var a = 0; a < k; a++) {
        final u = visits[at + a] == 0
            ? 1e18 + random.nextDouble()
            : value[at + a] / visits[at + a] +
                c * sqrt(log(total + 1) / visits[at + a]);
        if (u > best) {
          best = u;
          top = a;
        }
      }
      choice = top;
      average[at + top] += _round;
    }
    _stack[d + 1]
      ..copyFrom(x)
      ..play(menu[choice]);
    _uct(d + 1, _extend(history, choice), real, paid);
    visits[at + choice]++;
    value[at + choice] += paid[i];
    if (own) _rootSquare[choice] += paid[i] * paid[i];
  }

  /// How a quick, sensible player would split between [menu]'s options.
  void _prior(Sim x, List<int> menu, double q, Float64List out) {
    final i = x.toAct, st = x.street;
    final t = i == me ? const Tendency() : s.tendency;
    final rivals = x.livePlayers - 1;
    final strong = 1 - .22 / (1 + .35 * (rivals - 1));
    var fold = 0.0;
    if (!x.canCheck) {
      final price = x.callCost / (x.pot + x.callCost);
      // Big bets come from good hands, so they need more than the odds.
      final fear = .32 * min(1, x.callCost / (x.pot + 1.0)) +
          .3 * min(1, x.callCost / (40.0 * v.rules.bigBlind));
      // Even against a shove, the best few hands are worth playing.
      final need = min(st == 0 ? .945 : .9,
          price * 1.1 + .1 * rivals * price + fear);
      fold = 1 / (1 + exp((q - need) / (need > .85 ? .015 : .05)));
      fold = fold * t.fold / (fold * t.fold + (1 - fold) * t.call + 1e-9);
    }
    var raise = q > strong
        ? .75
        : q < .15
            ? .1
            : .05;
    raise = min(1, raise * t.raise / (1 + x.raises * (st == 0 ? .6 : 1.2)));
    var sizes = 0.0;
    final cur = x.currentBet, pot = x.pot + x.callCost;
    double size(int to) {
      // Pot-sized bets are normal; huge ones are rare.
      final f = (to - cur) / pot;
      return exp(-max(0, f - .8) * 1.2);
    }

    for (final to in menu) {
      if (to > cur) sizes += size(to);
    }
    if (sizes == 0) raise = 0;
    for (final (a, to) in menu.indexed) {
      out[a] = to < 0
          ? fold
          : to <= cur
              ? (1 - fold) * (1 - raise)
              : (1 - fold) * raise * size(to) / sizes;
    }
  }

  final Float64List _habits = Float64List(24);
  void _habit(Sim x) {
    final menu = _menu(x, false);
    final h = _held[x.toAct], st = x.street;
    _prior(x, menu, _quality(st, _b.bucket[st][h]), _habits);
    x.play(menu[_pick(_habits, menu.length)]);
  }
}

/// Draws hands in proportion to their weight, skipping dead cards.
class _Picker {
  _Picker(List<double> weights) {
    var sum = 0.0;
    for (final (i, w) in weights.indexed) {
      if (w <= 0) continue;
      _index.add(i);
      _sum.add(sum += w);
    }
  }
  final List<int> _index = [];
  final List<double> _sum = [];

  int pick(Random random, List<int> masks, int used) {
    if (_sum.isEmpty) return -1;
    for (var tries = 0; tries < 40; tries++) {
      final x = random.nextDouble() * _sum.last;
      var lo = 0, hi = _sum.length - 1;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        _sum[mid] <= x ? lo = mid + 1 : hi = mid;
      }
      final h = _index[lo];
      if (masks[h] & used == 0) return h;
    }
    return -1;
  }
}
