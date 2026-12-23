import 'dart:async';

import 'package:game_room/game_room.dart';
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';

import 'state.dart';
import 'table.dart';

/// A player's connection to a table. The app draws from this alone, so a
/// table on this phone and one across the room look the same.
abstract class TableLink {
  TableState? get state;
  Stream<TableState> get states;
  Future<void> act(Act act);

  /// Says something to the table.
  Future<void> say(String text);

  /// Solves on this device, from this seat's view only.
  Future<Analysis> study(StudySettings settings,
          {bool Function(int, double)? onProgress}) =>
      analyse(state!.view!, state!.log,
          settings: settings, onProgress: onProgress);
  Future<void> leave();
}

class LocalLink extends TableLink {
  LocalLink(this.table, this.seats);
  final Table table;

  /// The people playing on this device. With more than one, each sees only
  /// their own cards, and only after [take].
  List<int> seats;
  int _now = -1, _hand = 0;

  int get _seat {
    if (seats.length < 2) return seats.firstOrNull ?? -1;
    final hand = table.handNumber;
    if (hand != _hand) {
      // New cards: nobody may see them until someone says who is looking.
      _hand = hand;
      _now = -1;
    }
    return _now;
  }

  /// Whose turn it is on this device, when someone else is holding it.
  int? get handover {
    final to = table.waitingOn;
    return seats.length > 1 && to != null && seats.contains(to) && to != _seat
        ? to
        : null;
  }

  void take(int seat) => _now = seat;

  @override
  TableState get state => table.stateFor(_seat);
  @override
  Stream<TableState> get states => table.changes.map((_) => state);
  @override
  Future<void> act(Act act) async => table.act(_seat, act);
  @override
  Future<void> say(String text) async => table.say(_seat < 0 ? seats.first : _seat, text);
  @override
  Future<void> leave() async => table.close();
}

class RemoteLink extends TableLink {
  RemoteLink._(this._client);

  static Future<RemoteLink> join(
      String address, String code, String name,
      {String avatar = '', String chip = ''}) async {
    final client = RoomClient.parse(address, defaultPort: 47970);
    final j = await client.call('join',
        {'code': code, 'name': name, 'avatar': avatar, 'chip': chip});
    client.token = (j as Map)['token'] as String;
    final link = RemoteLink._(client);
    link._state = TableState.fromJson(
        (await client.call('state') as Map).cast<String, Object?>());
    unawaited(link._follow());
    return link;
  }

  final RoomClient _client;
  final _out = StreamController<TableState>.broadcast();
  TableState? _state;
  bool _closed = false;

  /// True while the host cannot be reached; play resumes by itself.
  bool lost = false;

  Future<void> _follow() async {
    while (!_closed) {
      try {
        final j = await _client.call(
            'state', {'after': _state!.version, 'wait_ms': 20000});
        lost = false;
        final s = TableState.fromJson((j as Map).cast());
        if (s.version != _state!.version && !_closed) _out.add(_state = s);
      } on Exception {
        if (_closed) return;
        lost = true;
        _out.add(_state!);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  @override
  TableState? get state => _state;
  @override
  Stream<TableState> get states => _out.stream;
  @override
  Future<void> act(Act act) =>
      _client.call('act', {...act.toJson(), 'turn': _state!.turn});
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
