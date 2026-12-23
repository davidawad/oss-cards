import 'package:material_ui/material_ui.dart' hide Card, Key;
import 'package:poker_core/poker_core.dart';
import 'package:table_kit/table_kit.dart';

/// Seven cards to choose the best five from.
class _PickFive extends StatefulWidget {
  const _PickFive(this.hole, this.board, this.done);
  final List<Card> hole, board;
  final VoidCallback done;
  @override
  State<_PickFive> createState() => _PickFiveState();
}

class _PickFiveState extends State<_PickFive> {
  final _picked = <Card>{};
  late final _goal = strengthOf(Variant.holdem, widget.hole, widget.board);
  bool get _right => _picked.length == 5 && evaluate(_picked.toList()) == _goal;

  Widget _card(Card c, double w) => Padding(
        padding: const EdgeInsets.all(3),
        child: GestureDetector(
          onTap: () {
            if (_right) return;
            setState(() {
              if (!_picked.remove(c) && _picked.length < 5) _picked.add(c);
            });
            if (_right) widget.done();
          },
          child: Container(
            transform: Matrix4.translationValues(0, _picked.contains(c) ? -8 : 0, 0),
            foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(context.skin.cardCorner(w)),
                border: Border.all(
                    width: 3,
                    color: _picked.contains(c)
                        ? context.skin.color('win')
                        : Colors.transparent)),
            child: PlayingCard(c, width: w),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = ((box.maxWidth - 34) / 5).clamp(40.0, 72.0);
        final quiet = TextStyle(color: context.skin.dim);
        return Column(children: [
          Text('On the table', style: quiet),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final c in widget.board) _card(c, w),
          ]),
          const SizedBox(height: 14),
          Text('Yours', style: quiet),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final c in widget.hole) _card(c, w),
          ]),
          const SizedBox(height: 10),
          Text(
              _picked.length < 5
                  ? '${_picked.length} of 5 chosen'
                  : describeHand(evaluate(_picked.toList())),
              style: context.skin.number),
        ]);
      });
}

/// Two hands; tap the better one.
class _WhichWins extends StatefulWidget {
  const _WhichWins(this.hands, this.done);
  final List<String> hands;
  final VoidCallback done;
  @override
  State<_WhichWins> createState() => _WhichWinsState();
}

class _WhichWinsState extends State<_WhichWins> {
  int _picked = -1;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final worth = [for (final h in widget.hands) evaluate(parseCards(h))];
    final best = worth[0] > worth[1] ? 0 : 1;
    return Column(children: [
      for (final (i, h) in widget.hands.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: s.surface,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(s.radius),
                side: BorderSide(
                    width: 2.5,
                    color: _picked != i
                        ? Colors.transparent
                        : i == best
                            ? s.color('high')
                            : s.color('low'))),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                setState(() => _picked = i);
                if (i == best) widget.done();
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  for (final c in parseCards(h))
                    Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: PlayingCard(c, width: 40)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(describeHand(worth[i]).split(',').first,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// A bet to answer. Folding a strong hand is the one wrong choice.
class _Answer extends StatefulWidget {
  const _Answer(this.done);
  final VoidCallback done;
  @override
  State<_Answer> createState() => _AnswerState();
}

class _AnswerState extends State<_Answer> {
  bool _folded = false, _did = false;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    void go() {
      if (_did) return;
      _did = true;
      widget.done();
    }

    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        ChipPile(List.filled(6, const ChipSpec('blocks', '#2559A0', '#F7F3EA', 'star')),
            radius: 13),
        const SizedBox(width: 12),
        Text('Leo bets 50', style: s.number.copyWith(fontSize: 19)),
      ]),
      const SizedBox(height: 16),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final c in parseCards('AsAh'))
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: PlayingCard(c, width: 66)),
      ]),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(child: Pill('Fold', onTap: () => setState(() => _folded = true))),
        const SizedBox(width: 8),
        Expanded(child: Pill('Call', detail: '50', onTap: go)),
        const SizedBox(width: 8),
        Expanded(child: Pill('Raise to', detail: '150', strong: true, onTap: go)),
      ]),
      if (_folded && !_did)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text('Folding gives up the hand, and this is the best start there is. Try again.',
              textAlign: TextAlign.center, style: TextStyle(color: s.dim)),
        ),
    ]);
  }
}

List<Lesson> pokerLessons() => [
      Lesson(
        'Best hand, or last one in',
        'You win the chips in the middle in one of two ways: hold the best five cards at the '
            'end, or bet so that everyone else gives up.',
        (_, _) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final (i, c) in parseCards('AsKhQdJcTs').indexed)
            DealtCard(c, width: 58, flipIn: true, delay: i * 90),
        ]),
      ),
      Lesson(
        'Two are yours, five are shared',
        'You get two cards nobody else sees. Then five are turned over for everyone: three '
            'at once, one more, and a last one. There is a round of betting before the first '
            'and after each.',
        (_, _) => Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final (i, c) in parseCards('Qh7h2s9c4h').indexed)
              Padding(
                padding: EdgeInsets.only(left: i == 3 || i == 4 ? 12 : 4),
                child: DealtCard(c, width: 50, flipIn: true, delay: 200 + i * 220),
              ),
          ]),
          const SizedBox(height: 18),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final c in parseCards('AhKh'))
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: PlayingCard(c, width: 66)),
          ]),
        ]),
      ),
      Lesson(
        'Make your best five',
        'Use any five of the seven cards you can see. The rest do not count.',
        (_, done) =>
            _PickFive(parseCards('AhKh'), parseCards('Qh7h2s9c4h'), done),
        task: 'Tap the five cards that make the best hand. Look for one suit.',
        praise: 'Five hearts: a flush, ace high.',
      ),
      Lesson(
        'Rarer beats commoner',
        'Hands rank by how hard they are to get. The full list, for the game you are '
            'playing, is under Hand chart in the menu.',
        (_, done) => _WhichWins(const ['TsJd9h8c7s', 'KsKhKd8c8s'], done),
        task: 'Tap the hand that wins.',
        praise: 'A full house beats a straight.',
      ),
      Lesson(
        'Your turn',
        'When someone bets, you fold and give up, call and match it, or raise and make them '
            'decide. If nobody has bet, you can check and pay nothing.',
        (_, done) => _Answer(done),
        task: 'You hold two aces. What do you do?',
        praise: 'Good. With a hand like that you want chips going in.',
      ),
      Lesson(
        'Is it worth calling?',
        'Say 150 is in the middle and calling costs 50. You pay 50 for a pot of 200, so if you '
            'win more than one time in four, calling makes money. The table shows your chance '
            'beside the least that is enough.',
        (_, _) => const FactRows([
          ('In the pot', '150'),
          ('To call', '50'),
          ('You win', '38%'),
          ('Is enough', '25%'),
        ]),
      ),
      Lesson(
        'You are ready',
        'Pause at any time and look back at any hand, card by card. The button at the top right '
            'shows the best play. The rulebook and hand chart are in the menu.',
        (context, _) => Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final (icon, label) in const [
                (Icons.pause, 'Pause'), (Icons.history, 'Look back'), //
                (Icons.insights, 'Best play'),
              ])
                Column(children: [
                  Icon(icon, size: 34, color: context.skin.accent),
                  const SizedBox(height: 6),
                  Text(label, style: TextStyle(color: context.skin.dim)),
                ]),
            ]),
      ),
    ];
