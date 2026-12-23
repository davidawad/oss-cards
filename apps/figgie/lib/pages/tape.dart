import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:table_kit/table_kit.dart';

String _who(TableState s, int seat) {
  if (seat == s.me) return 'You';
  final name = s.seats[seat]?.name ?? 'Someone';
  return name.length > 9 ? name.split(' ').last : name;
}

/// "Ada bought 7♠ from Leo  12": who, which card, from whom, and the price.
class TradeLine extends StatelessWidget {
  const TradeLine(this.state, this.e, {super.key, this.time = false});
  final TableState state;
  final TapeEvent e;
  final bool time;
  @override
  Widget build(BuildContext context) {
    final s = context.skin, card = e.card;
    final mine = e.buyer == state.me || e.seller == state.me;
    String after(int seat) => _who(state, seat) == 'You' ? 'you' : _who(state, seat);
    final (before, end) = switch (e.kind) {
      EventKind.trade => (
          '${_who(state, e.buyer)} bought ',
          ' from ${after(e.seller)}'
        ),
      EventKind.bid => ('${_who(state, e.seat)} bid for ', ''),
      EventKind.offer => ('${_who(state, e.seat)} offered ', ''),
      EventKind.cancel => ('${_who(state, e.seat)} withdrew on ', ''),
    };
    final said = card != null ? 'the ${spokenCard(card)}' : suitNames[e.suit];
    return Semantics(
      label: '$before$said$end, ${e.price}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(
            child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: before),
                  WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: card != null
                          ? CardTag(card)
                          : CardTag.suit(e.suit)),
                  TextSpan(text: end),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    color: mine ? s.text : s.dim,
                    fontWeight: mine ? FontWeight.w700 : FontWeight.w500)),
          ),
          if (time)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Text(
                  '${e.ms ~/ 60000}:${(e.ms ~/ 1000 % 60).toString().padLeft(2, '0')}',
                  style: s.number.copyWith(
                      fontSize: 13, color: s.dim, fontWeight: FontWeight.w500)),
            ),
          Text('${e.price}', style: s.number.copyWith(fontSize: 15)),
        ]),
      ),
    );
  }
}

/// The last few trades, as many as fit. Tap for the whole tape.
class TapeGlance extends StatelessWidget {
  const TapeGlance(this.state, {super.key, required this.onTap});
  final TableState state;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final s = context.skin;
        final trades = state.view!.trades.reversed;
        final room = ((box.maxHeight - 14) / 27).floor().clamp(0, 12);
        return Semantics(
          button: true,
          label: 'Recent trades. Open the full list',
          child: InkWell(
            onTap: onTap,
            child: SizedBox.expand(
              child: trades.isEmpty
                  ? Center(
                      child: Text(room == 0 ? '' : 'No trades yet',
                          style: TextStyle(color: s.dim)))
                  : Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 7),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          for (final (i, e)
                              in trades.take(room).toList().reversed.indexed)
                            Opacity(
                              // The newest sits nearest the market.
                              opacity: (.35 +
                                      .65 *
                                          (i + 1) /
                                          trades.take(room).length)
                                  .clamp(0, 1),
                              child: TradeLine(state, e),
                            ),
                        ],
                      ),
                    ),
            ),
          ),
        );
      });
}

/// Every trade this round, newest first, and quotes on request.
class TapeSheet extends StatefulWidget {
  const TapeSheet(this.state, this.link, {super.key});
  final TableState Function() state;
  final TableLink link;
  @override
  State<TapeSheet> createState() => _TapeSheetState();
}

class _TapeSheetState extends State<TapeSheet> {
  bool _quotes = false;
  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: widget.link.states,
        builder: (context, _) {
          final s = context.skin, st = widget.state(), v = st.view;
          final list = v == null
              ? const <TapeEvent>[]
              : (_quotes ? v.tape : v.trades).reversed.toList();
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: .6,
            maxChildSize: .94,
            builder: (context, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              children: [
                Row(children: [
                  Expanded(
                      child: Text('This round',
                          style: s.title.copyWith(fontSize: 26))),
                  Tag('Show quotes',
                      on: _quotes,
                      onTap: () => setState(() => _quotes = !_quotes)),
                ]),
                const SizedBox(height: 12),
                if (list.isEmpty)
                  Text('Nothing yet.', style: TextStyle(color: s.dim)),
                for (final e in list) TradeLine(st, e, time: true),
              ],
            ),
          );
        },
      );
}
