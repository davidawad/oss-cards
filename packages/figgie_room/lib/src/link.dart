import 'dart:async';

import 'package:figgie_core/figgie_core.dart';
import 'package:game_room/game_room.dart';

import 'actions.dart';
import 'settings.dart';
import 'state.dart';
import 'table.dart';

/// A player's connection to a table, on this device or across the room.
abstract class TableLink {
  TableState get state;
  Stream<TableState> get states;
  bool get lost => false;
  Future<void> act(Order o);

  /// Says something to the table.
  Future<void> say(String text);

  /// Passes play on, when the table takes turns.
  Future<void> endTurn();
  Future<void> leave();
}

class LocalLink extends TableLink {
  LocalLink(this.table, this.seat);
  final Table table;
  final int seat;
  @override
  TableState get state => table.stateFor(seat);
  @override
  Stream<TableState> get states =>
      table.changes.map((_) => table.stateFor(seat));
  @override
  Future<void> act(Order o) async => table.act(seat, o);
  @override
  Future<void> say(String text) async => table.say(seat, text);
  @override
  Future<void> endTurn() async => table.endTurn(seat);
  @override
  Future<void> leave() async => table.close();
}

class RemoteLink extends TableLink {
  RemoteLink._(this._client, this._state);

  static Future<RemoteLink> join(
      String address, String code, String name,
      {String avatar = '', String chip = ''}) async {
    final client = RoomClient.parse(address, defaultPort: figgiePort);
    final j = await client.call('join',
        {'code': code, 'name': name, 'avatar': avatar, 'chip': chip});
    client.token = (j as Map)['token'] as String;
    final link = RemoteLink._(client,
        TableState.fromJson((await client.call('state') as Map).cast()));
    unawaited(link._follow());
    return link;
  }

  final RoomClient _client;
  final _out = StreamController<TableState>.broadcast();
  TableState _state;
  bool _closed = false, _lost = false;

  /// True while the host cannot be reached; play resumes by itself.
  @override
  bool get lost => _lost;

  Future<void> _follow() async {
    while (!_closed) {
      try {
        final j = await _client
            .call('state', {'after': _state.version, 'wait_ms': 20000});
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
  Future<void> act(Order o) => _client.call('act', orderArgs(o));
  @override
  Future<void> say(String text) => _client.call('say', {'text': text});
  @override
  Future<void> endTurn() => _client.call('end_turn');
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
