import 'dart:async';
import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart' hide Key;

import 'archive.dart';
import 'avatar.dart';
import 'bits.dart';
import 'chips.dart';
import 'doors.dart';
import 'ledger_store.dart';
import 'looks.dart';
import 'presets.dart';
import 'settings_page.dart';
import 'shell.dart';
import 'skin.dart';
import 'stats_page.dart';
import 'themes_page.dart';
import 'tutorial.dart';

/// One line of choices on the lobby: label, options, and which is on.
class QuickRow {
  const QuickRow(this.label, this.options);
  final String label;
  final List<(String, bool, VoidCallback)> options;
}

/// A game this device is in, as host or guest.
abstract class Hosted {
  /// Set when this device hosts.
  OpenTable? get table;
  final Doors doors = Doors();
  Future<void> leave();

  /// Fires whenever there is something new to see at the table.
  Stream<void> get news;

  /// What this player bought in for and the unit results are measured in, or
  /// null until that is known.
  (int, int)? get stake;

  /// Hands finished since the last call, and the one cut short by leaving.
  List<Played> score();
  List<Played> scoreOut();

  /// Hands finished since the last call, in full, for the archive.
  List<Map<String, Object?>> records();

  /// This sitting in the ledger, once bought in.
  String? sitting;
  StreamSubscription<void>? _watch;

  Future<void> close() async {
    unawaited(_watch?.cancel());
    await doors.close();
    await leave();
  }
}

/// The shell of a game played around a table: the saved line-up, the lobby
/// before the first deal, and the game in progress.
abstract class GameShell<G extends Hosted> extends Shell {
  GameShell(super.schema, super.dir, {this.chairs = const {}})
      : store = LedgerStore.open(dir),
        archive = HandArchive(dir) {
    store.addListener(notifyListeners);
  }

  /// This player's chips and every hand they have played.
  final LedgerStore store;

  /// Every hand in full, by session.
  final HandArchive archive;

  /// The hands of a session, for its page.
  Widget sessionHands(Session x);
  MoreStats get moreStats;
  StatWords get statWords => const StatWords();
  bool get banked => config.get<bool>('play.bank');

  /// What it costs to sit down.
  int get buyIn;

  /// Chips missing for the buy-in; 0 when there are enough.
  int get short => banked ? max(0, buyIn - store.ledger.balance) : 0;

  void _follow(G g) {
    g._watch = g.news.listen((_) => _score(g));
    _score(g);
  }

  void _score(G g) {
    if (!banked && g.sitting == null) return;
    final plays = g.score();
    if (g.sitting == null) {
      final stake = g.stake;
      if (stake == null) return;
      final t = g.table;
      final seats = [
        if (t != null)
          for (var i = 0; i < t.chairs; i++) t.planOf(i)
      ].nonNulls;
      final cpus = seats.where((p) => p.kind == SeatKind.cpu).length;
      g.sitting = store.ledger
          .buyIn(stake.$1,
              game: gameTitle,
              unit: stake.$2,
              people: max(1, seats.length - cpus),
              cpus: cpus,
              lend: true)
          .id;
    }
    for (final p in plays) {
      store.ledger.record(g.sitting!, p);
    }
    for (final r in g.records()) {
      archive.add(g.sitting!, r);
    }
  }

  /// Leaves the table and takes the chips along. Returns the sitting when
  /// there is a result worth showing.
  Future<Session?> cashOut() async {
    final g = game, id = g?.sitting;
    if (g != null && id != null) {
      _score(g);
      for (final p in g.scoreOut()) {
        store.ledger.record(id, p);
      }
      store.ledger.cashOut(id);
    }
    await end();
    return id == null || store.ledger.playsOf(id).isEmpty
        ? null
        : store.ledger.session(id);
  }

