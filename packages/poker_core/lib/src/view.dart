import 'package:cards/cards.dart';

import 'hand.dart';
import 'pots.dart';
import 'rules.dart';

class SeatView {
  const SeatView({
    required this.stack,
    required this.bet,
    required this.committed,
    required this.folded,
    required this.dealt,
    required this.hole,
  });
  final int stack, bet, committed;
  final bool folded, dealt;

  /// Null when this viewer may not see the cards.
  final List<Card>? hole;
  bool get live => dealt && !folded;
  bool get allIn => live && stack == 0;

  Map<String, Object?> toJson() => {
        'stack': stack,
        'bet': bet,
        'committed': committed,
        'folded': folded,
        'dealt': dealt,
        'hole': hole?.map(cardName).toList(),
      };
  factory SeatView.fromJson(Map<String, Object?> j) => SeatView(
        stack: j['stack'] as int,
        bet: j['bet'] as int,
        committed: j['committed'] as int,
        folded: j['folded'] as bool,
        dealt: j['dealt'] as bool,
        hole: (j['hole'] as List?)?.map((c) => parseCard(c as String)).toList(),
      );
}

/// Everything one seat is allowed to know. The only thing any player, human,
/// CPU, phone or agent, ever receives: it has no deck and no hidden cards.
class HandView {
  const HandView({
    required this.rules,
    required this.me,
    required this.button,
    required this.seats,
    required this.board,
    required this.street,
    required this.toAct,
    required this.currentBet,
    required this.pot,
    required this.pots,
    required this.payouts,
    required this.legal,
  });

  /// [me] is -1 for a spectator.
  factory HandView.of(Hand h, int me) => HandView(
        rules: h.rules,
        me: me,
        button: h.button,
        seats: [
          for (final (i, s) in h.seats.indexed)
            SeatView(
              stack: s.stack,
              bet: s.bet,
              committed: s.committed,
              folded: s.folded,
              dealt: s.dealt,
              hole: s.dealt && (i == me || h.shown.contains(i)) ? s.hole : null,
            )
        ],
        board: h.board,
        street: h.street,
        toAct: h.toAct,
        currentBet: h.currentBet,
        pot: h.pot,
        pots: h.pots,
        payouts: h.payouts,
        legal: me >= 0 && h.toAct == me ? h.legal : null,
      );

  final Rules rules;
  final int me, button, toAct, currentBet, pot;
  final List<SeatView> seats;
  final List<Card> board;
  final Street street;
  final List<Pot> pots;
  final List<int> payouts;

  /// Set only when it is this viewer's turn.
  final Legal? legal;

  List<Card> get hole => me < 0 ? const [] : seats[me].hole ?? const [];
  int get opponents => [
        for (final (i, s) in seats.indexed)
          if (i != me && s.live) i
      ].length;

  Map<String, Object?> toJson() => {
        'rules': rules.toJson(),
        'me': me,
        'button': button,
        'seats': [for (final s in seats) s.toJson()],
        'board': board.map(cardName).toList(),
        'street': street.name,
        'toAct': toAct,
        'currentBet': currentBet,
        'pot': pot,
        'pots': [for (final p in pots) p.toJson()],
        'payouts': payouts,
        'legal': legal?.toJson(),
      };
  factory HandView.fromJson(Map<String, Object?> j) => HandView(
        rules: Rules.fromJson((j['rules'] as Map).cast()),
        me: j['me'] as int,
        button: j['button'] as int,
        seats: [
          for (final s in j['seats'] as List) SeatView.fromJson((s as Map).cast())
        ],
        board: [for (final c in j['board'] as List) parseCard(c as String)],
        street: Street.values.byName(j['street'] as String),
        toAct: j['toAct'] as int,
        currentBet: j['currentBet'] as int,
        pot: j['pot'] as int,
        pots: [
          for (final p in j['pots'] as List)
            Pot((p as Map)['amount'] as int, (p['eligible'] as List).cast())
        ],
        payouts: (j['payouts'] as List).cast(),
        legal: j['legal'] == null
            ? null
            : Legal.fromJson((j['legal'] as Map).cast()),
      );
}
