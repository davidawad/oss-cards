import 'dart:math';
import 'dart:typed_data';

import 'package:figgie_core/figgie_core.dart';

// Card counting by exact enumeration. A player dealt H cards is described by
// how many of each suit; the number of ways to deal a set of such hands from
// the unseen cards is proportional to the product of 1/(a! b! c! d!) over the
// players. Pairs of players are combined into one table first, so no step
// loops over all three or four opponents at once.

const _side = 13;
const _cube = _side * _side * _side;
final _inverse = () {
  final out = Float64List(_side);
  var f = 1.0;
  for (var i = 0; i < _side; i++) {
    if (i > 0) f *= i;
    out[i] = 1 / f;
  }
  return out;
}();

double _choose(int n, int k) {
  if (k < 0 || k > n) return 0;
  var x = 1.0;
  for (var i = 0; i < k; i++) {
    x = x * (n - i) / (i + 1);
  }
  return x;
}

class _Hand {
  _Hand(this.key, this.counts, this.weight);

  /// Index of the first three suits; the fourth follows from the hand size.
  final int key;
  final List<int> counts;
  final double weight;
}

final _handLists = <int, List<_Hand>>{};
List<_Hand> _hands(int size) => _handLists[size] ??= [
      for (var a = 0; a <= size; a++)
        for (var b = 0; b <= size - a; b++)
          for (var c = 0; c <= size - a - b; c++)
            _Hand(
                (a * _side + b) * _side + c,
                [a, b, c, size - a - b - c],
                _inverse[a] *
                    _inverse[b] *
                    _inverse[c] *
                    _inverse[size - a - b - c])
    ];

List<_Hand> _allowed(int size, List<int> floor) => [
      for (final h in _hands(size))
        if (h.counts[0] >= floor[0] &&
            h.counts[1] >= floor[1] &&
            h.counts[2] >= floor[2] &&
            h.counts[3] >= floor[3])
          h
    ];

/// The facts a card counter works from: this player's own deal, and the
/// fewest cards of each suit every opponent must have been dealt.
class Facts {
  Facts(this.size, this.mine, this.floors);

  /// From a seated player's view. Opponents are in seat order.
  factory Facts.of(RoundView v) => Facts(v.rules.handSize, v.dealt, [
        for (var p = 0; p < v.rules.players; p++)
          if (p != v.me) v.floor[p]
      ]);
  final int size;
  final List<int> mine;
  final List<List<int>> floors;

  late final String key = '$size$mine$floors';
}

/// The chance of each of the twelve decks, exactly, given [f] and nothing
/// else: no guesses from prices.
List<double> deckOdds(Facts f) {
  final a = _single(f.size, f.floors[0]);
  final ab = _join(a, _allowed(f.size, f.floors[1]));
  final rest = f.floors.length == 3
      ? _single(f.size, f.floors[2])
      : _join(_single(f.size, f.floors[2]), _allowed(f.size, f.floors[3]));
  final out = List.filled(12, 0.0);
  for (final (i, deck) in allDecks.indexed) {
    final left = [for (var s = 0; s < 4; s++) deck.count(s) - f.mine[s]];
    if (left.any((x) => x < 0)) continue;
    var ways = 0.0;
    for (var x = 0; x <= left[0]; x++) {
      for (var y = 0; y <= left[1]; y++) {
        for (var z = 0; z <= left[2]; z++) {
          final w = ab[(x * _side + y) * _side + z];
          if (w == 0) continue;
          ways += w *
              rest[((left[0] - x) * _side + left[1] - y) * _side + left[2] - z];
        }
      }
    }
    // Deals of my hand, times orderings of what is left.
    for (var s = 0; s < 4; s++) {
      ways *= _choose(deck.count(s), f.mine[s]) / _inverse[left[s]];
    }
    out[i] = ways;
  }
  final total = out.fold(0.0, (x, y) => x + y);
  if (total <= 0) return List.filled(12, 1 / 12);
  return [for (final x in out) x / total];
}

