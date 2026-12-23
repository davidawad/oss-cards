import 'dart:async';
import 'dart:isolate';

import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:table_kit/table_kit.dart';

import 'table_page.dart';

/// Exact odds and values, following the market while open.
class StudySheet extends StatefulWidget {
  const StudySheet(this.link, {super.key});
  final TableLink link;
  @override
  State<StudySheet> createState() => _StudySheetState();
}

class _StudySheetState extends State<StudySheet> {
  late final StreamSubscription<TableState> _sub;
  Study? _study;
  RoundView? _view;
  bool _busy = false, _again = false, _deep = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.link.states.listen((_) => _refresh());
    _refresh();
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  /// One calculation at a time, off the drawing thread, always ending on the
  /// latest market.
  Future<void> _refresh() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    do {
      _again = false;
      final s = widget.link.state, v = s.view;
      if (v == null || s.phase != Phase.trading || v.me < 0) break;
      final study = await _solve(v);
      if (!mounted) return;
      setState(() {
        _study = study;
        _view = v;
      });
    } while (_again);
    _busy = false;
  }

  static Future<Study> _solve(RoundView v) => Isolate.run(() => Study.of(v));

  @override
  Widget build(BuildContext context) {
    final s = context.skin, x = _study, v = _view;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .62,
      maxChildSize: .94,
      minChildSize: .3,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: x == null || v == null
            ? [Text('Counting cards', style: s.title.copyWith(fontSize: 28))]
            : _body(context, x, v),
      ),
    );
  }

  String _pc(double x) => x > 0 && x < .01
      ? '<1%'
      : x < 1 && x > .99
          ? '>99%'
          : '${(x * 100).round()}%';

  List<Widget> _body(BuildContext context, Study x, RoundView v) {
    final s = context.skin;
    final best = [0, 1, 2, 3]
        .reduce((a, b) => x.suits[b].goal > x.suits[a].goal ? b : a);
    final name = suitNames[best];
    return [
      Text(
          x.suits[best].goal > .999
              ? '${name[0].toUpperCase()}${name.substring(1)} are the goal'
              : '${name[0].toUpperCase()}${name.substring(1)}, ${_pc(x.suits[best].goal)}',
          style: s.title.copyWith(fontSize: 32)),
      const SizedBox(height: 6),
      Text(
          x.suits[best].goal > .999
              ? 'The cards you can account for leave no other choice.'
              : 'The likeliest goal suit, from the cards you can account for.',
          style: TextStyle(color: s.dim, height: 1.45)),
      const SizedBox(height: 20),
      for (final suit in rowOrder) _suit(context, x.suits[suit], v, suit),
      const SizedBox(height: 4),
      Text('${Study.note} This is counting, not a solution: Figgie has none.',
          style: TextStyle(color: s.dim, height: 1.45, fontSize: 13)),
      const SizedBox(height: 18),
      Pill(_deep ? 'Hide the count' : 'The full count',
          onTap: () => setState(() => _deep = !_deep)),
      if (_deep) ..._count(context, x, v),
    ];
  }

  Widget _suit(BuildContext context, SuitStudy q, RoundView v, int suit) {
    final s = context.skin;
    final bid = v.bids[suit], offer = v.offers[suit];
    String num(double x) =>
        x.abs() < .05 ? '0' : x.toStringAsFixed(x.abs() < 10 ? 1 : 0);
    // Only speak up when a price on screen is clearly off its value.
    String? tip;
    var good = false;
    if (offer != null && offer.seat != v.me) {
      final g = q.buy - offer.price;
      if (g >= 1) {
        tip = 'On offer at ${offer.price}, ${num(g)} under its worth';
        good = true;
      }
    }
    if (tip == null && bid != null && bid.seat != v.me && q.sell != null) {
      final g = bid.price - q.sell!;
      if (g >= 1) {
        tip = 'Bid at ${bid.price}, ${num(g)} over what it costs you';
        good = true;
      }
    }
    Widget fact(String k, String x) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(x, style: s.number.copyWith(fontSize: 17)),
            Text(k, style: TextStyle(color: s.dim, fontSize: 12)),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          SuitMark(suit, 20, color: suitOnSurface(context, suit)),
          const SizedBox(width: 12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  value: q.goal,
                  minHeight: 8,
                  color: s.accent,
                  backgroundColor: s.raised),
            ),
          ),
          SizedBox(
              width: 58,
              child: Text(_pc(q.goal),
                  textAlign: TextAlign.right,
                  semanticsLabel: '${suitNames[suit]} ${_pc(q.goal)}',
                  style: s.number.copyWith(fontSize: 16))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          const SizedBox(width: 32),
          fact('One more adds', num(q.buy)),
          fact('One fewer costs', q.sell == null ? 'None held' : num(q.sell!)),
          fact('You lead it now', v.hand[suit] == 0 ? 'No' : _pc(q.lead)),
        ]),
        if (tip != null)
          Padding(
            padding: const EdgeInsets.only(left: 32, top: 8),
            child: Text(tip,
                style: TextStyle(
                    color: good ? s.accent : s.dim,
                    fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }

  List<Widget> _count(BuildContext context, Study x, RoundView v) {
    final s = context.skin, st = widget.link.state;
    Widget cell(Widget child) => Expanded(child: Center(child: child));
    final decks = [for (var i = 0; i < 12; i++) i]
      ..sort((a, b) => x.decks[b].compareTo(x.decks[a]));
    Widget head(String first) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            SizedBox(width: 92, child: Text(first, style: TextStyle(color: s.dim))),
            for (final suit in rowOrder)
              cell(SuitMark(suit, 16, color: suitOnSurface(context, suit))),
            const SizedBox(width: 52),
          ]),
        );
    return [
      const SizedBox(height: 22),
      Text('Proved so far', style: s.title.copyWith(fontSize: 20)),
      const SizedBox(height: 4),
      Text('The fewest each player holds now, from sales and offers.',
          style: TextStyle(color: s.dim)),
      const SizedBox(height: 12),
      head('Player'),
      for (var p = 0; p < v.rules.players; p++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            SizedBox(
                width: 92,
                child: Text(p == v.me ? 'You' : st.seats[p]?.name ?? '',
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
            for (final suit in rowOrder)
              cell(Text(
                  '${p == v.me ? v.hand[suit] : (v.floor[p][suit] + v.net[p][suit]).clamp(0, 12)}',
                  style: s.number.copyWith(fontSize: 15))),
            const SizedBox(width: 52),
          ]),
        ),
      const SizedBox(height: 22),
      Text('Which deck is it?', style: s.title.copyWith(fontSize: 20)),
      const SizedBox(height: 12),
      head('Goal'),
      for (final i in decks)
        if (x.decks[i] > .0005)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(
                  width: 92,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SuitMark(allDecks[i].goal, 16,
                        color: suitOnSurface(context, allDecks[i].goal)),
                  )),
              for (final suit in rowOrder)
                cell(Text('${allDecks[i].count(suit)}',
                    style: s.number.copyWith(
                        fontSize: 15,
                        color: allDecks[i].goal == suit ? s.accent : s.text))),
              SizedBox(
                  width: 52,
                  child: Text(_pc(x.decks[i]),
                      textAlign: TextAlign.right,
                      style: s.number.copyWith(fontSize: 15))),
            ]),
          ),
    ];
  }
}
