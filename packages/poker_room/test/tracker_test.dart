import 'dart:async';

import 'package:game_config/game_config.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:test/test.dart';

Config cfg(Map<String, Object?> user) => Config(pokerSchema, user: {
      'motion.speed': 20.0,
      'cpu.brain': 'random',
      'table.seed': 4,
      ...user,
    });

/// A frozen table around [h], as [me] sees it.
TableState stateOf(Hand h, List<HandEvent> log,
        {int me = 0, int number = 1, bool? settled}) =>
    TableState(
        version: 1,
        phase: h.over ? Phase.between : Phase.playing,
        handNumber: number,
        me: me,
        seats: [
          for (final s in h.seats) SeatInfo('x', SeatKind.human, s.stack, '')
        ],
        view: HandView.of(h, me),
        log: log,
        turn: 1,
        boardShown: h.board.length,
        settled: settled ?? h.over,
        paused: false);

/// Plays [acts] from a fixed deal and returns the last table.
(Hand, List<HandEvent>) play(List<int> stacks, int button, List<Act> acts,
    {String deck = '', Rules? rules}) {
  final first = parseCards(deck);
  final step = Hand.start(rules ?? const Rules(smallBlind: 5, bigBlind: 10),
      stacks, button, [...first, ...fullDeck().where((c) => !first.contains(c))]);
  var h = step.hand;
  final log = [...step.events];
  for (final a in acts) {
    final s = h.apply(a);
    h = s.hand;
    log.addAll(s.events);
  }
  return (h, log);
}

const call = Act.call(), fold = Act.fold(), check = Act.check();

void main() {
  test('a hand read by hand: raise, reraise, call, showdown', () {
    // Button 0, small 1, big 2, first to act 3. Dealt from the small blind:
    // seat 1 AA, seat 2 72, seat 3 KK, seat 0 Q9.
    final (h, log) = play([1000, 1000, 1000, 1000], 0, [
      Act.raiseTo(30), fold, Act.raiseTo(90), fold, call, // Pre-flop.
      Act.raiseTo(100), call, check, check, check, check,
    ], deck: 'As7dKsQd Ah2cKh9c 3d4h8s Jc5s');
    expect(h.over, isTrue);
    final a = playedOf(stateOf(h, log), 1, at: DateTime(2026));
    expect((a.net, a.risked, a.pot, a.won), (200, 190, 390, true));
    expect(a.stack, 1200);
    expect(a.facts, {
      'pos': Position.small.index, 'vpip': 1, 'pfr': 1, 'threeBetSpot': 1, //
      'threeBet': 1, 'sawFlop': 1, 'betsRaises': 2, 'showdown': 1, 'wonShowdown': 1,
    });
    final k = playedOf(stateOf(h, log), 3, at: DateTime(2026));
    expect((k.net, k.won), (-190, false));
    expect(k.facts, {
      'pos': Position.late.index, 'vpip': 1, 'pfr': 1, 'sawFlop': 1, //
      'betsRaises': 1, 'calls': 2, 'showdown': 1,
    });
    final big = playedOf(stateOf(h, log), 2, at: DateTime(2026));
    expect((big.net, big.facts['vpip'], big.facts['sawFlop'], big.facts['folds']),
        (-10, null, null, 1));
    final button = playedOf(stateOf(h, log), 0, at: DateTime(2026));
    expect((button.net, button.risked, button.facts['pos']), (0, 0, 3));
  });

  test('a shove nobody calls is returned and still counts as all in', () {
    final (h, log) = play([500, 1000], 0, [Act.raiseTo(500), fold]);
    final a = playedOf(stateOf(h, log), 0, at: DateTime(2026));
    expect((a.net, a.risked, a.facts['allIn']), (10, 10, 1));
    expect(a.facts['showdown'], isNull);
    expect(a.facts['pos'], Position.button.index);
  });

  test('positions round a full table', () {
    final (h, _) = play(List.filled(9, 1000), 2, []);
    expect([for (var i = 0; i < 9; i++) positionOf(HandView.of(h, 0), (2 + i) % 9)], [
      Position.button, Position.small, Position.big, //
      Position.early, Position.early, Position.early, Position.middle, Position.middle,
      Position.late,
    ]);
  });

  test('leaving mid-hand gives up the chips in it, once', () {
    final t = HandTracker(seat: 0);
    final (h, log) = play([1000, 1000], 0, [Act.raiseTo(40)]);
    expect(t.feed(stateOf(h, log)), isEmpty);
    final p = t.quit().single;
    expect((p.net, p.stack, p.won, p.facts['left']), (-40, 960, false, 1));
    expect(t.quit(), isEmpty);
    // Leaving while a decided pot is still being pushed keeps the win.
    final u = HandTracker();
    final (o, log2) = play([1000, 1000], 0, [Act.raiseTo(40), fold]);
    u.feed(stateOf(o, log2, settled: false));
    expect(u.quit().single.net, 10);
  });

  for (final (name, settings) in [
    ('rebuys', {'table.rebuy': 'auto', 'table.stack': 60}),
    ('stacks reset every hand', {'table.topUp': true}),
  ]) {
    test('the ledger matches the table with $name', () async {
      final t = Table(cfg({'table.seats': 4, ...settings}), thinkInline: true);
      final full = t.config.get<int>('table.stack');
      for (var i = 0; i < 4; i++) {
        t.sit(SeatPlan('$i', SeatKind.cpu));
      }
      final tracker = HandTracker(seat: 0), l = Ledger();
      final s = l.buyIn(full, game: 'Poker', unit: 10);
      // Seen by a different player each time, as on a shared device.
      var k = 0;
      t.changes.listen((_) {
        for (final p in tracker.feed(t.stateFor(k++ % 5 - 1))) {
          l.record(s.id, p);
        }
      });
      await t.run(hands: 150);
      await Future<void>.delayed(Duration.zero);
      expect(l.plays.length, 150);
      expect([for (final p in l.plays) p.net],
          [for (final h in t.history) (h['net'] as List)[0]]);
      expect(l.plays.fold(0, (a, p) => a + p.net), s.profit);
      expect(s.stack, t.stateFor(0).seats[0]!.stack);
      expect(l.worth, 10000 + l.topUps + s.profit);
      expect(l.plays.where((p) => p.unseen), isEmpty);
      final rows = pokerStats(l.plays);
      expect(rows.map((g) => g.title), ['How you play', 'By position']);
      t.close();
    });
  }

  test('a guest who misses hands still ends with the right total', () async {
    final t = Table(cfg({'table.seats': 3, 'table.stack': 5000}), thinkInline: true);
    for (var i = 0; i < 3; i++) {
      t.sit(SeatPlan('$i', SeatKind.cpu));
    }
    final tracker = HandTracker(), l = Ledger();
    final s = l.buyIn(5000, game: 'Poker', unit: 10);
    var k = 0;
    t.changes.listen((_) {
      if (k++ % 23 != 0) return; // Most states never arrive.
      for (final p in tracker.feed(TableState.fromJson(t.stateFor(1).toJson()))) {
        l.record(s.id, p);
      }
    });
    await t.run(hands: 60);
    await Future<void>.delayed(Duration.zero);
    for (final p in tracker.feed(t.stateFor(1))) {
      l.record(s.id, p);
    }
    expect(l.plays.where((p) => p.unseen), isNotEmpty);
    expect(s.stack, t.stateFor(1).seats[1]!.stack);
    expect(l.plays.fold(0, (a, p) => a + p.net), s.profit);
    if (s.bought == 5000) expect(s.profit, s.stack - 5000);
    t.close();
  });
}
