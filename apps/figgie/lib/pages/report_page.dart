import 'dart:math';

import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:table_kit/table_kit.dart';

import 'market.dart';
import 'reveal.dart' show commasOf;
import 'table_page.dart' show rowOrder, suitOnSurface;
import 'tape.dart';

/// Four colours that can be told apart on any theme.
Color lineInk(Skin s, int suit) => switch (suit) {
      0 => s.color('high'),
      1 => s.scale(.5),
      2 => s.color('low'),
      _ => s.text,
    };

/// A finished round taken apart: prices, the order book at any moment, what
/// each player did, and how your own trades look in hindsight.
class ReportPage extends StatefulWidget {
  const ReportPage(this.rounds, {super.key, this.first});
  final List<RoundReport> rounds;

  /// The round to open on; the latest when left out.
  final int? first;
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  late int _i = widget.first == null
      ? widget.rounds.length - 1
      : max(0, widget.rounds.indexWhere((r) => r.number == widget.first));
  int _tab = 0, _step = 0;
  RoundReport get r => widget.rounds[_i];

  static const _tabs = ['Prices', 'Order book', 'Players', 'Your trades'];

  void _round(int by) => setState(() {
        _i += by;
        _step = 0;
      });

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: s.bg,
        title: Text('Round ${r.number}', style: s.title.copyWith(fontSize: 22)),
        actions: [
          IconButton(
              tooltip: 'Earlier round',
              onPressed: _i > 0 ? () => _round(-1) : null,
              icon: const Icon(Icons.chevron_left)),
          IconButton(
              tooltip: 'Later round',
              onPressed: _i < widget.rounds.length - 1 ? () => _round(1) : null,
              icon: const Icon(Icons.chevron_right)),
        ],
      ),
      body: PageColumn([
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (i, t) in _tabs.indexed)
              if (i < 3 || r.view.me >= 0)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: Tag(t,
                      on: i == _tab, onTap: () => setState(() => _tab = i)),
                ),
          ]),
        ),
        const SizedBox(height: 18),
        ...switch (_tab) {
          0 => _prices(s),
          1 => _book(s),
          2 => _players(s),
          _ => _mine(s),
        },
      ]),
    );
  }

  Widget _head(String text, String about, Skin s) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: s.title.copyWith(fontSize: 22)),
          const SizedBox(height: 3),
          Text(about, style: TextStyle(color: s.dim, height: 1.4)),
        ]),
      );

  static String _clock(int ms) =>
      '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';

  Widget _legend(Skin s) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 22),
        child: Wrap(spacing: 16, runSpacing: 6, children: [
          for (final suit in rowOrder)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 14, height: 3, color: lineInk(s, suit)),
              const SizedBox(width: 6),
              SuitMark(suit, 13, color: suitOnSurface(context, suit)),
              if (suit == r.goal)
                Text('  goal',
                    style: TextStyle(color: s.accent, fontSize: 12.5)),
            ]),
        ]),
      );

  List<Widget> _prices(Skin s) {
    final end = max(
        1, r.tape.isEmpty ? r.end.length.inMilliseconds : max(r.end.length.inMilliseconds, r.tape.last.ms));
    final top = r.trades.fold(10, (m, e) => max(m, e.price)).toDouble();
    return [
      _head('Prices', 'Every trade over the round, one line for each suit.', s),
      LineChart(
        lines: [
          for (var suit = 0; suit < 4; suit++)
            ChartLine(lineInk(s, suit), [
              for (final e in r.suits[suit].trades)
                Offset(e.ms / end, e.price / top)
            ])
        ],
        top: '${top.round()}',
        below: ['0:00', _clock(end)],
        dots: true,
        empty: 'Nothing was traded.',
      ),
      _legend(s),
      for (final suit in rowOrder) _suitRow(suit, s),
      if (r.odds.length > 1) ...[
        const SizedBox(height: 26),
        _head(
            'What the cards told you',
            'The exact chance of each suit being the goal, from your own cards and '
                'what others had to hold to trade.',
            s),
        LineChart(
          lines: [
            for (var suit = 0; suit < 4; suit++)
              ChartLine(lineInk(s, suit), [
                for (final (ms, o) in r.odds) Offset(ms / end, o[suit]),
                Offset(1, r.odds.last.$2[suit]),
              ])
          ],
          top: '100%',
          below: ['0:00', _clock(end)],
          steps: true,
        ),
        _legend(s),
      ],
    ];
  }

  Widget _suitRow(int suit, Skin s) {
    final x = r.suits[suit];
    Widget cell(String v, String label) => Expanded(
          child: Column(children: [
            Text(v, style: s.number.copyWith(fontSize: 15.5)),
            Text(label, style: TextStyle(color: s.dim, fontSize: 11.5)),
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
          color: s.surface,
          borderRadius: BorderRadius.circular(s.radius),
          border: Border.all(
              color: suit == r.goal ? s.accent : Colors.transparent)),
      child: Row(children: [
        SuitMark(suit, 20, color: suitOnSurface(context, suit)),
        const SizedBox(width: 8),
        cell('${x.trades.length}', 'trades'),
        cell('${x.low ?? '–'}', 'low'),
        cell(x.average?.toStringAsFixed(1) ?? '–', 'average'),
        cell('${x.high ?? '–'}', 'high'),
        cell('${x.last ?? '–'}', 'last'),
      ]),
    );
  }

  List<Widget> _book(Skin s) {
    final steps = r.steps.length, at = _step.clamp(0, steps - 1);
    final now = r.at(at);
    final e = at == 0 ? null : r.tape[at - 1];
    return [
      _head(
          'Order book',
          'The best bid and ask in every suit at any moment. Slide through the round.',
          s),
      if (!r.complete)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
              'Some quotes never reached this device, so this stops part of the way.',
              style: TextStyle(color: s.dim)),
        ),
      SizedBox(
        height: 30,
        child: e == null
            ? Align(
                alignment: Alignment.centerLeft,
                child: Text('Cards dealt, no quotes yet',
                    style: TextStyle(color: s.dim)))
            : TradeLine(now, e, time: true),
      ),
      Slider(
        value: at.toDouble(),
        max: max(1, steps - 1).toDouble(),
        divisions: max(1, steps - 1),
        semanticFormatterCallback: (v) => 'Event ${v.round()} of ${steps - 1}',
        onChanged: (v) => setState(() => _step = v.round()),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (icon, tip, to) in [
          (Icons.first_page, 'Start', 0),
          (Icons.keyboard_double_arrow_left, 'Previous trade', _trade(at, -1)),
          (Icons.chevron_left, 'Back one', at - 1),
          (Icons.chevron_right, 'Forward one', at + 1),
          (Icons.keyboard_double_arrow_right, 'Next trade', _trade(at, 1)),
          (Icons.last_page, 'End', steps - 1),
        ])
          IconButton(
              tooltip: tip,
              onPressed: to < 0 || to >= steps || to == at
                  ? null
                  : () => setState(() => _step = to),
              icon: Icon(icon)),
      ]),
      const SizedBox(height: 12),
      MarketBoard(
        style: 'spread',
        tight: false,
        picked: -1,
        onPick: (_) {},
        markets: [
          for (final suit in rowOrder) SuitMarket(now, suit, 1, (_) {})
        ],
      ),
    ];
  }

  /// The step just after the next trade in a direction, or -1.
  int _trade(int from, int by) {
    for (var i = from + by; i > 0 && i < r.steps.length; i += by) {
      if (r.tape[i - 1].kind == EventKind.trade) return i;
    }
    return -1;
  }

  List<Widget> _players(Skin s) {
    final order = [for (var i = 0; i < r.players.length; i++) i]
      ..sort((a, b) => r.players[b].net.compareTo(r.players[a].net));
    String each(double? x) => x == null ? '' : ' at ${x.toStringAsFixed(1)}';
    return [
      _head('Players',
          'Where everyone\'s chips came from. The ante was ${r.view.rules.ante} each.', s),
      for (final i in order)
        Container(
          margin: const EdgeInsets.only(bottom: 9),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: s.surface,
              borderRadius: BorderRadius.circular(s.radius),
              border: Border.all(
                  color: i == r.view.me ? s.accent : Colors.transparent)),
          child: Column(children: [
            Row(children: [
              if (r.end.seats[i] case final who?)
                Avatar(AvatarSpec.parse(who.avatar, seed: seedOf(who.name)),
                    name: who.name, size: 34),
              const SizedBox(width: 11),
              Expanded(
                  child: Text(
                      i == r.view.me ? 'You' : r.end.seats[i]?.name ?? '',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700))),
              Text('${r.players[i].net > 0 ? '+' : ''}${commasOf(r.players[i].net)}',
                  style: s.number.copyWith(
                      fontSize: 19,
                      color: r.players[i].net > 0 ? s.color('win') : s.dim)),
            ]),
            const SizedBox(height: 6),
            FactRows([
              ('Bought', '${r.players[i].bought}${each(r.players[i].averageBuy)}'),
              ('Sold', '${r.players[i].sold}${each(r.players[i].averageSell)}'),
              ('From trading',
                  '${r.players[i].trading > 0 ? '+' : ''}${commasOf(r.players[i].trading)}'),
              ('${r.players[i].goalCards} goal cards', '+${r.players[i].cardPay}'),
              if (r.players[i].bonus > 0) ('For the most', '+${r.players[i].bonus}'),
              ('Ante', '-${r.view.rules.ante}'),
            ]),
          ]),
        ),
    ];
  }

  List<Widget> _mine(Skin s) {
    final mine = r.mine;
    final total = mine.fold(0, (a, x) => a + x.$2);
    final sorted = [...mine]..sort((a, b) => b.$2.compareTo(a.$2));
    String signed(int n) => '${n > 0 ? '+' : ''}${commasOf(n)}';
    return [
      _head(
          'Your trades',
          'What each was worth now that the goal is known: a goal card pays '
              '${r.view.rules.cardPay}, anything else pays nothing. The prize for the most '
              'cards is left out.',
          s),
      if (mine.isEmpty)
        Text('You did not trade this round.', style: TextStyle(color: s.dim))
      else ...[
        FactRows([
          ('All your trades together', signed(total)),
          if (sorted.first.$2 > 0) ('Best', signed(sorted.first.$2)),
          if (sorted.last.$2 < 0) ('Worst', signed(sorted.last.$2)),
        ]),
        for (final (e, worth) in mine)
          Row(children: [
            Expanded(child: TradeLine(r.end, e)),
            SizedBox(
              width: 54,
              child: Text(signed(worth),
                  textAlign: TextAlign.right,
                  semanticsLabel: 'worth $worth in hindsight',
                  style: s.number.copyWith(
                      color: worth > 0
                          ? s.color('high')
                          : worth < 0
                              ? s.color('low')
                              : s.dim)),
            ),
          ]),
      ],
    ];
  }
}

