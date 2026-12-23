import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:poker_core/poker_core.dart';

import 'combos.dart';

part 'parallel.dart';

/// How each round learns. For two players they all approach the same
/// equilibrium; they differ in speed and in how they get there.
enum Algorithm {
  dcfr('DCFR', 'Discounted CFR: old regrets and averages fade'),
  linear('Linear CFR', 'Every iteration counts in proportion to its number'),
  cfrPlus('CFR+', 'Regrets floored at zero, linear averaging'),
  pcfrPlus('PCFR+', 'Predictive CFR+, quadratic averaging'),
  dcfrPlus('DCFR+', 'DCFR with regrets floored at zero'),
  pdcfrPlus('PDCFR+', 'DCFR+ that also predicts the next round'),
  cfr('CFR', 'The original: every iteration counts the same'),
  hedge('Hedge', 'Exponential weights instead of regret matching'),
  fictitious('Fictitious play',
      'Each side best-responds to the other\'s average so far');

  const Algorithm(this.label, this.doc);
  final String label, doc;
}

/// DCFR's three exponents: positive regrets, negative regrets, averages.
class Discount {
  const Discount({this.alpha = 1.5, this.beta = 0, this.gamma = 2});
  final double alpha, beta, gamma;
}

/// How one player strays from balanced play. Each number multiplies how often
/// they fold, call or check, and bet or raise; 1 is balanced.
class Tendency {
  const Tendency({this.fold = 1, this.call = 1, this.raise = 1});
  final double fold, call, raise;
  bool get balanced => fold == 1 && call == 1 && raise == 1;
}

/// The bet sizes the solver may use, as fractions of the pot.
class BetMenu {
  const BetMenu({
    this.bets = const [0.33, 0.75],
    this.raises = const [0.75],
    this.allIn = true,
    this.maxRaises = 3,
  });
  final List<double> bets, raises;
  final bool allIn;
  final int maxRaises;
}

/// A two-player spot, taken at the start of the current street. An empty board
/// is a heads-up hand before the flop.
class Spot {
  Spot({
    required this.board,
    required this.pot,
    required this.stack,
    required this.ranges,
    this.line = const [],
    this.menu = const BetMenu(),
    this.shortDeck = false,
    this.runouts = 0,
    this.posted = const [0, 0],
    this.sample = 1,
    this.exploit,
    this.tendency = const Tendency(),
    this.seed = 1,
  }) {
    if (board.isNotEmpty && board.length < 3 || board.length > 5) {
      throw ArgumentError('the board needs 0 or 3 to 5 cards');
    }
    if (size <= 0 || stack < 0) throw ArgumentError('bad pot or stack');
  }
  final List<Card> board;

  /// Pot and effective stack before any betting on this street.
  final int pot, stack;

  /// Ranges of the first and second player to act.
  final List<Range> ranges;

  /// Street bets already made, as "to" amounts; a check is 0. The tree is
  /// guaranteed to contain this line.
  final List<int> line;
  final BetMenu menu;
  final bool shortDeck;

  /// 0 plays out every later street. Above 0, later betting is skipped and
  /// this many sampled runouts go straight to showdown: an estimate.
  final int runouts;

  /// Blinds in front of each player when the street began.
  final List<int> posted;

  /// Share of the next cards each training round looks at. Below 1 rounds are
  /// quicker and noisier.
  final double sample;

  /// The player (0 or 1) whose [tendency] the other should take advantage of.
  final int? exploit;
  final Tendency tendency;
  final int seed;

  /// The pot everything is measured against, blinds included.
  int get size => pot + posted[0] + posted[1];
}

class _Node {
  _Node(this.player, this.fold, this.amount);

  /// 0 or 1 at a decision, -1 for a deal or showdown, -2 for a fold.
  final int player;

  /// The seat that folded.
  final int fold;

  /// Chips each side risks at a terminal.
  final double amount;

  /// What the player to act already has in front this street.
  int front = 0;
  List<int> acts = const [];
  List<_Node> kids = const [];
  int deal = -1;
  int chance = -1;
  Float32List? regret, average, last;
}