  Widget statsPage() => StatsPage(
        ledger: store.ledger,
        changes: store,
        onTopUp: store.ledger.topUp,
        onReset: () {
          store.reset();
          archive.clear();
        },
        hands: sessionHands,
        current: game?.sitting,
        more: moreStats,
        words: statWords,
        problem: store.problem,
      );

  /// Everyone but this player, by seat number from 1.
  Map<int, Chair> chairs;
  G? game;

  String get gameTitle;

  /// The rules in a few words.
  String get gameLine;

  /// A CPU's style and what it does, under its own settings.
  (String, String) cpuStyle(Map<String, Object?> own);

  /// Settings for a CPU made up from a number at a difficulty level.
  Map<String, Object?> makeCpu(int seed, String level);

  /// Choices worth having on the lobby itself: a label and its options.
  List<QuickRow> get quick => const [];

  /// Everyone who has not been set by hand is made up from this number.
  int crew = 1;
  void shuffleCrew() {
    crew = Random().nextInt(1 << 30);
    apply(config);
  }
  int get minSeats;
  int get maxSeats;

  /// Whether two people can play on one device.
  bool get canShare => false;

  /// Settings shown first when changing the game, and what no preset means.
  List<String> get setupKeys;
  String get standard;
  String? get setupNote => null;

  /// Pages worth reaching from the start: label and page.
  List<(String, Widget Function())> get extras => const [];

  /// The tap-through introduction to this game.
  List<Lesson> get lessons;

  /// Whether the introduction has been taken or turned down.
  bool toured = false;
  void setToured() {
    toured = true;
    save();
    notifyListeners();
  }

  G open();
  Future<G> connect(String address, String code);
  RoomActions actionsFor(G g);

  /// Tells the game which seats are played on this device.
  void playHere(G g, List<int> seats) {}
  void begin(G g);

  /// Why the first hand cannot start yet, or null.
  String? get notReady;
  Widget tablePage(G g);

  int get seatCount => config.get<int>('table.seats').clamp(minSeats, maxSeats);

  Chair chair(int i) {
    final c = chairs[i] ?? const Chair();
    return c.kind == ChairKind.shared && !canShare
        ? c.copy(kind: ChairKind.cpu)
        : c;
  }

  String nameOf(int i) {
    final me = config.get<String>('play.name');
    if (i == 0) return me;
    final c = chair(i);
    if (c.name.isNotEmpty) return c.name;
    final style = config.get<String>('play.names');
    if (c.kind == ChairKind.shared || style == 'plain') return 'Player ${i + 1}';
    return madeUpNames(crew, style, i, taken: {
      me,
      for (final e in chairs.entries)
        if (e.value.name.isNotEmpty) e.value.name
    }).last;
  }

  AvatarSpec avatarOf(int i) {
    final name = nameOf(i);
    final own =
        i == 0 ? config.get<String>('play.avatar') : chair(i).avatar;
    final seed = seedOf(name) ^ crew;
    if (own.isNotEmpty) return AvatarSpec.parse(own, seed: seed);
    final faces = config.get<String>('look.faces');
    return AvatarSpec(
        switch (faces) {
          'mix' => Dice(seed).pick(const ['face', 'animal', 'robot']),
          'none' => 'face',
          _ => faces,
        },
        seed);
  }

  /// What players bring besides a face. Chips unless the game says otherwise.
  Gear get gear => const ChipGear();

  /// The code of what the player in chair [i] brings: their own if they have
  /// picked one, otherwise one made up.
  String gearOf(int i) {
    if (gear is ChipGear) return '${chipOf(i)}';
    final own = i == 0 ? config.get<String>(gear.key) : chair(i).chip;
    return own.isNotEmpty ? own : gear.made(crew, i);
  }

  ChipSpec chipOf(int i) {
    final own = i == 0 ? config.get<String>('play.chip') : chair(i).chip;
    final made = ChipSpec.made(crew + i * 977);
    if (own.isNotEmpty) return ChipSpec.parse(own, seed: crew + i);
    // Neighbours never share a colour.
    final (fill, ink) = ChipSpec.colours[(crew + i) % ChipSpec.colours.length];
    return made.copy(fill: fill, ink: ink);
  }