/// The rounds of one session, newest first, each opening its analysis.
class SessionRounds extends StatelessWidget {
  const SessionRounds(this.rounds, {super.key});
  final List<RoundReport> rounds;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    if (rounds.isEmpty) {
      return Text('Rounds from before this version were not kept.',
          style: TextStyle(color: s.dim));
    }
    return Column(children: [
      for (final r in rounds.reversed)
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(s.radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => ReportPage(rounds, first: r.number))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
              child: Row(children: [
                SizedBox(
                    width: 30,
                    child: Text('${r.number}',
                        style: s.number.copyWith(color: s.dim))),
                CardTag.suit(r.goal, size: 17),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(
                        '${suitNames[r.goal][0].toUpperCase()}${suitNames[r.goal].substring(1)} '
                        'paid, ${r.trades.length} trades',
                        style: TextStyle(color: s.dim))),
                if (r.view.me >= 0)
                  Text(
                      '${r.players[r.view.me].net > 0 ? '+' : ''}${commasOf(r.players[r.view.me].net)}',
                      style: s.number.copyWith(
                          fontSize: 16,
                          color: r.players[r.view.me].net > 0
                              ? s.color('win')
                              : s.dim)),
                Icon(Icons.chevron_right, color: s.dim),
              ]),
            ),
          ),
        ),
    ]);
  }
}