/// Both players' hands ordered by strength on one full board.
class _Deal {
  _Deal(this.cards, this.order, this.strength, this.blocked);
  final List<Card> cards;
  final List<Uint16List> order;
  final List<Int32List> strength;
  final List<Uint16List> blocked;
}

class Solver {
  Solver(this.spot,
      {this.algorithm = Algorithm.dcfr, this.discount = const Discount()})
      : _own = null {
    _setup();
  }

  /// One worker's share: only every [of]th deal, starting at [part].
  Solver._part(this.spot, this.algorithm, this.discount, int part, int of)
      : _own = ((d) => d % of == part) {
    _setup();
  }

  /// The street being solved only; workers hold everything after the deal.
  Solver._trunk(this.spot, this.algorithm, this.discount)
      : _own = ((d) => false) {
    _setup();
  }

  final bool Function(int deal)? _own;

  void _setup() {
    final dead = spot.board.toSet();
    for (var p = 0; p < 2; p++) {
      final keep = <int>[
        for (var i = 0; i < comboCount; i++)
          if (spot.ranges[p][i] > 0 &&
              !dead.contains(comboLow[i]) &&
              !dead.contains(comboHigh[i]))
            i
      ];
      hands.add(keep);
      _a.add(Uint8List.fromList([for (final i in keep) comboLow[i]]));
      _b.add(Uint8List.fromList([for (final i in keep) comboHigh[i]]));
      _weight.add(
          Float64List.fromList([for (final i in keep) spot.ranges[p][i]]));
    }
    for (var p = 0; p < 2; p++) {
      final at = {for (final (k, c) in hands[1 - p].indexed) c: k};
      _same.add(Int32List.fromList([for (final c in hands[p]) at[c] ?? -1]));
    }
    var total = 0.0;
    for (var i = 0; i < hands[0].length; i++) {
      total += _weight[0][i] * _compatible(0, i, _weight[1]);
    }
    _pairs = total;
    if (total <= 0) throw ArgumentError('the ranges cannot both hold a hand');
    _makeDeals();
    final blinds = spot.board.isEmpty;
    _root = _grow(0, spot.posted, blinds ? 1 : 0, 0, true, spot.stack,
        option: blinds);
  }

  final Spot spot;
  final Algorithm algorithm;
  final Discount discount;

  /// Combo index of each solved hand, per player.
  final List<List<int>> hands = [];
  final List<Uint8List> _a = [], _b = [];
  final List<Float64List> _weight = [];
  final List<Int32List> _same = [];
  final List<_Deal> _deals = [];
  late final double _pairs;
  late final _Node _root;
  late double _dealWeight;
  int _nodes = 0;
  final List<_Node> _chances = [];
  static final _Node _skipped = _Node(-3, -1, 0);

  // Set while the trunk runs with workers: reaches to send out, then the
  // values that came back, by chance node.
  List<(int, Float64List, Float64List)>? _asks;
  Map<int, Float64List>? _answers;
  int iterations = 0;
  int get nodes => _nodes;

  double _compatible(int p, int i, Float64List reach) {
    var s = 0.0;
    final x = _a[p][i], y = _b[p][i], a = _a[1 - p], b = _b[1 - p];
    for (var j = 0; j < reach.length; j++) {
      if (a[j] != x && a[j] != y && b[j] != x && b[j] != y) s += reach[j];
    }
    return s;
  }

