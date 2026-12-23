import 'dart:math';

import 'ball.dart';
import 'geometry.dart';
import 'physics.dart';
import 'rack.dart';
import 'shot.dart';

enum Group {
  solids('Solids'),
  stripes('Stripes');

  const Group(this.label);
  final String label;
  Group get other => this == solids ? stripes : solids;
  bool has(int ball) => this == solids ? ball >= 1 && ball <= 7 : ball >= 9;
}

/// Choices the rules leave open.
class RuleOptions {
  const RuleOptions(
      {this.callEight = true,
      this.handAnywhere = true,
      this.eightOnBreak = 'spot'});

  /// Whether the eight has to be called into a pocket.
  final bool callEight;

  /// Ball in hand after a foul: anywhere on the table, or only behind the
  /// head string.
  final bool handAnywhere;

  /// An eight on the break: 'spot' puts it back and play goes on, 'win' wins.
  final String eightOnBreak;

  Map<String, Object?> toJson() => {
        'callEight': callEight,
        'handAnywhere': handAnywhere,
        'eightOnBreak': eightOnBreak,
      };
  factory RuleOptions.fromJson(Map<String, Object?> j) => RuleOptions(
      callEight: j['callEight'] as bool? ?? true,
      handAnywhere: j['handAnywhere'] as bool? ?? true,
      eightOnBreak: j['eightOnBreak'] as String? ?? 'spot');
}

/// What happened in one shot, as far as the rules are concerned.
class Outcome {
  Outcome(this.shooter, this.events, this.duration);

  /// Who took the shot.
  final int shooter;
  final List<SimEvent> events;

  /// Seconds the balls took to settle.
  final double duration;

  /// The first ball the cue ball touched, or null.
  int? firstHit;

  /// Every ball pocketed, in order, as (ball, pocket). The cue ball too.
  final List<(int, int)> pocketed = [];

  /// What went wrong, in words. Empty when the shot was fair.
  final List<String> fouls = [];

  /// The group the shooter was given by this shot, if any.
  Group? assigned;

  /// Who won, as of this shot, and why. -1 when play goes on.
  int winner = -1;
  String ending = '';

  /// Whose turn it is next, and whether they must place the cue ball.
  int next = 0;
  bool inHand = false;

  /// A ball put back on the table: (ball, x, y).
  final List<(int, double, double)> spotted = [];

  bool get foul => fouls.isNotEmpty;
  bool get scratched => pocketed.any((p) => p.$1 == cueBall);

  /// Object balls pocketed.
  List<int> get potted => [
        for (final p in pocketed)
          if (p.$1 != cueBall) p.$1
      ];
}

/// The state of a game of pool, and the rules that move it on. One of these
/// belongs to the table; everyone else sees copies.
class PoolGame {
  PoolGame(this.spec, this.variant,
      {this.options = const RuleOptions(), int seed = 0, this.players = 2}) {
    rerack(seed);
  }

  PoolGame._(this.spec, this.variant, this.options, this.players, this.balls);

  final TableSpec spec;
  final Variant variant;
  final RuleOptions options;
  final int players;

  /// Every ball, the cue ball first. Pocketed balls stay in the list.
  List<Ball> balls = [];

  int turn = 0;

  /// What each player shoots at, once the table is no longer open.
  List<Group?> groups = [null, null];
  bool get open => variant == Variant.eight && groups[0] == null;

  /// Nothing has been hit yet.
  bool breaking = true;

  /// The player to move holds the cue ball in their hand.
  bool inHand = true;

  /// ...but may only put it behind the head string.
  bool behindLine = true;
  int winner = -1;
  String ending = '';

  /// Shots taken, fouls and balls pocketed, for each player.
  List<int> shots = [0, 0], fouls = [0, 0], potted = [0, 0];

  Ball get cue => balls[cueBall];

  Ball ball(int id) => balls.firstWhere((b) => b.id == id);

  Iterable<Ball> get objects => balls.where((b) => b.id != cueBall);
  Iterable<Ball> get onTable => objects.where((b) => b.live);

