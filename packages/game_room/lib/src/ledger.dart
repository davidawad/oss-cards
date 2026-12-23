import 'dart:math';

/// One finished hand or round, from one player's side.
class Played {
  const Played({
    required this.at,
    required this.number,
    required this.net,
    required this.risked,
    required this.pot,
    required this.unit,
    required this.stack,
    required this.won,
    this.session = '',
    this.seconds = 0,
    this.facts = const {},
  });
  final DateTime at;
  final String session;

  /// Its number at the table, from 1.
  final int number;

  /// Chips won or lost, chips put in, everything that was in the middle, and
  /// chips in front of the player afterwards.
  final int net, risked, pot, stack;

  /// What a win is measured in: the big blind, or the ante.
  final int unit;
  final bool won;

  /// Playing time, without pauses.
  final double seconds;

  /// Counts that only this game has.
  final Map<String, num> facts;

  /// The chips changed while nobody was looking, so only [net] is known.
  bool get unseen => facts.containsKey('unseen');
  num fact(String k) => facts[k] ?? 0;

  Played inSession(String id) => Played(
      at: at,
      number: number,
      net: net,
      risked: risked,
      pot: pot,
      unit: unit,
      stack: stack,
      won: won,
      session: id,
      seconds: seconds,
      facts: facts);

  Map<String, Object?> toJson() => {
        'at': at.millisecondsSinceEpoch,
        's': session,
        'n': number,
        'net': net,
        'risked': risked,
        'pot': pot,
        'unit': unit,
        'stack': stack,
        'won': won,
        'sec': double.parse(seconds.toStringAsFixed(1)),
        'facts': facts,
      };
  factory Played.fromJson(Map<String, Object?> j) => Played(
        at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
        session: j['s'] as String,
        number: j['n'] as int,
        net: j['net'] as int,
        risked: j['risked'] as int,
        pot: j['pot'] as int,
        unit: j['unit'] as int,
        stack: j['stack'] as int,
        won: j['won'] as bool,
        seconds: (j['sec'] as num).toDouble(),
        facts: (j['facts'] as Map).cast(),
      );
}

/// One visit to a table, from buying in to leaving.
class Session {
  Session._(this.id, this.start, this.game, this.unit, this.bought, this.people,
      this.cpus)
      : stack = bought;
  final String id, game;
  final DateTime start;
  final int unit, people, cpus;

  /// Null while still at the table.
  DateTime? end;

  /// Every chip brought to the table, and chips the table handed back when it
  /// resets stacks between hands.
  int bought, returned = 0;

  /// Chips in front of the player now, or taken away at the end.
  int stack;
  int hands = 0;
  double seconds = 0;
  DateTime? _last;
  bool get open => end == null;
  int get profit => stack + returned - bought;
}

class NotEnoughChips implements Exception {
  const NotEnoughChips(this.short);

  /// How many more chips are needed.
  final int short;
  @override
  String toString() => 'You are $short chips short';
}

/// Play money: a balance, every session, and every hand. It is a list of
/// events; [sink] sees each new one, and [replay] reads them back.
class Ledger {
  Ledger({this.start = 10000});
  int start;
  int topUps = 0;
  final Map<String, Session> _sessions = {};
  final List<Played> plays = [];
  void Function(Map<String, Object?> event)? sink;

  /// Newest first.
  List<Session> get sessions => _sessions.values.toList().reversed.toList();
  Session? session(String id) => _sessions[id];
  List<Played> playsOf(String id) =>
      [for (final p in plays) if (p.session == id) p];

  /// Chips not at a table, chips at one, and both.
  int get balance => _sessions.values.fold(
      start + topUps, (t, s) => t + s.returned - s.bought + (s.open ? 0 : s.stack));
  int get atTable =>
      _sessions.values.fold(0, (t, s) => t + (s.open ? s.stack : 0));
  int get worth => balance + atTable;

  /// Sits down with [chips]. With [lend], a short balance is topped up, for a
  /// table whose host has already set the stack.
  Session buyIn(int chips,
      {required String game,
      required int unit,
      int people = 1,
      int cpus = 0,
      bool lend = false,
      DateTime? now}) {
    if (chips <= 0) throw ArgumentError('buy in with at least one chip');
    if (chips > balance && !lend) throw NotEnoughChips(chips - balance);
    final at = now ?? DateTime.now();
    _lend(chips, at);
    var id = 's${at.millisecondsSinceEpoch}';
    while (_sessions.containsKey(id)) {
      id += 'b';
    }
    _do({
      't': 'open',
      'at': at.millisecondsSinceEpoch,
      's': id,
      'game': game,
      'unit': unit,
      'chips': chips,
      'people': people,
      'cpus': cpus,
    });
    return _sessions[id]!;
  }

