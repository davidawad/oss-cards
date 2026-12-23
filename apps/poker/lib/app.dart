import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show Widget;
import 'package:poker_ai/poker_ai.dart' show Brain;
import 'package:poker_core/poker_core.dart' show Act, Variant;
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import 'charts/charts_page.dart';
import 'pages/hand_report.dart';
import 'pages/lessons.dart';
import 'pages/rulebook.dart';
import 'pages/table_page.dart';

/// The poker app: the shared shell and lobby, around a poker table.
class App extends GameShell<Game> {
  App(Directory? dir) : super(pokerSchema, dir);

  static Future<App> launch() async {
    final app = App(await Shell.folder());
    await app.load();
    return app;
  }

  @override
  Map<String, String> get icons => const {
        'spade': 'Spade',
        'heart': 'Heart',
        'diamond': 'Diamond',
        'club': 'Club',
      };

  @override
  List<SoundEvent> get soundEvents => pokerSounds;

  @override
  List<String> get lookKeysHere =>
      const ['look.chips', 'look.mess', 'look.stacks', 'look.deck'];

  @override
  String get gameTitle => config.variant.label;
  @override
  String get gameLine {
    final r = config.rules();
    return '${r.betting.label}, ${commas(r.smallBlind)} / ${commas(r.bigBlind)}, '
        '${commas(config.get('table.stack'))} chips, $seatCount players';
  }

  @override
  (String, String) cpuStyle(Map<String, Object?> own) {
    final b = config.brainFor(own);
    if (b.brain != Brain.character) return (b.brain.label, b.brain.doc);
    final hands = b.looseness > .58 ? 'Loose' : b.looseness < .42 ? 'Tight' : 'Steady';
    final push = b.aggression > .58
        ? 'aggressive'
        : b.aggression < .42
            ? 'passive'
            : 'calm';
    return (
      '$hands and $push${b.bluffing > .45 ? ', bluffs' : ''}',
      b.brain.doc
    );
  }

  @override
  Map<String, Object?> makeCpu(int seed, String level) =>
      madePokerCpu(seed, level);

  @override
  List<QuickRow> get quick {
    final big = config.get<int>('table.bigBlind');
    QuickRow pick(String label, String key, List<(String, Object)> options) =>
        QuickRow(label, [
          for (final (name, v) in options)
            (name, config[key] == v, () => set(key, v)),
          // A value of the player's own belongs in the row too.
          if (config[key] case final int own when !options.any((o) => o.$2 == own))
            (commas(own), true, () {}),
        ]);
    return [
      pick('Cards each', 'table.variant', [
        for (final v in Variant.values) ('${v.holeCards}  ${v.label}', v.name)
      ]),
      pick('Buy-in', 'table.stack', [
        for (final n in const [20, 50, 100, 200]) (commas(n * big), n * big)
      ]),
      pick('Hands', 'table.hands', const [
        ('No limit', 0), ('10', 10), ('25', 25), ('50', 50), ('100', 100) //
      ]),
    ];
  }

  @override
  int get minSeats => 2;
  @override
  int get maxSeats => config.variant.maxSeats;
  @override
  bool get canShare => true;
  @override
  List<String> get setupKeys => const [
        'table.variant', 'table.betting', 'table.seats', 'table.stack', //
        'table.smallBlind', 'table.bigBlind', 'table.rebuy',
      ];
  @override
  String get standard => 'Six seats, steady blinds.';
  @override
  String? get setupNote => config.get<int>('table.seats') > maxSeats
      ? '${config.variant.label} seats $maxSeats at most.'
      : null;

  @override
  List<(String, Widget Function())> get extras =>
      [
        ('Rulebook', () => PokerRulebook(config.rules(), config)),
        ('Charts', () => ChartsPage(this)),
      ];

  @override
  int get buyIn => config.get('table.stack');
  @override
  MoreStats get moreStats => pokerStats;

  @override
  List<Lesson> get lessons => pokerLessons();

  @override
  Widget sessionHands(Session x) => SessionHands(this, x.id);

  /// The hands of a session as this player saw them, oldest first.
  List<TableState> handsOf(String session) => [
        for (final j in archive.read(session)) ?_read(j)
      ];
  static TableState? _read(Map<String, Object?> j) {
    try {
      final s = TableState.fromJson(j);
      return s.view == null ? null : s;
    } on Object {
      return null; // Written by another version.
    }
  }

  @override
  Game open() {
    final t = Table(config, attended: true);
    return Game(LocalLink(t, [0]), table: t);
  }

  @override
  Future<Game> connect(String address, String code) async => Game(
      await RemoteLink.join(address, code, config.get('play.name'),
          avatar: '${avatarOf(0)}', chip: '${chipOf(0)}'));
  @override
  RoomActions actionsFor(Game g) => pokerActions(g.table!);
  @override
  void playHere(Game g, List<int> seats) =>
      (g.link as LocalLink).seats = seats;

  @override
  String? get notReady => (game?.table?.seated ?? 0) < 2
      ? 'Waiting for a second player'
      : null;

  /// Deals until the game ends.
  @override
  void begin(Game g) => unawaited(g.table!.run());
  @override
  Widget tablePage(Game g) => TablePage(this, g);
}

class Game extends Hosted {
  Game(this.link, {this.table});

  /// Finished hands to look through, with no game behind them.
  Game.past(List<TableState> hands, TableState now)
      : link = _PastLink(now),
        table = null {
    history.hands.addAll(hands);
  }
  bool get past => link is _PastLink;

  final TableLink link;
  @override
  final Table? table;

  /// Hands played since sitting down, for looking back.
  final HandHistory history = HandHistory();
  /// The host's own seat, so sharing the device keeps one person's results.
  late final _tracker = HandTracker(seat: table == null ? null : 0);

  @override
  Stream<void> get news => link.states;
  @override
  (int, int)? get stake {
    final t = table;
    if (t != null) {
      return (t.config.get('table.stack'), t.config.rules().bigBlind);
    }
    final s = link.state, v = s?.view;
    if (s == null || v == null || s.me < 0) return null;
    final x = v.seats[s.me];
    return (x.stack + x.committed - v.payouts[s.me], v.rules.bigBlind);
  }

  @override
  List<Played> score() {
    final s = link.state;
    return s == null ? const [] : _tracker.feed(s);
  }

  @override
  List<Played> scoreOut() => _tracker.quit();

  int _kept = 0;
  TableState? _last;

  /// A hand is kept once the table has moved past it, or when it stands
  /// finished, so every pot is in it.
  @override
  List<Map<String, Object?>> records() {
    final s = link.state, out = <Map<String, Object?>>[];
    void keep(TableState? h) {
      if (h != null && h.settled && h.handNumber > _kept) {
        _kept = h.handNumber;
        out.add(h.toJson());
      }
    }

    if (s == null) return out;
    if (_last != null && _last!.handNumber != s.handNumber) keep(_last);
    if (s.phase == Phase.between || s.phase == Phase.finished) keep(s);
    _last = s;
    return out;
  }
  @override
  Future<void> leave() => link.leave();
}

/// Stands in for a table when only the past is on show.
class _PastLink extends TableLink {
  _PastLink(this.state);
  @override
  final TableState state;
  @override
  Stream<TableState> get states => const Stream.empty();
  @override
  Future<void> act(Act act) async {}
  @override
  Future<void> say(String text) async {}
  @override
  Future<void> leave() async {}
}
