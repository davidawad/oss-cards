import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:test/test.dart';

Config cfg([Map<String, Object?> user = const {}]) => Config(pokerSchema, user: {
      'motion.speed': 20.0,
      'cpu.samples': 60,
      'study.samples': 200,
      'study.seconds': 0.3,
      'study.workers': 1,
      ...user,
    });

Matcher refuses(String m) => throwsA(isA<RoomError>()
    .having((e) => e.message, 'message', contains(m)));

/// An agent that only uses the public API.
Future<int> agent(RoomClient c, String code, String name, int hands) async {
  final j = await c.call('join', {'code': code, 'name': name}) as Map;
  c.token = j['token'] as String;
  final rnd = Random(name.hashCode);
  var version = -1, acts = 0;
  while (true) {
    final s = TableState.fromJson(((await c
        .call('state', {'after': version, 'wait_ms': 5000})) as Map).cast());
    version = s.version;
    if (s.handNumber > hands) return acts;
    final v = s.view;
    if (v != null) {
      for (final (i, x) in v.seats.indexed) {
        if (i != s.me && !v.payouts.any((p) => p > 0)) expect(x.hole, isNull);
      }
      for (final e in s.log) {
        if (e.type == 'deal' && e.seat != s.me) expect(e.cards, isEmpty);
      }
    }
    if (!s.myTurn) continue;
    final a = v!.legal!.coerce(rnd.nextInt(4) == 0
        ? Act.raiseTo(rnd.nextInt(300))
        : const Act.call());
    try {
      await c.call('act', {...a.toJson(), 'turn': s.turn});
      acts++;
    } on RoomError {
      // Lost a race with the turn moving on.
    }
  }
}

