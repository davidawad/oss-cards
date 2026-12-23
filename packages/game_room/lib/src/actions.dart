import 'dart:async';
import 'dart:math';

import 'package:game_config/game_config.dart';

import 'seats.dart';

class RoomError implements Exception {
  const RoomError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What a game must offer for others to join it.
abstract interface class OpenTable {
  Config get config;
  set config(Config c);

  /// Grows with every change.
  int get version;
  Stream<int> get changes;

  /// What [seat] may see; -1 is a spectator. Never includes anything hidden.
  Map<String, Object?> viewFor(int seat);

  /// Seats a guest and returns the seat, or throws [RoomError].
  int seatGuest(String name, {String avatar, String chip});
  void guestLeft(int seat);

  /// Before the first deal: sets who sits where. A null is an open chair, and
  /// a guest already in one stays there.
  void arrange(List<SeatPlan?> plans);
  bool get started;
  SeatPlan? planOf(int seat);
  int get chairs;

  /// A player speaks. Throws [RoomError] when it cannot be said.
  void say(int seat, String text);

  /// Stops everything at once, and picks up where it left off.
  void pause(bool on);
  bool get paused;
}

/// Who may call an action: anyone who can reach the table, a seated player,
/// or the host.
enum Access { open, player, host }

class Param {
  const Param(this.type, this.doc, {this.required = false, this.options});

  /// A JSON Schema type.
  final String type;
  final String doc;
  final bool required;
  final List<String>? options;
}

class Caller {
  const Caller.guest() : seat = -1, host = false;
  const Caller.seat(this.seat) : host = false;
  const Caller.host() : seat = -1, host = true;
  final int seat;
  final bool host;
}

typedef Handler = FutureOr<Object?> Function(Caller who, Map<String, Object?> a);

class ActionSpec {
  const ActionSpec(this.name, this.access, this.doc, this.params, this.run,
      {this.reads = false});
  final String name, doc;
  final Access access;
  final Map<String, Param> params;
  final Handler run;
  final bool reads;
}

/// Every way to use a table from outside. HTTP and MCP are both generated
/// from [specs], so they can never drift apart.
class RoomActions {
  RoomActions(this.table,
      {required this.title,
      required this.guide,
      required List<ActionSpec> game,
      Map<String, Object?> Function()? rules,
      String? code,
      Random? random})
      : _random = random ?? Random.secure(),
        _rules = rules ?? (() => const {}) {
    this.code = code ?? _secret(6);
    hostKey = _secret(24);
    specs = {for (final s in [..._common(), ...game]) s.name: s};
  }

  final OpenTable table;

  /// The game's name, and how to play it through these actions.
  final String title, guide;
  final Map<String, Object?> Function() _rules;
  final Random _random;
  late final String code, hostKey;
  late final Map<String, ActionSpec> specs;
  final Map<String, int> _tokens = {};
  int _wrongCodes = 0;

  String _secret(int n) {
    const letters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    return [for (var i = 0; i < n; i++) letters[_random.nextInt(letters.length)]]
        .join();
  }

  Caller callerFor(String? token) {
    if (token == null || token.isEmpty) return const Caller.guest();
    if (token == hostKey) return const Caller.host();
    final seat = _tokens[token];
    if (seat == null) throw const RoomError('unknown token; join first');
    return Caller.seat(seat);
  }

  Future<Object?> call(
      String name, Map<String, Object?> args, String? token) async {
    final s = specs[name];
    if (s == null) {
      throw RoomError('no action "$name" (${specs.keys.join(', ')})');
    }
    final who = callerFor(token);
    if (s.access == Access.host &&
        !(who.host && table.config.get<bool>('agents.admin'))) {
      throw const RoomError('only the host may do that, with '
          'agents.admin turned on in the app');
    }
    if (s.access == Access.player && who.seat < 0) {
      throw const RoomError('join first, then send your token');
    }
    for (final k in args.keys) {
      if (!s.params.containsKey(k)) {
        throw RoomError('$name has no "$k" (${s.params.keys.join(', ')})');
      }
    }
    for (final MapEntry(key: k, value: p) in s.params.entries) {
      final v = args[k];
      if (v == null) {
        if (p.required) throw RoomError('$name needs "$k": ${p.doc}');
        continue;
      }
      final ok = switch (p.type) {
        'integer' => v is int,
        'boolean' => v is bool,
        'string' => v is String && v.length <= 200,
        'object' => v is Map,
        _ => true,
      };
      if (!ok) throw RoomError('"$k" must be ${p.type}');
      if (p.options != null && !p.options!.contains(v)) {
        throw RoomError('"$k" must be one of ${p.options!.join(', ')}');
      }
    }
    return s.run(who, args);
  }