Float64List _single(int size, List<int> floor) {
  final t = Float64List(_cube);
  for (final h in _allowed(size, floor)) {
    if (h.counts.every((c) => c < _side)) t[h.key] = h.weight;
  }
  return t;
}

Float64List _join(Float64List a, List<_Hand> b) {
  final t = Float64List(_cube);
  for (var x = 0; x < _side; x++) {
    for (var y = 0; y < _side; y++) {
      for (var z = 0; z < _side; z++) {
        final w = a[(x * _side + y) * _side + z];
        if (w == 0) continue;
        for (final h in b) {
          if (x + h.counts[0] < _side &&
              y + h.counts[1] < _side &&
              z + h.counts[2] < _side) {
            t[(x * _side + y) * _side + z + h.key] += w * h.weight;
          }
        }
      }
    }
  }
  return t;
}

/// The chance each suit is the goal.
List<double> goalOdds(List<double> decks) {
  final out = List.filled(4, 0.0);
  for (final (i, d) in allDecks.indexed) {
    out[d.goal] += decks[i];
  }
  return out;
}

/// One way the unseen goal cards may lie: how many each opponent holds now.
typedef Split = ({List<int> held, double chance});

/// How the goal suit of deck [i] is spread over the opponents now, exactly.
/// Slower than [quickSplits]; used where the number is shown to a person.
List<Split> exactSplits(RoundView v, int i) {
  final f = Facts.of(v), deck = allDecks[i], s = deck.goal;
  final left = [for (var x = 0; x < 4; x++) deck.count(x) - f.mine[x]];
  if (left.any((x) => x < 0)) return const [];
  // Pairs of players: per combined hand, how the goal suit divides.
  Map<int, Map<int, double>> pair(List<int> a, List<int>? b) {
    final out = <int, Map<int, double>>{};
    final first = _allowed(f.size, a);
    if (b == null) {
      for (final h in first) {
        (out[h.key] ??= {})[h.counts[s] * 100] = h.weight;
      }
      return out;
    }
    final second = _allowed(f.size, b);
    for (final x in first) {
      for (final y in second) {
        var fits = true;
        for (var k = 0; k < 4; k++) {
          fits &= x.counts[k] + y.counts[k] <= left[k];
        }
        if (!fits) continue;
        final m = out[x.key + y.key] ??= {};
        final k = x.counts[s] * 100 + y.counts[s];
        m[k] = (m[k] ?? 0) + x.weight * y.weight;
      }
    }
    return out;
  }

  final ab = pair(f.floors[0], f.floors[1]);
  final cd = pair(f.floors[2], f.floors.length > 3 ? f.floors[3] : null);
  final whole = (left[0] * _side + left[1]) * _side + left[2];
  final sums = <int, double>{};
  for (final MapEntry(:key, value: m) in ab.entries) {
    final other = cd[whole - key];
    if (other == null) continue;
    for (final x in m.entries) {
      for (final y in other.entries) {
        final k = x.key * 10000 + y.key;
        sums[k] = (sums[k] ?? 0) + x.value * y.value;
      }
    }
  }
  final total = sums.values.fold(0.0, (a, b) => a + b);
  if (total <= 0) return const [];
  return _now(v, s, [
    for (final e in sums.entries)
      (
        held: [
          e.key ~/ 1000000,
          e.key ~/ 10000 % 100,
          e.key ~/ 100 % 100,
          if (f.floors.length > 3) e.key % 100,
        ],
        chance: e.value / total
      )
  ]);
}

/// Dealt counts plus known trades.
List<Split> _now(RoundView v, int s, List<Split> dealt) {
  final net = [
    for (var p = 0; p < v.rules.players; p++) if (p != v.me) v.net[p][s]
  ];
  return [
    for (final x in dealt)
      (
        held: [for (var k = 0; k < net.length; k++) x.held[k] + net[k]],
        chance: x.chance
      )
  ];
}

