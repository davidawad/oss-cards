import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';

import 'settings.dart';
import 'state.dart';

class _Seat {
  _Seat(this.plan, this.stack);
  SeatPlan plan;
  int stack;
}

const pokerCpuNames = [
  'Ada', 'Blaise', 'Clio', 'Dante', 'Edda', 'Faro', 'Greta', 'Hugo', 'Iris', 'Jules', //
];

/// Deals hands, asks each seat in turn, and tells every viewer what changed.
/// Holds the only copy of the hidden cards.
class Table implements OpenTable {
  Table(this._config,
      {Random? random, this.thinkInline = false, this.attended = false})
      : _random = random ??
            (_config.get<int>('table.seed') == 0
                ? Random.secure()
                : Random(_config.get<int>('table.seed'))) {
    _seats = List.filled(_config.seatCount, null, growable: false);
  }

  Config _config;
  final Random _random;

  /// Someone is sitting in front of this table: CPUs talk, and a finished
  /// hand can wait for a tap.
  final bool attended;

  late final TableTalk _talk = TableTalk(
      seed: _config.get<int>('table.seed') == 0
          ? _random.nextInt(1 << 30)
          : _config.get('table.seed'),
      config: () => _config,
      seats: () => [for (final s in _seats) s?.plan],
      onSaid: _changed);

  @override
  void say(int seat, String text) {
    if (_talk.say(seat, text) case final no?) throw RoomError(no);
  }

  /// Runs CPUs on this isolate, for tests.
  final bool thinkInline;

  late List<_Seat?> _seats;
  Hand? _hand;
  final List<HandEvent> _log = [];
  int _version = 0, _handNumber = 0, _turn = 0, _button = -1;
  int _boardShown = 0;
  bool _settled = false, _running = false, _paused = false, _closed = false;
  Phase _phase = Phase.waiting;
  DateTime? _deadline;
  Completer<Act>? _waiting;
  Completer<void>? _nudge, _resumed;
  final _changes = StreamController<int>.broadcast();
  final List<Map<String, Object?>> _history = [];

  /// What anyone watching could have noticed about each seat's habits.
  final Notes _notes = Notes();

  @override
  Stream<int> get changes => _changes.stream;
  @override
  int get version => _version;
  @override
  Config get config => _config;
  bool get running => _running;
  @override
  bool get started => _running || _handNumber > 0;
  @override
  bool get paused => _paused;
  int get seated => _seats.nonNulls.length;
  int get handNumber => _handNumber;

  /// The seat whose move it is, during play.
  int? get waitingOn {
    final h = _hand;
    return h == null || h.over || _phase != Phase.playing ? null : h.toAct;
  }

  @override
  int get chairs => _seats.length;
  List<Map<String, Object?>> get history => List.unmodifiable(_history);

  /// New settings apply from the next hand; seats never vanish mid-game.
  @override
  set config(Config c) {
    _config = c;
    _changed();
  }

  @override
  Map<String, Object?> viewFor(int seat) => stateFor(seat).toJson();
  @override
  int seatGuest(String name, {String avatar = '', String chip = ''}) => sit(
      SeatPlan(name, SeatKind.remote, avatar: avatar, chip: chip));
  @override
  void guestLeft(int seat) => stand(seat, replaceWithCpu: started);

  @override
  void arrange(List<SeatPlan?> plans) {
    if (started) throw const RoomError('the game has started');
    bool guest(int i) =>
        i < _seats.length && _seats[i]?.plan.kind == SeatKind.remote;
    for (var i = plans.length; i < _seats.length; i++) {
      if (guest(i)) throw RoomError('${_seats[i]!.plan.name} is sitting there');
    }
    plans.nonNulls.forEach(_checkPlan);
    _seats = [
      for (final (i, p) in plans.indexed)
        p == null
            ? (guest(i) ? _seats[i] : null)
            : _Seat(p, _config.get('table.stack'))
    ];
    for (final s in _seats.nonNulls) {
      s.stack = _config.get('table.stack');
    }
    _changed();
  }

  static void _checkPlan(SeatPlan plan) {
    if (plan.kind != SeatKind.cpu) return;
    final bad = [
      for (final k in plan.settings.keys)
        if (!k.startsWith('cpu.')) '$k: not a CPU setting',
      ...pokerSchema.check(plan.settings),
    ];
    if (bad.isNotEmpty) throw RoomError(bad.join('\n'));
  }

  void _changed() {
    _version++;
    if (!_changes.isClosed) _changes.add(_version);
  }

