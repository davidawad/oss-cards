import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';
import 'package:pool_ai/pool_ai.dart';
import 'package:pool_core/pool_core.dart';

import 'settings.dart';
import 'state.dart';

class _Seat {
  _Seat(this.plan, this.cash);
  SeatPlan plan;
  int cash, wins = 0;
  Map<String, int> power = {};
}

const poolCpuNames = ['Rack', 'Chalk'];

/// Runs games of pool: racks, takes each player's turn, plays the shots out,
/// and tells everyone what happened. Holds the only copy of the game.
class Table implements OpenTable {
  /// [scale] speeds up time, for tests. [thinkInline] works out CPU shots on
  /// this isolate instead of another one.
  Table(this._config,
      {Random? random,
      this.scale = 1,
      this.attended = false,
      this.thinkInline = false})
      : _random = random ??
            (_config.get<int>('table.seed') == 0
                ? Random.secure()
                : Random(_config.get<int>('table.seed'))) {
    _seats = List.filled(2, null);
  }

  final bool attended, thinkInline;
  final double scale;
  final Random _random;
  Config _config;
  late List<_Seat?> _seats;
  PoolGame? _game;
  Phase _phase = Phase.waiting;
  int _version = 0, _number = 0, _shotId = 0, _toAct = 0, _lastWinner = -1;
  bool _paused = false, _closed = false, _running = false, _settling = false;
  Aim? _aim;
  ShotRecord? _shot;
  DateTime? _turnStart;
  Completer<void>? _turn, _resumed, _wake;
  Timer? _clockTimer;
  final _changes = StreamController<int>.broadcast();
  final List<Map<String, Object?>> _history = [];
  late final TableTalk _talk = TableTalk(
      seed: _config.get<int>('table.seed') == 0
          ? _random.nextInt(1 << 30)
          : _config.get('table.seed'),
      config: () => _config,
      seats: () => [for (final s in _seats) s?.plan],
      scale: scale,
      onSaid: _changed);

  @override
  Config get config => _config;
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
  int get chairs => 2;
  PoolGame? get game => _game;

  void _changed() {
    _version++;
    if (!_changes.isClosed) _changes.add(_version);
  }

  int _index(int i) =>
      i >= 0 && i < 2 ? i : throw const RoomError('no such seat');

  @override
  SeatPlan? planOf(int i) => _seats[_index(i)]?.plan;

  @override
  void say(int seat, String text) {
    if (_talk.say(seat, text) case final no?) throw RoomError(no);
  }

  // ---- seating ---------------------------------------------------------------

  @override
  void arrange(List<SeatPlan?> plans) {
    if (started) throw const RoomError('the game has started');
    bool guest(int i) => i < 2 && _seats[i]?.plan.kind == SeatKind.remote;
    plans.nonNulls.forEach(_checkPlan);
    _seats = [
      for (var i = 0; i < 2; i++)
        i >= plans.length || plans[i] == null
            ? (guest(i) ? _seats[i] : null)
            : _Seat(plans[i]!, _config.get('table.cash'))
    ];
    _changed();
  }

  static void _checkPlan(SeatPlan plan) {
    if (plan.kind != SeatKind.cpu) return;
    final bad = [
      for (final k in plan.settings.keys)
        if (!k.startsWith('cpu.')) '$k: not a CPU setting',
      ...poolSchema.check(plan.settings),
    ];
    if (bad.isNotEmpty) throw RoomError(bad.join('\n'));
  }

  int sit(SeatPlan plan, {int? at}) {
    final i = at ?? _seats.indexOf(null);
    if (i < 0 || i >= 2 || _seats[i] != null) {
      throw const RoomError('the table is full');
    }
    _checkPlan(plan);
    _seats[i] = _Seat(plan, _config.get('table.cash'));
    _changed();
    return i;
  }

  void fill() {
    final used = {for (final s in _seats) s?.plan.name};
    final names = poolCpuNames.where((n) => !used.contains(n)).iterator;
    while (!full && names.moveNext()) {
      sit(SeatPlan(names.current, SeatKind.cpu));
    }
  }

  /// A leaver's seat passes to a CPU while a game is on, and empties before.
  void stand(int i, {bool replaceWithCpu = false}) {
    final s = _seats[_index(i)];
    if (s == null) return;
    if (replaceWithCpu || _phase == Phase.playing) {
      s.plan = s.plan.asCpu;
      _nudge();
    } else {
      _seats[i] = null;
    }
    _changed();
  }