  void _makeDeals() {
    final board = spot.board;
    final live = fullDeck(lowRank: spot.shortDeck ? 4 : 0)
        .where((c) => !board.contains(c))
        .toList();
    final need = 5 - board.length;
    final List<List<Card>> deals;
    if (need == 0) {
      deals = [[]];
      _dealWeight = 1;
    } else if (need == 1) {
      deals = [for (final c in live) [c]];
      _dealWeight = 1 / (live.length - 4);
    } else {
      final random = Random(spot.seed);
      final n = spot.runouts > 0 ? spot.runouts : 100;
      deals = [
        for (var k = 0; k < n; k++)
          (([...live]..shuffle(random)).sublist(0, need))
      ];
      // Chance that a runout misses the four hole cards.
      final m = live.length;
      var miss = 1.0;
      for (var k = 0; k < need; k++) {
        miss *= (m - 4 - k) / (m - k);
      }
      _dealWeight = 1 / (n * miss);
    }
    for (final d in deals) {
      final full = [...board, ...d];
      final order = <Uint16List>[], strength = <Int32List>[];
      final blocked = <Uint16List>[];
      for (var p = 0; p < 2; p++) {
        final s = Int32List(hands[p].length);
        final ok = <int>[], no = <int>[];
        final seven = [...full, 0, 0];
        for (var i = 0; i < s.length; i++) {
          if (d.contains(_a[p][i]) || d.contains(_b[p][i])) {
            no.add(i);
            continue;
          }
          seven[5] = _a[p][i];
          seven[6] = _b[p][i];
          s[i] = evaluate(seven, shortDeck: spot.shortDeck);
          ok.add(i);
        }
        ok.sort((x, y) => s[x].compareTo(s[y]));
        order.add(Uint16List.fromList(ok));
        strength.add(Int32List.fromList([for (final i in ok) s[i]]));
        blocked.add(Uint16List.fromList(no));
      }
      _deals.add(_Deal(d, order, strength, blocked));
    }
  }

  /// Builds the tree below a decision. [put] is what each side has bet on
  /// this street; [base] what each side already has in the pot.
  _Node _grow(int player, List<int> put, int raises, int depth, bool main,
      int stack,
      {double? base, int deal = -1, bool first = true, bool option = false}) {
    _nodes++;
    final sunk = base ?? spot.pot / 2;
    final node = _Node(player, -1, 0)..front = put[player];
    final me = put[player], other = put[1 - player];
    final toCall = other - me;
    final acts = <int>{};
    if (toCall > 0) acts.add(-1);
    acts.add(other); // check or call
    final pot = (sunk * 2 + put[0] + put[1]).round();
    void add(int to) {
      final int least = other + max<int>(toCall, 1);
      if (to >= stack || to > stack * 0.85) to = stack;
      if (to < least) to = min<int>(least, stack);
      if (to > other && to <= stack) acts.add(to);
    }

    if (other < stack && raises < spot.menu.maxRaises) {
      for (final f in raises == 0 ? spot.menu.bets : spot.menu.raises) {
        add(other + ((pot + toCall) * f).round());
      }
      if (spot.menu.allIn) add(stack);
    }
    if (main && depth < spot.line.length) {
      final to = spot.line[depth];
      if (to > other) acts.add(min(to, stack));
    }
    node.acts = acts.toList()..sort();
    node.kids = [
      for (final to in node.acts)
        if (to == -1)
          _leaf(-2, player, sunk + me)
        else if (to == other && (toCall > 0 || !first) && !option)
          _close(sunk + other, stack - other, deal)
        else
          _grow(
            1 - player,
            [...put]..[player] = to,
            to > other ? raises + 1 : raises,
            depth + 1,
            main && depth < spot.line.length && spot.line[depth] == to,
            stack,
            base: sunk,
            deal: deal,
            first: false,
          )
    ];
    final size = node.acts.length * hands[player].length;
    node.regret = Float32List(size);
    node.average = Float32List(size);
    if (algorithm == Algorithm.pcfrPlus ||
        algorithm == Algorithm.pdcfrPlus ||
        algorithm == Algorithm.hedge) {
      node.last = Float32List(size);
    }
    return node;
  }

  _Node _leaf(int kind, int fold, double amount) {
    _nodes++;
    return _Node(kind, fold, amount);
  }

  /// The betting round is over: deal, or show down.
  _Node _close(double each, int left, int deal) {
    if (deal >= 0 || spot.board.length == 5) {
      return _leaf(-1, -1, each)..deal = max(deal, 0);
    }
    final node = _leaf(-1, -1, each)..chance = _chances.length;
    _chances.add(node);
    final more = left > 0 && spot.board.length == 4 && spot.runouts == 0;
    node.kids = [
      for (var d = 0; d < _deals.length; d++)
        _own != null && !_own(d)
            ? _skipped
            : more
            ? _grow(0, [0, 0], 0, 0, false, left, base: each, deal: d)
            : (_leaf(-1, -1, each)..deal = d)
    ];
    return node;
  }

