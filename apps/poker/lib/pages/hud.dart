import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Card, Key, Table;
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import '../amount.dart';

/// What this player holds, in words; empty when there is nothing to say.
String handInWords(TableState s) {
  final v = s.view;
  if (v == null || v.hole.isEmpty) return '';
  if (s.boardShown < 3) return describeStart(v.hole);
  return describeHand(strengthOf(v.rules.variant, v.hole, s.board),
      shortDeck: v.rules.variant.isShort);
}

/// The facts behind this decision in one line: your hand, your seat, what it
/// costs to stay, and how often you must win for that to pay.
class HudStrip extends StatelessWidget {
  const HudStrip(this.state, this.config, {super.key, this.chance});
  final TableState state;
  final Config config;

  /// How often this hand wins, once worked out.
  final double? chance;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, v = state.view!, me = state.me;
    if (me < 0 || !v.seats[me].dealt) return const SizedBox.shrink();
    final x = v.seats[me];
    final narrow = MediaQuery.sizeOf(context).width < 380;
    String chips(num n) => amount(n, config, v.rules);
    final cost = x.folded || state.phase != Phase.playing
        ? 0
        : (v.currentBet - x.bet).clamp(0, x.stack);
    final hand = x.folded ? 'Folded' : handInWords(state);
    Widget fact(String value, String label, {bool lit = false, Color? color}) =>
        Padding(
          padding: EdgeInsets.only(left: narrow ? 9 : 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(value,
                maxLines: 1,
                style: s.number.copyWith(
                    fontSize: 15.5, color: color ?? (lit ? s.accent : s.text))),
            Text(label,
                maxLines: 1, style: TextStyle(fontSize: 11, color: s.dim)),
          ]),
        );
    return Semantics(
      container: true,
      child: InkWell(
        onTap: cost == 0 ? null : () => _explain(context, cost),
        child: Row(children: [
        Expanded(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(hand.isEmpty ? ' ' : hand,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700)),
                Text(positionOf(v, me).label,
                    style: TextStyle(fontSize: 11, color: s.dim)),
              ]),
        ),
        if (cost > 0) ...[
          fact(chips(cost), 'to call', lit: state.myTurn),
          if (chance case final c? when state.myTurn)
            fact('${(100 * c).round()}%', 'you win',
                color: switch (_worth(c, cost / (v.pot + cost))) {
                  > 0 => s.color('high'),
                  < 0 => s.color('low'),
                  _ => s.scale(.5),
                }),
          fact('${(100 * cost / (v.pot + cost)).round()}%', 'is enough'),
        ] else
          fact('${(x.stack / v.rules.bigBlind).round()}', 'big blinds'),
        if (cost == 0 || !narrow && (chance == null || !state.myTurn))
          fact(chips(v.pot), 'in the pot'),
      ]),
      ),
    );
  }

  /// 1 when calling pays, -1 when it costs, 0 when the estimate cannot tell.
  static int _worth(double chance, double need) =>
      (chance - need).abs() < .02 ? 0 : (chance - need).sign.toInt();

  /// The same numbers as a sentence.
  void _explain(BuildContext context, int cost) {
    final v = state.view!, need = cost / (v.pot + cost);
    String chips(num n) => amount(n, config, v.rules);
    final oneIn = 1 / need;
    final c = chance;
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Is the call worth it?'),
        content: Text(
            'Calling costs ${chips(cost)} for a chance at the ${chips(v.pot)} already in the pot.\n\n'
            'If you win at least ${(need * 100).round()} times in 100, about 1 hand in '
            '${oneIn < 4 ? oneIn.toStringAsFixed(1) : oneIn.round()}, calling makes money over time.'
            '${c == null ? '' : '\n\nYou win about ${(c * 100).round()} in 100 here, going by how the others have bet, so ${switch (_worth(c, need)) { > 0 => 'calling pays', < 0 => 'calling costs you', _ => 'it is about even' }}. It leaves out bets still to come.'}'),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(d), child: const Text('Got it')),
        ],
      ),
    );
  }
}

