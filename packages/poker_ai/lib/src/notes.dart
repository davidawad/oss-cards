import 'package:poker_core/poker_core.dart';

import 'solver.dart' show Tendency;

/// Counts how each seat has acted, from public actions only.
class Notes {
  final Map<int, _Tally> _seats = {};

  void forget(int seat) => _seats.remove(seat);
  int seen(int seat) => _seats[seat]?.total ?? 0;

  /// Adds one finished hand.
  void learn(List<HandEvent> log) {
    var facing = false;
    for (final e in log) {
      switch (e.type) {
        case 'bigBlind':
          facing = true;
        case 'board':
          facing = false;
        case 'fold':
          _at(e.seat!).fold++;
        case 'check':
          _at(e.seat!).check++;
        case 'call':
          _at(e.seat!).call++;
        case 'bet' || 'raise':
          facing ? _at(e.seat!).raise++ : _at(e.seat!).bet++;
          facing = true;
      }
    }
  }

  _Tally _at(int seat) => _seats[seat] ??= _Tally();

  /// How [seat] strays from ordinary play. With few hands seen it stays close
  /// to balanced.
  Tendency tendencyOf(int seat) {
    final t = _seats[seat];
    if (t == null) return const Tendency();
    // Rough habits of an ordinary player, worth 30 decisions of evidence.
    const trust = 30.0;
    double ratio(int seen, int of, double usual) =>
        ((seen + trust * usual) / (of + trust) / usual).clamp(.25, 4);
    final faced = t.fold + t.call + t.raise;
    return Tendency(
      fold: ratio(t.fold, faced, .5),
      call: ratio(t.call, faced, .36),
      raise: (ratio(t.raise, faced, .14) + ratio(t.bet, t.bet + t.check, .3)) / 2,
    );
  }
}

class _Tally {
  int fold = 0, check = 0, call = 0, bet = 0, raise = 0;
  int get total => fold + check + call + bet + raise;
}
