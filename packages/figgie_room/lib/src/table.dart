import 'dart:async';
import 'dart:math';

import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';
import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';

import 'settings.dart';
import 'state.dart';

class _Seat {
  _Seat(this.plan, this.cash);
  SeatPlan plan;
  int cash, score = 0;
}

const figgieCpuNames = ['Ada', 'Blaise', 'Clio', 'Dante', 'Edda'];

/// Deals rounds, runs the clock, and passes every order to the market.
/// Holds the only copy of the deck and the hidden hands.
class Table implements OpenTable {
  /// [scale] speeds up time, for tests.
  Table(this._config, {Random? random, this.scale = 1, this.attended = false})
      : _random = random ??
            (_config.get<int>('table.seed') == 0
                ? Random.secure()
                : Random(_config.get<int>('table.seed'))) {
    _seats = List.filled(_config.seatCount, null);
  }

  /// Someone is sitting in front of this table, so CPUs talk.
  final bool attended;

  late final TableTalk _talk = TableTalk(
      seed: _config.get<int>('table.seed') == 0
          ? _random.nextInt(1 << 30)
          : _config.get('table.seed'),
      config: () => _config,
      seats: () => [for (final s in _seats) s?.plan],
      scale: scale,
      onSaid: _changed);

  @override
  void say(int seat, String text) {
    if (_talk.say(seat, text) case final no?) throw RoomError(no);
  }

  Config _config;
  final Random _random;
  final double scale;
  late List<_Seat?> _seats;
  Round? _round;
  Phase _phase = Phase.waiting;
  int _version = 0, _number = 0;
  bool _paused = false, _closed = false, _running = false;

  /// Runs only while trading or showing a result, and stops when paused.
  final Stopwatch _clock = Stopwatch();
  Duration _length = Duration.zero;

  /// Taking turns: whose it is, and which time round the table.
  int _toAct = -1, _lap = 0, _laps = 0;
  Completer<void>? _turn, _resumed;
  Completer<void>? _bell;
  Timer? _bellTimer;
  final List<Timer?> _thinking = [];
  final _changes = StreamController<int>.broadcast();
  final List<Map<String, Object?>> _history = [];

  @override
  Config get config => _config;

  /// New settings apply from the next round.
  @override
  set config(Config c) {
    _config = c;
    _changed();
  }