  /// Racks a fresh set of balls and starts the game over.
  void rerack(int seed) {
    balls = rackBalls(spec, variant, seed);
    turn = 0;
    groups = [null, null];
    breaking = true;
    inHand = true;
    behindLine = true;
    winner = -1;
    ending = '';
    shots = [0, 0];
    fouls = [0, 0];
    potted = [0, 0];
  }

  PoolGame copy() => PoolGame._(spec, variant, options, players,
      [for (final b in balls) b.copy()])
    ..turn = turn
    ..groups = List.of(groups)
    ..breaking = breaking
    ..inHand = inHand
    ..behindLine = behindLine
    ..winner = winner
    ..ending = ending
    ..shots = List.of(shots)
    ..fouls = List.of(fouls)
    ..potted = List.of(potted);

  int remaining(Group g) => onTable.where((b) => g.has(b.id)).length;

  /// The balls the player to move may touch first.
  Set<int> get targets {
    final live = [for (final b in onTable) b.id];
    switch (variant) {
      case Variant.free:
        return live.toSet();
      case Variant.nine:
        return live.isEmpty ? {} : {live.reduce(min)};
      case Variant.eight:
        if (breaking) return live.toSet();
        final g = groups[turn];
        if (g == null) return {for (final n in live) if (n != 8) n};
        final own = [for (final n in live) if (g.has(n)) n];
        return own.isEmpty ? {8} : own.toSet();
    }
  }

  /// Whether the player to move is shooting at the eight.
  bool get onEight {
    if (variant != Variant.eight || breaking) return false;
    final g = groups[turn];
    return g != null && remaining(g) == 0 && ball(8).live;
  }

  /// Whether the cue ball may be put at ([x], [y]).
  bool canPlace(double x, double y) {
    if (!inHand) return false;
    if (!spec.onCloth(x, y)) return false;
    if (behindLine && x > spec.headString) return false;
    for (final b in onTable) {
      final dx = b.x - x, dy = b.y - y;
      if (dx * dx + dy * dy < 4 * ballRadius * ballRadius + 1e-6) return false;
    }
    return true;
  }

  /// The nearest legal place to ([x], [y]) for the cue ball.
  (double, double) nearestPlace(double x, double y) {
    final l = spec.length, w = spec.width;
    final xmax = behindLine ? spec.headString : l - ballRadius;
    var px = x.clamp(ballRadius, xmax), py = y.clamp(ballRadius, w - ballRadius);
    if (canPlaceAt(px, py)) return (px, py);
    // Spiral outwards in small steps.
    for (var r = 0.005; r < 1.5; r += 0.005) {
      for (var k = 0; k < 24; k++) {
        final a = k * pi / 12;
        final cx = (x + r * cos(a)).clamp(ballRadius, xmax);
        final cy = (y + r * sin(a)).clamp(ballRadius, w - ballRadius);
        if (canPlaceAt(cx, cy)) return (cx, cy);
      }
    }
    return spec.headSpot;
  }

  bool canPlaceAt(double x, double y) {
    for (final b in onTable) {
      final dx = b.x - x, dy = b.y - y;
      if (dx * dx + dy * dy < 4 * ballRadius * ballRadius + 1e-6) return false;
    }
    return spec.onCloth(x, y) && !(behindLine && x > spec.headString);
  }

  /// Puts the cue ball down. Throws [StateError] if that is not allowed.
  void placeCue(double x, double y) {
    if (!canPlace(x, y)) throw StateError('the cue ball cannot go there');
    cue
      ..x = x
      ..y = y
      ..pocket = -1
      ..stop();
    inHand = false;
  }

  /// Takes a stroke for the player to move. [call] is the pocket named for the
  /// eight, when the rules ask for one.
  Outcome shoot(Shot shot, {int? call, double pockets = 1}) {
    if (winner >= 0) throw StateError('the game is over');
    if (inHand) throw StateError('place the cue ball first');
    final me = turn;
    final wasBreak = breaking;
    final target = targets;
    final cleared = onEight;
    final lowestBefore = target;
    final world = World(spec.scaled(pockets), balls, events: <SimEvent>[]);
    shot.strike(cue);
    while (!world.settled && world.time < 60) {
      world.advance(1 / 120);
    }
    if (!world.settled) {
      for (final b in balls) {
        b.stop();
      }
    }
    final out = Outcome(me, world.events!, world.time);
    _read(out);
    shots[me]++;
    breaking = false;
    switch (variant) {
      case Variant.free:
        _free(out, wasBreak);
      case Variant.eight:
        _eight(out, wasBreak, target, cleared, call);
      case Variant.nine:
        _nine(out, wasBreak, lowestBefore);
    }
    return out;
  }