void main() {
  test('the schema and every pack are valid', () {
    expect(pokerSchema.keys.length, greaterThan(50));
    for (final p in pokerSchema.packs) {
      Config(pokerSchema, pack: p.id)
        ..rules()
        ..study
        ..brainFor(const {});
    }
    for (final k in pokerSchema.keys.values) {
      expect(pokerSchema.sections.keys, contains(k.section));
    }
    jsonEncode(pokerSchema.toJsonSchema());
  });

  test('ten CPUs play a tournament to one winner', () async {
    final t = Table(
        cfg({
          'table.seats': 10,
          'table.rebuy': 'off',
          'table.blindUpHands': 5,
          'table.seed': 3
        }),
        thinkInline: true)
      ..fill();
    await t.run(hands: 2000);
    final s = t.stateFor(-1);
    expect(s.phase, Phase.finished);
    expect(s.seats.map((x) => x!.stack).fold(0, (a, b) => a + b), 10000);
    expect(s.seats.where((x) => x!.stack > 0), hasLength(1));
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('two agents and a CPU play over HTTP without seeing hidden cards',
      () async {
    final t = Table(cfg({'table.seats': 3}));
    final a = pokerActions(t);
    final s = await RoomServer.start(a, port: 0);
    t.sit(const SeatPlan('Ada', SeatKind.cpu));
    RoomClient client() => RoomClient.parse('127.0.0.1:${s.port}', defaultPort: 47970);
    final players = [
      agent(client(), a.code, 'one', 15),
      agent(client(), a.code, 'two', 15)
    ];
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final game = t.run(hands: 17);
    final acts = await Future.wait(players);
    expect(acts.every((n) => n > 5), isTrue);
    t.close();
    await game;
    await s.close();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('access rules hold', () async {
    final t = Table(cfg({'table.seats': 2}));
    final a = pokerActions(t);
    final s = await RoomServer.start(a, port: 0);
    final c = RoomClient.parse('127.0.0.1:${s.port}', defaultPort: 47970);
    Matcher says(String m) => throwsA(
        isA<RoomError>().having((e) => e.message, 'message', contains(m)));
    await expectLater(
        c.call('join', {'code': 'NOPE', 'name': 'x'}), says('wrong room code'));
    await expectLater(c.call('act', {'kind': 'fold'}), says('join first'));
    await expectLater(c.call('set', {'key': 'table.ante', 'value': 1}),
        says('only the host'));
    final j = await c.call('join', {'code': a.code, 'name': 'x'}) as Map;
    c.token = j['token'] as String;
    await expectLater(c.call('act', {'kind': 'fold'}), says('not your turn'));
    await expectLater(c.call('act', {'kind': 'jump'}), says('one of'));
    c.token = a.hostKey;
    await expectLater(c.call('pause', {'on': true}), says('only the host'));
    t.config = t.config.set('agents.admin', true);
    await c.call('set', {'key': 'table.ante', 'value': 1});
    expect(t.config['table.ante'], 1);
    await expectLater(c.call('set', {'key': 'agents.lan', 'value': true}),
        says('in the app only'));
    // A web page cannot reach the table.
    final r = await HttpClient()
        .postUrl(Uri.parse('http://127.0.0.1:${s.port}/api/info'));
    r.headers.set('origin', 'https://example.com');
    expect((await r.close()).statusCode, 403);
    t.close();
    await s.close();
  });

  test('MCP: list tools, join, look, play, study', () async {
    final t = Table(cfg({'table.seats': 2}));
    final a = pokerActions(t);
    final s = await RoomServer.start(a, port: 0);
    var id = 0;
    Future<Map> rpc(String method, [Object? params]) async {
      final r = await HttpClient()
          .postUrl(Uri.parse('http://127.0.0.1:${s.port}/mcp'));
      r.write(jsonEncode(
          {'jsonrpc': '2.0', 'id': ++id, 'method': method, 'params': params}));
      return jsonDecode(await utf8.decodeStream(await r.close())) as Map;
    }

    Future<dynamic> tool(String name, [Map args = const {}]) async {
      final r = await rpc('tools/call', {'name': name, 'arguments': args});
      final text = ((r['result'] as Map)['content'] as List).first['text'];
      expect((r['result'] as Map)['isError'], isFalse, reason: '$text');
      return jsonDecode(text as String);
    }

    expect((await rpc('initialize'))['result']['serverInfo']['name'],
        'cardroom-poker');
    final tools = (await rpc('tools/list'))['result']['tools'] as List;
    expect(tools.map((t) => t['name']), containsAll(['join', 'state', 'act']));
    final me = await tool('join', {'code': a.code, 'name': 'Claude'});
    t.sit(const SeatPlan('Ada', SeatKind.cpu));
    final game = t.run(hands: 5);
    dynamic state;
    do {
      state = await tool('state', {
        'token': me['token'],
        'after': state?['version'] ?? -1,
        'wait_ms': 2000
      });
    } while (state['myTurn'] != true);
    final answer = await tool('study', {'token': me['token']});
    expect(answer['options'], isNotEmpty);
    await tool('act', {
      'token': me['token'],
      'kind': state['view']['legal']['canCheck'] == true ? 'check' : 'call'
    });
    t.close();
    await game;
    await s.close();
  });

  test('a remote phone plays through the same link as a local seat', () async {
    final t = Table(cfg({'table.seats': 2}));
    final a = pokerActions(t);
    final s = await RoomServer.start(a, port: 0);
    final host = LocalLink(t, [t.sit(const SeatPlan('Host', SeatKind.human))]);
    final guest =
        await RemoteLink.join('127.0.0.1:${s.port}', a.code, 'Guest');
    for (final link in <TableLink>[host, guest]) {
      var last = -1;
      link.states.listen((x) {
        if (x.myTurn && x.turn != last) {
          last = x.turn;
          link.act(x.view!.legal!.coerce(const Act.call())).ignore();
        }
      });
    }
    await t.run(hands: 6);
    expect(t.history, hasLength(6));
    await guest.leave();
    expect(t.planOf(1)!.kind, SeatKind.cpu);
    t.close();
    await s.close();
  });

  test('someone waiting for a player can start the game at once', () async {
    final t = Table(cfg({'table.seats': 2}))
      ..sit(const SeatPlan('Host', SeatKind.cpu));
    final played = () async {
      while (t.stateFor(-1).seats.nonNulls.length < 2) {
        await t.changes.first;
      }
      await t.run(hands: 2);
    }();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    t.seatGuest('Late');
    t.stand(1, replaceWithCpu: true);
    await played;
    expect(t.history, hasLength(2));
    t.close();
  });

  test('arranging chairs keeps guests and refuses to drop one', () {
    final t = Table(cfg({'table.seats': 4}));
    SeatPlan cpu(String n) => SeatPlan(n, SeatKind.cpu);
    t.arrange([const SeatPlan('Me', SeatKind.human), cpu('A'), null, cpu('B')]);
    expect(t.seatGuest('Sam'), 2);
    t.arrange([const SeatPlan('Me', SeatKind.human), null, null]);
    expect(t.planOf(2)!.name, 'Sam');
    expect(t.planOf(1), isNull);
    expect(() => t.arrange([const SeatPlan('Me', SeatKind.human), null]),
        refuses('Sam is sitting there'));
    t.guestLeft(2);
    expect(t.planOf(2), isNull, reason: 'before the deal a chair just opens');
    t.close();
  });

  test('a pause stops the turn clock with its time left', () async {
    final t = Table(cfg({'table.seats': 2, 'table.turnSeconds': 1}));
    t.arrange([
      const SeatPlan('A', SeatKind.human),
      const SeatPlan('B', SeatKind.human)
    ]);
    unawaited(t.run());
    await t.changes.firstWhere((_) => t.waitingOn != null &&
        t.stateFor(t.waitingOn!).deadline != null);
    final hand = t.handNumber, who = t.waitingOn!;
    t.pause(true);
    expect(t.stateFor(who).deadline, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect((t.handNumber, t.waitingOn), (hand, who),
        reason: 'nobody is folded while paused');
    expect(() => t.act(who, const Act.fold()), refuses('paused'));
    t.pause(false);
    await t.changes
        .firstWhere((_) => t.waitingOn != who || t.handNumber != hand)
        .timeout(const Duration(seconds: 3));
    t.close();
  });
}