  // Scratch buffers, reused per recursion depth.
  final List<List<Float64List>> _pool = [[], []];
  final List<int> _used = [0, 0];
  Float64List _take(int p) {
    final pool = _pool[p];
    if (_used[p] == pool.length) pool.add(Float64List(hands[p].length));
    return pool[_used[p]++];
  }

  final Float64List _card = Float64List(52);

  void _foldValue(int p, Float64List opp, double amount, Float64List out) {
    final card = _card..fillRange(0, 52, 0);
    final a = _a[1 - p], b = _b[1 - p];
    var total = 0.0;
    for (var j = 0; j < opp.length; j++) {
      final r = opp[j];
      if (r == 0) continue;
      total += r;
      card[a[j]] += r;
      card[b[j]] += r;
    }
    final x = _a[p], y = _b[p], same = _same[p];
    for (var i = 0; i < out.length; i++) {
      final s = same[i];
      out[i] = amount *
          (total - card[x[i]] - card[y[i]] + (s >= 0 ? opp[s] : 0.0));
    }
  }

  void _showdown(
      int p, _Deal d, Float64List opp, double amount, Float64List out) {
    out.fillRange(0, out.length, 0);
    final card = _card..fillRange(0, 52, 0);
    final mine = d.order[p], ms = d.strength[p];
    final his = d.order[1 - p], hs = d.strength[1 - p];
    final x = _a[p], y = _b[p], a = _a[1 - p], b = _b[1 - p];
    var sum = 0.0, j = 0;
    final n = mine.length, m = his.length;
    for (var i = 0; i < n; i++) {
      final v = ms[i];
      while (j < m && hs[j] < v) {
        final h = his[j++];
        final r = opp[h];
        sum += r;
        card[a[h]] += r;
        card[b[h]] += r;
      }
      final h = mine[i];
      out[h] = amount * (sum - card[x[h]] - card[y[h]]);
    }
    sum = 0;
    card.fillRange(0, 52, 0);
    j = m - 1;
    for (var i = n - 1; i >= 0; i--) {
      final v = ms[i];
      while (j >= 0 && hs[j] > v) {
        final h = his[j--];
        final r = opp[h];
        sum += r;
        card[a[h]] += r;
        card[b[h]] += r;
      }
      final h = mine[i];
      out[h] -= amount * (sum - card[x[h]] - card[y[h]]);
    }
  }

  /// Regret matching into [out] (actions x hands).
  void _strategy(_Node node, Float64List out) {
    final n = hands[node.player].length, k = node.acts.length;
    final r = node.regret!, last = node.last;
    if (algorithm == Algorithm.hedge) return _exponential(node, out);
    final peek = algorithm == Algorithm.pdcfrPlus ? _pos : 1.0;
    for (var i = 0; i < n; i++) {
      var sum = 0.0;
      for (var a = 0, q = i; a < k; a++, q += n) {
        var v = r[q];
        if (last != null) v = v * peek + last[q];
        if (v > 0) {
          out[q] = v;
          sum += v;
        } else {
          out[q] = 0;
        }
      }
      if (sum > 0) {
        final inv = 1 / sum;
        for (var a = 0, q = i; a < k; a++, q += n) {
          out[q] *= inv;
        }
      } else {
        for (var a = 0, q = i; a < k; a++, q += n) {
          out[q] = 1 / k;
        }
      }
    }
  }