  int sit(SeatPlan plan, {int? at}) {
    final i = at ?? _seats.indexWhere((s) => s == null);
    if (i < 0 || i >= _seats.length || _seats[i] != null) {
      throw const RoomError('the table is full');
    }
    _checkPlan(plan);
    _seats[i] = _Seat(plan, _config.get('table.stack'));
    _changed();
    return i;
  }

  /// Fills empty seats with CPUs.
  void fill() {
    final used = {for (final s in _seats) s?.plan.name};
    final names = pokerCpuNames.where((n) => !used.contains(n)).iterator;
    while (_seats.contains(null) && names.moveNext()) {
      sit(SeatPlan(names.current, SeatKind.cpu));
    }
  }

  /// A leaver's cards are folded; a remote player's seat can pass to a CPU.
  void stand(int i, {bool replaceWithCpu = false}) {
    final s = _seats[_index(i)];
    if (s == null) return;
    _notes.forget(i);
    if (replaceWithCpu) {
      s.plan = s.plan.asCpu;
    } else {
      _seats[i] = null;
    }
    final h = _hand;
    if (h != null && h.toAct == i) {
      final w = _waiting;
      if (w != null && !w.isCompleted) w.complete(h.legal.coerce(const Act.fold()));
    }
    _changed();
  }

  int _index(int i) => i >= 0 && i < _seats.length
      ? i
      : throw const RoomError('no such seat');

  @override
  SeatPlan? planOf(int i) => _seats[_index(i)]?.plan;

  /// Submits a decision. Throws with the reason when it is not legal.
  void act(int seat, Act act, {int? turn}) {
    final h = _hand;
    if (h == null || h.over || h.toAct != seat || _phase != Phase.playing) {
      throw const RoomError('it is not your turn');
    }
    if (_paused) throw const RoomError('the game is paused');
    if (turn != null && turn != _turn) {
      throw RoomError('that turn has passed (now turn $_turn)');
    }
    h.apply(act); // Validates; the loop applies it.
    final w = _waiting;
    if (w == null || w.isCompleted) throw const RoomError('already acted');
    w.complete(act);
  }

  @override
  void pause(bool on) {
    if (on == _paused) return;
    _paused = on;
    _talk.pause(on);
    if (on) {
      _resumed = Completer();
      _stopClock();
    } else {
      _resumed?.complete();
      _resumed = null;
      _startClock();
    }
    _changed();
  }

  /// Returns once the table is not paused.
  Future<void> _go() async {
    while (_paused && !_closed) {
      await _resumed!.future;
    }
  }

  /// The turn clock keeps its remaining time across a pause.
  Timer? _clock;
  Duration? _left;
  void _startClock() {
    final left = _left;
    if (left == null || _paused) return;
    _deadline = DateTime.now().add(left);
    _clock = Timer(left, () {
      final w = _waiting;
      if (w != null && !w.isCompleted) {
        w.complete(_hand!.legal.coerce(const Act.fold()));
      }
    });
  }

  void _stopClock() {
    _clock?.cancel();
    final end = _deadline;
    if (_left == null || end == null) return;
    final rest = end.difference(DateTime.now());
    _left = rest.isNegative ? Duration.zero : rest;
    _deadline = null;
  }

  /// Deals the next hand when automatic dealing is off.
  void next() => _poke();
  void _poke() {
    final n = _nudge;
    if (n != null && !n.isCompleted) n.complete();
  }

  TableState stateFor(int me) {
    final h = _hand;
    final open = h != null &&
        h.over &&
        _settled &&
        _config.get<bool>('play.showCpuCards');
    final view = h == null ? null : HandView.of(h, me);
    return TableState(
      version: _version,
      phase: _phase,
      handNumber: _handNumber,
      me: me,
      seats: [
        for (final (i, s) in _seats.indexed)
          s == null
              ? null
              : SeatInfo(
                  s.plan.name,
                  s.plan.kind,
                  s.stack,
                  s.plan.kind == SeatKind.cpu
                      ? _config.brainFor(s.plan.settings).brain.label
                      : '',
                  avatar: s.plan.avatar,
                  chip: s.plan.chip,
                  habit: _notes.tendencyOf(i),
                  seen: _notes.seen(i))
      ],
      view: view,
      log: [
        for (final e in _log)
          e.type == 'deal' && e.seat != me && !open
              ? HandEvent('deal', seat: e.seat)
              : e
      ],
      turn: _turn,
      boardShown: _boardShown,
      settled: _settled,
      paused: _paused,
      deadline: _deadline,
      talk: [
        for (final r in _talk.said.reversed.take(60).toList().reversed) r
      ],
    );
  }