  /// What a CPU chair really plays with: made up for its level, then the
  /// table's settings, then its own.
  Map<String, Object?> cpuSettings(int i) {
    final own = chair(i).settings;
    final level = own['cpu.level'] ?? config['cpu.level'];
    final made = level == 'own'
        ? const <String, Object?>{}
        : makeCpu(crew + i * 7919, level as String);
    return {
      for (final e in made.entries)
        if (own.containsKey('cpu.level') ||
            config.explain(e.key).$2 == Origin.fallback)
          e.key: e.value,
      ...own,
    };
  }

  /// Gives every chair still waiting for someone to a CPU.
  void fillChairs() {
    chairs = {
      ...chairs,
      for (var i = 1; i < seatCount; i++)
        if (chair(i).open && !guestIn(i)) i: chair(i).copy(kind: ChairKind.cpu)
    };
    apply(config);
  }

  /// A chair with dials of its own is no longer any particular level.
  String levelOf(int i) => chair(i).settings.keys.any((k) => k != 'cpu.level')
      ? cpuLevels['own']!
      : cpuLevels[levelFor(crew + i * 7919,
      '${chair(i).settings['cpu.level'] ?? config['cpu.level']}')]!;

  List<SeatPlan?> get lineUp => [
        for (var i = 0; i < seatCount; i++)
          i == 0
              ? SeatPlan(nameOf(0), SeatKind.human,
                  avatar: '${avatarOf(0)}', chip: gearOf(0))
              : switch (chair(i).kind) {
                  ChairKind.open => null,
                  ChairKind.shared => SeatPlan(nameOf(i), SeatKind.human,
                      avatar: '${avatarOf(i)}', chip: gearOf(i)),
                  ChairKind.cpu => SeatPlan(nameOf(i), SeatKind.cpu,
                      settings: cpuSettings(i),
                      avatar: '${avatarOf(i)}',
                      chip: gearOf(i)),
                }
      ];

  @override
  void firstRun() => crew = Random().nextInt(1 << 30);

  @override
  Map<String, Object?> saveExtra() => {
        'crew': crew,
        'toured': toured,
        'chairs': {for (final e in chairs.entries) '${e.key}': e.value.toJson()},
      };

  @override
  void loadExtra(Map<String, Object?> json) {
    if (json['crew'] case final int n) crew = n;
    toured = json['toured'] == true;
    if (json['chairs'] case final Map<Object?, Object?> saved) {
      chairs = {
        for (final e in saved.entries)
          if (int.tryParse('${e.key}') case final int i)
            i: _clean(Chair.fromJson((e.value as Map).cast()))
      };
    }
  }

  Chair _clean(Chair c) => c.copy(settings: {
        for (final e in c.settings.entries)
          if (e.key.startsWith('cpu.') && schema.check({e.key: e.value}).isEmpty)
            e.key: e.value
      });

  void setChair(int i, Chair c) {
    // Opening a chair is the decision to let someone in; the switches for it
    // sit right there to turn back off.
    if (c.open && !chair(i).open) {
      config = config.set('agents.enabled', true).set('agents.lan', true);
    }
    if (!c.open && guestIn(i)) sendOff(i);
    chairs = {...chairs, i: c};
    apply(config);
  }

  void addChair() {
    if (seatCount < maxSeats) {
      chairs = {...chairs}..remove(seatCount);
      set('table.seats', seatCount + 1);
    }
  }

  /// Takes a chair away and closes the gap. Guests cannot be moved.
  void removeChair(int i) {
    if (seatCount <= minSeats) return;
    for (var k = i; k < seatCount; k++) {
      if (guestIn(k)) throw RoomError('${guestName(k)} is sitting further down');
    }
    chairs = {
      for (final e in chairs.entries)
        if (e.key != i) (e.key > i ? e.key - 1 : e.key): e.value
    };
    set('table.seats', seatCount - 1);
  }

