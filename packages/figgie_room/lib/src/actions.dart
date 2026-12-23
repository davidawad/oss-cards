import 'dart:math';

import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';
import 'package:game_room/game_room.dart';

import 'settings.dart';
import 'state.dart';
import 'table.dart';

const _kinds = {
  'bid': OrderKind.bid,
  'offer': OrderKind.offer,
  'buy': OrderKind.buy,
  'sell': OrderKind.sell,
  'cancel_bid': OrderKind.cancelBid,
  'cancel_offer': OrderKind.cancelOffer,
};

Map<String, Object?> orderArgs(Order o) => {
      'kind': _kinds.entries.firstWhere((e) => e.value == o.kind).key,
      'suit': suitNames[o.suit],
      if (o.price > 0) 'price': o.price,
    };

/// Figgie's own actions, added to the ones every game shares.
RoomActions figgieActions(Table table) {
  late final RoomActions actions;
  return actions = RoomActions(
    table,
    title: 'four-suits',
    rules: () => table.config.rules.toJson(),
    guide: 'This is Figgie, invented by Jane Street. Forty cards: one suit has '
        '12, one has 8, two have 10. The goal suit is the other suit of the '
        'same colour as the 12-card suit, and nobody is told which it is. At '
        'the end each goal card pays cardPay and whoever holds the most takes '
        'the rest of the pot. Trading is live with no turns: act with bid, '
        'offer, buy or sell, one card at a time. Every trade cancels all quotes '
        'in every suit. join with the room code for a token, then call state '
        'with after=<version> and wait_ms to wait for a change. No real money '
        'is involved.',
    game: [
      ActionSpec('act', Access.player, 'Send one order for one card.', {
        'kind': Param('string', 'what to do',
            required: true, options: _kinds.keys.toList()),
        'suit': const Param('string', 'the suit',
            required: true, options: suitNames),
        'price': const Param('integer',
            'bid and offer: your price. buy: the most you will pay. sell: the '
                'least you will take. Leave out for the price on screen.'),
      }, (who, a) {
        final kind = _kinds[a['kind']]!;
        final price = a['price'] as int? ?? 0;
        if (price < 0) throw const RoomError('a price cannot be negative');
        if (price == 0 && (kind == OrderKind.bid || kind == OrderKind.offer)) {
          throw const RoomError('a bid or offer needs a price');
        }
        table.act(who.seat, Order(kind, parseSuit(a['suit'] as String), price));
        return {'ok': true, 'version': table.version};
      }),
      ActionSpec('end_turn', Access.player,
          'Pass play on, when the table takes turns.', const {}, (who, _) {
        table.endTurn(who.seat);
        return {'ok': true};
      }),
      ActionSpec('study', Access.player,
          'Exact goal-suit odds from the cards you can account for.', const {},
          (who, _) {
        if (!table.config.get<bool>('agents.study')) {
          throw const RoomError('the host has turned odds off');
        }
        final s = table.stateFor(who.seat);
        if (s.phase != Phase.trading) throw const RoomError('trading is closed');
        return Study.of(s.view!).toJson();
      }, reads: true),
      ActionSpec('history', Access.open, 'Results of recent rounds.', {
        'last': const Param('integer', 'how many, up to 500'),
      }, (_, a) {
        final h = table.history;
        final n = ((a['last'] as int?) ?? 20).clamp(1, 500);
        return h.sublist(max(0, h.length - n));
      }, reads: true),
      ActionSpec('add_cpu', Access.host, 'Seat a CPU trader.', {
        'name': const Param('string', 'its name', required: true),
        'settings': const Param('object',
            'its own cpu.* settings, e.g. {"cpu.trader": "maker"}'),
      }, (_, a) => {
            'seat': table.sit(SeatPlan(a['name'] as String, SeatKind.cpu,
                settings: ((a['settings'] as Map?) ?? const {}).cast()))
          }),
      ActionSpec('fill', Access.host, 'Put a CPU in every empty chair.',
          const {}, (_, _) {
        table.fill();
        return {'ok': true};
      }),
      ActionSpec('remove', Access.host,
          'Empty a chair. During a round a CPU takes the hand over.', {
        'seat': const Param('integer', 'seat number from 0', required: true),
      }, (_, a) {
        table.stand(a['seat'] as int);
        actions.forget(a['seat'] as int);
        return {'ok': true};
      }),
      ActionSpec('pause', Access.host, 'Stop or restart the clock.', {
        'on': const Param('boolean', 'true pauses', required: true),
      }, (_, a) {
        table.pause(a['on'] as bool);
        return {'ok': true};
      }),
      ActionSpec('next', Access.host, 'Start the next round without waiting.',
          const {}, (_, _) {
        table.next();
        return {'ok': true};
      }),
    ],
  );
}