  /// Weights each action by the exponential of its regret. The step size
  /// shrinks with the squared regrets seen, kept in the first row of `last`.
  void _exponential(_Node node, Float64List out) {
    final n = hands[node.player].length, k = node.acts.length;
    final r = node.regret!, seen = node.last!;
    for (var i = 0; i < n; i++) {
      final rate = seen[i] > 0 ? sqrt(4 * log(k + 1) / seen[i]) : 0.0;
      var top = double.negativeInfinity;
      for (var a = 0, q = i; a < k; a++, q += n) {
        if (r[q] > top) top = r[q];
      }
      var sum = 0.0;
      for (var a = 0, q = i; a < k; a++, q += n) {
        sum += out[q] = exp((r[q] - top) * rate);
      }
      for (var a = 0, q = i; a < k; a++, q += n) {
        out[q] /= sum;
      }
    }
  }

  /// Bends a strategy the way the modelled opponent strays.
  void _bend(_Node node, Float64List out) {
    final n = hands[node.player].length, k = node.acts.length;
    final t = spot.tendency;
    final call = node.acts.first < 0 ? 1 : 0;
    for (var i = 0; i < n; i++) {
      var sum = 0.0;
      for (var a = 0, q = i; a < k; a++, q += n) {
        final m = node.acts[a] < 0
            ? t.fold
            : a == call
                ? t.call
                : t.raise;
        // Nobody is perfectly pure, so a leaning can show everywhere.
        sum += out[q] = (out[q] + .01) * m;
      }
      if (sum <= 0) {
        for (var a = 0, q = i; a < k; a++, q += n) {
          out[q] = a == call ? 1 : 0;
        }
        continue;
      }
      for (var a = 0, q = i; a < k; a++, q += n) {
        out[q] /= sum;
      }
    }
  }

  void _averageStrategy(_Node node, Float64List out) {
    final n = hands[node.player].length, k = node.acts.length;
    final s = node.average!;
    for (var i = 0; i < n; i++) {
      var sum = 0.0;
      for (var a = 0, q = i; a < k; a++, q += n) {
        sum += s[q];
      }
      for (var a = 0, q = i; a < k; a++, q += n) {
        out[q] = sum > 0 ? s[q] / sum : 1 / k;
      }
    }
  }

  // Strategy buffers by depth: sized for the widest node seen.
  final List<Float64List> _strat = [];
  Float64List _stratAt(int depth, int size) {
    while (_strat.length <= depth) {
      _strat.add(Float64List(size));
    }
    if (_strat[depth].length < size) _strat[depth] = Float64List(size);
    return _strat[depth];
  }

  late double _pos, _neg, _avg, _add;