  /// Runs hands until [close], or until [hands] have been played.
  Future<void> run({int? hands}) async {
    if (_running) throw const RoomError('the game is already running');
    _running = true;
    if (attended) _talk.start();
    try {
      for (var n = 0; !_closed && (hands == null || n < hands); n++) {
        if (!await _playHand()) break;
      }
    } finally {
      _running = false;
      _talk.stop();
    }
  }

  Future<void> _wait(double ms) async {
    final speed = _config.get<double>('motion.speed');
    if (speed < 20 && ms > 0) {
      await Future<void>.delayed(
          Duration(microseconds: (ms * 1000 / speed).round()));
    }
    await _go();
  }

  Future<void> _hold() async {
    _nudge = Completer();
    await _nudge!.future;
    _nudge = null;
  }

  Future<bool> _playHand() async {
    await _go();
    if (_closed) return false;
    final c = _config;
    final full = c.get<int>('table.stack');
    for (final s in _seats) {
      if (s == null) continue;
      if (c.get<bool>('table.topUp') ||
          s.stack <= 0 && c.get<String>('table.rebuy') == 'auto') {
        s.stack = full;
      }
    }
    final stacks = [for (final s in _seats) s?.stack ?? 0];
    if (stacks.where((x) => x > 0).length < 2) {
      _phase = Phase.finished;
      _changed();
      return false;
    }
    do {
      _button = (_button + 1) % _seats.length;
    } while (stacks[_button] <= 0);
    final every = c.get<int>('table.blindUpHands');
    final rules = c.rules(level: every == 0 ? 0 : _handNumber ~/ every);
    _handNumber++;
    _log.clear();
    _boardShown = 0;
    _settled = false;
    final who = [..._seats];
    await _take(Hand.start(rules, stacks, _button,
        shuffled(fullDeck(lowRank: rules.variant.lowRank), _random)));
    while (!_hand!.over && !_closed) {
      await _take(_hand!.apply(await _decide()));
    }
    if (_closed) return false;
    for (var i = 0; i < _seats.length; i++) {
      // A seat that changed hands mid-game keeps its own chips.
      if (who[i] != null && identical(who[i], _seats[i])) {
        _seats[i]!.stack = _hand!.seats[i].stack;
      }
    }
    _notes.learn(_log);
    _remarkOnEnd(who);
    _history.add({
      'hand': _handNumber,
      'names': [for (final s in who) s?.plan.name],
      'button': _button,
      'net': [
        for (var i = 0; i < stacks.length; i++) _hand!.seats[i].stack - stacks[i]
      ],
      'board': [for (final x in _hand!.board) cardName(x)],
    });
    if (_history.length > 500) _history.removeAt(0);
    final limit = c.get<int>('table.hands');
    if (limit > 0 && _handNumber >= limit) {
      _phase = Phase.finished;
      _changed();
      return false;
    }
    _phase = Phase.between;
    _changed();
    if (c.get<bool>('play.autoDeal') &&
        !(attended && c.get<bool>('play.tap'))) {
      // Nothing to read when everyone folded.
      await _wait(c.get<double>('play.handPause') *
          (_hand!.shown.isEmpty ? 500 : 1000));
    } else {
      await _hold();
    }
    return !_closed;
  }

  /// Publishes a step, showing each part in turn when a hand runs out.
  Future<void> _take(Step step) async {
    _hand = step.hand;
    _phase = step.hand.over ? Phase.reveal : Phase.playing;
    if (!step.hand.over) {
      _log.addAll(step.events);
      _remarkOn(step.events);
      _boardShown = step.hand.board.length;
      _changed();
      await _wait(step.events.any((e) => e.type == 'deal')
          ? 900
          : step.events.any((e) => e.type == 'board')
              ? 700
              : 350);
      return;
    }
    // All-in hands are turned over before the remaining cards come.
    final events = [
      ...step.events.where((e) => !_late.contains(e.type)),
      ...step.events.where((e) => e.type == 'refund' || e.type == 'show'),
      ...step.events.where((e) => e.type == 'win'),
    ];
    final runout = events.where((e) => e.type == 'board').length;
    if (runout > 0) {
      final boards = [for (final e in events) if (e.type == 'board') e];
      events.removeWhere((e) => e.type == 'board');
      final at = events.indexWhere((e) => e.type == 'win');
      events.insertAll(at, boards);
    }
    for (final e in events) {
      _log.add(e);
      if (e.type == 'board') _boardShown += e.cards.length;
      if (e.type == 'win') _settled = true;
      _changed();
      await _wait(switch (e.type) {
        'board' => 1100,
        'show' => 450,
        'win' => 500,
        _ => 250,
      });
      if (_closed) return;
    }
  }

