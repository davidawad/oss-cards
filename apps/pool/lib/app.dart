import 'dart:async';
import 'dart:io';

import 'package:game_config/game_config.dart' show Config;
import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart' show BuildContext, Widget;
import 'package:pool_core/pool_core.dart' show Variant;
import 'package:pool_room/pool_room.dart';
import 'package:table_kit/table_kit.dart';

import 'paint/cue.dart';
import 'pages/locker.dart';
import 'pages/lessons.dart';
import 'pages/rulebook.dart';
import 'pages/session_games.dart';
import 'pages/table_page.dart';

/// The cue a player brings: chosen in the locker, carried by their seat.
class CueGear extends Gear {
  const CueGear();
  @override
  String get label => 'Cue';
  @override
  String get key => 'look.cue';
  @override
  String made(int crew, int i) {
    final names = cuePresets.keys.toList();
    return names[(crew * 7 + i * 5) % names.length];
  }

  @override
  Widget face(String code, double size) => CueBadge(CueSpec.parse(code), size: size);
  @override
  Future<void> edit(BuildContext context, String code, void Function(String) to) =>
      openCueEditor(context, code, to);
}

/// OSS Pool: the shared shell and lobby, around a pool table.
class App extends GameShell<Game> {
  App(Directory? dir) : super(poolSchema, dir);

  static Future<App> launch() async {
    final app = App(await Shell.folder());
    await app.load();
    return app;
  }

  @override
  Gear get gear => const CueGear();

  @override
  Map<String, String> get icons =>
      const {'eight': 'Night', 'chalk': 'Chalk', 'felt': 'Felt', 'neon': 'Neon'};

  @override
  List<SoundEvent> get soundEvents => poolSounds;

  @override
  String get gameTitle => config.variant.label;

  @override
  String get gameLine {
    final c = config, fee = c.get<int>('table.fee');
    return '${c.variant.label}, ${c.get<String>('table.size')} foot table'
        '${fee == 0 ? '' : ', ${commas(fee)} a game'}'
        '${c.get<bool>('table.powerups') ? ', powerups' : ''}';
  }

  @override
  (String, String) cpuStyle(Map<String, Object?> own) {
    final s = config.skillFor(own);
    final label = s.aim < .25
        ? 'Sharp'
        : s.aim < .7
            ? 'Steady'
            : s.aim < 1.6
                ? 'Casual'
                : 'Learner';
    final miss = s.aim < .05 ? 'almost never off line' : 'about ${s.aim.toStringAsFixed(1)} degrees off a third of the time';
    return (label, '${s.position > .5 ? 'plays for the next shot, ' : 'takes what is there, '}$miss, '
        'looks at ${s.care} shots');
  }

  @override
  Map<String, Object?> makeCpu(int seed, String level) => madePoolCpu(seed, level);

  @override
  List<QuickRow> get quick {
    QuickRow pick(String label, String key, List<(String, Object)> options) => QuickRow(label, [
          for (final (name, v) in options) (name, config[key] == v, () => set(key, v)),
        ]);
    return [
      pick('Game', 'table.variant',
          const [('Eight ball', 'eight'), ('Nine ball', 'nine'), ('Free play', 'free')]),
      pick('Table', 'table.size', const [('7 foot', '7'), ('8 foot', '8'), ('9 foot', '9')]),
      pick('Pockets', 'table.pockets',
          const [('Roomy', 1.25), ('Regular', 1.0), ('Tight', 0.9)]),
      pick('Stake', 'table.fee', const [('Friendly', 0), ('50', 50), ('200', 200), ('1,000', 1000)]),
      pick('Powerups', 'table.powerups', const [('Off', false), ('On', true)]),
    ];
  }

  @override
  int get minSeats => 2;
  @override
  int get maxSeats => 2;
  @override
  bool get canShare => true;
  @override
  List<String> get setupKeys => const [
        'table.variant', 'table.size', 'table.pockets', 'table.callEight', //
        'table.hand', 'table.fee', 'table.games', 'table.powerups'
      ];
  @override
  String get standard => 'Eight ball on a nine foot table, call the eight.';
  @override
  String? get setupNote => config.variant == Variant.free
      ? 'Free play has no rules and no winner: just a table.'
      : null;
  @override
  List<(String, Widget Function())> get extras => [
        ('Locker', () => LockerPage(this)),
        ('Rulebook', rulebook),
      ];

  Widget rulebook() => PoolRulebook(config);

  @override
  int get buyIn => config.get('table.cash');
  @override
  MoreStats get moreStats => poolStats;
  @override
  StatWords get statWords => const StatWords(hand: 'game', unit: 'stake');
  @override
  List<Lesson> get lessons => poolLessons();

  @override
  Widget sessionHands(Session x) => SessionGames(archive.read(x.id));

  CueSpec get cue => CueSpec.parse(config.get('look.cue'));
  TableLook get tableLook => TableLook.parse(config.get('look.felt'));
  BallSet get ballSet => BallSet.parse(config.get('look.balls'));

  @override
  Game open() {
    final t = Table(config, attended: true);
    return Game(LocalLink(t, 0), table: t);
  }

  @override
  Future<Game> connect(String address, String code) async => Game(
      await RemoteLink.join(address, code, config.get('play.name'),
          avatar: '${avatarOf(0)}', chip: gearOf(0)));
  @override
  RoomActions actionsFor(Game g) => poolActions(g.table!);
  @override
  void playHere(Game g, List<int> seats) => (g.link as LocalLink).seats = seats;

  @override
  String? get notReady => (game?.table?.full ?? false)
      ? null
      : 'Every chair has to be filled before a game can start';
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

  /// Nothing to keep beyond the ledger: pool has no hidden hands to review.
  final history = _NoHistory();
  late final _tracker = GameTracker(seat: table == null ? null : 0);
  int _kept = 0;

  @override
  Stream<void> get news => link.states;

  @override
  (int, int)? get stake {
    final t = table;
    if (t != null) {
      final fee = t.config.get<int>('table.fee');
      return (t.config.get('table.cash'), fee == 0 ? 1 : fee);
    }
    final s = link.state;
    if (s.me < 0) return null;
    return (s.seats[s.me]?.cash ?? 0, s.fee == 0 ? 1 : s.fee);
  }

  @override
  List<Played> score() => _tracker.feed(link.state);
  @override
  List<Played> scoreOut() => _tracker.quit();

  @override
  List<Map<String, Object?>> records() {
    final t = table;
    if (t == null) return const [];
    final h = t.history;
    if (h.length <= _kept) return const [];
    final out = h.skip(_kept).toList();
    _kept = h.length;
    return out;
  }

  @override
  Future<void> leave() => link.leave();
}

/// A look at this config's chosen looks, for painters that have no [App].
extension LooksOf on Config {
  CueSpec get cue => CueSpec.parse(get('look.cue'));
  TableLook get tableLook => TableLook.parse(get('look.felt'));
  BallSet get ballSet => BallSet.parse(get('look.balls'));
}

class _NoHistory {
  void see(TableState s) {}
}