  @override
  int seatGuest(String name, {String avatar = '', String chip = ''}) =>
      sit(SeatPlan(name, SeatKind.remote, avatar: avatar, chip: chip));
  @override
  void guestLeft(int seat) => stand(seat, replaceWithCpu: started);

  // ---- clock and waiting -------------------------------------------------------

  Duration _real(double seconds) =>
      Duration(microseconds: (seconds * 1e6 / scale).round());

  /// Waits [seconds] of table time, stopping with the pause button. [next]
  /// or [close] end it early.
  Future<void> _sleep(double seconds) async {
    final end = DateTime.now().add(_real(seconds));
    while (!_closed) {
      if (_paused) {
        _resumed ??= Completer();
        await _resumed!.future;
        continue;
      }
      final left = end.difference(DateTime.now());
      if (left <= Duration.zero) return;
      _wake = Completer();
      final t = Timer(left, () {
        if (!(_wake?.isCompleted ?? true)) _wake!.complete();
      });
      await _wake!.future;
      t.cancel();
      if (_skip) {
        _skip = false;
        return;
      }
    }
  }

  bool _skip = false;

  /// Ends a wait now: the balls still rolling, or the pause between games.
  void next() {
    if (_phase == Phase.over || _settling) {
      _skip = true;
      final w = _wake;
      if (w != null && !w.isCompleted) w.complete();
    }
  }

  @override
  void pause(bool on) {
    if (on == _paused) return;
    _paused = on;
    _talk.pause(on);
    if (!on) {
      _resumed?.complete();
      _resumed = null;
    }
    _armClock();
    _changed();
  }

  void _armClock() {
    _clockTimer?.cancel();
    final limit = _config.get<int>('table.clock');
    if (limit <= 0 ||
        _paused ||
        _phase != Phase.playing ||
        _settling ||
        _seats[_toAct]?.plan.kind == SeatKind.cpu) {
      return;
    }
    _turnStart ??= DateTime.now();
    final left = limit - DateTime.now().difference(_turnStart!).inMilliseconds / 1000 * scale;
    _clockTimer = Timer(_real(max(0.0, left.toDouble())), _timeUp);
  }

  /// Out of time: a foul, and the other player has the cue ball in hand.
  void _timeUp() {
    final g = _game;
    if (g == null || _closed || _phase != Phase.playing || _settling) return;
    g.fouls[g.turn]++;
    g.turn = (g.turn + 1) % 2;
    g.inHand = true;
    g.behindLine = false;
    g.cue
      ..pocket = -1
      ..stop();
    _shot = null;
    _aim = null;
    _timedOut = true;
    final t = _turn;
    if (t != null && !t.isCompleted) t.complete();
    _changed();
  }

  bool _timedOut = false;

  /// Wakes whoever is waiting for a move, so it can look again.
  void _nudge() {
    final t = _turn;
    if (t != null && !t.isCompleted) t.complete();
  }

  // ---- the game loop -------------------------------------------------------------

  /// Plays games until [close], the last game, or [games] of them.
  Future<void> run({int? games}) async {
    if (_running) throw const RoomError('the game is already running');
    _running = true;
    if (attended) _talk.start();
    try {
      for (var n = 0; !_closed && (games == null || n < games); n++) {
        while (!full && !_closed) {
          if (_phase != Phase.waiting) {
            _phase = Phase.waiting;
            _changed();
          }
          await _changes.stream.first;
        }
        if (_closed) return;
        await _playGame();
        final limit = _config.get<int>('table.games');
        if (limit > 0 && _number >= limit && !_closed) {
          _phase = Phase.finished;
          _changed();
          return;
        }
      }
    } on StateError {
      if (!_closed) rethrow;
    } finally {
      _running = false;
      _talk.stop();
    }
  }

