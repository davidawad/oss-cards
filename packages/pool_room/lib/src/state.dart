import 'package:game_room/game_room.dart' show Remark, SeatKind;
import 'package:pool_core/pool_core.dart';

/// waiting: empty chairs. playing: a game is on. over: a game has just ended.
/// finished: the last game of the set is over.
enum Phase { waiting, playing, over, finished }

class SeatInfo {
  const SeatInfo(this.name, this.kind, this.cash, this.wins, this.detail,
      {this.avatar = '', this.cue = ''});
  final String name, detail, avatar, cue;
  final SeatKind kind;

  /// Chips in front of the player, and games won since sitting down.
  final int cash, wins;

  Map<String, Object?> toJson() => {
        'name': name,
        'kind': kind.name,
        'cash': cash,
        'wins': wins,
        'detail': detail,
        'avatar': avatar,
        'cue': cue,
      };
  factory SeatInfo.fromJson(Map<String, Object?> j) => SeatInfo(
      j['name'] as String,
      SeatKind.values.byName(j['kind'] as String),
      j['cash'] as int,
      j['wins'] as int,
      j['detail'] as String? ?? '',
      avatar: j['avatar'] as String? ?? '',
      cue: j['cue'] as String? ?? '');
}

/// What the player at the table is lining up: shown to everyone, so an
/// opponent can watch the cue swing.
class Aim {
  const Aim(this.angle, this.power, {this.side = 0, this.top = 0, this.call});
  final double angle, power, side, top;
  final int? call;
  Map<String, Object?> toJson() => {
        'angle': angle,
        'power': power,
        'side': side,
        'top': top,
        if (call != null) 'call': call,
      };
  factory Aim.fromJson(Map<String, Object?> j) => Aim(
      (j['angle'] as num).toDouble(), (j['power'] as num).toDouble(),
      side: (j['side'] as num? ?? 0).toDouble(),
      top: (j['top'] as num? ?? 0).toDouble(),
      call: j['call'] as int?);
}

/// One shot as it happened: enough to play it again on any screen.
class ShotRecord {
  ShotRecord({
    required this.id,
    required this.seat,
    required this.shot,
    required this.before,
    required this.duration,
    required this.speed,
    required this.pocketed,
    required this.fouls,
    required this.next,
    required this.inHand,
    required this.winner,
    required this.ending,
    this.firstHit,
    this.call,
    this.powerup = '',
    this.pockets = 1,
    this.assigned,
    this.spotted = const [],
    this.text = '',
  });

  /// Counts up from 1 for the whole sitting.
  final int id;
  final int seat;
  final Shot shot;

  /// Every ball before the stroke: (id, x, y, pocket).
  final List<(int, double, double, int)> before;

  /// Seconds the balls took to settle, and how fast to play them back.
  final double duration, speed;
  final List<(int, int)> pocketed;
  final List<String> fouls;
  final int next, winner;
  final bool inHand;
  final String ending, powerup, text;
  final int? firstHit, call;

  /// The pockets were this much wider for the stroke.
  final double pockets;
  final Group? assigned;
  final List<(int, double, double)> spotted;

  bool get foul => fouls.isNotEmpty;

  Map<String, Object?> toJson() => {
        'id': id,
        'seat': seat,
        'shot': shot.toJson(),
        'before': [for (final b in before) [b.$1, b.$2, b.$3, b.$4]],
        'duration': duration,
        'speed': speed,
        'pocketed': [for (final p in pocketed) [p.$1, p.$2]],
        'fouls': fouls,
        'next': next,
        'inHand': inHand,
        'winner': winner,
        'ending': ending,
        'powerup': powerup,
        'text': text,
        'firstHit': firstHit,
        'call': call,
        'pockets': pockets,
        'assigned': assigned?.name,
        'spotted': [for (final s in spotted) [s.$1, s.$2, s.$3]],
      };

  factory ShotRecord.fromJson(Map<String, Object?> j) => ShotRecord(
        id: j['id'] as int,
        seat: j['seat'] as int,
        shot: Shot.fromJson((j['shot'] as Map).cast()),
        before: [
          for (final b in j['before'] as List)
            ((b as List)[0] as int, (b[1] as num).toDouble(), (b[2] as num).toDouble(), b[3] as int)
        ],
        duration: (j['duration'] as num).toDouble(),
        speed: (j['speed'] as num).toDouble(),
        pocketed: [for (final p in j['pocketed'] as List) ((p as List)[0] as int, p[1] as int)],
        fouls: (j['fouls'] as List).cast<String>(),
        next: j['next'] as int,
        inHand: j['inHand'] as bool,
        winner: j['winner'] as int,
        ending: j['ending'] as String? ?? '',
        powerup: j['powerup'] as String? ?? '',
        text: j['text'] as String? ?? '',
        firstHit: j['firstHit'] as int?,
        call: j['call'] as int?,
        pockets: (j['pockets'] as num? ?? 1).toDouble(),
        assigned: j['assigned'] == null ? null : Group.values.byName(j['assigned'] as String),
        spotted: [
          for (final s in j['spotted'] as List? ?? const [])
            ((s as List)[0] as int, (s[1] as num).toDouble(), (s[2] as num).toDouble())
        ],
      );
}

