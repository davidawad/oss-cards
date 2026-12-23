import 'dart:async';

import 'package:game_room/game_room.dart';
import 'package:pool_ai/pool_ai.dart';
import 'package:pool_core/pool_core.dart';

import 'actions.dart';
import 'settings.dart';
import 'state.dart';
import 'table.dart';

/// What a player at the table can do, whether it sits on this device or
/// across the room.
abstract class TableLink {
  TableState get state;
  Stream<TableState> get states;
  bool get lost => false;

  /// Puts the cue ball down at ([x], [y]).
  Future<void> place(double x, double y);

  /// Shows everyone how the cue is lined up.
  Future<void> aim(Aim a);
  Future<void> shoot(Shot s, {int? call, String powerup = ''});

  /// A strong player's shot, for a hint.
  Future<Aim> hint();

  /// Ends the wait for balls to stop, or for the next game.
  Future<void> next();
  Future<void> say(String text);
  Future<void> leave();
}

class LocalLink extends TableLink {
  LocalLink(this.table, this.seat);
  final Table table;
  final int seat;

  /// Seats played on this device. When several people share it, whoever's
  /// turn it is is the one looking.
  List<int> seats = const [];

  int get _acting {
    final g = table.game;
    return g != null && seats.contains(g.turn) ? g.turn : seat;
  }

  @override
  TableState get state => table.stateFor(_acting);
  @override
  Stream<TableState> get states => table.changes.map((_) => table.stateFor(_acting));
  @override
  Future<void> place(double x, double y) async => table.place(_acting, x, y);
  @override
  Future<void> aim(Aim a) async => table.aim(_acting, a);
  @override
  Future<void> shoot(Shot s, {int? call, String powerup = ''}) async =>
      table.shoot(_acting, s, call: call, powerup: powerup);
  @override
  Future<Aim> hint() async {
    final d = await table.hint(_acting);
    return Aim(d.shot.angle, d.shot.power, side: d.shot.side, top: d.shot.top, call: d.call);
  }

  @override
  Future<void> next() async => table.next();
  @override
  Future<void> say(String text) async => table.say(_acting, text);
  @override
  Future<void> leave() async => table.close();
}

class RemoteLink extends TableLink {
  RemoteLink._(this._client, this._state);

  static Future<RemoteLink> join(String address, String code, String name,
      {String avatar = '', String chip = ''}) async {
    final client = RoomClient.parse(address, defaultPort: poolPort);
    final j = await client.call('join',
        {'code': code, 'name': name, 'avatar': avatar, 'chip': chip});
    client.token = (j as Map)['token'] as String;
    final link = RemoteLink._(
        client, TableState.fromJson((await client.call('state') as Map).cast()));
    unawaited(link._follow());
    return link;
  }

  final RoomClient _client;
  final _out = StreamController<TableState>.broadcast();
  TableState _state;
  bool _closed = false, _lost = false;

  @override
  bool get lost => _lost;

  Future<void> _follow() async {
    while (!_closed) {
      try {
        final j = await _client.call('state', {'after': _state.version, 'wait_ms': 20000});
        final back = _lost;
        _lost = false;
        final s = TableState.fromJson((j as Map).cast());
        if (_closed) return;
        if (s.version != _state.version || back) _out.add(_state = s);
      } on Exception {
        if (_closed) return;
        _lost = true;
        _out.add(_state);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  @override
  TableState get state => _state;
  @override
  Stream<TableState> get states => _out.stream;
  @override
  Future<void> place(double x, double y) => _client.call('place', {'x': x, 'y': y});
  @override
  Future<void> aim(Aim a) => _client.call('aim', a.toJson());
  @override
  Future<void> shoot(Shot s, {int? call, String powerup = ''}) =>
      _client.call('shoot', shotArgs(s, call: call, powerup: powerup));
  @override
  Future<Aim> hint() async =>
      Aim.fromJson(((await _client.call('hint')) as Map).cast());
  @override
  Future<void> next() => _client.call('next_game');
  @override
  Future<void> say(String text) => _client.call('say', {'text': text});
  @override
  Future<void> leave() async {
    _closed = true;
    try {
      await _client.call('leave').timeout(const Duration(seconds: 2));
    } on Exception {
      // The host may already be gone.
    }
    _client.close();
    await _out.close();
  }
}

/// A CPU's pick as an [Aim], for showing a hint.
Aim aimOf(Decision d) =>
    Aim(d.shot.angle, d.shot.power, side: d.shot.side, top: d.shot.top, call: d.call);