  /// Brings more chips to the table. [record] notices the table's own rebuys
  /// by itself; this is for one made by hand.
  void rebuy(String id, int chips, {DateTime? now}) {
    if (chips <= 0) throw ArgumentError('add at least one chip');
    if (chips > balance) throw NotEnoughChips(chips - balance);
    _do({
      't': 'chips',
      'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
      's': id,
      'chips': chips,
    });
  }

  /// Adds a finished hand. If the player started it with more or fewer chips
  /// than they last had, the table refilled or reset their stack in between.
  void record(String id, Played p) {
    final s = _sessions[id];
    if (s == null || !s.open) throw StateError('that session is over');
    final change = p.stack - p.net - s.stack;
    if (change != 0) {
      _lend(change, p.at);
      _do({
        't': 'chips',
        'at': p.at.millisecondsSinceEpoch,
        's': id,
        'chips': change,
      });
    }
    _do({'t': 'play', ...p.inSession(id).toJson()});
  }

  /// Leaves the table with whatever is in front of the player.
  Session cashOut(String id, {DateTime? now}) {
    final s = _sessions[id]!;
    if (s.open) {
      _do({
        't': 'close',
        'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
        's': id,
      });
    }
    return s;
  }

  void topUp(int chips, {DateTime? now}) {
    if (chips <= 0) throw ArgumentError('add at least one chip');
    _do({
      't': 'top',
      'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
      'chips': chips,
    });
  }

  void _lend(int chips, DateTime at) {
    if (chips > balance) topUp(chips - balance, now: at);
  }

  /// Ends sessions a crash left open, at the last chips they were seen with.
  void closeLoose() {
    for (final s in _sessions.values.where((s) => s.open).toList()) {
      cashOut(s.id, now: s._last ?? s.start);
    }
  }

  void clear() {
    _sessions.clear();
    plays.clear();
    topUps = 0;
  }

  void _do(Map<String, Object?> e) {
    replay(e);
    sink?.call(e);
  }

  /// Applies one saved event. Throws on anything it cannot read.
  void replay(Map<String, Object?> e) {
    DateTime at() => DateTime.fromMillisecondsSinceEpoch(e['at'] as int);
    Session of() =>
        _sessions[e['s']] ?? (throw const FormatException('no such session'));
    switch (e['t']) {
      case 'open':
        final id = e['s'] as String;
        _sessions[id] = Session._(id, at(), e['game'] as String,
            e['unit'] as int, e['chips'] as int, e['people'] as int, e['cpus'] as int);
      case 'chips':
        final s = of(), n = e['chips'] as int;
        n > 0 ? s.bought += n : s.returned -= n;
        s.stack += n;
        s._last = at();
      case 'play':
        final p = Played.fromJson(e), s = of();
        plays.add(p);
        s
          ..stack = p.stack
          ..seconds += p.seconds
          .._last = p.at;
        if (!p.unseen) s.hands++;
      case 'close':
        of().end = at();
      case 'start':
        start = e['chips'] as int;
      case 'top':
        topUps += e['chips'] as int;
      default:
        throw const FormatException('unknown entry');
    }
  }

  /// Every hand as a spreadsheet.
  String csv() {
    final extra = {for (final p in plays) ...p.facts.keys}.toList()..sort();
    String q(String s) => '"${s.replaceAll('"', '""')}"';
    return [
      ['time', 'game', 'session', 'hand', 'net', 'put in', 'pot', 'unit', //
        'won', 'stack', 'seconds', ...extra].map(q).join(','),
      for (final p in plays)
        [
          p.at.toIso8601String(),
          q(_sessions[p.session]?.game ?? ''),
          p.session,
          p.number,
          p.net,
          p.risked,
          p.pot,
          p.unit,
          p.won ? 1 : 0,
          p.stack,
          p.seconds.toStringAsFixed(1),
          for (final k in extra) p.facts[k] ?? '',
        ].join(','),
    ].join('\n');
  }
}