  static const _late = {'refund', 'show', 'win'};

  bool _cpu(int i) => _seats[i]?.plan.kind == SeatKind.cpu;

  /// Gives CPUs something to say about what just happened.
  void _remarkOn(List<HandEvent> events) {
    final h = _hand!;
    for (final e in events) {
      final i = e.seat;
      if (i == null || _seats[i] == null) continue;
      switch (e.type) {
        case 'fold':
          _cpu(i)
              ? _talk.happened('fold', by: i, chance: .1)
              : _talk.happened('youFold', about: i, chance: .22);
        case 'call' || 'bet' || 'raise' when h.seats[i].allIn && _cpu(i):
          _talk.happened('allIn', by: i, chance: .85);
        case 'bet' || 'raise' when _cpu(i):
          final others = h.pot - h.seats[i].bet;
          if (e.amount >= 8 * h.rules.bigBlind && h.seats[i].bet > others * .6) {
            _talk.happened('bigBet', by: i, chance: .5);
          }
      }
    }
  }

  void _remarkOnEnd(List<_Seat?> who) {
    final h = _hand!;
    final best = [for (var i = 0; i < h.payouts.length; i++) i]
        .reduce((a, b) => h.payouts[b] > h.payouts[a] ? b : a);
    final shown = h.shown.isNotEmpty;
    for (var i = 0; i < who.length; i++) {
      if (who[i] != null && h.seats[i].dealt && h.seats[i].stack == 0) {
        _talk.happened('bust', about: i, chance: .9);
      }
    }
    if (!_cpu(best)) {
      return _talk.happened('youWin', about: best, chance: .55);
    }
    final hurt = [
      for (final i in h.shown)
        if (i != best && _cpu(i) && h.payouts[i] == 0) i
    ];
    for (final i in hurt) {
      final c = classOf(strengthOf(h.rules.variant, h.seats[i].hole, h.board),
          shortDeck: h.rules.variant.isShort);
      if (c.index >= HandClass.trips.index) {
        return _talk.happened('badBeat', by: i, chance: .9);
      }
    }
    if (hurt.isNotEmpty && _random.nextDouble() < .3) {
      return _talk.happened('lose', by: hurt.first);
    }
    _talk.happened(shown ? 'win' : 'bluff', by: best, chance: shown ? .5 : .3);
  }

  Future<Act> _decide() async {
    final h = _hand!;
    final i = h.toAct;
    _turn++;
    final plan = _seats[i]?.plan;
    if (plan == null) return h.legal.coerce(const Act.fold());
    if (plan.kind == SeatKind.cpu) {
      _changed();
      final view = HandView.of(h, i);
      final log = stateFor(i).log;
      final brain = _config.brainFor(plan.settings);
      final seed = _random.nextInt(1 << 32);
      final habits = [
        for (var k = 0; k < _seats.length; k++) _notes.tendencyOf(k)
      ];
      final clock = Stopwatch()..start();
      final act = thinkInline
          ? await think(view, log, brain, random: Random(seed), habits: habits)
          : await _thinkAway(view, log, brain, seed, habits);
      await _wait(_config.get<double>('play.cpuPause') * 1000 - clock.elapsedMilliseconds);
      return h.legal.coerce(act);
    }
    final limit = _config.get<int>('table.turnSeconds');
    final waiting = _waiting = Completer<Act>();
    final bored = !attended
        ? null
        : Timer(const Duration(seconds: 28), () => _talk.happened('slow', about: i));
    _left = limit == 0 ? null : Duration(seconds: limit);
    _startClock();
    _changed();
    final act = await waiting.future;
    bored?.cancel();
    _clock?.cancel();
    _left = null;
    _deadline = null;
    return act;
  }

  static Future<Act> _thinkAway(
          HandView v, List<HandEvent> log, BrainSettings b, int seed,
          List<Tendency> habits) =>
      Isolate.run(
          () => think(v, log, b, random: Random(seed), habits: habits));

  void close() {
    _closed = true;
    _talk.stop();
    _clock?.cancel();
    _poke();
    final r = _resumed;
    if (r != null && !r.isCompleted) r.complete();
    final w = _waiting;
    if (w != null && !w.isCompleted) {
      w.complete(_hand!.legal.coerce(const Act.fold()));
    }
    _changes.close();
  }
}
