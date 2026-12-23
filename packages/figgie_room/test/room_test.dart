import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:game_config/game_config.dart';
import 'package:test/test.dart';

Config cfg([Map<String, Object?> user = const {}]) =>
    Config(figgieSchema, user: {'table.seconds': 30, 'table.break': 2, ...user});

RoomClient clientOf(RoomServer s) =>
    RoomClient.parse('127.0.0.1:${s.port}', defaultPort: figgiePort);

/// An agent that only uses the public API. Fails if anything hidden arrives.
Future<int> agent(RoomClient c, String code, String name, int rounds) async {
  final j = await c.call('join', {'code': code, 'name': name}) as Map;
  c.token = j['token'] as String;
  final rnd = Random(name.hashCode);
  var version = -1, acts = 0;
  while (true) {
    final raw = await c.call('state', {'after': version, 'wait_ms': 3000}) as Map;
    final s = TableState.fromJson(raw.cast());
    version = s.version;
    if (s.phase == Phase.trading) {
      final text = jsonEncode(raw);
      for (final word in ['goal', 'twelve', 'eight', 'settlement']) {
        expect(text, isNot(contains('"$word"')));
      }
      expect(s.view!.me, j['seat']);
    }
    if (s.round >= rounds && s.phase == Phase.reveal) return acts;
    if (!s.trading) continue;
    try {
      await c.call('act', {
        'kind': ['bid', 'offer', 'buy', 'sell'][rnd.nextInt(4)],
        'suit': suitNames[rnd.nextInt(4)],
        'price': 1 + rnd.nextInt(15),
      });
      acts++;
    } on RoomError {
      // Refused orders are part of a live market.
    }
  }
}