/// Figures over any set of hands. A null figure cannot be worked out yet.
class Stats {
  Stats(Iterable<Played> all, {this.bought = 0})
      : hands = [for (final p in all) if (!p.unseen) p] {
    var total = 0, high = 0;
    final run = [0];
    for (final p in all) {
      total += p.net;
      high = max(high, total);
      downswing = max(downswing, high - total);
      run.add(total);
    }
    net = total;
    series = run;
    final n = hands.length;
    if (n == 0) return;
    wonShare = hands.where((p) => p.won).length / n;
    final risked = hands.fold(0, (t, p) => t + p.risked);
    if (risked > 0) returnOnRisk = net / risked;
    if (bought > 0) roi = net / bought;
    final seconds = all.fold(0.0, (t, p) => t + p.seconds);
    if (seconds >= 60) perHour = net / seconds * 3600;
    best = hands.reduce((a, b) => b.net > a.net ? b : a);
    worst = hands.reduce((a, b) => b.net < a.net ? b : a);
    biggestPot = hands.map((p) => p.pot).reduce(max);
    if (n < 2) return;
    final x = [for (final p in hands) p.net / p.unit];
    final mean = x.reduce((a, b) => a + b) / n;
    final spread = x.fold(0.0, (t, v) => t + (v - mean) * (v - mean)) / (n - 1);
    rate = mean * 100;
    rateError = sqrt(spread / n) * 100;
  }

  final List<Played> hands;

  /// Chips brought to the tables these hands came from.
  final int bought;
  late final int net;

  /// The running total after each hand, from 0.
  late final List<int> series;

  /// The furthest the running total ever fell from a high.
  int downswing = 0;
  int biggestPot = 0;
  double? wonShare, returnOnRisk, roi, perHour;

  /// Units won per 100 hands, and its standard error.
  double? rate, rateError;
  Played? best, worst;

  /// The range the true win rate is in, 19 times out of 20.
  (double, double)? get range => rate == null
      ? null
      : (rate! - 1.96 * rateError!, rate! + 1.96 * rateError!);

  /// Whether the result is more than luck would explain. One big pot can carry
  /// a short run, so below 200 hands the answer is always no.
  bool get sure =>
      hands.length >= 200 && range != null && (range!.$1 > 0 || range!.$2 < 0);
}

/// A figure on the statistics page, with what it means.
class StatRow {
  const StatRow(this.label, this.value, this.doc);
  final String label, value, doc;
}

class StatGroup {
  const StatGroup(this.title, this.rows);
  final String title;
  final List<StatRow> rows;
}

String percentOf(num part, num whole) =>
    whole == 0 ? 'None yet' : '${(part / whole * 100).round()}%';

/// Adds up playing time between looks at a table: pauses do not count, and a
/// long silence counts as a short one.
class PlayClock {
  PlayClock([DateTime Function()? now]) : now = now ?? DateTime.now;
  final DateTime Function() now;
  DateTime? _last;
  double _seconds = 0;
  void look({required bool paused}) {
    final t = now(), last = _last;
    if (last != null && !_paused) {
      _seconds += min(180, t.difference(last).inMilliseconds / 1000);
    }
    _last = t;
    _paused = paused;
  }

  bool _paused = false;
  double take() {
    final s = _seconds;
    _seconds = 0;
    return s;
  }
}

/// Notices hands that came and went unseen, on a connection that stalled.
class StackWatch {
  int? _first, _stack;
  int _number = 0;
  bool _resets = false, _open = false;

  /// Call when hand [number] is first seen, starting with [start] chips.
  /// Returns chips won or lost in unseen hands and the stack they left, or
  /// null.
  ({int net, int stack})? begin(int number, int start) {
    final last = _stack, missed = _open || _number > 0 && number > _number + 1;
    _first ??= start;
    int? net;
    if (last != null && last != start) {
      if (!missed) {
        if (last > 0) _resets = true;
      } else if (!_resets) {
        // Back at exactly the first stack from below: they went broke unseen.
        net = start == _first && start > last ? -last : start - last;
      }
    }
    _number = number;
    _stack = start;
    _open = true;
    return net == null ? null : (net: net, stack: last! + net);
  }

  /// Call for a hand this player sat out.
  void skip(int number) => _number = number;

  /// Call when that hand is over.
  void end(int stack) {
    _stack = stack;
    _open = false;
  }
}

/// A record that chips moved while the connection was down.
Played unseenPlay(({int net, int stack}) x,
        {required int number, required int unit, required DateTime at}) =>
    Played(
        at: at,
        number: number,
        net: x.net,
        risked: 0,
        pot: 0,
        unit: unit,
        stack: x.stack,
        won: false,
        facts: const {'unseen': 1});