  bool guestIn(int i) {
    final t = game?.table;
    return t != null &&
        i < t.chairs &&
        t.planOf(i)?.kind == SeatKind.remote;
  }

  String guestName(int i) => game!.table!.planOf(i)!.name;

  void sendOff(int i) {
    final g = game;
    g?.doors.actions?.forget(i);
    g?.table?.guestLeft(i);
  }

  @override
  void applied(Config c) {
    final g = game, t = g?.table;
    if (g == null || t == null) return;
    t.config = c;
    _seat(g);
    unawaited(_doors(g));
  }

  void _seat(G g) {
    final t = g.table!;
    if (t.started) return;
    final plans = lineUp;
    try {
      t.arrange(plans);
    } on RoomError {
      return; // A guest sits beyond the new end; the lobby says so.
    }
    playHere(g, [
      for (final (i, p) in plans.indexed)
        if (p?.kind == SeatKind.human) i
    ]);
  }

  Future<void> _doors(G g) async {
    await g.doors.follow(config, () => actionsFor(g));
    if (identical(g, game)) notifyListeners();
  }

  /// Opens a table for people to gather at. Nothing is dealt until [deal].
  Future<G> host() async {
    await end();
    final g = game = open();
    _seat(g);
    await _doors(g);
    notifyListeners();
    return g;
  }

  G deal() {
    final g = game!;
    begin(g);
    _follow(g);
    notifyListeners();
    return g;
  }

  Future<G> join(String address, String code) async {
    await end();
    final g = game = await connect(address, code);
    _follow(g);
    notifyListeners();
    return g;
  }

  Future<void> end() async {
    final g = game;
    game = null;
    await g?.close();
  }
}

/// Opens the introduction to the game.
Future<void> openTutorial(BuildContext context, GameShell app) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => TutorialPage(app.lessons, last: 'Done')));

/// Leaves the table from [context], showing how it went.
Future<void> leaveTable(BuildContext context, GameShell app) async {
  final x = await app.cashOut();
  if (!context.mounted) return;
  final nav = Navigator.of(context);
  if (x == null) return nav.pop();
  await nav.pushReplacement(_fade(Builder(
      builder: (c) => SessionSummary(
          session: x,
          plays: app.store.ledger.playsOf(x.id),
          more: app.moreStats,
          words: app.statWords,
          hands: app.sessionHands,
          onDone: () => Navigator.of(c).pop()))));
}

Route<void> _fade(Widget page) => PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a, child: child),
    );

/// The first screen: a picture, the game, and two ways in.
class GameHome extends StatefulWidget {
  const GameHome(this.app, {super.key, required this.picture});
  final GameShell app;
  final Widget picture;
  @override
  State<GameHome> createState() => _GameHomeState();
}

class _GameHomeState extends State<GameHome> {
  bool _busy = false;
  GameShell get app => widget.app;

