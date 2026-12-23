import 'dart:math';

import 'package:game_room/game_room.dart';
import 'package:poker_core/poker_core.dart';

import 'state.dart';

/// Where a player sat, from first to act after the blinds to last.
enum Position {
  early('Early'),
  middle('Middle'),
  late('Late'),
  button('Button'),
  small('Small blind'),
  big('Big blind');

  const Position(this.label);
  final String label;
}

/// Watches one player's hands and reports each when it settles. It reads only
/// what is public, so it works the same for a host, a guest, and several
/// people passing one device around.
class HandTracker {
  /// [seat] is fixed on a device several people share. Left out, it is the
  /// first seat this viewer turns out to have.
  HandTracker({int? seat, DateTime Function()? now})
      : _seat = seat,
        _clock = PlayClock(now);
  int? _seat;
  final PlayClock _clock;
  final StackWatch _watch = StackWatch();
  int _begun = 0, _done = 0;
  TableState? _state;

  /// Call with every state. Usually empty; one hand when one has settled, and
  /// before it any chips that moved in hands a stalled connection missed.
  List<Played> feed(TableState s) {
    _clock.look(paused: s.paused || s.phase == Phase.waiting);
    if (_seat == null && s.me >= 0) _seat = s.me;
    final v = s.view, i = _seat;
    _state = s;
    if (v == null || i == null || i >= v.seats.length) return const [];
    final x = v.seats[i], n = s.handNumber, out = <Played>[];
    if (!x.dealt) {
      _watch.skip(n);
      return const [];
    }
    if (n != _begun) {
      _begun = n;
      final start = x.stack + x.committed - v.payouts[i];
      final missed = _watch.begin(n, start);
      if (missed != null) {
        out.add(unseenPlay(missed, number: n - 1, unit: v.rules.bigBlind, at: _clock.now()));
      }
    }
    if (s.settled && _done != n) {
      _done = n;
      final p = playedOf(s, i, at: _clock.now(), seconds: _clock.take());
      _watch.end(p.stack);
      out.add(p);
    }
    return out;
  }

  /// Call when leaving. Walking out of a live hand gives up the chips already
  /// in it.
  List<Played> quit() {
    final s = _state, v = s?.view, i = _seat;
    if (s == null || v == null || i == null || i >= v.seats.length) {
      return const [];
    }
    if (_done == s.handNumber || _begun != s.handNumber || !v.seats[i].dealt) {
      return const [];
    }
    _done = s.handNumber;
    // The cards may already have decided it, with chips still on their way.
    final over = v.payouts.any((p) => p > 0);
    return [
      playedOf(s, i, at: _clock.now(), seconds: _clock.take(), left: !over)
    ];
  }
}

/// One seat's result and choices in the hand on show.
Played playedOf(TableState s, int seat,
    {required DateTime at, double seconds = 0, bool left = false}) {
  final v = s.view!, x = v.seats[seat], log = s.log;
  final paid = left ? 0 : v.payouts[seat];
  final f = <String, num>{'pos': positionOf(v, seat).index};
  void count(String k) => f[k] = (f[k] ?? 0) + 1;

  var board = false, folded = false, refund = 0, raises = 0;
  for (final e in log) {
    if (e.type == 'board') {
      if (!folded) f['sawFlop'] = 1;
      board = true;
    }
    final mine = e.seat == seat, raise = e.type == 'raise' || e.type == 'bet';
    final acts = raise || const {'fold', 'check', 'call'}.contains(e.type);
    if (mine && !board && acts) {
      if (raise || e.type == 'call') f['vpip'] = 1;
      if (raise) f['pfr'] = 1;
      if (raises == 1 && f['raised'] == null) {
        f['threeBetSpot'] = 1;
        if (raise) f['threeBet'] = 1;
      }
      if (raise) f['raised'] = 1;
    }
    if (raise && !board) raises++;
    if (!mine) continue;
    switch (e.type) {
      case 'bet' || 'raise':
        count('betsRaises');
      case 'call':
        count('calls');
      case 'fold':
        folded = true;
        count('folds');
      case 'refund':
        refund = e.amount;
      case 'show':
        f['showdown'] = 1;
        if (paid > 0) f['wonShowdown'] = 1;
    }
  }
  f.remove('raised');
  if (!folded && x.stack - v.payouts[seat] - refund == 0) f['allIn'] = 1;
  if (left && !folded) f['left'] = 1;
  return Played(
    at: at,
    number: s.handNumber,
    net: paid - x.committed,
    risked: x.committed,
    pot: v.pot,
    unit: v.rules.bigBlind,
    stack: x.stack,
    won: paid > 0,
    seconds: seconds,
    facts: f,
  );
}

Position positionOf(HandView v, int seat) {
  final n = v.seats.length;
  // Players from the button round; heads-up the button is the small blind.
  final order = [
    for (var k = 0; k < n; k++)
      if (v.seats[(v.button + k) % n].dealt) (v.button + k) % n
  ];
  final k = order.indexOf(seat);
  if (k <= 0) return Position.button;
  if (order.length == 2) return Position.big;
  if (k == 1) return Position.small;
  if (k == 2) return Position.big;
  final place = k - 3, others = order.length - 3;
  if (place == others - 1) return Position.late;
  return place < (others - 1) / 2 ? Position.early : Position.middle;
}

/// Poker's own figures, for the statistics page.
List<StatGroup> pokerStats(List<Played> all) {
  final hands = [for (final p in all) if (!p.unseen) p];
  num sum(String k) => hands.fold(0, (t, p) => t + p.fact(k));
  final n = hands.length, calls = sum('calls'), raises = sum('betsRaises');
  return [
    StatGroup('How you play', [
      StatRow('Played by choice', percentOf(sum('vpip'), n),
          'Hands you called or raised before the flop. Often shortened to VPIP.'),
      StatRow('Raised before the flop', percentOf(sum('pfr'), n),
          'Hands you bet or raised before the flop. Often shortened to PFR.'),
      StatRow('Raised a raise', percentOf(sum('threeBet'), sum('threeBetSpot')),
          'How often you raised again when someone raised before you. A 3-bet.'),
      StatRow(
          'Aggression',
          raises + calls == 0
              ? 'None yet'
              : calls == 0
                  ? 'Never called'
                  : '${(raises / calls).toStringAsFixed(1)} to 1',
          'Your bets and raises for each call.'),
      StatRow('Went to showdown', percentOf(sum('showdown'), sum('sawFlop')),
          'Of the hands where you saw the flop, those you took to the end.'),
      StatRow('Won at showdown', percentOf(sum('wonShowdown'), sum('showdown')),
          'Of the hands you took to the end, those you won or shared.'),
      StatRow('All in', percentOf(sum('allIn'), n),
          'Hands where every chip you had was in the middle.'),
    ]),
    if (n > 0)
      StatGroup('By position', [
        for (final p in Position.values)
          if ([for (final h in hands) if (h.fact('pos') == p.index) h]
              case final at when at.isNotEmpty)
            StatRow(p.label, _rate(at),
                'Big blinds per 100 hands, over ${at.length} hand${at.length == 1 ? '' : 's'}.'),
      ]),
  ];
}

String _rate(List<Played> at) {
  final r = at.fold(0.0, (t, p) => t + p.net / p.unit) / at.length * 100;
  final text = r.abs() >= 100 ? '${r.round()}' : r.toStringAsFixed(1);
  return max(r, 0) > 0 ? '+$text' : text;
}
