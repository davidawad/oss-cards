import 'package:material_ui/material_ui.dart' hide Card, Key;
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

/// What beats what, best first, and how often each turns up.
class HandsView extends StatelessWidget {
  const HandsView(this.variant, {super.key, this.state, this.heading = true});

  /// Off where the page around it already has the title.
  final bool heading;
  final Variant variant;
  final TableState? state;

  static const examples = {
    HandClass.straightFlush: 'JhTh9h8h7h',
    HandClass.quads: 'QsQhQdQc7s',
    HandClass.fullHouse: 'KsKhKd8c8s',
    HandClass.flush: 'AdJd9d7d6d',
    HandClass.straight: 'TsJd9h8c7s',
    HandClass.trips: '9s9h9dKcQs',
    HandClass.twoPair: 'AsAh8d8cKs',
    HandClass.pair: 'JsJhAd9c7s',
    HandClass.highCard: 'AsQh9d8c6s',
  };

  /// What each one is, for anyone who has not met it.
  static const meaning = {
    HandClass.straightFlush: 'Five in a row, all of one suit',
    HandClass.quads: 'All four cards of one number',
    HandClass.fullHouse: 'Three of one number and two of another',
    HandClass.flush: 'Five of one suit, in any order',
    HandClass.straight: 'Five numbers in a row, any suits',
    HandClass.trips: 'Three cards of one number',
    HandClass.twoPair: 'Two of one number and two of another',
    HandClass.pair: 'Two cards of one number',
    HandClass.highCard: 'None of these: your highest card counts',
  };

  /// Best first, by asking the evaluator rather than a list: short deck puts
  /// the flush above the full house.
  static List<HandClass> order(Variant v) {
    int strength(HandClass h) =>
        evaluate(parseCards(examples[h]!), shortDeck: v.isShort);
    return [...HandClass.values]
      ..sort((a, b) => strength(b).compareTo(strength(a)));
  }

  static String odds(double p) => p >= .1
      ? '${(p * 100).round()}%'
      : '${(p * 100).toStringAsFixed(p >= .01 ? 1 : 2)}%';

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final counts = handCounts[variant]!;
    final total = counts.fold(0, (a, b) => a + b);
    final hole = state?.view?.hole ?? const <Card>[];
    final board = state?.board ?? const <Card>[];
    final now = hole.isEmpty || board.length < 3
        ? null
        : classOf(strengthOf(variant, hole, board), shortDeck: variant.isShort);
    final quiet = TextStyle(color: s.dim, fontSize: 13, height: 1.45);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (heading) ...[
        Text('What beats what', style: s.title.copyWith(fontSize: 28)),
        const SizedBox(height: 6),
      ],
      Text(
          '${variant.label}, best first. The share is how often a hand ends up '
          'as each one if you never fold.',
          style: TextStyle(color: s.dim, height: 1.45)),
      const SizedBox(height: 12),
      for (final h in order(variant))
        Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(s.radius * .7),
            border: Border.all(
                color: h == now ? s.accent : s.accent.withValues(alpha: 0),
                width: 2),
          ),
          child: Row(children: [
            for (final c in parseCards(examples[h]!))
              Padding(
                padding: const EdgeInsets.only(right: 3),
                child: PlayingCard(c, width: 25),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(h.label,
                        style: TextStyle(
                            color: s.text,
                            fontWeight: FontWeight.w600,
                            fontSize: 14)),
                    Text(meaning[h]!,
                        style: TextStyle(
                            color: s.dim, fontSize: 12.5, height: 1.3)),
                    if (h == now)
                      Text('You have this now',
                          style: TextStyle(
                              color: s.accent,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600)),
                  ]),
            ),
            const SizedBox(width: 14),
            Text(odds(counts[h.index] / total), style: s.number),
          ]),
        ),
      const SizedBox(height: 12),
      Text(
          [
            'The best straight flush, ten to ace, is a royal flush.',
            if (variant.isShort)
              'With no twos to fives, a flush beats a full house, and the ace '
                  'also plays low in ace, six, seven, eight, nine.'
            else
              'The ace also plays low, in ace to five.',
            if (variant.exactlyTwo)
              'Use exactly two of your own cards and three from the table. '
                  'These shares come from ${commas(total)} random deals.'
            else
              'These shares count every possible deal.',
          ].join(' '),
          style: quiet),
    ]);
  }
}