  /// Counterfactual values of [p]'s hands. [mode] 0 trains, 1 evaluates the
  /// average strategies, 2 is [p]'s best response to the other's average, 3
  /// follows the training strategies without learning. Fictitious play uses 4,
  /// a best response that is remembered, then 5, which averages it in. 6
  /// replaces [p]'s average with the remembered best response.
  void _walk(_Node node, int p, Float64List mine, Float64List opp,
      Float64List out, int depth, int mode) {
    if (mode >= 5 && node.player < 0 && node.kids.isEmpty) return;
    if (mode == 6 && node.player == p) {
      node.average!.setAll(0, node.regret!);
    }
    if (node.player == -2) {
      _foldValue(p, opp, node.fold == p ? -node.amount : node.amount, out);
      return;
    }
    if (node.player == -1) {
      if (node.kids.isEmpty) {
        _showdown(p, _deals[node.deal], opp, node.amount, out);
        return;
      }
      _chance(node, p, mine, opp, out, depth, mode);
      return;
    }
    final k = node.acts.length;
    final who = node.player;
    final n = hands[who].length;
    final strat = _stratAt(depth, k * n);
    if (mode == 0 || mode == 3 || mode == 5) {
      _strategy(node, strat);
    } else {
      _averageStrategy(node, strat);
    }
    if (_bent && who != p && who == spot.exploit) _bend(node, strat);
    final mp = _used[p], mo = _used[1 - p];
    if (who != p) {
      final next = _take(1 - p), value = _take(p);
      out.fillRange(0, out.length, 0);
      for (var a = 0; a < k; a++) {
        final o = a * n;
        var any = false;
        for (var i = 0; i < n; i++) {
          final v = opp[i] * strat[o + i];
          next[i] = v;
          any |= v > 0;
        }
        // While training, [p]'s averages must also advance on lines the
        // opponent currently never takes, or the average is skewed.
        if (!any &&
            (mode == 1 ||
                mode == 2 ||
                mode == 4 ||
                mode < 5 && node.kids[a].player == -2)) {
          continue;
        }
        _walk(node.kids[a], p, mine, next, value, depth + 1, mode);
        for (var i = 0; i < out.length; i++) {
          out[i] += value[i];
        }
      }
      _used[p] = mp;
      _used[1 - p] = mo;
      return;
    }
    final next = _take(p);
    final values = [for (var a = 0; a < k; a++) _take(p)];
    for (var a = 0; a < k; a++) {
      final o = a * n;
      if (mode == 0 || mode == 3 || mode == 5) {
        for (var i = 0; i < n; i++) {
          next[i] = mine[i] * strat[o + i];
        }
      }
      _walk(node.kids[a], p, next, opp, values[a], depth + 1, mode);
    }
    if (mode == 6) {
      // Already replaced on the way in.
    } else if (mode == 5) {
      final s = node.average!;
      for (var a = 0; a < k; a++) {
        final o = a * n;
        for (var i = 0; i < n; i++) {
          s[o + i] += mine[i] * strat[o + i] * _add;
        }
      }
    } else if (mode == 2 || mode == 4) {
      out.setAll(0, values[0]);
      for (var a = 1; a < k; a++) {
        final v = values[a];
        for (var i = 0; i < n; i++) {
          if (v[i] > out[i]) out[i] = v[i];
        }
      }
      if (mode == 4) {
        // The regret table holds the chosen action for the averaging pass.
        final r = node.regret!..fillRange(0, k * n, 0);
        for (var i = 0; i < n; i++) {
          for (var a = 0; a < k; a++) {
            if (values[a][i] == out[i]) {
              r[a * n + i] = 1;
              break;
            }
          }
        }
      }
    } else {
      out.fillRange(0, n, 0);
      for (var a = 0; a < k; a++) {
        final v = values[a], o = a * n;
        for (var i = 0; i < n; i++) {
          out[i] += strat[o + i] * v[i];
        }
      }
    }
    if (mode == 0) {
      final r = node.regret!, s = node.average!, last = node.last;
      final pos = _pos, neg = _neg, avg = _avg, add = _add;
      final floor = switch (algorithm) {
        Algorithm.cfrPlus ||
        Algorithm.pcfrPlus ||
        Algorithm.dcfrPlus ||
        Algorithm.pdcfrPlus =>
          true,
        _ => false,
      };
      if (algorithm == Algorithm.hedge) {
        for (var i = 0; i < n; i++) {
          var most = 0.0;
          for (var a = 0; a < k; a++) {
            most = max(most, (values[a][i] - out[i]).abs());
          }
          last![i] += most * most;
        }
      }
      for (var a = 0; a < k; a++) {
        final v = values[a], o = a * n;
        for (var i = 0; i < n; i++) {
          final q = o + i;
          final now = v[i] - out[i];
          final old = r[q];
          var x = old * (old > 0 ? pos : neg) + now;
          if (floor && x < 0) x = 0;
          r[q] = x;
          if (last != null && algorithm != Algorithm.hedge) last[q] = now;
          s[q] = s[q] * avg + mine[i] * strat[q] * add;
        }
      }
    }
    _used[p] = mp;
    _used[1 - p] = mo;
  }

