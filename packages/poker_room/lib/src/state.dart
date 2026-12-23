import 'package:game_room/game_room.dart' show Remark, SeatKind;
import 'package:poker_ai/poker_ai.dart' show Tendency;
import 'package:poker_core/poker_core.dart';

class SeatInfo {
  const SeatInfo(this.name, this.kind, this.stack, this.detail,
      {this.habit = const Tendency(),
      this.seen = 0,
      this.avatar = '',
      this.chip = ''});
  final String name, detail, avatar, chip;

  /// How this seat has strayed from ordinary play, from [seen] public actions.
  final Tendency habit;
  final int seen;
  final SeatKind kind;
  final int stack;
  Map<String, Object?> toJson() =>
      {
        'name': name,
        'kind': kind.name,
        'stack': stack,
        'detail': detail,
        'habit': [habit.fold, habit.call, habit.raise],
        'seen': seen,
        'avatar': avatar,
        'chip': chip,
      };
  factory SeatInfo.fromJson(Map<String, Object?> j) => SeatInfo(
      j['name'] as String,
      SeatKind.values.byName(j['kind'] as String),
      j['stack'] as int,
      j['detail'] as String? ?? '',
      habit: switch (j['habit']) {
        [final num f, final num c, final num r] => Tendency(
            fold: f.toDouble(), call: c.toDouble(), raise: r.toDouble()),
        _ => const Tendency(),
      },
      seen: j['seen'] as int? ?? 0,
      avatar: j['avatar'] as String? ?? '',
      chip: j['chip'] as String? ?? '');
}

/// waiting: no hand yet. playing: someone is to act. reveal: cards and pots
/// are being shown. between: the hand is over. finished: one player has it all.
enum Phase { waiting, playing, reveal, between, finished }

/// One viewer's complete picture of the table. The only thing ever sent out.
class TableState {
  const TableState({
    required this.version,
    required this.phase,
    required this.handNumber,
    required this.me,
    required this.seats,
    required this.view,
    required this.log,
    required this.turn,
    required this.boardShown,
    required this.settled,
    required this.paused,
    this.deadline,
    this.talk = const [],
  });

  /// Grows with every change; pass it back to wait for the next one.
  final int version;
  final Phase phase;
  final int handNumber, me;
  final List<SeatInfo?> seats;
  final HandView? view;

  /// What happened this hand, with cards this viewer may not see removed.
  final List<HandEvent> log;

  /// Identifies the current decision, so a late act cannot hit the next one.
  final int turn;

  /// Board cards turned over so far, and whether the pots have been paid.
  final int boardShown;
  final bool settled, paused;
  final DateTime? deadline;

  /// What has been said lately, oldest first.
  final List<Remark> talk;

  bool get myTurn => view?.legal != null && phase == Phase.playing;
  List<Card> get board => view?.board.take(boardShown).toList() ?? const [];

  /// Chips in front of a seat, holding winnings back until they are paid.
  int stackOf(int seat) {
    final v = view;
    if (v == null || !v.seats[seat].dealt) return seats[seat]?.stack ?? 0;
    return v.seats[seat].stack - (settled ? 0 : v.payouts[seat]);
  }

  Map<String, Object?> toJson() => {
        'version': version,
        'phase': phase.name,
        'hand': handNumber,
        'me': me,
        'myTurn': myTurn,
        'turn': turn,
        'seats': [for (final s in seats) s?.toJson()],
        'view': view?.toJson(),
        'log': [for (final e in log) e.toJson()],
        'boardShown': boardShown,
        'settled': settled,
        'paused': paused,
        'deadline': deadline?.toUtc().toIso8601String(),
        'talk': [for (final r in talk) r.toJson()],
      };
  factory TableState.fromJson(Map<String, Object?> j) => TableState(
        version: j['version'] as int,
        phase: Phase.values.byName(j['phase'] as String),
        handNumber: j['hand'] as int,
        me: j['me'] as int,
        turn: j['turn'] as int,
        seats: [
          for (final s in j['seats'] as List)
            s == null ? null : SeatInfo.fromJson((s as Map).cast())
        ],
        view: j['view'] == null
            ? null
            : HandView.fromJson((j['view'] as Map).cast()),
        log: [
          for (final e in j['log'] as List) HandEvent.fromJson((e as Map).cast())
        ],
        boardShown: j['boardShown'] as int,
        settled: j['settled'] as bool,
        paused: j['paused'] as bool,
        deadline: DateTime.tryParse(j['deadline'] as String? ?? ''),
        talk: Remark.listOf(j['talk']),
      );
}
