import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:table_kit/table_kit.dart';

import 'market.dart';
import 'table_page.dart' show rowOrder;

const _people = ['You', 'Ada', 'Leo', 'Iris'];

/// Spades have twelve, hearts eight, so clubs are the goal.
Round _deal() => Round.fixed(
        const RoundRules(),
        const [350, 350, 350, 350],
        allDecks.firstWhere((d) => d.twelve == 3 && d.eight == 2),
        const [[3, 2, 1, 4], [3, 2, 2, 3], [3, 3, 2, 2], [1, 3, 3, 3]]);

TableState _state(Round r) => TableState(
      version: r.tape.length,
      phase: Phase.trading,
      round: 1,
      rounds: 1,
      me: 0,
      seats: [
        for (final n in _people)
          SeatInfo(n, n == 'You' ? SeatKind.human : SeatKind.cpu, 0, '')
      ],
      view: RoundView.of(r, 0),
      length: const Duration(minutes: 4),
      left: const Duration(minutes: 3),
      paused: false,
    );

/// A market on the real rules, waiting for one particular kind of order.
class _Practice extends StatefulWidget {
  const _Practice(this.start, this.wants, this.done);
  final Round start;
  final OrderKind wants;
  final VoidCallback done;
  @override
  State<_Practice> createState() => _PracticeState();
}

class _PracticeState extends State<_Practice> {
  late Round _r = widget.start;
  bool _did = false;

  void _send(Order o) {
    if (_did || o.kind != widget.wants) return;
    try {
      setState(() => _r = _r.apply(0, o));
    } on IllegalOrder {
      return;
    }
    _did = true;
    widget.done();
  }

  @override
  Widget build(BuildContext context) {
    final s = _state(_r);
    return Column(children: [
      MarketBoard(
        style: 'spread',
        tight: true,
        picked: -1,
        onPick: (_) {},
        markets: [for (final suit in rowOrder) SuitMarket(s, suit, 5, _send)],
      ),
      const SizedBox(height: 10),
      HandFan(_r.holding[0], height: 62, order: rowOrder, deal: 'practice'),
    ]);
  }
}

/// Four suits to choose between; only [right] will do.
class _PickSuit extends StatefulWidget {
  const _PickSuit(this.right, this.done);
  final int right;
  final VoidCallback done;
  @override
  State<_PickSuit> createState() => _PickSuitState();
}

class _PickSuitState extends State<_PickSuit> {
  int _picked = -1;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      for (final suit in rowOrder)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Semantics(
            button: true,
            label: suitNames[suit],
            child: GestureDetector(
              onTap: () {
                setState(() => _picked = suit);
                if (suit == widget.right) widget.done();
              },
              child: Opacity(
                opacity: _picked >= 0 && _picked != suit ? .45 : 1,
                child: Container(
                  width: 68,
                  height: 92,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: s.color('card'),
                    borderRadius: BorderRadius.circular(s.radius),
                    border: Border.all(
                        width: 3,
                        color: _picked != suit
                            ? Colors.transparent
                            : suit == widget.right
                                ? s.color('high')
                                : s.color('low')),
                  ),
                  child: SuitMark(suit, 40),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

List<Lesson> figgieLessons() {
  final quoted = _deal()
      .apply(1, const Order.offer(0, 9))
      .apply(2, const Order.bid(0, 6))
      .apply(3, const Order.bid(3, 5))
      .apply(2, const Order.offer(3, 8));
  return [
    Lesson(
      'One suit pays',
      'Forty cards, four suits. At the end only one suit is worth anything, and nobody '
          'knows which. You trade cards with everyone else while you work it out.',
      (_, _) => HandFan(_deal().holding[0],
          height: 100, order: rowOrder, deal: 'first'),
    ),
    Lesson(
      'The secret is in the counts',
      'One suit has twelve cards, one has eight and two have ten. The suit that pays is '
          'the other one of the same colour as the twelve.',
      (_, done) => _PickSuit(0, done),
      task: 'Say spades have twelve. Tap the suit that pays.',
      praise: 'Clubs: the other black suit. All those spades are worth nothing.',
    ),
    Lesson(
      'Bid and ask',
      'For each suit you see the most anyone will pay, the bid, and the least anyone will '
          'take, the ask. The gap between them is where deals are made.',
      (_, done) => _Practice(quoted, OrderKind.buy, done),
      task: 'Ada asks 9 for a club. Tap the green 9 to buy it.',
      praise: 'Bought. The new club is in your hand, and every price on the table was '
          'wiped. That happens after every trade.',
    ),
    Lesson(
      'Selling is half the game',
      'Cards you do not believe in are worth whatever someone will pay for them.',
      (_, done) => _Practice(quoted, OrderKind.sell, done),
      task: 'Iris bids 5 for a spade. Tap the 5 beside spades to sell one of yours.',
      praise: 'Sold. If spades turn out worthless, those chips are pure profit.',
    ),
    Lesson(
      'Name your own price',
      'The small arrows beat the best price by one. The dial under your hand sets any '
          'price you like.',
      (_, done) => _Practice(quoted, OrderKind.bid, done),
      task: 'Tap a small up arrow to put in a better bid.',
      praise: 'Your bid now stands for everyone to see. Tap it to take it back.',
    ),
    Lesson(
      'When the bell rings',
      'Every goal card you hold pays ten. Whoever holds the most takes the rest of the pot, '
          'so the fifth or sixth card can be worth far more than ten.',
      (_, _) => const FactRows([
        ('Five goal cards', '+50'),
        ('The most of anyone', '+100'),
        ('Your ante', '-50'),
        ('You make', '+100'),
      ]),
    ),
    Lesson(
      'You are ready',
      'Pause whenever you like. The button at the top right counts cards for you, and after '
          'each round you can go through the whole order book. The rulebook is in the menu.',
      (context, _) => const Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _Sign(Icons.pause, 'Pause'),
            _Sign(Icons.insights, 'Odds'),
            _Sign(Icons.menu_book_outlined, 'Rulebook'),
          ]),
    ),
  ];
}

class _Sign extends StatelessWidget {
  const _Sign(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Column(children: [
        Icon(icon, size: 34, color: context.skin.accent),
        const SizedBox(height: 6),
        Text(label, style: TextStyle(color: context.skin.dim)),
      ]);
}
