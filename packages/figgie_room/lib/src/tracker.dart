import 'package:game_room/game_room.dart';

import 'state.dart';

/// Watches one player's rounds and reports each when its cards are shown.
class RoundTracker {
  RoundTracker({int? seat, DateTime Function()? now})
      : _seat = seat,
        _clock = PlayClock(now);
  int? _seat;
  final PlayClock _clock;
  final StackWatch _watch = StackWatch();
  int _begun = 0, _done = 0;
  TableState? _state;

  /// Call with every state. Usually empty; one round when one has settled, and
  /// before it any chips that moved in rounds a stalled connection missed.
  List<Played> feed(TableState s) {
    _clock.look(paused: s.paused || s.phase != Phase.trading);
    if (_seat == null && s.me >= 0) _seat = s.me;
    _state = s;
    final v = s.view, i = _seat;
    if (v == null || i == null || i >= v.cash.length) return const [];
    final out = <Played>[], n = s.round;
    if (n != _begun) {
      _begun = n;
      final missed = _watch.begin(n, v.startCash[i]);
      if (missed != null) {
        out.add(unseenPlay(missed,
            number: n - 1, unit: v.rules.ante, at: _clock.now()));
      }
    }
    if (v.reveal != null && _done != n) {
      _done = n;
      final p = playedOf(s, i, at: _clock.now(), seconds: _clock.take());
      _watch.end(p.stack);
      out.add(p);
    }
    return out;
  }

  /// Call when leaving. Walking out of a live round gives up its cards, so
  /// only the trading so far counts.
  List<Played> quit() {
    final s = _state, i = _seat;
    if (s?.view == null || i == null || _begun == 0 || _done == _begun) {
      return const [];
    }
    _done = _begun;
    return [playedOf(s!, i, at: _clock.now(), seconds: _clock.take())];
  }
}

/// One seat's result and trading in the round on show.
Played playedOf(TableState s, int seat,
    {required DateTime at, double seconds = 0}) {
  final v = s.view!, ante = v.rules.ante, end = v.reveal?.settlement;
  var bought = 0, sold = 0, paid = 0, got = 0;
  for (final t in v.trades) {
    if (t.buyer == seat) {
      bought++;
      paid += t.price;
    }
    if (t.seller == seat) {
      sold++;
      got += t.price;
    }
  }
  final bonus = end?.bonus[seat] ?? 0;
  return Played(
    at: at,
    number: s.round,
    net: v.cash[seat] - v.startCash[seat],
    risked: ante + paid,
    pot: v.rules.pot,
    unit: ante,
    stack: v.cash[seat],
    won: bonus > 0,
    seconds: seconds,
    facts: {
      'trades': bought + sold,
      'bought': bought,
      'sold': sold,
      'traded': got - paid,
      if (end != null) 'goalCards': end.goalCards[seat],
      if (end != null) 'cardPay': end.cardPay[seat],
      if (bonus > 0) 'bonus': 1,
      if (bonus > 0) 'bonusChips': bonus,
      if (end == null) 'left': 1,
    },
  );
}

/// Figgie's own figures, for the statistics page.
List<StatGroup> figgieStats(List<Played> all) {
  final rounds = [for (final p in all) if (!p.unseen) p];
  final n = rounds.length;
  num sum(String k) => rounds.fold(0, (t, p) => t + p.fact(k));
  String each(String k) =>
      n == 0 ? 'None yet' : (sum(k) / n).toStringAsFixed(1);
  String chips(String k) {
    if (n == 0) return 'None yet';
    final x = sum(k) / n;
    return '${x > 0 ? '+' : ''}${x.toStringAsFixed(1)}';
  }

  return [
    StatGroup('How you trade', [
      StatRow('Trades a round', each('trades'), 'Cards you bought or sold.'),
      StatRow('Bought a round', each('bought'), 'Cards you paid for.'),
      StatRow('Sold a round', each('sold'), 'Cards others paid you for.'),
      StatRow('Trading alone', chips('traded'),
          'Chips a round from buying and selling, before any goal cards pay.'),
    ]),
    StatGroup('At the bell', [
      StatRow('Goal cards held', each('goalCards'),
          'Cards of the goal suit in your hand at the end of a round.'),
      StatRow('Took the bonus', percentOf(sum('bonus'), n),
          'Rounds where you held the most goal cards, alone or tied.'),
      StatRow('Paid by goal cards', chips('cardPay'), 'Chips a round.'),
    ]),
  ];
}