  Future<void> _enter(Future<Widget> Function() start) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final page = await start();
      if (mounted) await Navigator.of(context).push(_fade(page));
    } on Object catch (e) {
      if (mounted) say(context, 'Could not open the table: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _go(Widget page) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _join() async {
    final to = await askWhere(context);
    if (to == null) return;
    await _enter(() async => app.tablePage(await app.join(to.$1, to.$2)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final s = context.skin;
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [
                          for (final (label, page) in app.extras)
                            TextButton(
                                onPressed: () => _go(page()),
                                child:
                                    Text(label, style: TextStyle(color: s.dim))),
                          TextButton(
                              onPressed: () => _go(app.statsPage()),
                              child: Text(
                                  app.banked
                                      ? commas(app.store.ledger.balance)
                                      : 'Results',
                                  semanticsLabel: app.banked
                                      ? 'Balance ${app.store.ledger.balance} chips, open results'
                                      : null,
                                  style: s.number.copyWith(color: s.accent))),
                              ]),
                            ),
                          ),
                          IconButton(
                              tooltip: 'Themes',
                              onPressed: () => _go(ThemesPage(app)),
                              icon: Icon(Icons.palette_outlined, color: s.dim)),
                          IconButton(
                              tooltip: 'Settings',
                              onPressed: () => _go(SettingsPage(app)),
                              icon: Icon(Icons.tune, color: s.dim)),
                        ]),
                        Expanded(child: Center(child: widget.picture)),
                        Text(app.gameTitle,
                            style: s.title.copyWith(fontSize: 34)),
                        const SizedBox(height: 6),
                        Text(app.gameLine,
                            style: TextStyle(color: s.dim, fontSize: 15)),
                        const SizedBox(height: 26),
                        if (!app.toured) ...[
                          Container(
                            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                            decoration: BoxDecoration(
                                color: s.surface,
                                borderRadius: BorderRadius.circular(s.radius)),
                            child: Row(children: [
                              const Expanded(child: Text('First time here?')),
                              TextButton(
                                  onPressed: app.setToured,
                                  child: Text('Skip',
                                      style: TextStyle(color: s.dim))),
                              TextButton(
                                  onPressed: () {
                                    app.setToured();
                                    openTutorial(context, app);
                                  },
                                  child: Text('Show me how',
                                      style: TextStyle(color: s.accent))),
                            ]),
                          ),
                          const SizedBox(height: 10),
                        ],
                        Pill('Play',
                            strong: true,
                            height: 60,
                            onTap: _busy
                                ? null
                                : () => _enter(() async {
                                      await app.host();
                                      return LobbyPage(app);
                                    })),
                        const SizedBox(height: 10),
                        Pill('Join a table',
                            height: 52, onTap: _busy ? null : _join),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

/// Everyone gathers here before the first deal: who is in each chair, how to
/// let others in, and the rules.
class LobbyPage extends StatefulWidget {
  const LobbyPage(this.app, {super.key});
  final GameShell app;
  @override
  State<LobbyPage> createState() => _LobbyPageState();
}