  Future<void> _playGame() async {
    final c = _config;
    _number++;
    final seed = c.get<int>('table.seed') == 0
        ? _random.nextInt(1 << 30)
        : c.get<int>('table.seed') + _number;
    final g = PoolGame(c.spec, c.variant, options: c.rules, seed: seed);
    g.turn = switch (c.get<String>('table.breaker')) {
      'winner' when _lastWinner >= 0 => _lastWinner,
      'loser' when _lastWinner >= 0 => 1 - _lastWinner,
      _ => (_number - 1) % 2,
    };
    _game = g;
    _shot = null;
    _aim = null;
    final uses = c.get<bool>('table.powerups') ? c.get<int>('table.powerUses') : 0;
    for (final s in _seats.nonNulls) {
      s.power = uses == 0 ? {} : {for (final k in powerups.keys) k: uses};
    }
    _phase = Phase.playing;
    _changed();
    while (g.winner < 0 && !_closed) {
      _toAct = g.turn;
      _settling = false;
      _aim = null;
      _timedOut = false;
      _turnStart = null;
      _phase = Phase.playing;
      _changed();
      _armClock();
      final before = _shotId;
      final plan = _seats[_toAct]!.plan;
      if (plan.kind == SeatKind.cpu) {
        await _cpuTurn(plan);
      } else {
        _turn = Completer();
        await _turn!.future;
      }
      _clockTimer?.cancel();
      if (_closed) return;
      if (_timedOut || _shotId != before) await _settle();
    }
    if (_closed) return;
    _finishGame(g);
    if (_phase == Phase.finished) return;
    if (_config.get<bool>('play.autoNext')) {
      await _sleep(_config.get<bool>('motion.reduced') ? 2 : 6);
    } else {
      _skip = false;
      await _sleep(3600);
    }
  }

  /// Lets the balls roll on the screens before the next turn starts.
  Future<void> _settle() async {
    final s = _shot;
    if (s == null) return;
    final speed = _config.get<double>('motion.speed');
    final reduced = _config.get<bool>('motion.reduced');
    await _sleep(reduced ? 0.4 : min(s.duration, 30.0) / speed + 0.6);
    _settling = false;
    _skip = false;
  }

  void _finishGame(PoolGame g) {
    final w = g.winner;
    _lastWinner = w;
    final fee = _config.get<int>('table.fee');
    if (w >= 0) {
      _seats[w]!.wins++;
      _seats[w]!.cash += fee;
      _seats[1 - w]!.cash -= fee;
    }
    _history.add({
      'game': _number,
      'winner': w,
      'ending': g.ending,
      'names': [for (final s in _seats) s?.plan.name],
      'shots': g.shots,
      'fouls': g.fouls,
      'potted': g.potted,
    });
    final limit = _config.get<int>('table.games');
    _phase = limit > 0 && _number >= limit ? Phase.finished : Phase.over;
    if (w >= 0) {
      bool cpu(int i) => _seats[i]?.plan.kind == SeatKind.cpu;
      if (cpu(w)) {
        _talk.happened('win', by: w, about: 1 - w, chance: .8);
      } else if (cpu(1 - w)) {
        _talk.happened('lose', by: 1 - w, about: w, chance: .8);
      }
    }
    _changed();
  }

  // ---- moves ---------------------------------------------------------------------

  /// Puts the cue ball down for [seat]. Throws with the reason when refused.
  void place(int seat, double x, double y) {
    final g = _live(seat);
    if (!g.inHand) throw const RoomError('the cue ball is not in hand');
    if (!g.canPlace(x, y)) {
      throw RoomError(g.behindLine && x > g.spec.headString
          ? 'behind the head string, please'
          : 'the cue ball cannot go there');
    }
    g.placeCue(x, y);
    _changed();
  }

  /// Free play only: sets the balls up again.
  void rerack() {
    final g = _game;
    if (g == null || g.variant != Variant.free) {
      throw const RoomError('only free play can be racked again');
    }
    g.rerack(_random.nextInt(1 << 30));
    _shot = null;
    _aim = null;
    _changed();
  }

  /// Shows everyone how the cue is lined up.
  void aim(int seat, Aim a) {
    _live(seat);
    _aim = a;
    _changed();
  }

  PoolGame _live(int seat) {
    final g = _game;
    if (g == null || _phase != Phase.playing) throw const RoomError('no game is on');
    if (_paused) throw const RoomError('the game is paused');
    if (_settling) throw const RoomError('wait for the balls to stop');
    if (g.winner >= 0) throw const RoomError('the game is over');
    if (seat != g.turn) throw const RoomError('it is not your turn');
    return g;
  }