  void _chance(_Node node, int p, Float64List mine, Float64List opp,
      Float64List out, int depth, int mode) {
    if (_answers case final ready?) {
      out.setAll(0, ready[node.chance]!);
      return;
    }
    if (_asks case final asks?) {
      asks.add((
        node.chance,
        Float64List.fromList(mine),
        Float64List.fromList(opp)
      ));
      out.fillRange(0, out.length, 0);
      return;
    }
    final mp = _used[p], mo = _used[1 - p];
    final next = _take(1 - p), value = _take(p);
    out.fillRange(0, out.length, 0);
    final pick = mode == 0 && spot.sample < 1 ? _chosen() : null;
    for (final (d, kid) in node.kids.indexed) {
      if (identical(kid, _skipped) || pick != null && !pick.contains(d)) {
        continue;
      }
      final deal = _deals[d];
      next.setAll(0, opp);
      for (final i in deal.blocked[1 - p]) {
        next[i] = 0;
      }
      _walk(kid, p, mine, next, value, depth + 1, mode);
      for (final i in deal.blocked[p]) {
        value[i] = 0;
      }
      for (var i = 0; i < out.length; i++) {
        out[i] += value[i];
      }
    }
    final weight = pick == null
        ? _dealWeight
        : _dealWeight * _mineDeals.length / pick.length;
    for (var i = 0; i < out.length; i++) {
      out[i] *= weight;
    }
    _used[p] = mp;
    _used[1 - p] = mo;
  }

  late final List<int> _mineDeals = [
    for (var d = 0; d < _deals.length; d++)
      if (_own == null || _own(d)) d
  ];
  int _pickRound = -1, _round = 0;
  Set<int> _pick = const {};

  /// This round's random next cards, the same for both players.
  Set<int> _chosen() {
    if (_pickRound != _round) {
      _pickRound = _round;
      final n = max(1, (_mineDeals.length * spot.sample).round());
      _pick = ([..._mineDeals]..shuffle(Random(_round * 7919 + spot.seed)))
          .take(n)
          .toSet();
    }
    return _pick;
  }

  /// Sets the weights of iteration [n].
  void _schedule(int n) {
    _round = n;
    final t = n.toDouble();
    double fade(double e) {
      final x = pow(t - 1, e).toDouble();
      return x / (x + 1);
    }

    switch (algorithm) {
      case Algorithm.dcfr:
        _pos = fade(discount.alpha);
        _neg = discount.beta == 0 ? 0.5 : fade(discount.beta);
        _avg = pow((t - 1) / t, discount.gamma).toDouble();
        _add = 1;
      case Algorithm.linear:
        _pos = _neg = _avg = (t - 1) / t;
        _add = 1;
      case Algorithm.cfrPlus:
        _pos = _neg = _avg = 1;
        _add = t;
      case Algorithm.pcfrPlus:
        _pos = _neg = _avg = 1;
        _add = t * t;
      case Algorithm.dcfrPlus:
        _pos = _neg = fade(1.5);
        _avg = pow((t - 1) / t, 4).toDouble();
        _add = 1;
      case Algorithm.pdcfrPlus:
        _pos = _neg = fade(2.3);
        _avg = pow((t - 1) / t, 5).toDouble();
        _add = 1;
      case Algorithm.cfr || Algorithm.hedge:
        _pos = _neg = _avg = _add = 1;
      case Algorithm.fictitious:
        _pos = _neg = _avg = 1;
        _add = t;
    }
  }

  /// Runs [n] iterations.
  void run(int n) {
    for (var k = 0; k < n; k++) {
      _schedule(++iterations);
      for (var p = 0; p < 2; p++) {
        for (final mode in _modes) {
          _walk(_root, p, _weight[p], _weight[1 - p], _rootOut(p), 0, mode);
        }
      }
    }
  }

  List<int> get _modes =>
      algorithm == Algorithm.fictitious ? const [4, 5] : const [0];

  final List<Float64List?> _outs = [null, null];
  Float64List _rootOut(int p) => _outs[p] ??= Float64List(hands[p].length);

  double _value(int p, int mode) {
    final out = Float64List(hands[p].length);
    _walk(_root, p, _weight[p], _weight[1 - p], out, 0, mode);
    var s = 0.0;
    for (var i = 0; i < out.length; i++) {
      s += out[i] * _weight[p][i];
    }
    return s / _pairs;
  }

  /// Expected chips for player [p], relative to splitting the starting pot.
  double ev(int p) => _value(p, 1);

  /// What a perfect opponent gains on average, as a fraction of the pot.
  /// 0 is an exact equilibrium of this tree.
  double exploitability() => (_value(0, 2) + _value(1, 2)) / 2 / spot.size;