  @override
  int get version => _version;
  @override
  Stream<int> get changes => _changes.stream;
  List<Map<String, Object?>> get history => List.unmodifiable(_history);
  bool get full => !_seats.contains(null);
  @override
  bool get started => _running || _number > 0;
  @override
  bool get paused => _paused;
  @override
  int get chairs => _seats.length;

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
            : _Seat(p, _config.get('table.cash'))
    ];
    for (final s in _seats.nonNulls) {
      s.cash = _config.get('table.cash');
    }
    _changed();
  }

  static void _checkPlan(SeatPlan plan) {
    if (plan.kind != SeatKind.cpu) return;
    final bad = [
      for (final k in plan.settings.keys)
        if (!k.startsWith('cpu.')) '$k: not a CPU setting',
      ...figgieSchema.check(plan.settings),
    ];
    if (bad.isNotEmpty) throw RoomError(bad.join('\n'));
  }
  @override
  SeatPlan? planOf(int i) => _seats[_index(i)]?.plan;

  void _changed() {
    _version++;
    if (!_changes.isClosed) _changes.add(_version);
  }

  int _index(int i) => i >= 0 && i < _seats.length
      ? i
      : throw const RoomError('no such seat');

  int sit(SeatPlan plan, {int? at}) {
    final i = at ?? _seats.indexOf(null);
    if (i < 0 || i >= _seats.length || _seats[i] != null) {
      throw const RoomError('the table is full');
    }
    _checkPlan(plan);
    _seats[i] = _Seat(plan, _config.get('table.cash'));
    _changed();
    return i;
  }

  /// Puts a CPU in every empty chair.
  void fill() {
    final used = {for (final s in _seats) s?.plan.name};
    final names = figgieCpuNames.where((n) => !used.contains(n)).iterator;
    while (!full && names.moveNext()) {
      sit(SeatPlan(names.current, SeatKind.cpu));
    }
  }

  /// During a round a leaver's hand passes to a CPU; otherwise the chair
  /// empties unless [replaceWithCpu].
  void stand(int i, {bool replaceWithCpu = false}) {
    final s = _seats[_index(i)];
    if (s == null) return;
    if (replaceWithCpu || _phase == Phase.trading) {
      s.plan = s.plan.asCpu;
      if (_laps > 0) {
        // Whoever takes the hand over plays from the next turn.
        if (_toAct == i) _passOn();
      } else if (_phase == Phase.trading) {
        _startMind(i);
      }
    } else {
      _seats[i] = null;
    }
    _changed();
  }

  @override
  int seatGuest(String name, {String avatar = '', String chip = ''}) => sit(
      SeatPlan(name, SeatKind.remote, avatar: avatar, chip: chip));
  @override
  void guestLeft(int seat) => stand(seat, replaceWithCpu: started);

  /// Sends an order to the market. Throws with the reason when refused.
  void act(int seat, Order o) {
    if (_phase != Phase.trading) throw const RoomError('trading is closed');
    if (_paused) throw const RoomError('the game is paused');
    if (_laps > 0 && seat != _toAct) throw const RoomError('it is not your turn');
    try {
      _round = _round!.apply(seat, o, ms: _elapsed.inMilliseconds);
    } on IllegalOrder catch (e) {
      throw RoomError(e.message);
    }
    // One trade is a whole turn; quotes are free.
    if (_laps > 0 && _round!.tape.last.kind == EventKind.trade) _passOn();
    final e = _round!.tape.last;
    if (e.kind == EventKind.trade && e.price >= 12) {
      final high = e.price >= 16 ? .5 : .25;
      _seats[e.seller]!.plan.kind == SeatKind.cpu
          ? _talk.happened('soldHigh', by: e.seller, chance: high)
          : _seats[e.buyer]!.plan.kind == SeatKind.cpu
              ? _talk.happened('boughtHigh', by: e.buyer, chance: high)
              : null;
    }
    _changed();
  }

  /// Ends [seat]'s turn, when the table takes turns.
  void endTurn(int seat) {
    if (_laps == 0) throw const RoomError('this table does not take turns');
    if (seat != _toAct) throw const RoomError('it is not your turn');
    if (_paused) throw const RoomError('the game is paused');
    _passOn();
  }

  void _passOn() {
    final t = _turn;
    if (t != null && !t.isCompleted) t.complete();
  }

  Duration get _elapsed => _clock.elapsed * scale;

  @override
  void pause(bool on) {
    if (on == _paused) return;
    _paused = on;
    _talk.pause(on);
    if (on) {
      _resumed = Completer();
    } else {
      _resumed?.complete();
      _resumed = null;
    }
    if (on) {
      _clock.stop();
      _bellTimer?.cancel();
    } else if (_bell != null) {
      _clock.start();
      _armBell();
    }
    _changed();
  }

  /// Starts the next round now, or ends the wait for one.
  void next() {
    if (_phase == Phase.reveal) _ring();
  }

  void _ring() {
    final b = _bell;
    if (b != null && !b.isCompleted) b.complete();
  }

  void _armBell() {
    _bellTimer?.cancel();
    final left = _length - _elapsed;
    _bellTimer =
        Timer(left.isNegative ? Duration.zero : left * (1 / scale), _ring);
  }

  /// Waits [length] of table time, stopping with the pause button. A null
  /// length waits for [next].
  Future<void> _wait(Duration length, {bool forever = false}) async {
    _length = length;
    _bell = Completer();
    _clock.reset();
    if (!_paused) {
      _clock.start();
      if (!forever) _armBell();
    }
    _changed();
    await _bell!.future;
    _bellTimer?.cancel();
    _clock.stop();
    _bell = null;
  }

  TableState stateFor(int me, {int tail = 1 << 30}) => TableState(
        version: _version,
        phase: _phase,
        round: _number,
        rounds: _config.get('table.rounds'),
        me: me,
        seats: [
          for (final s in _seats)
            s == null
                ? null
                : SeatInfo(
                    s.plan.name,
                    s.plan.kind,
                    s.score,
                    s.plan.kind == SeatKind.cpu
                        ? _config.traderFor(s.plan.settings).trader.label
                        : '',
                    avatar: s.plan.avatar,
                    chip: s.plan.chip)
        ],
        view: _round == null ? null : RoundView.of(_round!, me, tail: tail),
        length: _length,
        left: _length - _elapsed,
        paused: _paused,
        toAct: _toAct,
        lap: _lap,
        laps: _laps,
        talk: [
          for (final r in _talk.said.reversed.take(60).toList().reversed) r
        ],
      );

  @override
  Map<String, Object?> viewFor(int seat) => stateFor(seat, tail: 40).toJson();

  /// Plays rounds until [close], the last round, or [rounds] of them.
  Future<void> run({int? rounds}) async {
    if (_running) throw const RoomError('the game is already running');
    _running = true;
    if (attended) _talk.start();
    try {
      for (var n = 0; !_closed && (rounds == null || n < rounds); n++) {
        while (!full && !_closed) {
          if (_phase != Phase.waiting) {
            _phase = Phase.waiting;
            _changed();
          }
          await _changes.stream.first;
        }
        if (_closed) return;
        await _play();
        final limit = _config.get<int>('table.rounds');
        if (limit > 0 && _number >= limit && !_closed) {
          _phase = Phase.finished;
          _changed();
          return;
        }
      }
    } on StateError {
      if (!_closed) rethrow; // Closed while waiting for a player.
    } finally {
      _running = false;
      _talk.stop();
    }
  }

  Future<void> _play() async {
    final c = _config, rules = _config.rules;
    // The number of chairs is fixed when the table opens.
    final r = RoundRules(
        players: _seats.length,
        pot: rules.pot,
        cardPay: c.get('table.cardPay'),
        maxPrice: rules.maxPrice);
    final fresh = max(c.get<int>('table.cash'), r.ante);
    for (final s in _seats) {
      if (c.get<String>('table.money') == 'reset' || s!.cash < r.ante) {
        s!.cash = fresh;
      }
    }
    final before = [for (final s in _seats) s!.cash];
    _round = Round.deal(r, before, _random, oddFrom: _number % r.players);
    _number++;
    _phase = Phase.trading;
    _thinking
      ..clear()
      ..addAll(List.filled(r.players, null));
    if (c.get<String>('table.play') == 'turns') {
      await _takeTurns(c.get('table.laps'), r.players);
    } else {
      for (var i = 0; i < r.players; i++) {
        if (_seats[i]!.plan.kind == SeatKind.cpu) _startMind(i);
      }
      await _wait(Duration(seconds: c.get('table.seconds')));
    }
    for (final t in _thinking) {
      t?.cancel();
    }
    if (_closed) return;
    final done = _round = _round!.settle();
    for (var i = 0; i < r.players; i++) {
      _seats[i]!
        ..cash = done.cash[i]
        ..score += done.cash[i] - before[i];
    }
    _history.add({
      'round': _number,
      'names': [for (final s in _seats) s!.plan.name],
      'goal': suitNames[done.deck.goal],
      'net': [for (var i = 0; i < r.players; i++) done.cash[i] - before[i]],
      'goalCards': done.settlement!.goalCards,
      'trades': done.tape.where((e) => e.kind == EventKind.trade).length,
    });
    if (_history.length > 500) _history.removeAt(0);
    _phase = Phase.reveal;
    final net = [for (var i = 0; i < r.players; i++) done.cash[i] - before[i]];
    final cpus = [
      for (var i = 0; i < r.players; i++)
        if (_seats[i]!.plan.kind == SeatKind.cpu) i
    ]..sort((a, b) => net[b] - net[a]);
    if (cpus.isNotEmpty) {
      _random.nextBool()
          ? _talk.happened('roundWin', by: cpus.first, about: cpus.last, chance: .8)
          : _talk.happened('roundLose', by: cpus.last, chance: .8);
    }
    final limit = c.get<int>('table.rounds');
    if (limit > 0 && _number >= limit) return;
    await _wait(Duration(seconds: c.get('table.break')),
        forever: !c.get<bool>('play.autoDeal'));
  }

  /// Goes round the table [laps] times, or until nobody does anything for a
  /// whole lap. A turn is any number of quotes and at most one trade.
  Future<void> _takeTurns(int laps, int players) async {
    final minds = <int, (SeatPlan, Mind)>{};
    _laps = laps;
    _length = Duration.zero;
    _clock
      ..reset()
      ..start();
    try {
      for (_lap = 1; _lap <= laps; _lap++) {
        final before = _round!.tape.length;
        for (var k = 0; k < players; k++) {
          _toAct = (_number - 1 + k) % players;
          _turn = Completer();
          _changed();
          final plan = _seats[_toAct]!.plan;
          if (plan.kind == SeatKind.cpu) {
            var mind = minds[_toAct];
            if (mind == null || !identical(mind.$1, plan)) {
              mind = minds[_toAct] = (
                plan,
                Mind.of(_config.traderFor(plan.settings),
                    Random(_random.nextInt(1 << 32)))
              );
            }
            await _cpuTurn(_toAct, mind.$2,
                ((_lap - 1) * players + k) / (laps * players));
          } else {
            final limit = _config.get<int>('table.turnSeconds');
            final timer = limit == 0
                ? null
                : Timer(Duration(seconds: limit) * (1 / scale), _passOn);
            await _turn!.future;
            timer?.cancel();
          }
          if (_closed) return;
        }
        if (_round!.tape.length == before) return;
      }
    } finally {
      _clock.stop();
      _laps = _lap = 0;
      _toAct = -1;
      _turn = null;
    }
  }

  /// Up to three things, with a pause before each so people can follow.
  Future<void> _cpuTurn(int seat, Mind mind, double done) async {
    for (var n = 0; n < 3; n++) {
      await _breath(n == 0 ? 750 : 550);
      if (_closed || _turn!.isCompleted) return;
      final o = mind.decide(RoundView.of(_round!, seat), done);
      if (o == null) return;
      try {
        act(seat, o);
      } on RoomError {
        return;
      }
    }
  }

  Future<void> _breath(int ms) async {
    await Future<void>.delayed(
        Duration(microseconds: (ms * 1000 / scale).round()));
    while (_paused && !_closed) {
      await _resumed!.future;
    }
  }

  /// A CPU thinks at random moments, on average once per reaction time.
  void _startMind(int i) {
    final plan = _seats[i]!.plan;
    final mind = Mind.of(
        _config.traderFor(plan.settings), Random(_random.nextInt(1 << 32)));
    final reaction = _config.reactionFor(plan.settings);
    void arm() {
      final wait = -log(1 - _random.nextDouble()) * reaction;
      _thinking[i] = Timer(
          Duration(microseconds: (wait * 1e6 / scale).round()), () {
        if (_closed || _phase != Phase.trading) return;
        if (!identical(_seats[i]?.plan, plan)) return;
        if (!_paused) {
          final done = _elapsed.inMicroseconds / _length.inMicroseconds;
          final o = mind.decide(RoundView.of(_round!, i), done.clamp(0, 1));
          if (o != null) act(i, o);
        }
        arm();
      });
    }

    arm();
  }

  void close() {
    _closed = true;
    _talk.stop();
    _passOn();
    final r = _resumed;
    if (r != null && !r.isCompleted) r.complete();
    _bellTimer?.cancel();
    for (final t in _thinking) {
      t?.cancel();
    }
    _ring();
    _changes.close();
  }
}