  /// First contact and pockets, from the events.
  void _read(Outcome o) {
    double? contact;
    final onRail = <int>{};
    var railAfter = false;
    for (final e in o.events) {
      switch (e.kind) {
        case EventKind.hit:
          if (o.firstHit == null && (e.a == cueBall || e.b == cueBall)) {
            o.firstHit = e.a == cueBall ? e.b : e.a;
            contact = e.time;
          }
        case EventKind.cushion:
          if (e.a != cueBall) onRail.add(e.a);
          if (contact != null) railAfter = true;
        case EventKind.pocket:
          o.pocketed.add((e.a, e.b));
        case EventKind.off:
          o.pocketed.add((e.a, 6));
      }
    }
    _railBalls = onRail.length;
    _railAfterContact = railAfter;
  }

  int _railBalls = 0;
  bool _railAfterContact = false;

  /// The common fouls: no contact, wrong ball, no rail, scratch.
  void _fouls(Outcome o, bool wasBreak, Set<int> legal) {
    if (o.scratched) {
      o.fouls.add(o.pocketed.any((p) => p.$1 == cueBall && p.$2 == 6)
          ? 'The cue ball left the table'
          : 'Scratch');
    }
    final first = o.firstHit;
    if (first == null) {
      o.fouls.add('The cue ball hit nothing');
    } else if (!wasBreak && !legal.contains(first)) {
      o.fouls.add(variant == Variant.nine
          ? 'Hit the ${legal.first} first'
          : 'Wrong ball first');
    }
    if (wasBreak) {
      if (o.potted.isEmpty && _railBalls < 4) {
        o.fouls.add('Fewer than four balls reached a cushion on the break');
      }
    } else if (first != null && o.potted.isEmpty && !_railAfterContact) {
      o.fouls.add('No ball reached a cushion');
    }
  }

  /// Everything that follows a foul or a turn changing hands.
  void _pass(Outcome o, {required bool keep, required bool wasBreak}) {
    final me = o.shooter;
    if (o.foul) fouls[me]++;
    if (keep && !o.foul) {
      turn = me;
      inHand = false;
    } else {
      turn = (me + 1) % players;
      inHand = o.foul;
      behindLine = wasBreak && o.scratched
          ? true
          : !options.handAnywhere && o.foul;
    }
    if (o.scratched) {
      cue
        ..pocket = -1
        ..x = spec.headSpot.$1
        ..y = spec.headSpot.$2
        ..stop();
      if (!o.foul) inHand = true;
    }
    o.next = turn;
    o.inHand = inHand;
  }

  void _free(Outcome o, bool wasBreak) {
    potted[o.shooter] += o.potted.length;
    if (o.scratched) {
      cue
        ..pocket = -1
        ..x = spec.headSpot.$1
        ..y = spec.headSpot.$2
        ..stop();
      inHand = true;
      behindLine = false;
    }
    o.next = turn;
    o.inHand = inHand;
  }