void main() {
  test('the schema and every pack are valid', () {
    for (final p in figgieSchema.packs) {
      Config(figgieSchema, pack: p.id)
        ..rules
        ..traderFor(const {});
    }
    for (final k in figgieSchema.keys.values) {
      expect(figgieSchema.sections.keys, contains(k.section));
    }
    jsonEncode(figgieSchema.toJsonSchema());
  });

  test('CPUs play rounds on the clock; chips add up', () async {
    final t = Table(cfg({'table.seats': 5, 'table.rounds': 6, 'table.seed': 3}),
        scale: 60)
      ..fill();
    final clock = Stopwatch()..start();
    await t.run();
    expect(clock.elapsedMilliseconds, inInclusiveRange(2900, 9000));
    final s = t.stateFor(-1);
    expect(s.phase, Phase.finished);
    expect(t.history, hasLength(6));
    for (final h in t.history) {
      expect((h['net'] as List).cast<int>().reduce((a, b) => a + b), 0);
    }
    // Sixty times real speed: a busy machine leaves the CPUs little time.
    expect(t.history.fold<int>(0, (n, h) => n + (h['trades'] as int)),
        greaterThan(5));
    expect(s.seats.map((x) => x!.score).reduce((a, b) => a + b), 0);
  });

  test('pause stops the clock and the market', () async {
    final t = Table(cfg(), scale: 20)..fill();
    unawaited(t.run(rounds: 1));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    t.pause(true);
    final a = t.stateFor(0);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final b = t.stateFor(0);
    expect(b.version, a.version);
    expect(b.remaining, a.remaining);
    expect(() => t.act(0, const Order.bid(0, 1)), throwsA(isA<RoomError>()));
    t.pause(false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(t.stateFor(0).remaining, lessThan(a.remaining));
    t.close();
  });

  test('two agents and two CPUs trade over HTTP; nothing hidden is sent',
      () async {
    final t = Table(cfg(), scale: 12);
    final a = figgieActions(t);
    final s = await RoomServer.start(a, port: 0);
    t
      ..sit(const SeatPlan('Ada', SeatKind.cpu))
      ..sit(const SeatPlan('Blaise', SeatKind.cpu,
          settings: {'cpu.trader': 'maker'}));
    final game = t.run(rounds: 3);
    final acts = await Future.wait([
      agent(clientOf(s), a.code, 'one', 2),
      agent(clientOf(s), a.code, 'two', 2),
    ]);
    expect(acts.every((n) => n > 5), isTrue, reason: '$acts');
    t.close();
    await game;
    await s.close();
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a player only ever sees their own cards until the end', () async {
    final t = Table(cfg({'table.seed': 9}), scale: 30)..fill();
    final game = t.run(rounds: 1);
    var looked = 0;
    final sub = t.changes.listen((_) {
      for (var i = -1; i < 4; i++) {
        final x = t.stateFor(i);
        if (x.phase == Phase.trading) {
          looked++;
          expect(x.view!.reveal, isNull);
          expect(jsonEncode(x), isNot(contains('goal')));
        } else if (x.phase == Phase.reveal) {
          expect(x.view!.reveal, isNotNull);
        }
      }
    });
    await game;
    expect(looked, greaterThan(50));
    await sub.cancel();
    t.close();
  });

  test('access rules, refusals and leaving', () async {
    final t = Table(cfg(), scale: 5);
    final a = figgieActions(t);
    final s = await RoomServer.start(a, port: 0);
    final c = clientOf(s);
    Matcher says(String m) => throwsA(
        isA<RoomError>().having((e) => e.message, 'message', contains(m)));
    await expectLater(c.call('act', {'kind': 'bid', 'suit': 'clubs', 'price': 1}),
        says('join first'));
    await expectLater(c.call('fill'), says('only the host'));
    final j = await c.call('join', {'code': a.code, 'name': 'x'}) as Map;
    c.token = j['token'] as String;
    await expectLater(c.call('act', {'kind': 'bid', 'suit': 'clubs', 'price': 1}),
        says('closed'));
    unawaited(t.run(rounds: 1));
    t.fill();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await expectLater(
        c.call('act', {'kind': 'bid', 'suit': 'clubs'}), says('needs a price'));
    await expectLater(c.call('act', {'kind': 'bid', 'suit': 'stars', 'price': 1}),
        says('one of'));
    final odds = await c.call('study') as Map;
    expect(
        (odds['suits'] as Map)
            .values
            .fold<double>(0, (x, y) => x + (y as Map)['goalChance']),
        closeTo(1, 1e-6));
    await c.call('leave');
    expect(t.planOf(0)!.kind, SeatKind.cpu, reason: 'a CPU takes the hand over');
    t.close();
    await s.close();
  });

  test('MCP: list tools, join, trade', () async {
    final t = Table(cfg({'table.seconds': 600}));
    final a = figgieActions(t);
    final s = await RoomServer.start(a, port: 0);
    Future<Map> rpc(String method, [Object? params]) async {
      final r = await HttpClient()
          .postUrl(Uri.parse('http://127.0.0.1:${s.port}/mcp'));
      r.write(jsonEncode(
          {'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params}));
      return jsonDecode(await utf8.decodeStream(await r.close())) as Map;
    }

    Future<dynamic> tool(String name, [Map args = const {}]) async {
      final r = await rpc('tools/call', {'name': name, 'arguments': args});
      final text = ((r['result'] as Map)['content'] as List).first['text'];
      expect((r['result'] as Map)['isError'], isFalse, reason: '$text');
      return jsonDecode(text as String);
    }

    expect((await rpc('initialize'))['result']['serverInfo']['name'],
        'four-suits');
    final names = [
      for (final t in (await rpc('tools/list'))['result']['tools'] as List)
        t['name']
    ];
    expect(names, containsAll(['join', 'state', 'act', 'study', 'fill']));
    final token = (await tool('join', {'code': a.code, 'name': 'Claude'}))['token'];
    unawaited(t.run(rounds: 1));
    t.fill();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final st = await tool('state', {'token': token});
    expect(st['phase'], 'trading');
    await tool('act',
        {'token': token, 'kind': 'bid', 'suit': 'spades', 'price': 1});
    t.close();
    await s.close();
  });

  test('a remote phone trades through the same link as a local seat', () async {
    final t = Table(cfg(), scale: 10);
    final a = figgieActions(t);
    final s = await RoomServer.start(a, port: 0);
    final host = LocalLink(t, t.sit(const SeatPlan('Host', SeatKind.human)));
    final guest = await RemoteLink.join('127.0.0.1:${s.port}', a.code, 'Guest');
    t.fill();
    final game = t.run(rounds: 1);
    final seen = await guest.states.firstWhere((x) => x.trading);
    final suit = [0, 1, 2, 3].firstWhere((x) => seen.view!.hand[x] > 0);
    var worked = false;
    for (var k = 0; k < 40 && !worked; k++) {
      try {
        await guest.act(Order.offer(suit, 200 - k));
        worked = true;
      } on RoomError {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }
    expect(worked, isTrue);
    expect(host.state.view!.floor[1][suit], greaterThan(0));
    await game;
    await guest.leave();
    t.close();
    await s.close();
  });
}
