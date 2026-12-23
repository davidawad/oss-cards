import 'package:game_room/game_room.dart';
import 'package:pool_core/pool_core.dart';

import 'settings.dart';
import 'state.dart';
import 'table.dart';

Map<String, Object?> shotArgs(Shot s, {int? call, String powerup = ''}) => {
      'angle': s.angle,
      'power': s.power,
      if (s.side != 0) 'side': s.side,
      if (s.top != 0) 'top': s.top,
      'call': ?call,
      if (powerup.isNotEmpty) 'powerup': powerup,
    };

double _n(Map<String, Object?> a, String k, [double d = 0]) =>
    (a[k] as num? ?? d).toDouble();

/// Pool's own actions, added to the ones every game shares.
RoomActions poolActions(Table table) {
  late final RoomActions actions;
  return actions = RoomActions(
    table,
    title: 'pool',
    rules: () => {
          'variant': table.config.get<String>('table.variant'),
          'size': table.config.get<String>('table.size'),
        },
    guide: 'This is pool: eight ball, nine ball or free play, on a table '
        '${table.config.spec.length} by ${table.config.spec.width} metres, origin at one corner, '
        'x along the long side and y across, angles in radians from +x towards +y. '
        'Pockets 0 to 5 are (0,0), (middle,0), (length,0), (0,width), (middle,width), (length,width). '
        'Balls are 0 (the cue ball) to 15. On your turn: if pool.inHand is true call place with x and y, '
        'then call shoot with angle, power from 0 to 1, side and top spin from -1 to 1, and call (a '
        'pocket number) when shooting at the eight. join with the room code for a token, then call '
        'state with after=<version> and wait_ms to wait for a change. hint gives a strong shot. '
        'No real money is involved.',
    game: [
      ActionSpec('place', Access.player, 'Put the cue ball down when it is in hand.', {
        'x': const Param('number', 'metres along the table', required: true),
        'y': const Param('number', 'metres across the table', required: true),
      }, (who, a) {
        table.place(who.seat, _n(a, 'x'), _n(a, 'y'));
        return {'ok': true, 'version': table.version};
      }),
      ActionSpec('aim', Access.player, 'Show the table how the cue is lined up.', {
        'angle': const Param('number', 'radians', required: true),
        'power': const Param('number', '0 to 1', required: true),
        'side': const Param('number', '-1 to 1'),
        'top': const Param('number', '-1 to 1'),
        'call': const Param('integer', 'pocket'),
      }, (who, a) {
        table.aim(who.seat, Aim.fromJson(a));
        return {'ok': true};
      }),
      ActionSpec('shoot', Access.player, 'Take a shot.', {
        'angle': const Param('number', 'radians from +x towards +y', required: true),
        'power': const Param('number', '0 to 1', required: true),
        'side': const Param('number', 'English, -1 left to 1 right'),
        'top': const Param('number', '-1 draw to 1 follow'),
        'call': const Param('integer', 'the pocket named for the eight, 0 to 5'),
        'powerup': const Param('string', 'power, spin, wide or sight when the table has powerups'),
      }, (who, a) {
        table.shoot(who.seat, Shot(_n(a, 'angle'), _n(a, 'power'), side: _n(a, 'side'), top: _n(a, 'top')),
            call: a['call'] as int?, powerup: a['powerup'] as String? ?? '');
        return {'ok': true, 'version': table.version};
      }),
      ActionSpec('hint', Access.player, 'A strong player\'s shot from here.', const {},
          (who, _) async {
        if (!table.config.get<bool>('agents.hint')) {
          throw const RoomError('the host has turned hints off');
        }
        final d = await table.hint(who.seat);
        return Aim(d.shot.angle, d.shot.power, side: d.shot.side, top: d.shot.top, call: d.call).toJson();
      }, reads: true),
      ActionSpec('next_game', Access.player, 'End the wait for the balls, or for the next game.',
          const {}, (_, _) {
        table.next();
        return {'ok': true};
      }),
      ActionSpec('history', Access.open, 'Results of recent games.', {
        'last': const Param('integer', 'how many, up to 500'),
      }, (_, a) {
        final h = table.history;
        final n = ((a['last'] as int?) ?? 20).clamp(1, 500);
        return h.sublist(h.length > n ? h.length - n : 0);
      }, reads: true),
      ActionSpec('add_cpu', Access.host, 'Seat a CPU player.', {
        'name': const Param('string', 'its name', required: true),
        'settings': const Param('object', 'its own cpu.* settings, e.g. {"cpu.aim": 0.2}'),
      }, (_, a) => {
            'seat': table.sit(SeatPlan(a['name'] as String, SeatKind.cpu,
                settings: ((a['settings'] as Map?) ?? const {}).cast()))
          }),
      ActionSpec('fill', Access.host, 'Put a CPU in every empty chair.', const {}, (_, _) {
        table.fill();
        return {'ok': true};
      }),
      ActionSpec('remove', Access.host, 'Empty a chair. During a game a CPU takes over.', {
        'seat': const Param('integer', 'seat number from 0', required: true),
      }, (_, a) {
        table.stand(a['seat'] as int);
        actions.forget(a['seat'] as int);
        return {'ok': true};
      }),
      ActionSpec('pause', Access.host, 'Stop or restart the game.', {
        'on': const Param('boolean', 'true pauses', required: true),
      }, (_, a) {
        table.pause(a['on'] as bool);
        return {'ok': true};
      }),
    ],
  );
}