/// Who won, how much, and the five cards that did it.
class WinnerStrip extends StatelessWidget {
  const WinnerStrip(this.state, this.config, {super.key});
  final TableState state;
  final Config config;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, l = context.look, v = state.view!;
    final winners = [
      for (var i = 0; i < v.payouts.length; i++) if (v.payouts[i] > 0) i
    ]..sort((a, b) => v.payouts[b].compareTo(v.payouts[a]));
    if (winners.isEmpty) return const SizedBox.shrink();
    final first = winners.first, info = state.seats[first];
    String name(int i) => i == state.me ? 'You' : state.seats[i]?.name ?? '';
    final split = winners.length > 1 && v.payouts[winners[1]] * 2 >= v.payouts[first];
    final sum = split
        ? winners.fold(0, (t, i) => t + v.payouts[i])
        : v.payouts[first];
    final who = split ? winners.map(name).join(' and ') : name(first);
    final hole = v.seats[first].hole;
    final shown = state.log.any((e) => e.type == 'show');
    final five = shown && hole != null && v.board.length == 5
        ? bestFive(v.rules.variant, hole, v.board)
        : const <Card>[];
    final words = five.isEmpty
        ? 'Everyone else folded'
        : describeHand(strengthOf(v.rules.variant, hole!, v.board),
            shortDeck: v.rules.variant.isShort);
    return Semantics(
      liveRegion: true,
      child: TweenAnimationBuilder<double>(
        key: ValueKey('win-${state.handNumber}'),
        tween: Tween(begin: 0, end: 1),
        duration: l.time(320),
        curve: Curves.easeOutBack,
        builder: (_, t, child) => Transform.scale(
            scale: .9 + .1 * t,
            child: Opacity(opacity: t.clamp(0, 1), child: child)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: s.surface,
            borderRadius: BorderRadius.circular(s.radius),
            border: Border.all(color: s.color('win'), width: 2),
          ),
          child: Row(children: [
            if (info != null && config.get<String>('look.faces') != 'none')
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Avatar(
                    AvatarSpec.parse(info.avatar, seed: seedOf(info.name)),
                    name: info.name,
                    size: 36),
              ),
            Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$who ${split ? 'split' : first == state.me ? 'win' : 'wins'} '
                        '${amount(sum, config, v.rules)}',
                        maxLines: 1,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15.5)),
                    ),
                    Text(words,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: s.dim, fontSize: 12.5)),
                  ]),
            ),
            const SizedBox(width: 8),
            for (final (i, c) in five.indexed)
              Padding(
                padding: const EdgeInsets.only(left: 3),
                child: DealtCard(c,
                    key: ValueKey('five-${state.handNumber}-$c'),
                    width: 25,
                    flipIn: true,
                    from: const Offset(0, -2),
                    delay: 160 + i * 110),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Lifts a card and rings it when it is part of the winning hand.
class Winning extends StatelessWidget {
  const Winning(
      {super.key,
      required this.on,
      required this.width,
      required this.order,
      required this.child});
  final bool on;
  final double width;

  /// Where it comes in the row of five, so they rise one after another.
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, l = context.look;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: on ? 1 : 0),
      duration: l.time(on ? 380 + order * 110 : 200),
      curve: on
          ? Interval((order * 110) / (380 + order * 110), 1,
              curve: Curves.easeOutBack)
          : Curves.easeOut,
      builder: (_, t, child) => Transform.translate(
        offset: Offset(0, -width * .14 * t),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(s.cardCorner(width)),
            border: t <= .01
                ? null
                : Border.all(
                    color: s.color('win').withValues(alpha: t.clamp(0, 1)),
                    width: (width * .05).clamp(1.5, 3)),
          ),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// One player up close: who they are and how they have been playing.
class PlayerSheet extends StatelessWidget {
  const PlayerSheet(this.state, this.seat, this.stats, this.config, {super.key});
  final TableState state;
  final int seat;
  final SeatStats stats;
  final Config config;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, info = state.seats[seat]!, x = stats;
    final rules = state.view?.rules ?? config.rules();
    String share(int n, int of) => of == 0 ? '–' : '${(100 * n / of).round()}%';
    final who = switch (info.kind) {
      SeatKind.cpu => 'CPU, ${info.detail}',
      SeatKind.remote => 'Playing from another device',
      SeatKind.human => 'Playing on this device',
    };
    Widget fact(String value, String label, String doc) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(doc, style: TextStyle(color: s.dim, fontSize: 13)),
                  ]),
            ),
            const SizedBox(width: 12),
            Text(value, style: s.number.copyWith(fontSize: 19)),
          ]),
        );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Row(children: [
              Avatar(AvatarSpec.parse(info.avatar, seed: seedOf(info.name)),
                  name: info.name, size: 64),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(info.name, style: s.title.copyWith(fontSize: 26)),
                      const SizedBox(height: 3),
                      Text(who, style: TextStyle(color: s.dim)),
                    ]),
              ),
              ChipFace(ChipSpec.parse(info.chip, seed: seedOf(info.name)),
                  size: 44),
            ]),
            const SizedBox(height: 14),
            Text(
                x.hands == 0
                    ? 'No finished hands yet.'
                    : x.style.isEmpty
                        ? 'Seen for ${x.hands} hand${x.hands == 1 ? '' : 's'}, '
                            'too few to call a style.'
                        : '${x.style}, over ${x.hands} hands.',
                style: const TextStyle(fontSize: 15.5)),
            const SizedBox(height: 6),
            if (x.hands > 0) ...[
              fact(share(x.played, x.hands), 'Plays',
                  'Puts chips in by choice before the flop. Known as VPIP.'),
              fact(share(x.raised, x.hands), 'Raises first',
                  'Raises before the flop. Known as PFR.'),
              fact(x.aggression?.toStringAsFixed(1) ?? '–', 'Aggression',
                  'Bets and raises for each call after the flop.'),
              fact(share(x.showdowns, x.flops), 'Goes to showdown',
                  'Of the hands where they saw a flop.'),
              fact(share(x.wins, x.hands), 'Wins', 'Of all hands dealt in.'),
              fact(
                  '${x.net > 0 ? '+' : ''}${amount(x.net, config, rules)}',
                  'Won or lost', 'Since you sat down together.'),
            ],
            if (x.shown.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('Hands they have shown',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              for (final (n, cards, label) in x.shown.reversed.take(6))
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Row(children: [
                    for (final c in cards)
                      Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: CardTag(c, size: 15)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(label, style: TextStyle(color: s.dim))),
                    Text('Hand $n', style: TextStyle(color: s.dim, fontSize: 13)),
                  ]),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
