import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Card, Key;
import 'package:poker_core/poker_core.dart';
import 'package:table_kit/table_kit.dart';

import '../charts/hands_view.dart';

/// The rules of the game being played, with this table's own numbers.
class PokerRulebook extends StatelessWidget {
  const PokerRulebook(this.rules, this.config, {super.key});
  final Rules rules;
  final Config config;

  @override
  Widget build(BuildContext context) {
    final r = rules, v = r.variant;
    final sb = commas(r.smallBlind), bb = commas(r.bigBlind);
    final n = v.holeCards;
    const count = {2: 'two', 4: 'four', 5: 'five'};
    final each = config.get<int>('table.blindUpHands');
    final hands = config.get<int>('table.hands');
    final clock = config.get<int>('table.turnSeconds');
    final hole = parseCards(switch (n) { 2 => 'AhKh', 4 => 'AhKhTc9c', _ => 'AhKhTc9c4d' });
    final board = parseCards('Qh7hTs8d2h');
    final five = bestFive(v, hole, board).toSet();
    return Rulebook(
      title: v.label,
      lead: 'Win chips by holding the best hand at the end, or by betting so '
          'that everyone else gives up first.',
      chapters: [
        Chapter('This table', [
          FactRows([
            ('Game', '${v.label}, $n cards each'),
            ('Betting', r.betting.label),
            ('Blinds', '$sb and $bb'),
            if (r.ante > 0) ('Ante', '${commas(r.ante)} each'),
            if (r.straddle) ('Straddle', commas(r.bigBlind * 2)),
            ('Buy-in', '${commas(config.get('table.stack'))} chips'),
            if (each > 0) ('Blinds go up', 'Every $each hands'),
            (
              'Out of chips',
              config.get<String>('table.rebuy') == 'auto'
                  ? 'You are topped up'
                  : 'You are out'
            ),
            if (hands > 0) ('Length', '$hands hands'),
            if (clock > 0) ('Time to act', '$clock seconds'),
          ]),
        ]),
        Chapter('A hand from start to finish', short: 'A hand', [
          Steps([
            (
              'Blinds',
              'The two players after the dealer button put in $sb and $bb, so there '
                  'is something to win. With two players the button pays the small one.'
            ),
            (
              'Your cards',
              'Everyone gets ${count[n]} cards that only they can see. Betting starts '
                  'with the player after the big blind.'
            ),
            ('The flop', 'Three cards are turned over for everyone to use. Betting goes '
                'round again, now from the first player after the button.'),
            ('The turn', 'A fourth shared card, and another round of betting.'),
            ('The river', 'The fifth and last shared card, and the last bets.'),
            ('Showdown', 'Whoever is left turns their cards over. The best five-card '
                'hand takes the pot, and the button moves on one seat.'),
          ]),
          const Aside('If everyone else folds, you win at once and never have to show.'),
        ]),
        Chapter('What you can do on your turn', short: 'Your turn', [
          const FactRows(words: true, [
            ('Fold', 'Give up the hand and whatever you have already put in.'),
            ('Check', 'Pass without betting, when nobody has bet this round.'),
            ('Call', 'Put in the same as the highest bet so far.'),
            ('Bet', 'Be the first to put chips in this round.'),
            ('Raise', 'Make the highest bet bigger. Everyone must answer it.'),
          ]),
          const Para('A round ends when everyone still in has put in the same amount, '
              'or is all in.'),
        ]),
        Chapter('How much you can bet', short: 'Bet sizes', [
          Para(switch (r.betting) {
            Betting.noLimit =>
              'There is no limit: you can bet everything in front of you at any time.',
            Betting.potLimit =>
              'The most you can raise is the size of the pot, counting the chips you '
                  'would first put in to call.',
            Betting.fixedLimit =>
              'Bets come in one size: $bb before and on the flop, ${commas(r.bigBlind * 2)} '
                  'on the turn and river, with at most ${r.raiseCap} bets and raises in a round.',
          }),
          if (r.betting != Betting.fixedLimit)
            Para('A bet is at least $bb. A raise must be at least as big as the last bet or '
                'raise. If someone bets 60, the next raise is to 120 or more.'),
          const Aside('Going all in for less than a full raise is allowed, but it does not '
              'let players who have already acted raise again.'),
        ]),
        Chapter('What beats what', short: 'Hands', [HandsView(v, heading: false)]),
        Chapter('Making your hand', [
          Para(v.exactlyTwo
              ? 'Use exactly two of your own ${count[n]} cards and exactly three of the '
                  'five shared ones. Not one, not three.'
              : 'Use any five of the seven cards you can see: both of yours, one, or none.'),
          CardsFigure(hole, 'Yours'),
          CardsFigure(board,
              'Shared. Together they make: ${describeHand(strengthOf(v, hole, board), shortDeck: v.isShort).toLowerCase()}.',
              lit: five.intersection(board.toSet())),
          const Para('Two players with the same kind of hand compare its cards from the top. '
              'If all five match, they split the pot. Suits never break a tie.'),
        ]),
        Chapter('All in, and side pots', short: 'All in', [
          const Para('You can always call with whatever you have left. You then stay in to the '
              'end, but can only win from each player as much as you put in yourself.'),
          const FactRows([
            ('Ada is all in for', '100'),
            ('Ben and Cleo each bet', '300'),
            ('Main pot, open to all three', '300'),
            ('Side pot, Ben and Cleo only', '400'),
          ]),
          const Para('Chips nobody matched go straight back to whoever bet them. When a pot '
              'does not split evenly, the odd chip goes to the first winner after the button.'),
        ]),
        const Chapter('Where you sit', short: 'Seats', [
          Para('The button marks the dealer and moves one seat after every hand. Acting later '
              'is an advantage, because you have seen what the others did.'),
          FactRows(words: true, [
            ('Early', 'First to act before the flop. Play your better hands.'),
            ('Late and button', 'Last to act after the flop, and the best seats to play from.'),
            ('Blinds', 'Already paid something, but act first in every later round.'),
          ]),
        ]),
        const Chapter('Reading the screen', short: 'The screen', [
          FactRows(words: true, [
            ('To call', 'What it costs to stay in.'),
            ('You win, and is enough', 'Your chance to win, beside the least that makes a call pay '
                'for itself. Green means the call pays. Tap for the reasoning.'),
            ('Big blinds', 'Your chips measured in big blinds. Under about 20 is short.'),
            ('24 / 18 under a name', 'How often that player plays a hand, and how often they '
                'raise before the flop. It appears after five hands. Tap a player for more.'),
            ('Pause', 'Stops the table at once. From there you can look back at any hand '
                'and step through it.'),
            ('Solver', 'The button at the top right: the best play here, charts, whole '
                'ranges, and what beats what.'),
          ]),
        ]),
        if (v != Variant.holdem)
          Chapter('What makes ${v.label.toLowerCase()} different', short: 'Differences', [
            if (v.isShort) ...const [
              Para('The twos, threes, fours and fives are taken out, leaving 36 cards.'),
              Para('Flushes are harder to make, so a flush beats a full house. The ace also '
                  'counts low: ace, six, seven, eight, nine is a straight.'),
            ] else ...[
              Para('With ${count[n]} cards each, everyone has more ways to hit, so winning hands '
                  'are stronger. A hand that wins in hold\'em often loses here.'),
              const Para('The two-and-three rule catches people out: four hearts on the table and '
                  'one in your hand is not a flush.'),
            ],
          ]),
      ],
      note: 'Play chips only. The balance has no value and cannot be bought or cashed in.',
    );
  }
}