  /// Forgets a player's token, for example when the host empties the seat.
  void forget(int seat) => _tokens.removeWhere((_, s) => s == seat);

  List<ActionSpec> _common() => [
        ActionSpec('info', Access.open,
            'What this is, how to play it here, and the rules in play.',
            const {},
            (_, _) => {
                  'app': title,
                  'protocol': 1,
                  'rules': _rules(),
                  'howToPlay': guide,
                },
            reads: true),
        ActionSpec('join', Access.open, 'Take a free seat. Returns your token.', {
          'code': const Param('string', 'the room code shown by the host',
              required: true),
          'name': const Param('string', 'your name at the table', required: true),
          'avatar': const Param('string',
              'optional portrait: face, animal, robot or letter, a number and '
              'a colour, such as robot.42.2A7A47'),
          'chip': const Param('string',
              'optional chip design: pattern, colour, second colour and mark, '
              'such as blocks.C2402F.F7F3EA.spade'),
        }, _join),
        ActionSpec('state', Access.open,
            'The table as you may see it. Without a token you watch.', {
          'after': const Param('integer', 'wait for a version above this'),
          'wait_ms': const Param('integer', 'longest wait, up to 30000'),
        }, _state, reads: true),
        ActionSpec('leave', Access.player, 'Give up your seat to a CPU.',
            const {}, (who, _) {
          forget(who.seat);
          table.guestLeft(who.seat);
          return {'ok': true};
        }),
        ActionSpec('say', Access.player,
            'Say something to the table. CPUs may answer. It shows up under talk in the state.', {
          'text': const Param('string', 'up to 140 characters', required: true),
        }, (who, a) {
          table.say(who.seat, a['text'] as String);
          return {'ok': true};
        }),
        ActionSpec('settings', Access.open,
            'Every setting with its value, range and meaning.', {
          'section': Param('string', 'only this section',
              options: table.config.schema.sections.keys.toList()),
        }, (_, a) => [
              for (final k in table.config.schema.keys.values)
                if (a['section'] == null || k.section == a['section'])
                  {
                    'key': k.path,
                    'value': table.config[k.path],
                    'from': table.config.explain(k.path).$2.name,
                    'doc': '${k.label}. ${k.doc}'.trim(),
                    ...k.kind.schema(),
                  }
            ], reads: true),
        ActionSpec('set', Access.host, 'Change one setting.', {
          'key': const Param('string', 'a key from settings', required: true),
          'value': const Param('any', 'the new value', required: true),
        }, (_, a) {
          _guard(a['key'] as String);
          table.config = _config(() =>
              table.config.set(a['key'] as String, a['value']));
          return {'key': a['key'], 'value': table.config[a['key'] as String]};
        }),
        ActionSpec('pack', Access.host, 'Switch to a preset.', {
          'id': Param('string', 'the preset',
              required: true,
              options: ['', for (final p in table.config.schema.packs) p.id]),
        }, (_, a) {
          table.config = _config(() => table.config.withPack(a['id'] as String));
          return {'pack': table.config.pack};
        }),
      ];

  /// The API can never widen its own access.
  void _guard(String key) {
    if (key.startsWith('agents.')) {
      throw const RoomError('agent access is changed in the app only');
    }
  }

  Config _config(Config Function() f) {
    try {
      return f();
    } on ConfigError catch (e) {
      throw RoomError('$e');
    }
  }

  static final _looks = RegExp(r'^[a-zA-Z0-9.]{0,60}$');
  Future<Object?> _join(Caller who, Map<String, Object?> a) async {
    if (who.seat >= 0) throw const RoomError('you already have a seat');
    if ((a['code'] as String).trim().toUpperCase() != code) {
      _wrongCodes++;
      if (_wrongCodes > 5) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      throw const RoomError('wrong room code');
    }
    final name = (a['name'] as String).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty || name.length > 24) {
      throw const RoomError('names have 1 to 24 characters');
    }
    String code_(String k) {
      final v = a[k] as String? ?? '';
      if (!_looks.hasMatch(v)) throw RoomError('that is not a valid $k');
      return v;
    }

    final seat = table.seatGuest(name, avatar: code_('avatar'), chip: code_('chip'));
    final token = _secret(24);
    _tokens[token] = seat;
    return {'token': token, 'seat': seat};
  }

  Future<Object?> _state(Caller who, Map<String, Object?> a) async {
    final after = a['after'] as int?;
    final wait = ((a['wait_ms'] as int?) ?? 0).clamp(0, 30000);
    if (after != null && table.version <= after && wait > 0) {
      await table.changes
          .firstWhere((v) => v > after, orElse: () => 0)
          .timeout(Duration(milliseconds: wait), onTimeout: () => 0);
    }
    return table.viewFor(who.seat);
  }
}
