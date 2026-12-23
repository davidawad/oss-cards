import 'package:game_room/game_room.dart';

import 'state.dart';

/// Watches one player's games and reports each when it ends.
class GameTracker {
  GameTracker({int? seat, DateTime Function()? now})
      : _seat = seat,
        _clock = PlayClock(now);
  int? _seat;
  final PlayClock _clock;
  int _done = 0, _shotsSeen = 0, _run = 0, _best = 0;
  int _scratches = 0;
  TableState? _state;

  /// Call with every state. Usually empty; one game when one has just ended.
  List<Played> feed(TableState s) {
    _clock.look(paused: s.paused || s.phase != Phase.playing);
    if (_seat == null && s.me >= 0) _seat = s.me;
    _state = s;
    final i = _seat, g = s.pool, shot = s.shot;
    if (i == null || g == null) return const [];
    if (shot != null && shot.id != _shotsSeen) {
      _shotsSeen = shot.id;
      if (shot.seat == i) {
        final mine = shot.pocketed.where((p) => p.$1 != 0).length;
        _run = shot.foul || mine == 0 ? 0 : _run + mine;
        if (_run > _best) _best = _run;
        if (shot.pocketed.any((p) => p.$1 == 0)) _scratches++;
      }
    }
    if (g.winner >= 0 && _done != s.game) {
      _done = s.game;
      final p = _played(s, i);
      _run = 0;
      _best = 0;
      _scratches = 0;
      return [p];
    }
    return const [];
  }

  /// Leaving a game early gives it up.
  List<Played> quit() {
    final s = _state, i = _seat, g = s?.pool;
    if (s == null || i == null || g == null || g.winner >= 0 || _done == s.game || g.shots[0] + g.shots[1] == 0) {
      return const [];
    }
    _done = s.game;
    return [_played(s, i, gaveUp: true)];
  }

  Played _played(TableState s, int i, {bool gaveUp = false}) {
    final g = s.pool!;
    final won = !gaveUp && g.winner == i;
    final fee = s.fee;
    return Played(
      at: _clock.now(),
      number: s.game,
      net: gaveUp || g.winner >= 0 ? (won ? fee : -fee) : 0,
      risked: fee,
      pot: fee * 2,
      unit: fee == 0 ? 1 : fee,
      stack: s.seats[i]?.cash ?? 0,
      won: won,
      seconds: _clock.take(),
      facts: {
        'potted': g.potted[i],
        'shots': g.shots[i],
        'fouls': g.fouls[i],
        'scratches': _scratches,
        'run': _best,
        'broke': s.pool!.balls.isEmpty ? 0 : (s.game.isOdd == (i == 0) ? 1 : 0),
        if (won && g.ending.contains('nine')) 'nine': 1,
        if (won && g.ending.contains('eight')) 'eight': 1,
        if (gaveUp) 'left': 1,
      },
    );
  }
}

/// Pool's own figures, for the statistics page.
List<StatGroup> poolStats(List<Played> all) {
  final games = [for (final p in all) if (!p.unseen) p];
  final n = games.length;
  num sum(String k) => games.fold(0, (t, p) => t + p.fact(k));
  String each(String k) => n == 0 ? 'None yet' : (sum(k) / n).toStringAsFixed(1);
  final shots = sum('shots');
  return [
    StatGroup('At the table', [
      StatRow('Balls pocketed a game', each('potted'), 'Object balls you sank.'),
      StatRow('Shots a game', each('shots'), 'Every stroke of the cue, fair or not.'),
      StatRow('Pocketed per shot', shots == 0 ? 'None yet' : percentOf(sum('potted'), shots),
          'Balls pocketed divided by shots taken.'),
      StatRow('Best run', n == 0 ? 'None yet' : '${games.map((p) => p.fact('run')).reduce((a, b) => a > b ? a : b)}',
          'Most balls in a row without missing or fouling.'),
    ]),
    StatGroup('Discipline', [
      StatRow('Fouls a game', each('fouls'), 'Scratches, wrong ball first, no cushion.'),
      StatRow('Scratches a game', each('scratches'), 'The cue ball dropped.'),
      StatRow('Won on the eight', percentOf(sum('eight'), n), 'Games you finished with the eight ball.'),
      StatRow('Won on the nine', percentOf(sum('nine'), n), 'Games you finished with the nine ball.'),
    ]),
  ];
}