  void _eight(Outcome o, bool wasBreak, Set<int> legal, bool onEightBefore,
      int? call) {
    final me = o.shooter, other = (me + 1) % players;
    _fouls(o, wasBreak, legal);
    var potted8 = false, eightPocket = -1;
    for (final (id, pocket) in o.pocketed) {
      if (id == 8) {
        potted8 = true;
        eightPocket = pocket;
      }
    }
    final objects = o.potted.where((n) => n != 8).toList();
    if (potted8) {
      if (wasBreak) {
        if (options.eightOnBreak == 'win' && !o.foul) {
          o.winner = me;
          o.ending = 'Pocketed the eight on the break';
        } else {
          _respot(o, 8);
        }
      } else {
        final needCall = options.callEight;
        final right = !needCall || (call != null && call == eightPocket);
        if (onEightBefore && !o.foul && right) {
          o.winner = me;
          o.ending = 'Pocketed the eight';
        } else {
          o.winner = other;
          o.ending = !onEightBefore
              ? 'Pocketed the eight too soon'
              : o.foul
                  ? 'Pocketed the eight on a foul'
                  : 'The eight went in the wrong pocket';
        }
      }
    }
    // The first ball down on an open table gives each player a group.
    if (!wasBreak && open && !o.foul && objects.isNotEmpty && o.winner < 0) {
      final g = Group.values.firstWhere((g) => g.has(objects.first));
      groups[me] = g;
      groups[other] = g.other;
      o.assigned = g;
    }
    potted[me] += objects.length;
    final keep = objects.isNotEmpty &&
        (wasBreak || groups[me] == null || objects.any((n) => groups[me]!.has(n)));
    if (o.winner >= 0) {
      winner = o.winner;
      ending = o.ending;
      o.next = turn;
      o.inHand = false;
      if (o.foul) fouls[me]++;
      return;
    }
    _pass(o, keep: keep, wasBreak: wasBreak);
  }

  void _nine(Outcome o, bool wasBreak, Set<int> legal) {
    final me = o.shooter;
    _fouls(o, wasBreak, legal);
    final objects = o.potted;
    if (objects.contains(9)) {
      if (o.foul) {
        _respot(o, 9);
      } else {
        o.winner = me;
        o.ending = 'Pocketed the nine';
      }
    }
    potted[me] += objects.length;
    if (o.winner >= 0) {
      winner = o.winner;
      ending = o.ending;
      o.next = turn;
      o.inHand = false;
      return;
    }
    _pass(o, keep: objects.isNotEmpty, wasBreak: wasBreak);
  }

  /// Puts a pocketed ball back on the long string, at the foot spot or as
  /// near behind it as there is room.
  void _respot(Outcome o, int id) {
    final b = ball(id);
    final (fx, fy) = spec.footSpot;
    bool free(double x) {
      for (final c in onTable) {
        if (c.id == id) continue;
        final dx = c.x - x, dy = c.y - fy;
        if (dx * dx + dy * dy < 4 * ballRadius * ballRadius + 1e-6) return false;
      }
      return true;
    }

    var x = fx;
    while (x <= spec.length - ballRadius && !free(x)) {
      x += 0.001;
    }
    if (x > spec.length - ballRadius) {
      x = fx;
      while (x >= ballRadius && !free(x)) {
        x -= 0.001;
      }
    }
    b
      ..pocket = -1
      ..x = x
      ..y = fy
      ..stop();
    o.spotted.add((id, x, fy));
  }

  Map<String, Object?> toJson() => {
        'variant': variant.name,
        'options': options.toJson(),
        'players': players,
        'balls': [
          for (final b in balls)
            [b.id, _r(b.x), _r(b.y), b.pocket]
        ],
        'turn': turn,
        'groups': [for (final g in groups) g?.name],
        'breaking': breaking,
        'inHand': inHand,
        'behindLine': behindLine,
        'winner': winner,
        'ending': ending,
        'shots': shots,
        'fouls': fouls,
        'potted': potted,
      };

  static double _r(double v) => (v * 1e6).roundToDouble() / 1e6;

  factory PoolGame.fromJson(TableSpec spec, Map<String, Object?> j) {
    final g = PoolGame._(
        spec,
        Variant.values.byName(j['variant'] as String),
        RuleOptions.fromJson((j['options'] as Map).cast()),
        j['players'] as int,
        [
          for (final b in j['balls'] as List)
            Ball((b as List)[0] as int, (b[1] as num).toDouble(),
                (b[2] as num).toDouble())
              ..pocket = b[3] as int
        ]);
    g
      ..turn = j['turn'] as int
      ..groups = [
        for (final n in j['groups'] as List) n == null ? null : Group.values.byName(n as String)
      ]
      ..breaking = j['breaking'] as bool
      ..inHand = j['inHand'] as bool
      ..behindLine = j['behindLine'] as bool
      ..winner = j['winner'] as int
      ..ending = j['ending'] as String
      ..shots = (j['shots'] as List).cast<int>()
      ..fouls = (j['fouls'] as List).cast<int>()
      ..potted = (j['potted'] as List).cast<int>();
    return g;
  }
}
