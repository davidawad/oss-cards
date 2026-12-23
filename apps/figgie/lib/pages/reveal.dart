import 'package:cards/cards.dart' show suitOf;
import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:table_kit/table_kit.dart';

import 'table_page.dart';

/// The end of a round: the goal suit, who held it, and where the pot went.
class RevealView extends StatelessWidget {
  const RevealView(
      {super.key, required this.state, required this.onNext, required this.onLeave, this.onReport});
  final TableState state;
  final VoidCallback? onNext;
  final VoidCallback onLeave;

  /// Opens the order book and analysis.
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, l = context.look;
    final v = state.view!, r = v.reveal!, goal = r.deck.goal;
    final n = v.rules.players;
    final order = [for (var i = 0; i < n; i++) i]..sort((a, b) =>
        (v.cash[b] - v.startCash[b]).compareTo(v.cash[a] - v.startCash[a]));
    final finished = state.phase == Phase.finished;
    final secs = (state.remaining.inMilliseconds / 1000).ceil();
    final name = suitNames[goal];
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
          children: [
            Center(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(state.round),
                tween: Tween(begin: .4, end: 1),
                duration: l.time(500),
                curve: Curves.easeOutBack,
                builder: (_, x, child) =>
                    Transform.scale(scale: x, child: child),
                child: Container(
                  width: 92,
                  height: 116,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: s.color('card'),
                      borderRadius: BorderRadius.circular(s.radius)),
                  child: SuitMark(goal, 54),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('${name[0].toUpperCase()}${name.substring(1)} were the goal',
                textAlign: TextAlign.center,
                style: s.title.copyWith(fontSize: 28)),
            const SizedBox(height: 6),
            Text(
                'Twelve ${suitNames[r.deck.twelve]}, '
                'eight ${suitNames[r.deck.eight]}, ten of the rest',
                textAlign: TextAlign.center,
                style: TextStyle(color: s.dim)),
            const SizedBox(height: 22),
            for (final i in order) _player(context, i, v, r),
          ],
        ),
      ),
      if (onReport != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Pill('Order book and analysis', onTap: onReport),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: finished
            ? Pill('See how you did', strong: true, onTap: onLeave)
            : onNext == null
                ? Text('Next round in $secs',
                    style: TextStyle(color: s.dim))
                : Pill('Next round',
                    strong: true,
                    detail: secs > 0 ? 'in $secs' : null,
                    onTap: onNext),
      ),
    ]);
  }

  Widget _player(BuildContext context, int i, RoundView v, Reveal r) {
    final s = context.skin;
    final net = v.cash[i] - v.startCash[i];
    final held = r.hands[i], pay = r.settlement;
    final me = i == v.me, total = state.seats[i]?.score ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(s.radius),
        border: Border.all(color: me ? s.accent : s.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text.rich(TextSpan(
                text: me ? 'You' : state.seats[i]?.name ?? '',
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 16),
                children: [
                  if (state.round > 1)
                    TextSpan(
                        text: '   ${total > 0 ? '+' : ''}${commasOf(total)} in all',
                        style: TextStyle(
                            color: s.dim,
                            fontSize: 13,
                            fontWeight: FontWeight.w500)),
                ])),
          ),
          Text('${net > 0 ? '+' : ''}${commasOf(net)}',
              semanticsLabel: net < 0 ? 'lost ${-net}' : 'won $net',
              style: s.number.copyWith(
                  fontSize: 19,
                  color: net > 0
                      ? s.color('win')
                      : net < 0
                          ? s.dim
                          : s.text)),
        ]),
        const SizedBox(height: 7),
        Row(children: [
          for (final suit in rowOrder)
            Padding(
              padding: const EdgeInsets.only(right: 13),
              child: Opacity(
                opacity: suit == r.deck.goal ? 1 : .45,
                child: Row(children: [
                  SuitMark(suit, 14, color: suitOnSurface(context, suit)),
                  const SizedBox(width: 5),
                  Text('${held[suit]}',
                      style: s.number.copyWith(fontSize: 14.5)),
                ]),
              ),
            ),
          Expanded(
            child: Text(
                pay.bonus[i] > 0
                    ? '${pay.cardPay[i]} + ${pay.bonus[i]} for the most'
                    : pay.cardPay[i] > 0
                        ? '${pay.cardPay[i]} from the pot'
                        : 'Nothing from the pot',
                textAlign: TextAlign.right,
                maxLines: 2,
                style: TextStyle(color: s.dim, fontSize: 13)),
          ),
        ]),
        if (held[r.deck.goal] > 0)
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Wrap(spacing: 5, runSpacing: 5, children: [
              for (final c in r.holding[i])
                if (suitOf(c) == r.deck.goal) CardTag(c, size: 13),
            ]),
          ),
      ]),
    );
  }
}

String commasOf(int n) => n < 0 ? '-${commas(-n)}' : commas(n);