  /// Set once the modelled opponent's habits apply.
  bool _bent = false;

  /// Freezes the opponent at their balanced play plus their habits, and
  /// switches the other side to the best response. Returns what that wins
  /// over balanced play, as a fraction of the pot.
  double adapt() {
    final hero = 1 - spot.exploit!;
    _bent = true;
    final before = _value(hero, 1);
    final best = _value(hero, 4);
    _value(hero, 6);
    return (best - before) / spot.size;
  }

  /// Runs until [target] (fraction of pot), [budget] or [maxIterations].
  double solve({
    double target = 0.005,
    Duration budget = const Duration(seconds: 5),
    int maxIterations = 5000,
    void Function(int iterations, double exploitability)? onProgress,
  }) {
    final clock = Stopwatch()..start();
    var e = double.infinity;
    while (iterations < maxIterations && clock.elapsed < budget) {
      run(min(10, maxIterations - iterations));
      e = exploitability();
      onProgress?.call(iterations, e);
      if (e <= target) break;
    }
    return e;
  }

  /// The strategy at the end of [Spot.line].
  Strategy strategy() {
    final (node, reach) = _descend();
    return _report(node, reach, [
      for (final kid in node.kids)
        () {
          final p = node.player;
          final out = Float64List(hands[p].length);
          _walk(kid, p, reach[p], reach[1 - p], out, 0, 1);
          return out;
        }()
    ]);
  }

  (_Node, List<Float64List>) _descend() {
    var node = _root;
    final reach = [Float64List.fromList(_weight[0]), Float64List.fromList(_weight[1])];
    for (final to in spot.line) {
      final a = node.acts.indexOf(min(to, spot.stack));
      if (a < 0 || node.kids[a].player < 0) {
        throw StateError('the line leaves this street');
      }
      final n = hands[node.player].length;
      final s = Float64List(n * node.acts.length);
      _averageStrategy(node, s);
      if (_bent && node.player == spot.exploit) _bend(node, s);
      for (var i = 0; i < n; i++) {
        reach[node.player][i] *= s[a * n + i];
      }
      node = node.kids[a];
    }
    return (node, reach);
  }

  Strategy _report(
      _Node node, List<Float64List> reach, List<Float64List> evs) {
    final p = node.player, n = hands[p].length;
    final freq = Float64List(n * node.acts.length);
    _averageStrategy(node, freq);
    // Report EV from this decision on: money already in is gone.
    final put = node.front;
    final compatible = [
      for (var i = 0; i < n; i++) _compatible(p, i, reach[1 - p])
    ];
    for (final out in evs) {
      for (var i = 0; i < n; i++) {
        final c = compatible[i];
        out[i] = (c > 0 ? out[i] / c : 0) + spot.pot / 2 + put;
      }
    }
    return Strategy(p, node.acts, hands[p], freq, evs, reach);
  }
}

/// What the solver plays at one decision.
class Strategy {
  Strategy(this.player, this.actions, this.hands, this._freq, this._ev,
      this.reach);
  final int player;

  /// -1 is a fold; otherwise the total street bet (0 is a check).
  final List<int> actions;
  final List<int> hands;
  final Float64List _freq;
  final List<Float64List> _ev;

  /// How likely each side still holds each of its hands.
  final List<Float64List> reach;

  int indexOf(Card x, Card y) => hands.indexOf(comboOf(x, y));
  List<double> frequencies(int hand) => [
        for (var a = 0; a < actions.length; a++) _freq[a * hands.length + hand]
      ];

  /// Expected chips won from here on, per action. Folding is 0.
  List<double> evs(int hand) => [for (final e in _ev) e[hand]];

  /// Whole-range frequency of each action.
  List<double> overall() {
    final r = reach[player];
    final total = r.fold(0.0, (a, b) => a + b);
    return [
      for (var a = 0; a < actions.length; a++)
        total == 0
            ? 0
            : [
                  for (var i = 0; i < r.length; i++)
                    r[i] * _freq[a * hands.length + i]
                ].fold(0.0, (x, y) => x + y) /
                total
    ];
  }
}