class _LobbyPageState extends State<LobbyPage> {
  GameShell get app => widget.app;
  late final StreamSubscription<int> _sub =
      app.game!.table!.changes.listen((_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _sub; // Starts listening: guests arrive without the app changing.
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  void _try(void Function() f) {
    try {
      f();
    } on RoomError catch (e) {
      say(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        onPopInvokedWithResult: (gone, _) {
          if (gone && !(app.game?.table?.started ?? true)) unawaited(app.end());
        },
        child: ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            final s = context.skin, g = app.game;
            if (g == null) return Scaffold(backgroundColor: s.bg);
            final wait = app.notReady ??
                (app.short > 0
                    ? 'You are ${commas(app.short)} chips short of the buy-in'
                    : null);
            final open = [
              for (var i = 1; i < app.seatCount; i++)
                if (app.chair(i).open) i
            ];
            return Scaffold(
              appBar: AppBar(
                backgroundColor: s.bg,
                title: Text('Who is playing',
                    style: s.title.copyWith(fontSize: 22)),
              ),
              body: SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(children: [
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                          children: [
                            _rules(s),
                            _labelled('Rules',
                                PresetBar(app, 'rules', ready: rulePacks(app)), s),
                            for (final q in [
                              ...app.quick,
                              QuickRow('Difficulty', [
                                for (final e in cpuLevels.entries)
                                  if (e.key != 'own')
                                    (
                                      e.value,
                                      app.config['cpu.level'] == e.key,
                                      () => app.set('cpu.level', e.key)
                                    )
                              ]),
                            ])
                              _quick(q, s),
                            if (app.banked) _balance(s),
                            const SizedBox(height: 10),
                            Row(children: [
                              Expanded(
                                  child: Text('Players',
                                      style: s.title.copyWith(fontSize: 21))),
                              TextButton.icon(
                                onPressed: app.shuffleCrew,
                                icon: Icon(Icons.casino_outlined,
                                    size: 18, color: s.accent),
                                label: Text('Shuffle',
                                    style: TextStyle(color: s.accent)),
                              ),
                            ]),
                            const SizedBox(height: 6),
                            for (var i = 0; i < app.seatCount; i++) _seat(i, s),
                            if (app.seatCount < app.maxSeats)
                              _Line(
                                picture:
                                    Icon(Icons.add, size: 22, color: s.dim),
                                name: 'Add a player',
                                about: 'Up to ${app.maxSeats}',
                                onTap: () => _try(app.addChair),
                              ),
                            if (open.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              if (g.doors.open) ...[
                                DoorCard(g.doors),
                                const SizedBox(height: 8),
                                Text(
                                    'On the other device open the app, choose Join a table '
                                    'and type these in. Both need the same Wi-Fi or hotspot.',
                                    style: TextStyle(
                                        color: s.dim, fontSize: 13, height: 1.4)),
                              ] else
                                Text(
                                    g.doors.problem ??
                                        'Open the table in the chair\'s page so others can reach it.',
                                    style: TextStyle(color: s.dim)),
                            ],
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                        child: Column(children: [
                          if (wait != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child:
                                  Text(wait, style: TextStyle(color: s.dim)),
                            ),
                          if (app.notReady != null && open.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Pill('Fill with CPUs', onTap: app.fillChairs),
                            ),
                          Pill('Deal',
                              strong: true,
                              height: 60,
                              onTap: wait != null
                                  ? null
                                  : () => Navigator.of(context).pushReplacement(
                                      _fade(app.tablePage(app.deal())))),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      );

  Widget _balance(Skin s) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(children: [
          SizedBox(
              width: 86, child: Text('Balance', style: TextStyle(color: s.dim))),
          Expanded(
              child: Text(commas(app.store.ledger.balance),
                  style: s.number.copyWith(fontSize: 16))),
          TextButton(
              onPressed: () => app.store.ledger.topUp(10000),
              child: Text('Add 10,000',
                  style: TextStyle(color: app.short > 0 ? s.accent : s.dim))),
        ]),
      );

  Widget _labelled(String label, Widget row, Skin s) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          SizedBox(width: 86, child: Text(label, style: TextStyle(color: s.dim))),
          Expanded(child: row),
        ]),
      );

  Widget _quick(QuickRow q, Skin s) => _labelled(
      q.label,
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (label, on, tap) in q.options)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tag(label, on: on, onTap: tap),
            ),
        ]),
      ),
      s);

  Widget _rules(Skin s) => InkWell(
        borderRadius: BorderRadius.circular(s.radius),
        onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => SetupSheet(app)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(app.gameTitle, style: s.title.copyWith(fontSize: 24)),
                    const SizedBox(height: 4),
                    Text(app.gameLine, style: TextStyle(color: s.dim)),
                  ]),
            ),
            Text('Change',
                style:
                    TextStyle(color: s.accent, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _seat(int i, Skin s) {
    final c = app.chair(i);
    final guest = app.guestIn(i);
    final t = app.game!.table!;
    final (name, about) = i == 0
        ? (app.nameOf(0), 'Playing on this device')
        : guest
            ? (app.guestName(i), 'Joined from another device')
            : switch (c.kind) {
                ChairKind.open => (
                    'Open chair',
                    'Waiting for a friend or an agent to join'
                  ),
                ChairKind.shared => (
                    app.nameOf(i),
                    'Shares this device, passing it between turns'
                  ),
                ChairKind.cpu => (
                    app.nameOf(i),
                    '${app.levelOf(i)} CPU. ${app.cpuStyle(app.cpuSettings(i)).$1}'
                  ),
              };
    final plan = guest ? t.planOf(i)! : null;
    return _Line(
      picture: c.open && !guest
          ? Icon(Icons.hourglass_empty, size: 22, color: s.dim)
          : Avatar(
              guest
                  ? AvatarSpec.parse(plan!.avatar, seed: seedOf(name))
                  : app.avatarOf(i),
              name: name,
              size: 40),
      badge: c.open && !guest
          ? null
          : app.gear.face(guest ? plan!.chip : app.gearOf(i), 24),
      name: name,
      about: about,
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => i == 0 ? _MyChair(app) : ChairPage(app, i))),
      onRemove: i == 0 || app.seatCount <= app.minSeats
          ? null
          : () => _try(() => app.removeChair(i)),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(
      {required this.picture,
      required this.name,
      required this.about,
      required this.onTap,
      this.badge,
      this.onRemove});
  final Widget picture;
  final String name, about;
  final Widget? badge;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: s.surface,
        borderRadius: BorderRadius.circular(s.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
            child: Row(children: [
              SizedBox(width: 40, height: 40, child: Center(child: picture)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 15.5)),
                      const SizedBox(height: 2),
                      Text(about, style: TextStyle(color: s.dim, fontSize: 13)),
                    ]),
              ),
              if (badge != null) ...[
                const SizedBox(width: 8),
                badge!,
                const SizedBox(width: 4),
              ],
              if (onRemove != null)
                IconButton(
                    tooltip: 'Remove $name',
                    onPressed: onRemove,
                    icon: Icon(Icons.close, size: 18, color: s.dim))
              else
                const SizedBox(width: 10, height: 40),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The built-in rule presets of a game, the plain one first.
Map<String, String> rulePacks(Shell app) => {
      '': 'Standard',
      for (final p in app.schema.packs) p.id: p.label,
    };

/// Presets and the main rules. Everything else is under Settings.
class SetupSheet extends StatelessWidget {
  const SetupSheet(this.app, {super.key});
  final GameShell app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final s = context.skin, c = app.config;
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: .8,
            maxChildSize: .95,
            builder: (context, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              children: [
                PresetBar(app, 'rules', ready: rulePacks(app), wrap: true),
                const SizedBox(height: 8),
                Text(app.schema.pack(c.pack)?.doc ?? app.standard,
                    style: TextStyle(color: s.dim)),
                const SizedBox(height: 10),
                for (final k in app.setupKeys)
                  KeyRow(app.schema.keys[k]!, c, app.set, app.reset),
                if (app.setupNote case final note?)
                  Text(note, style: TextStyle(color: s.dim)),
                const SizedBox(height: 16),
                Pill('All settings',
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => SettingsPage(app)))),
              ],
            ),
          );
        },
      );
}

