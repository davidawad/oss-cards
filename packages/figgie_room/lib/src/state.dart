import 'package:figgie_core/figgie_core.dart';
import 'package:game_room/game_room.dart' show Remark, SeatKind;

class SeatInfo {
  const SeatInfo(this.name, this.kind, this.score, this.detail,
      {this.avatar = '', this.chip = ''});
  final String name, detail, avatar, chip;
  final SeatKind kind;

  /// Chips won or lost since sitting down, over finished rounds.
  final int score;
  Map<String, Object?> toJson() => {
        'name': name,
        'kind': kind.name,
        'score': score,
        'detail': detail,
        'avatar': avatar,
        'chip': chip,
      };
  factory SeatInfo.fromJson(Map<String, Object?> j) => SeatInfo(
      j['name'] as String,
      SeatKind.values.byName(j['kind'] as String),
      j['score'] as int,
      j['detail'] as String? ?? '',
      avatar: j['avatar'] as String? ?? '',
      chip: j['chip'] as String? ?? '');
}

/// waiting: empty chairs. trading: the clock runs. reveal: hands are open.
/// finished: the last round is over.
enum Phase { waiting, trading, reveal, finished }

/// One viewer's complete picture of the table. The only thing ever sent out.
class TableState {
  TableState({
    required this.version,
    required this.phase,
    required this.round,
    required this.rounds,
    required this.me,
    required this.seats,
    required this.view,
    required this.length,
    required this.left,
    required this.paused,
    this.toAct = -1,
    this.lap = 0,
    this.laps = 0,
    this.talk = const [],
  }) : _at = Stopwatch()..start();

  /// Grows with every change; pass it back to wait for the next one.
  final int version;
  final Phase phase;

  /// This round's number, and how many there will be (0: no end).
  final int round, rounds, me;
  final List<SeatInfo?> seats;
  final RoundView? view;

  /// Length of the round, and time left when this was made.
  final Duration length, left;
  final bool paused;

  /// Taking turns: whose turn it is, and how far round the table play has
  /// got. [laps] is 0 when everyone trades at once.
  final int toAct, lap, laps;
  bool get byTurns => laps > 0;

  /// What has been said lately, oldest first.
  final List<Remark> talk;
  final Stopwatch _at;

  /// Time left right now, by this device's own clock.
  Duration get remaining {
    final x = paused || phase == Phase.waiting ? left : left - _at.elapsed;
    return x.isNegative ? Duration.zero : x;
  }

  bool get trading => phase == Phase.trading && !paused;

  /// Whether this viewer may send an order right now.
  bool get canTrade => trading && me >= 0 && (!byTurns || toAct == me);

  Map<String, Object?> toJson() => {
        'version': version,
        'phase': phase.name,
        'round': round,
        'rounds': rounds,
        'me': me,
        'seats': [for (final s in seats) s?.toJson()],
        'view': view?.toJson(),
        'lengthMs': length.inMilliseconds,
        'leftMs': remaining.inMilliseconds,
        'paused': paused,
        'toAct': toAct,
        'lap': lap,
        'laps': laps,
        'myTurn': canTrade,
        'talk': [for (final r in talk) r.toJson()],
      };
  factory TableState.fromJson(Map<String, Object?> j) => TableState(
        version: j['version'] as int,
        phase: Phase.values.byName(j['phase'] as String),
        round: j['round'] as int,
        rounds: j['rounds'] as int,
        me: j['me'] as int,
        seats: [
          for (final s in j['seats'] as List)
            s == null ? null : SeatInfo.fromJson((s as Map).cast())
        ],
        view: j['view'] == null
            ? null
            : RoundView.fromJson((j['view'] as Map).cast()),
        length: Duration(milliseconds: j['lengthMs'] as int),
        left: Duration(milliseconds: j['leftMs'] as int),
        paused: j['paused'] as bool,
        toAct: j['toAct'] as int? ?? -1,
        lap: j['lap'] as int? ?? 0,
        laps: j['laps'] as int? ?? 0,
        talk: Remark.listOf(j['talk']),
      );
}