/// As [exactSplits], but treats the goal suit on its own, ignoring that hands
/// have a fixed size. Close, and fast enough for every CPU decision.
List<Split> quickSplits(RoundView v, int i) {
  final f = Facts.of(v), deck = allDecks[i], s = deck.goal;
  final left = deck.count(s) - f.mine[s];
  if (left < 0) return const [];
  final out = <Split>[];
  var total = 0.0;
  final held = <int>[];
  void go(int p, int n, double w) {
    if (p == f.floors.length - 1) {
      if (n < f.floors[p][s] || n > f.size) return;
      final x = w * _choose(f.size, n);
      out.add((held: [...held, n], chance: x));
      total += x;
      return;
    }
    for (var k = f.floors[p][s]; k <= min(n, f.size); k++) {
      held.add(k);
      go(p + 1, n - k, w * _choose(f.size, k));
      held.removeLast();
    }
  }

  go(0, left, 1);
  if (total <= 0) return const [];
  return _now(v, s,
      [for (final x in out) (held: x.held, chance: x.chance / total)]);
}

/// What holdings are worth at settlement.
class Worth {
  /// [sharpness] null means the exact rule: most goal cards takes the bonus.
  /// A number softens the race while cards are still moving: the share is
  /// k^a / (k^a + the others' y^a). The softened race follows figgie-bot
  /// (MIT, https://github.com/RasmusCodes/figgie-bot).
  Worth(this.view, this.decks,
      {this.sharpness, bool exact = false}) {
    for (var i = 0; i < 12; i++) {
      if (decks[i] < 1e-9) {
        _splits.add(const []);
      } else {
        _splits.add(exact ? exactSplits(view, i) : quickSplits(view, i));
      }
    }
  }
  final RoundView view;
  final List<double> decks;
  final double? sharpness;
  final List<List<Split>> _splits = [];

  int _index(int seat) => seat < view.me ? seat : seat - 1;

  /// Expected payout from holding [k] cards of [suit], if [seat]'s count
  /// also changes by [shift].
  double hold(int suit, int k, {int seat = -1, int shift = 0}) {
    var sum = 0.0;
    final at = seat < 0 ? -1 : _index(seat);
    for (final (i, d) in allDecks.indexed) {
      if (d.goal != suit || decks[i] < 1e-9) continue;
      var share = 0.0;
      for (final x in _splits[i]) {
        share += x.chance * _share(k, x.held, at, shift);
      }
      sum += decks[i] *
          (view.rules.cardPay * k + view.rules.bonus(d) * share);
    }
    return sum;
  }

  double _share(int k, List<int> held, int at, int shift) {
    if (k <= 0) return 0;
    final a = sharpness;
    if (a != null) {
      final mine = pow(k, a).toDouble();
      var all = mine;
      for (var j = 0; j < held.length; j++) {
        final y = max(0, held[j] + (j == at ? shift : 0));
        if (y > 0) all += pow(y, a);
      }
      return mine / all;
    }
    var ties = 1;
    for (var j = 0; j < held.length; j++) {
      final y = held[j] + (j == at ? shift : 0);
      if (y > k) return 0;
      if (y == k) ties++;
    }
    return 1 / ties;
  }

  /// Gain from one more card of [suit], bought from [seat]; or averaged over
  /// the others when nobody is named.
  double buy(int suit, {int seat = -1}) {
    final k = view.hand[suit], now = hold(suit, k);
    if (seat >= 0) return hold(suit, k + 1, seat: seat, shift: -1) - now;
    return _others((p) => hold(suit, k + 1, seat: p, shift: -1)) - now;
  }

  /// Loss from giving one card of [suit] to [seat].
  double sell(int suit, {int seat = -1}) {
    final k = view.hand[suit], now = hold(suit, k);
    if (seat >= 0) return now - hold(suit, k - 1, seat: seat, shift: 1);
    return now - _others((p) => hold(suit, k - 1, seat: p, shift: 1));
  }

  double _others(double Function(int) f) {
    var sum = 0.0;
    for (var p = 0; p < view.rules.players; p++) {
      if (p != view.me) sum += f(p);
    }
    return sum / (view.rules.players - 1);
  }
}