  /// Takes a shot for [seat]. Throws with the reason when refused.
  void shoot(int seat, Shot shot, {int? call, String powerup = ''}) {
    final g = _live(seat);
    if (g.inHand) throw const RoomError('place the cue ball first');
    if (!shot.angle.isFinite || !shot.power.isFinite) {
      throw const RoomError('that is not a shot');
    }
    if (g.onEight && g.options.callEight && (call == null || call < 0 || call > 5)) {
      throw const RoomError('name the pocket for the eight');
    }
    var s = Shot(shot.angle, shot.power.clamp(0.0, 1.0),
        side: shot.side.clamp(-1.0, 1.0), top: shot.top.clamp(-1.0, 1.0));
    var pockets = 1.0;
    if (powerup.isNotEmpty) {
      final p = _seats[seat]!.power;
      if (!(p[powerup] != null && p[powerup]! > 0)) {
        throw const RoomError('no such powerup left');
      }
      switch (powerup) {
        case 'power':
          s = Shot(s.angle, s.power, side: s.side, top: s.top, boost: 4 / 3);
        case 'spin':
          s = Shot(s.angle, s.power, side: s.side, top: s.top, reach: 1.8);
        case 'wide':
          pockets = 1.25;
        case 'sight':
          break;
        default:
          throw const RoomError('no such powerup');
      }
      p[powerup] = p[powerup]! - 1;
    }
    _perform(seat, s, call: call, powerup: powerup, pockets: pockets);
    _nudge();
  }

  void _perform(int seat, Shot s, {int? call, String powerup = '', double pockets = 1}) {
    final g = _game!;
    final before = [for (final b in g.balls) (b.id, b.x, b.y, b.pocket)];
    final out = g.shoot(s, call: call, pockets: pockets);
    _aim = null;
    _shot = ShotRecord(
      id: ++_shotId,
      seat: seat,
      shot: s,
      before: before,
      duration: out.duration,
      speed: _config.get<double>('motion.speed'),
      pocketed: out.pocketed,
      fouls: out.fouls,
      next: out.next,
      inHand: out.inHand,
      winner: out.winner,
      ending: out.ending,
      firstHit: out.firstHit,
      call: call,
      powerup: powerup,
      pockets: pockets,
      assigned: out.assigned,
      spotted: out.spotted,
      text: _describe(g, out, seat),
    );
    _remark(g, out, seat);
    // From this moment nobody may move until the balls have stopped.
    _settling = true;
    _changed();
  }

  String _describe(PoolGame g, Outcome o, int seat) {
    final who = _seats[seat]!.plan.name, you = who == 'You';
    String verb(String one, String many) => you ? one : many;
    if (o.winner >= 0) {
      final w = _seats[o.winner]!.plan.name;
      return '$w ${w == 'You' ? 'win' : 'wins'}: ${o.ending.toLowerCase()}';
    }
    final parts = <String>[];
    if (o.assigned != null) {
      parts.add('$who ${verb('have', 'has')} ${o.assigned!.label.toLowerCase()}');
    }
    final potted = o.potted;
    if (potted.isNotEmpty) {
      parts.add('$who ${verb('pocket', 'pockets')} the ${potted.join(', ')}');
    }
    if (o.foul) parts.add('Foul: ${o.fouls.first.toLowerCase()}');
    if (parts.isEmpty) parts.add('$who ${verb('miss', 'misses')}');
    return parts.join('. ');
  }

  void _remark(PoolGame g, Outcome o, int seat) {
    bool cpu(int i) => _seats[i]?.plan.kind == SeatKind.cpu;
    final other = 1 - seat;
    if (o.winner >= 0) return;
    if (o.foul && cpu(other)) {
      _talk.happened('youFoul', about: seat, by: other, chance: .6);
    } else if (o.foul && cpu(seat)) {
      _talk.happened('scratch', by: seat, chance: .5);
    } else if (o.potted.isNotEmpty && cpu(seat)) {
      _talk.happened('pot', by: seat, chance: .3);
    } else if (o.potted.isEmpty && cpu(seat)) {
      _talk.happened('miss', by: seat, chance: .25);
    } else if (o.potted.isNotEmpty && cpu(other)) {
      _talk.happened('youPot', about: seat, by: other, chance: .3);
    }
  }

  // ---- CPU -----------------------------------------------------------------------

  Future<void> _cpuTurn(SeatPlan plan) async {
    final g = _game!;
    final seat = g.turn;
    final dec = await _decide(g, plan.settings);
    if (_closed) return;
    final think = _config.thinkFor(plan.settings);
    if (_seats[seat]?.plan.kind != SeatKind.cpu || g.turn != seat) return;
    if (dec.place != null) {
      g.placeCue(dec.place!.$1, dec.place!.$2);
      _changed();
      await _sleep(0.7);
    }
    if (_closed) return;
    _aim = Aim(dec.shot.angle, dec.shot.power,
        side: dec.shot.side, top: dec.shot.top, call: dec.call);
    _changed();
    await _sleep(think);
    if (_closed || _seats[seat]?.plan.kind != SeatKind.cpu || g.turn != seat) return;
    _perform(seat, dec.shot, call: dec.call);
  }

