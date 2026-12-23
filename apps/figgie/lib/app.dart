import 'dart:async';
import 'dart:io';

import 'package:figgie_room/figgie_room.dart';
import 'package:material_ui/material_ui.dart' show Widget;
import 'package:table_kit/table_kit.dart';

import 'pages/help_page.dart';
import 'pages/lessons.dart';
import 'pages/report_page.dart';
import 'pages/table_page.dart';

String lengthOf(int seconds) => seconds < 120
    ? '$seconds seconds'
    : seconds % 60 == 0
        ? '${seconds ~/ 60} minutes'
        : '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')} minutes';

/// The Figgie app: the shared shell and lobby, around a Figgie market.
class App extends GameShell<Game> {
  App(Directory? dir) : super(figgieSchema, dir);

  static Future<App> launch() async {
    final app = App(await Shell.folder());
    await app.load();
    return app;
  }

  @override
  Map<String, String> get icons => const {
        'suits': 'Night',
        'paper': 'Paper',
        'felt': 'Card club',
        'dusk': 'Dusk',
      };

  @override
  List<SoundEvent> get soundEvents => figgieSounds;

  @override
  String get gameTitle => 'Market Suits';
  @override
  String get gameLine =>
      '${config['table.play'] == 'turns' ? 'Taking turns, ${config.get<int>('table.laps')} times round' : 'Rounds of ${lengthOf(config.get('table.seconds'))}'}, '
      '$seatCount players, '
      'ante ${commas(config.rules.ante)}';
  @override
  (String, String) cpuStyle(Map<String, Object?> own) {
    final t = config.traderFor(own).trader;
    return (t.label, t.doc);
  }

  @override
  Map<String, Object?> makeCpu(int seed, String level) =>
      madeFiggieCpu(seed, level);

  @override
  List<QuickRow> get quick {
    QuickRow pick(String label, String key, List<(String, Object)> options) =>
        QuickRow(label, [
          for (final (name, v) in options)
            (name, config[key] == v, () => set(key, v)),
          // A value of the player's own belongs in the row too.
          if (config[key] case final int own when !options.any((o) => o.$2 == own))
            (commas(own), true, () {}),
        ]);
    return [
      pick('Trading', 'table.play',
          const [('All at once', 'live'), ('Taking turns', 'turns')]),
      if (config['table.play'] == 'turns')
        pick('Laps', 'table.laps',
            const [('4', 4), ('6', 6), ('8', 8), ('12', 12), ('20', 20)])
      else
        pick('Round', 'table.seconds', const [
          ('1 min', 60), ('2 min', 120), ('4 min', 240), ('8 min', 480) //
        ]),
      pick('Buy-in', 'table.cash',
          const [('200', 200), ('350', 350), ('700', 700), ('1,400', 1400)]),
      pick('Rounds', 'table.rounds',
          const [('No limit', 0), ('1', 1), ('3', 3), ('5', 5), ('10', 10)]),
    ];
  }

  @override
  int get minSeats => 4;
  @override
  int get maxSeats => 5;
  @override
  List<String> get setupKeys => const [
        'table.seats', 'table.seconds', 'table.cash', 'table.pot' //
      ];
  @override
  String get standard => 'The official game: four players, four minutes.';
  @override
  String? get setupNote => 'The ante is ${commas(config.rules.ante)} each.';
  @override
  List<(String, Widget Function())> get extras =>
      [('Rulebook', rulebook)];

  Widget rulebook() => HelpPage(config.rules, config.get('table.seconds'));

  @override
  int get buyIn => config.get('table.cash');
  @override
  MoreStats get moreStats => figgieStats;
  @override
  StatWords get statWords => const StatWords(hand: 'round', unit: 'ante');

  @override
  List<Lesson> get lessons => figgieLessons();

  @override
  Widget sessionHands(Session x) => SessionRounds(roundsOf(x.id));

  /// The rounds of a session as this player saw them, oldest first.
  List<RoundReport> roundsOf(String session) => [
        for (final j in archive.read(session)) ?_read(j)
      ];
  static RoundReport? _read(Map<String, Object?> j) {
    try {
      return RoundReport.fromJson(j);
    } on Object {
      return null; // Written by another version.
    }
  }

  @override
  Game open() {
    final t = Table(config, attended: true);
    return Game(LocalLink(t, 0), table: t);
  }

  @override
  Future<Game> connect(String address, String code) async => Game(
      await RemoteLink.join(address, code, config.get('play.name'),
          avatar: '${avatarOf(0)}', chip: '${chipOf(0)}'));
  @override
  RoomActions actionsFor(Game g) => figgieActions(g.table!);
  @override
  String? get notReady => (game?.table?.full ?? false)
      ? null
      : 'Every chair has to be filled before a round can start';
  @override
  void begin(Game g) => unawaited(g.table!.run());
  @override
  Widget tablePage(Game g) => TablePage(this, g);
}

class Game extends Hosted {
  Game(this.link, {this.table});
  final TableLink link;
  @override
  final Table? table;

  /// Rounds played since sitting down, for looking back.
  final RoundHistory history = RoundHistory();
  /// The host's own seat, so sharing the device keeps one person's results.
  late final _tracker = RoundTracker(seat: table == null ? null : 0);

  @override
  Stream<void> get news => link.states;
  @override
  (int, int)? get stake {
    final t = table;
    if (t != null) return (t.config.get('table.cash'), t.config.rules.ante);
    final v = link.state.view, me = link.state.me;
    return v == null || me < 0 ? null : (v.startCash[me], v.rules.ante);
  }

  @override
  List<Played> score() {
    return _tracker.feed(link.state);
  }

  @override
  List<Played> scoreOut() => _tracker.quit();

  final RoundHistory _book = RoundHistory();
  int _kept = 0;

  @override
  List<Map<String, Object?>> records() {
    _book.see(link.state);
    final last = _book.rounds.lastOrNull;
    if (last == null || last.number == _kept) return const [];
    _kept = last.number;
    return [last.toJson()];
  }
  @override
  Future<void> leave() => link.leave();
}