class _MyChair extends StatelessWidget {
  const _MyChair(this.app);
  final GameShell app;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
              backgroundColor: context.skin.bg,
              title: Text('You', style: context.skin.title.copyWith(fontSize: 22))),
          body: PageColumn([
            LookRow(
              name: app.nameOf(0),
              avatar: app.avatarOf(0),
              gear: app.gear,
              gearCode: app.gearOf(0),
              onAvatar: (a) => app.set('play.avatar', '$a'),
              onGear: (c) => app.set(app.gear.key, c),
            ),
            const SizedBox(height: 14),
            _NameField(app.nameOf(0), (t) => app.set('play.name', t),
                needed: true),
          ]),
        ),
      );
}

class _NameField extends StatefulWidget {
  const _NameField(this.name, this.to,
      {super.key, this.hint, this.needed = false});
  final String name;
  final String? hint;
  final bool needed;
  final void Function(String) to;
  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  late final _text = TextEditingController(text: widget.name);
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _text,
        maxLength: 24,
        textCapitalization: TextCapitalization.words,
        onChanged: (t) {
          if (!widget.needed || t.trim().isNotEmpty) widget.to(t.trim());
        },
        decoration: InputDecoration(
          labelText: 'Name',
          hintText: widget.hint,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          counterText: '',
          suffixIcon: IconButton(
            tooltip: 'Make up a name',
            icon: Icon(Icons.casino_outlined, color: context.skin.dim),
            onPressed: () {
              final n = madeUpName(Random().nextInt(1 << 30), 'nick', 0);
              setState(() => _text.text = n);
              widget.to(n);
            },
          ),
        ),
      );
}

