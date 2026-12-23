import 'dart:math';
import 'dart:typed_data';

import 'package:poker_core/poker_core.dart';

/// The betting of a hand in progress, in flat arrays that are cheap to copy.
/// Follows the same rules as [Hand]; a test plays the two side by side.
class Sim {
  Sim(this.rules, this.n) : _d = Int32List(n * 4 + 7);

  factory Sim.of(HandView v) {
    final s = Sim(v.rules, v.seats.length);
    for (final (i, x) in v.seats.indexed) {
      s._d[i] = x.stack;
      s._d[s.n + i] = x.bet;
      s._d[2 * s.n + i] = x.committed;
      s._d[3 * s.n + i] = x.live ? _live : 0;
    }
    s
      .._button = v.button
      .._cur = v.currentBet
      ..street = v.street.index
      ..toAct = v.toAct;
    return s;
  }

  static const _live = 1, _acted = 2;
  final Rules rules;
  final int n;
  final Int32List _d;

  int stack(int i) => _d[i];
  int bet(int i) => _d[n + i];
  int put(int i) => _d[2 * n + i];
  bool live(int i) => _d[3 * n + i] & _live != 0;
  bool canAct(int i) => live(i) && _d[i] > 0;

  int get _button => _d[4 * n];
  set _button(int x) => _d[4 * n] = x;
  int get _cur => _d[4 * n + 1];
  set _cur(int x) => _d[4 * n + 1] = x;
  int get lastRaise => _d[4 * n + 2];
  set lastRaise(int x) => _d[4 * n + 2] = x;
  int get raises => _d[4 * n + 3];
  set raises(int x) => _d[4 * n + 3] = x;

  /// 0 preflop to 3 river; 4 when the hand is over.
  int get street => _d[4 * n + 4];
  set street(int x) => _d[4 * n + 4] = x;
  int get toAct => _d[4 * n + 5];
  set toAct(int x) => _d[4 * n + 5] = x;
  int get currentBet => _cur;
  bool get over => street > 3;

  void markActed(int i) => _d[3 * n + i] |= _acted;

  void copyFrom(Sim o) => _d.setAll(0, o._d);

  int get pot {
    var s = 0;
    for (var i = 2 * n; i < 3 * n; i++) {
      s += _d[i];
    }
    return s;
  }

  int get livePlayers {
    var c = 0;
    for (var i = 0; i < n; i++) {
      if (live(i)) c++;
    }
    return c;
  }

  int get callCost => min(max(0, _cur - bet(toAct)), stack(toAct));
  bool get canCheck => _cur <= bet(toAct);

  /// The allowed raise range, or (0, 0).
  (int, int) get raiseRange {
    final i = toAct, all = bet(i) + stack(i);
    final toCall = max(0, _cur - bet(i));
    if (all <= _cur || _d[3 * n + i] & _acted != 0 && toCall < lastRaise) {
      return (0, 0);
    }
    var other = false;
    for (var j = 0; j < n; j++) {
      other |= j != i && canAct(j);
    }
    if (!other) return (0, 0);
    final int cap;
    switch (rules.betting) {
      case Betting.noLimit:
        cap = all;
      case Betting.potLimit:
        cap = min(all, _cur + pot + toCall);
      case Betting.fixedLimit:
        if (raises >= rules.raiseCap) return (0, 0);
        cap = min(all, _cur + lastRaise);
    }
    return (min(_cur + lastRaise, cap), cap);
  }

  void fold() {
    _d[3 * n + toAct] &= ~_live;
    _next();
  }

  void call() {
    final i = toAct, c = callCost;
    _pay(i, c);
    markActed(i);
    _next();
  }

  void raiseTo(int to) {
    final i = toAct;
    _pay(i, to - bet(i));
    markActed(i);
    lastRaise = max(lastRaise, to - _cur);
    _cur = to;
    raises++;
    _next();
  }

  /// -1 folds, up to the current bet checks or calls, above it raises.
  void play(int to) => to < 0
      ? fold()
      : to <= _cur
          ? call()
          : raiseTo(to);

  void _pay(int i, int x) {
    _d[i] -= x;
    _d[n + i] += x;
    _d[2 * n + i] += x;
  }

  bool _needs(int i) {
    if (!canAct(i)) return false;
    var others = false;
    var top = 0;
    for (var j = 0; j < n; j++) {
      if (j == i || !live(j)) continue;
      others |= stack(j) > 0;
      top = max(top, bet(j));
    }
    if (!others) return bet(i) < top;
    return _d[3 * n + i] & _acted == 0 || bet(i) < _cur;
  }

  void _next() {
    while (true) {
      if (livePlayers == 1) {
        street = 4;
        toAct = -1;
        return;
      }
      final from = toAct < 0 ? _button : toAct;
      for (var k = 1; k <= n; k++) {
        final i = (from + k) % n;
        if (_needs(i)) {
          toAct = i;
          return;
        }
      }
      if (street == 3) {
        street = 4;
        toAct = -1;
        return;
      }
      street++;
      for (var i = 0; i < n; i++) {
        _d[n + i] = 0;
        _d[3 * n + i] &= ~_acted;
      }
      _cur = 0;
      raises = 0;
      lastRaise = rules.bigBlind *
          (rules.betting == Betting.fixedLimit && street >= 2 ? 2 : 1);
      toAct = _button;
    }
  }

  /// What [seat] gets back, given everyone's showdown [strength]. Chips put in
  /// earlier are not subtracted.
  double payout(int seat, List<int> strength) {
    if (!live(seat)) return 0;
    if (livePlayers == 1) return pot.toDouble();
    var won = 0.0;
    var floor = 0;
    while (true) {
      // The next level at which some live player's money runs out.
      var level = 1 << 30;
      for (var i = 0; i < n; i++) {
        if (live(i) && put(i) > floor && put(i) < level) level = put(i);
      }
      if (level == 1 << 30) break;
      var amount = 0, best = -1, ties = 0;
      for (var i = 0; i < n; i++) {
        amount += min(put(i), level) - min(put(i), floor);
        if (!live(i) || put(i) < level) continue;
        if (strength[i] > best) {
          best = strength[i];
          ties = 1;
        } else if (strength[i] == best) {
          ties++;
        }
      }
      if (put(seat) >= level && strength[seat] == best) won += amount / ties;
      floor = level;
    }
    return won;
  }
}
