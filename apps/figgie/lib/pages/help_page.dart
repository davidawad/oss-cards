import 'package:figgie_core/figgie_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_kit/table_kit.dart';

/// The rules of Figgie, with this table's own numbers.
class HelpPage extends StatelessWidget {
  const HelpPage(this.rules, this.seconds, {super.key});
  final RoundRules rules;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, r = rules;
    final ten = r.pot - r.cardPay * 10, eight = r.pot - r.cardPay * 8;
    Widget suits(List<(int, int, String)> rows) => Column(children: [
          for (final (suit, n, about) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                SuitMark(suit, 22,
                    color: suit == 0 || suit == 3 ? s.text : s.color('red')),
                const SizedBox(width: 12),
                SizedBox(
                    width: 30,
                    child: Text('$n', style: s.number.copyWith(fontSize: 17))),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: n / 12,
                      child: Container(
                        height: 10,
                        decoration: BoxDecoration(
                            color: about.isEmpty ? s.line : s.accent,
                            borderRadius: BorderRadius.circular(5)),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                    width: 82,
                    child: Text(about,
                        textAlign: TextAlign.right,
                        style: TextStyle(color: s.dim, fontSize: 13))),
              ]),
            ),
        ]);
    return Rulebook(
      title: 'Market Suits',
      lead: 'A trading game. One suit is worth money, nobody knows which, and '
          'everyone is buying and selling at once.',
      chapters: [
        Chapter('This table', [
          FactRows([
            ('Players', '${r.players}, with ${r.handSize} cards each'),
            ('Round', seconds % 60 == 0 ? '${seconds ~/ 60} min' : '$seconds seconds'),
            ('Ante', '${commas(r.ante)} each'),
            ('Pot', commas(r.pot)),
            ('Each goal card pays', commas(r.cardPay)),
            ('Holding the most pays', '${commas(ten)} or ${commas(eight)}'),
          ]),
        ]),
        Chapter('The secret deck', short: 'The deck', [
          const Para('Forty cards are dealt out. One suit has twelve, one has eight, and '
              'the other two have ten. Which is which changes every round, and nobody is told.'),
          BookFigure(
              suits(const [(3, 12, 'The most'), (0, 10, ''), (2, 8, ''), (1, 10, '')]),
              'One of the twelve possible decks.'),
          const Para('The numbers on the cards do not matter. Only the suit does.'),
        ]),
        Chapter('The goal suit', [
          const Para('The goal is the other suit of the same colour as the twelve-card suit. '
              'Spades and clubs go together, and so do hearts and diamonds.'),
          BookFigure(
              suits(const [(3, 12, 'The most'), (0, 10, 'The goal')]),
              'Twelve spades, so clubs are the goal. Every spade is worth nothing.'),
          const Aside('That is the trap: the suit you see most of is probably not the one you want. '
              'Its partner is.'),
        ]),
        Chapter('The money', [
          Para('Everyone puts ${commas(r.ante)} into the pot. When the bell rings, each goal card '
              'you hold pays ${commas(r.cardPay)}, and whoever holds the most takes everything left.'),
          FactRows([
            ('Four goal cards pay', commas(r.cardPay * 4)),
            ('The most, if the goal suit has ten', '+${commas(ten)}'),
            ('The most, if it has eight', '+${commas(eight)}'),
          ]),
          const Para('Players tied for the most share that part. Every other card is worth nothing, '
              'so what you were paid for it is all profit.'),
        ]),
        const Chapter('Trading', [
          Para('There are no turns. Anyone can act at any time until the clock runs out.'),
          FactRows(words: true, [
            ('Bid', 'Say what you will pay for one card of a suit. It must beat the bid already there.'),
            ('Offer', 'Say what you will sell one for. It must be lower than the offer already there.'),
            ('Buy or sell', 'Tap a coloured price to take it at once.'),
            ('Cancel', 'Tap your own quote to withdraw it.'),
          ]),
          Aside('Every trade moves one card and wipes every bid and offer in all four suits. '
              'Then everyone quotes again.'),
        ]),
        const Chapter('The screen', [
          FactRows(words: true, [
            ('Bid', 'The most anyone will pay. Tap it to sell one card at that price.'),
            ('Ask', 'The least anyone will take. Tap it to buy one card.'),
            ('Gap', 'The space between them, with the last price paid underneath. The line below '
                'shows both on a scale shared by all four suits.'),
            ('The small arrows', 'Beat the best bid or ask by one.'),
            ('Numbers under each player', 'How many of each suit they have gained or lost since the '
                'deal. It never shows what they hold.'),
            ('The suit', 'How many you hold. Tap it to choose that suit for the price dial. The menu '
                'has two other market layouts.'),
            ('Your hand', 'Your cards, grouped by suit. The chosen suit stands a little higher.'),
            ('The list at the top', 'Every trade: who bought which card, from whom, and for how much.'),
            ('Odds', 'The button at the top right counts cards for you: the exact chance that each '
                'suit is the goal, from what you have seen.'),
          ]),
        ]),
        Chapter('Getting better', [
          const Para('Look at your own hand first. If you hold many spades, spades are likelier to be the '
              'twelve, so clubs are likelier to pay.'),
          const Para('Watch who buys what. Someone paying up for hearts may know something, or may want '
              'you to think so.'),
          Para('The biggest prize is for holding the most, so the fifth and sixth goal cards can be worth '
              'far more than ${commas(r.cardPay)}. A lone card rarely is.'),
          const Para('Selling is half the game. A card you think is worthless is worth whatever someone '
              'will pay.'),
        ]),
      ],
      note: 'Market Suits is an independent version of Figgie, a game invented by Jane Street. It is '
          'not made or endorsed by them. No real money is involved. If chips cannot be split '
          'evenly in a tie, the odd ones go to the tied players in turn; the official rules do not say.',
    );
  }
}