/// One chair: a CPU with its own style and dials, someone sharing this
/// device, or a guest from another one.
class ChairPage extends StatelessWidget {
  const ChairPage(this.app, this.i, {super.key});
  final GameShell app;
  final int i;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final s = context.skin;
          final chair = app.chair(i), schema = app.schema;
          // This chair's dials, laid over the shared CPU settings.
          final own = Config(schema, user: chair.settings);
          final shared = app.config;
          final shown = Config(schema,
              pack: shared.pack, user: {...shared.user, ...app.cpuSettings(i)});
          final (style, doc) = app.cpuStyle(app.cpuSettings(i));
          return Scaffold(
            appBar: AppBar(
                backgroundColor: s.bg,
                title: Text(
                    app.guestIn(i)
                        ? app.guestName(i)
                        : chair.open
                            ? 'Open chair'
                            : app.nameOf(i),
                    style: s.title.copyWith(fontSize: 22))),
            body: PageColumn([
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (kind, label) in [
                    (ChairKind.cpu, 'CPU'),
                    if (app.canShare) (ChairKind.shared, 'On this device'),
                    (ChairKind.open, 'Another device'),
                  ])
                    Tag(label,
                        on: chair.kind == kind,
                        onTap: () =>
                            app.setChair(i, chair.copy(kind: kind))),
                ]),
                const SizedBox(height: 14),
                if (chair.open) ...[
                  if (app.guestIn(i))
                    Pill('Remove ${app.guestName(i)}',
                        onTap: () => app.sendOff(i))
                  else
                    Text(
                        shared.get<bool>('agents.enabled')
                            ? 'Anyone with the room code can take this chair.'
                            : 'Turn on Open the table so others can reach it.',
                        style: TextStyle(color: s.dim)),
                  for (final k in ['agents.enabled', 'agents.lan'])
                    KeyRow(schema.keys[k]!, shared, app.set, app.reset),
                ] else ...[
                  LookRow(
                    name: app.nameOf(i),
                    avatar: app.avatarOf(i),
                    gear: app.gear,
                    gearCode: app.gearOf(i),
                    onAvatar: (a) =>
                        app.setChair(i, app.chair(i).copy(avatar: '$a')),
                    onGear: (c) =>
                        app.setChair(i, app.chair(i).copy(chip: c)),
                  ),
                  const SizedBox(height: 14),
                  _NameField(chair.name,
                      (t) => app.setChair(i, app.chair(i).copy(name: t)),
                      key: ValueKey(chair.kind),
                      hint: app.nameOf(i)),
                  const SizedBox(height: 10),
                ],
                if (chair.kind == ChairKind.shared)
                  Text(
                      'You pass the device between turns. The cards stay hidden '
                      'until the next player says they are ready.',
                      style: TextStyle(color: s.dim, height: 1.4)),
                if (chair.kind == ChairKind.cpu) ...[
                  Text('$style. $doc.', style: TextStyle(color: s.dim)),
                  for (final k in schema.keys.values)
                    if (k.section == 'cpu')
                      KeyRow(
                        k,
                        shown,
                        (path, v) => app.setChair(
                            i, chair.copy(settings: own.set(path, v).user)),
                        (path) => app.setChair(
                            i, chair.copy(settings: own.reset(path).user)),
                      ),
                ],
              ]),
          );
        },
      );
}
