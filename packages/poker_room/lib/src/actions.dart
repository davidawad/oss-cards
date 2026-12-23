import 'dart:math';

import 'package:game_room/game_room.dart';
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';

import 'settings.dart';
import 'table.dart';

/// Poker's own actions, added to the ones every game shares.
RoomActions pokerActions(Table table) {
  late final RoomActions actions;
  return actions = RoomActions(
    table,
    title: 'cardroom-poker',
    rules: () => table.config.rules().toJson(),
    guide: 'join with the room code to get a token. Call state with '
        'after=<version> and wait_ms to wait for a change. When myTurn is '
        'true, call act with one of the choices in view.legal. Amounts in "to" '
        'are the total bet this street. No real money is involved.',
    game: [
        ActionSpec('act', Access.player, 'Make your move.', {
          'kind': const Param('string', 'your move',
              required: true, options: ['fold', 'check', 'call', 'raise']),
          'to': const Param('integer',
              'raise only: total bet this street, from minRaiseTo to maxRaiseTo'),
          'turn': const Param('integer',
              'the turn number you are answering, to reject late moves'),
        }, (who, a) {
          final Act act;
          try {
            act = Act.fromJson(a);
          } on FormatException catch (e) {
            throw RoomError(e.message);
          }
          table.act(who.seat, act, turn: a['turn'] as int?);
          return {'ok': true};
        }),
        ActionSpec('study', Access.player,
            'Ask the solver about your current decision.', const {},
            (who, _) => _study(table, who),
            reads: true),
        ActionSpec('history', Access.open, 'Results of recent hands.', {
          'last': const Param('integer', 'how many, up to 500'),
        }, (_, a) {
          final h = table.history;
          final n = ((a['last'] as int?) ?? 20).clamp(1, 500);
          return h.sublist(max(0, h.length - n));
        }, reads: true),
        ActionSpec('add_cpu', Access.host, 'Seat a CPU player.', {
          'name': const Param('string', 'its name', required: true),
          'settings': const Param('object',
              'its own cpu.* settings, e.g. {"cpu.brain": "solver"}'),
        }, (_, a) => {
              'seat': table.sit(SeatPlan(a['name'] as String, SeatKind.cpu,
                  settings: ((a['settings'] as Map?) ?? const {}).cast()))
            }),
        ActionSpec('remove', Access.host, 'Empty a seat.', {
          'seat': const Param('integer', 'seat number from 0', required: true),
        }, (_, a) {
          actions.forget(a['seat'] as int);
          table.stand(a['seat'] as int);
          return {'ok': true};
        }),
        ActionSpec('pause', Access.host, 'Pause or resume the game at once.', {
          'on': const Param('boolean', 'true pauses', required: true),
        }, (_, a) {
          table.pause(a['on'] as bool);
          return {'ok': true};
        }),
        ActionSpec('deal', Access.host,
            'Deal the next hand when automatic dealing is off.', const {},
            (_, _) {
          table.next();
          return {'ok': true};
        }),
    ],
  );
}

final Expando<Set<int>> _studying = Expando();
Future<Object?> _study(Table table, Caller who) async {
  if (!table.config.get<bool>('agents.study')) {
    throw const RoomError('the host has turned analysis off');
  }
  final s = table.stateFor(who.seat);
  if (!s.myTurn) throw const RoomError('it is not your turn');
  final busy = _studying[table] ??= {};
  if (!busy.add(who.seat)) {
    throw const RoomError('already working on it');
  }
  try {
    final a = await analyse(s.view!, s.log, settings: table.config.study);
    return a.toJson();
  } finally {
    busy.remove(who.seat);
  }
}