/// One viewer's whole picture of the table. The only thing ever sent out.
/// Pool has no hidden information, so everyone sees the same table.
class TableState {
  TableState({
    required this.version,
    required this.phase,
    required this.game,
    required this.games,
    required this.me,
    required this.seats,
    required this.spec,
    required this.pool,
    required this.fee,
    required this.toAct,
    required this.settling,
    required this.paused,
    this.aim,
    this.shot,
    this.clock = 0,
    this.powerLeft = const [],
    this.hintOk = false,
    this.talk = const [],
  }) : _at = Stopwatch()..start();

  final int version;
  final Phase phase;

  /// This game's number, and how many there will be (0: no end).
  final int game, games, me;
  final List<SeatInfo?> seats;
  final TableSpec spec;

  /// The balls and the rules' state. Null until the first rack.
  final PoolGame? pool;
  final int fee;

  /// Whose turn, and whether the balls from the last shot are still rolling.
  final int toAct;
  final bool settling, paused;
  final Aim? aim;
  final ShotRecord? shot;

  /// Seconds left on the shot clock when this was made, or 0 for no clock.
  final double clock;

  /// Each seat's powerups left, by name.
  final List<Map<String, int>> powerLeft;
  final bool hintOk;
  final List<Remark> talk;
  final Stopwatch _at;

  double get clockLeft => clock <= 0 ? 0 : (clock - _at.elapsed.inMilliseconds / 1000).clamp(0, clock);

  /// Whether this viewer may place the cue ball or shoot right now.
  bool get myTurn =>
      phase == Phase.playing && !settling && !paused && me >= 0 && toAct == me && (pool?.winner ?? -1) < 0;

  Map<String, Object?> toJson() => {
        'version': version,
        'phase': phase.name,
        'game': game,
        'games': games,
        'me': me,
        'seats': [for (final s in seats) s?.toJson()],
        'spec': {
          'length': spec.length,
          'width': spec.width,
          'corner': spec.cornerMouth,
          'side': spec.sideMouth,
        },
        'pool': pool?.toJson(),
        'fee': fee,
        'toAct': toAct,
        'settling': settling,
        'paused': paused,
        'aim': aim?.toJson(),
        'shot': shot?.toJson(),
        'clock': clockLeft,
        'power': [for (final p in powerLeft) p],
        'hintOk': hintOk,
        'myTurn': myTurn,
        'talk': [for (final r in talk) r.toJson()],
      };

  factory TableState.fromJson(Map<String, Object?> j) {
    final sj = (j['spec'] as Map).cast<String, Object?>();
    final spec = TableSpec(
        length: (sj['length'] as num).toDouble(),
        width: (sj['width'] as num).toDouble(),
        cornerMouth: (sj['corner'] as num).toDouble(),
        sideMouth: (sj['side'] as num).toDouble());
    return TableState(
      version: j['version'] as int,
      phase: Phase.values.byName(j['phase'] as String),
      game: j['game'] as int,
      games: j['games'] as int,
      me: j['me'] as int,
      seats: [
        for (final s in j['seats'] as List)
          s == null ? null : SeatInfo.fromJson((s as Map).cast())
      ],
      spec: spec,
      pool: j['pool'] == null ? null : PoolGame.fromJson(spec, (j['pool'] as Map).cast()),
      fee: j['fee'] as int,
      toAct: j['toAct'] as int,
      settling: j['settling'] as bool,
      paused: j['paused'] as bool,
      aim: j['aim'] == null ? null : Aim.fromJson((j['aim'] as Map).cast()),
      shot: j['shot'] == null ? null : ShotRecord.fromJson((j['shot'] as Map).cast()),
      clock: (j['clock'] as num? ?? 0).toDouble(),
      powerLeft: [
        for (final p in j['power'] as List? ?? const []) (p as Map).cast<String, int>()
      ],
      hintOk: j['hintOk'] as bool? ?? false,
      talk: Remark.listOf(j['talk']),
    );
  }
}