  /// What the CPU in [own] settings would do now.
  Future<Decision> _decide(PoolGame g, Map<String, Object?> own) async {
    final skill = _config.skillFor(own);
    final seed = _random.nextInt(1 << 30);
    if (thinkInline) return _think(_args(g, skill, seed));
    final args = _args(g, skill, seed);
    final r = await Isolate.run(() => _think(args));
    return r;
  }

  /// A strong player's shot for [seat], for hints. Works whoever's turn it is.
  Future<Decision> hint(int seat) async {
    final g = _game;
    if (g == null) throw const RoomError('no game is on');
    if (seat != g.turn) throw const RoomError('it is not your turn');
    final c = g.copy();
    final args = _args(c, skillFor('expert', 1), _random.nextInt(1 << 30), clean: true);
    return thinkInline ? _think(args) : Isolate.run(() => _think(args));
  }

  static Map<String, Object?> _args(PoolGame g, Skill s, int seed, {bool clean = false}) => {
        'game': g.toJson(),
        'spec': [g.spec.length, g.spec.width, g.spec.cornerMouth, g.spec.sideMouth],
        'skill': [s.aim, s.power, s.care, s.position, s.english, s.safety, s.mistakes],
        'seed': seed,
        'clean': clean,
      };

  // ---- views -----------------------------------------------------------------------

  TableState stateFor(int me) {
    final g = _game;
    final c = _config;
    return TableState(
      version: _version,
      phase: _phase,
      game: _number,
      games: c.get('table.games'),
      me: me,
      seats: [
        for (final s in _seats)
          s == null
              ? null
              : SeatInfo(s.plan.name, s.plan.kind, s.cash, s.wins,
                  s.plan.kind == SeatKind.cpu ? _levelText(s.plan) : '',
                  avatar: s.plan.avatar, cue: s.plan.chip)
      ],
      spec: g?.spec ?? c.spec,
      pool: g,
      fee: c.get('table.fee'),
      toAct: g?.turn ?? 0,
      settling: _settling,
      paused: _paused,
      aim: _aim,
      shot: _shot,
      clock: _phase == Phase.playing && !_settling && !_paused && c.get<int>('table.clock') > 0
          ? max(0, c.get<int>('table.clock') - (_turnStart == null ? 0 : DateTime.now().difference(_turnStart!).inMilliseconds / 1000 * scale)).toDouble()
          : 0,
      powerLeft: [for (final s in _seats) s?.power ?? const {}],
      hintOk: c.get('play.hints'),
      talk: [for (final r in _talk.said.reversed.take(60).toList().reversed) r],
    );
  }

  String _levelText(SeatPlan p) {
    final s = _config.skillFor(p.settings);
    final n = 3 - (s.aim * 1.1).clamp(0, 3.0);
    return n >= 2.4 ? 'Sharp' : n >= 1.5 ? 'Steady' : n >= 0.7 ? 'Casual' : 'Learner';
  }

  @override
  Map<String, Object?> viewFor(int seat) => stateFor(seat).toJson();

  void close() {
    _closed = true;
    _talk.stop();
    _clockTimer?.cancel();
    _nudge();
    final w = _wake;
    if (w != null && !w.isCompleted) w.complete();
    final r = _resumed;
    if (r != null && !r.isCompleted) r.complete();
    _changes.close();
  }
}

/// Runs on another isolate: what [Brain] would do with these arguments.
Decision _think(Map<String, Object?> a) {
  final sp = (a['spec'] as List).cast<double>();
  final spec = TableSpec(length: sp[0], width: sp[1], cornerMouth: sp[2], sideMouth: sp[3]);
  final g = PoolGame.fromJson(spec, (a['game'] as Map).cast());
  final k = (a['skill'] as List).cast<num>();
  final skill = Skill(
      aim: k[0].toDouble(),
      power: k[1].toDouble(),
      care: k[2].toInt(),
      position: k[3].toDouble(),
      english: k[4].toDouble(),
      safety: k[5].toDouble(),
      mistakes: k[6].toDouble());
  return Brain(skill, seed: a['seed'] as int).decide(g);
}
