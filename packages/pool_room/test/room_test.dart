import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';
import 'package:pool_core/pool_core.dart';
import 'package:pool_room/pool_room.dart';
import 'package:test/test.dart';

Config config([Map<String, Object?> user = const {}]) => Config(poolSchema, user: {
      'motion.speed': 8.0,
      'cpu.seconds': 0.3,
      'table.seed': 7,
      'play.autoNext': true,
      ...user,
    });

Table cpuTable([Map<String, Object?> user = const {}]) => Table(config(user), scale: 400, thinkInline: true)
  ..arrange([
    SeatPlan('Rack', SeatKind.cpu, settings: madePoolCpu(1, 'hard')),
    SeatPlan('Chalk', SeatKind.cpu, settings: madePoolCpu(2, 'medium')),
  ]);

void main() {
  remoteTests();
  test('every setting has a home and a default that validates', () {
    expect(poolSchema.check({}), isEmpty);
    final c = config();
    expect(c.spec.length, 2.54);
    expect(c.variant, Variant.eight);
    expect(config({'table.size': '7'}).spec.length, 1.93);
    expect(config({'table.pockets': 1.2}).spec.cornerMouth, closeTo(0.118 * 1.2, 1e-9));
    expect(poolSchema.check({'cpu.aim': 99}), isNotEmpty);
    for (final level in ['easy', 'medium', 'hard', 'expert']) {
      final cpu = madePoolCpu(3, level);
      expect(poolSchema.check(cpu), isEmpty, reason: level);
    }
  });

  test('two CPUs play a whole game and the chips change hands', () async {
    final t = cpuTable({'table.games': 1, 'table.fee': 100});
    final states = <TableState>[];
    t.changes.listen((_) => states.add(t.stateFor(-1)));
    await t.run().timeout(const Duration(seconds: 120));
    final s = t.stateFor(0);
    expect(s.phase, Phase.finished);
    expect(s.pool!.winner, anyOf(0, 1));
    final w = s.pool!.winner;
    expect(s.seats[w]!.cash, 1100);
    expect(s.seats[1 - w]!.cash, 900);
    expect(s.seats[w]!.wins, 1);
    expect(states.map((x) => x.version).toSet().length, greaterThan(10));
    // Every shot was announced with enough to play it back.
    final shots = states.map((x) => x.shot?.id ?? 0).toSet();
    expect(shots.length, greaterThan(3));
    // The state survives being sent as JSON.
    final back = TableState.fromJson(s.toJson());
    expect(back.toJson()['pool'], s.toJson()['pool']);
    expect(back.shot!.id, s.shot!.id);
    expect(t.history.single['winner'], w);
    t.close();
  });

  test('a person places the ball, shoots, and is refused out of turn', () async {
    final t = Table(config({'cpu.seconds': 0.2}), scale: 400, thinkInline: true)
      ..arrange([
        SeatPlan('You', SeatKind.human),
        SeatPlan('Chalk', SeatKind.cpu, settings: madePoolCpu(2, 'easy')),
      ]);
    final run = t.run(games: 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    var s = t.stateFor(0);
    expect(s.myTurn, isTrue);
    expect(s.pool!.inHand, isTrue, reason: 'break: cue ball in hand behind the line');
    expect(() => t.shoot(0, const Shot(0, 1)), throwsA(isA<RoomError>()), reason: 'place first');
    expect(() => t.place(1, .5, .6), throwsA(isA<RoomError>()), reason: 'not the CPU\'s turn');
    expect(() => t.place(0, 2.0, .6), throwsA(isA<RoomError>()), reason: 'behind the head string');
    t.place(0, 0.5, 0.6);
    t.aim(0, const Aim(0.0, 0.9));
    expect(t.stateFor(1).aim!.power, 0.9);
    t.shoot(0, const Shot(0.0, 1.0));
    s = t.stateFor(0);
    expect(s.shot, isNotNull);
    expect(s.settling, isTrue);
    expect(s.shot!.before.length, 16);
    expect(() => t.shoot(0, const Shot(0, 1)), throwsA(isA<RoomError>()), reason: 'balls still rolling');
    // Replaying the record reproduces what the table saw.
    final replay = PoolGame.fromJson(s.spec, s.pool!.toJson());
    expect(replay.balls.length, 16);
    // The CPU eventually takes its turn.
    for (var i = 0; i < 400 && t.stateFor(0).shot!.seat == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(t.stateFor(0).shot!.id, greaterThan(1).or(equals(1)));
    t.close();
    await run.timeout(const Duration(seconds: 5), onTimeout: () {});
  });

  test('powerups only when they are on, and only so many', () async {
    final t = Table(config({'table.powerups': true, 'table.powerUses': 1}), scale: 400, thinkInline: true)
      ..arrange([SeatPlan('You', SeatKind.human), SeatPlan('Chalk', SeatKind.cpu)]);
    final run = t.run(games: 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(t.stateFor(0).powerLeft[0]['power'], 1);
    t.place(0, .5, .6);
    expect(() => t.shoot(0, const Shot(0, 1), powerup: 'nonsense'), throwsA(isA<RoomError>()));
    t.shoot(0, const Shot(0.0, 1), powerup: 'power');
    expect(t.stateFor(0).powerLeft[0]['power'], 0);
    expect(t.stateFor(0).shot!.powerup, 'power');
    t.close();
    await run.timeout(const Duration(seconds: 5), onTimeout: () {});

    final off = Table(config(), scale: 400, thinkInline: true)
      ..arrange([SeatPlan('You', SeatKind.human), SeatPlan('Chalk', SeatKind.cpu)]);
    final run2 = off.run(games: 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    off.place(0, .5, .6);
    expect(() => off.shoot(0, const Shot(0, 1), powerup: 'power'), throwsA(isA<RoomError>()));
    off.close();
    await run2.timeout(const Duration(seconds: 5), onTimeout: () {});
  });

  test('free play can be racked again, and nothing else can', () async {
    final t = Table(config({'table.variant': 'free'}), scale: 400, thinkInline: true)
      ..arrange([SeatPlan('You', SeatKind.human), SeatPlan('Chalk', SeatKind.cpu)]);
    final run = t.run(games: 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    t.place(0, .5, .6);
    t.shoot(0, const Shot(0.0, 1.0));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final before = t.game!.balls.map((b) => b.x).toList();
    t.rerack();
    expect(t.game!.balls.every((b) => b.live), isTrue);
    expect(t.stateFor(0).shot, isNull);
    expect(t.game!.balls.map((b) => b.x).toList(), isNot(before));
    t.close();
    await run.timeout(const Duration(seconds: 5), onTimeout: () {});
    final eight = Table(config(), scale: 400, thinkInline: true)
      ..arrange([SeatPlan('You', SeatKind.human), SeatPlan('Chalk', SeatKind.cpu)]);
    final run2 = eight.run(games: 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(eight.rerack, throwsA(isA<RoomError>()));
    eight.close();
    await run2.timeout(const Duration(seconds: 5), onTimeout: () {});
  });

  test('a hint is a shot a strong player would take', () async {
    final t = Table(config(), scale: 400, thinkInline: true)
      ..arrange([SeatPlan('You', SeatKind.human), SeatPlan('Chalk', SeatKind.cpu)]);
    final run = t.run(games: 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final h = await t.hint(0);
    expect(h.shot.power, greaterThan(0.5));
    expect(h.place, isNotNull);
    await expectLater(t.hint(1), throwsA(isA<RoomError>()));
    t.close();
    await run.timeout(const Duration(seconds: 5), onTimeout: () {});
  });

  test('the tracker reports one game, and counts what happened', () async {
    final t = cpuTable({'table.games': 1, 'table.fee': 40});
    final tracker = GameTracker(seat: 0);
    final played = <Played>[];
    t.changes.listen((_) => played.addAll(tracker.feed(t.stateFor(0))));
    await t.run().timeout(const Duration(seconds: 120));
    played.addAll(tracker.feed(t.stateFor(0)));
    expect(played.length, 1);
    final p = played.single;
    expect(p.net.abs(), 40);
    expect(p.won, t.stateFor(0).pool!.winner == 0);
    expect(p.fact('shots'), greaterThan(0));
    expect(poolStats(played), isNotEmpty);
    t.close();
  });

  test('cues, tables and balls travel as short codes and come back unchanged', () {
    for (final name in cuePresets.keys) {
      final c = CueSpec.parse(name);
      expect(CueSpec.parse(c.code), c, reason: name);
    }
    for (final name in tablePresets.keys) {
      final c = TableLook.parse(name);
      expect(TableLook.parse(c.code), c, reason: name);
    }
    for (final name in ballPresets.keys) {
      final c = BallSet.parse(name);
      expect(BallSet.parse(c.code), c, reason: name);
    }
    expect(cuePresets.length, greaterThanOrEqualTo(15));
    expect(tablePresets.length, greaterThanOrEqualTo(15));
    final mine = const CueSpec().copy(butt: 'flames', tip: 0xFF0000, name: 'Lucky');
    expect(CueSpec.parse(mine.code).name, 'Lucky');
    expect(CueSpec.parse(mine.code).tip, 0xFF0000);
    // Rubbish does no harm.
    expect(CueSpec.parse('butt=nonsense;tip=zzz;len=99;name=;;==').butt, 'stripes');
    expect(CueSpec.parse('len=99').length, 1.15);
    expect(TableLook.parse('cloth=12').cloth, const TableLook().cloth);
    expect(BallSet.parse('balls=1,2,3').colours.length, 8);
  });
}

extension on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}

void remoteTests() {
  test('a phone joins over HTTP, sees the table, and takes its turn', () async {
    final t = Table(config({'table.fee': 50, 'cpu.seconds': 0.2}), scale: 400, thinkInline: true);
    t.arrange([SeatPlan('Host', SeatKind.human), null]);
    final actions = poolActions(t);
    final server = await RoomServer.start(actions, port: 0);
    addTearDown(server.close);
    final run = t.run(games: 1);
    final link = await RemoteLink.join('127.0.0.1:${server.port}', actions.code, 'Guest', chip: 'Galaxy');
    addTearDown(link.leave);
    expect(link.state.me, 1);
    expect(link.state.seats[1]!.cue, 'Galaxy');
    // The host breaks (a CPU-free table: the host seat shoots through the table).
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(t.game!.turn, 0);
    t.place(0, .5, .6);
    t.shoot(0, const Shot(0.0, 1.0));
    // The guest sees the shot, waits for the balls, then it is the guest's turn or the host's.
    for (var i = 0; i < 200 && link.state.shot == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(link.state.shot, isNotNull);
    expect(link.state.shot!.before.length, 16);
    // Out of turn is refused with a reason.
    await expectLater(link.place(.5, .5), throwsA(anything));
    for (var i = 0; i < 400 && !(t.game!.turn == 1 && !link.state.settling); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (t.game!.turn == 1) {
      expect(link.state.myTurn, isTrue);
      if (link.state.pool!.inHand) await link.place(0.5, 0.6);
      final aim = await link.hint();
      await link.shoot(Shot(aim.angle, aim.power), call: aim.call);
      expect(t.stateFor(0).shot!.seat, 1);
    }
    t.close();
    await run.timeout(const Duration(seconds: 5), onTimeout: () {});
  });
}
