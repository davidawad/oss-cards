import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Card, Key, Table;
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import '../amount.dart';
import '../app.dart';
import '../charts/ranges_view.dart' show percent;
import 'hud.dart';
import 'review.dart';
import 'study_sheet.dart' show FrequencyChart;
import 'table_page.dart';

/// The hands of one session, newest first, each opening its analysis.
class SessionHands extends StatelessWidget {
  const SessionHands(this.app, this.session, {super.key});
  final App app;
  final String session;

  @override
  Widget build(BuildContext context) {
    final hands = app.handsOf(session);
    if (hands.isEmpty) {
      return Text('Hands from before this version were not kept.',
          style: TextStyle(color: context.skin.dim));
    }
    return Column(children: [
      for (final h in hands.reversed)
        HandRow(h, app.config,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => HandReport(app, hands, h.handNumber)))),
    ]);
  }
}

/// On its own so the job carries nothing of the page with it.
Future<HandAnalysis> _analysed(Map<String, Object?> json) => Isolate.run(() {
      final t = TableState.fromJson(json);
      return analyseHand(t, t.me);
    });

/// One hand taken apart: how the pot grew, how likely you were to win, and
/// what a quick read makes of each decision.
class HandReport extends StatefulWidget {
  const HandReport(this.app, this.hands, this.first, {super.key});
  final App app;
  final List<TableState> hands;
  final int first;
  @override
  State<HandReport> createState() => _HandReportState();
}

class _HandReportState extends State<HandReport> {
  late int _i =
      max(0, widget.hands.indexWhere((h) => h.handNumber == widget.first));
  TableState get h => widget.hands[_i];
  HandAnalysis? _found;
  final _solved = <int, Analysis>{};
  int _solving = -1;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    final s = h;
    _found = null;
    _solved.clear();
    _solving = -1;
    _problem = null;
    if (s.me < 0 || s.view!.hole.isEmpty) return;
    // The work moves off the screen's thread; only plain data goes across.
    final json = s.toJson();
    final HandAnalysis a;
    try {
      a = await _analysed(json);
    } on Object catch (e) {
      if (mounted) setState(() => _problem = 'This hand could not be read: $e');
      return;
    }
    if (mounted && identical(s, h)) setState(() => _found = a);
  }

  void _go(int by) => setState(() {
        _i += by;
        _look();
      });

  Future<void> _solve(int i, Decision d) async {
    final s = h;
    setState(() => _solving = i);
    try {
      final a = await analyse(d.view, d.log, settings: widget.app.config.study);
      if (mounted && identical(s, h)) setState(() => _solved[i] = a);
    } on Object catch (e) {
      if (mounted) say(context, 'That spot could not be solved: $e');
    }
    if (mounted && identical(s, h)) setState(() => _solving = -1);
  }

  void _replay() => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TablePage(widget.app, Game.past(widget.hands, h),
          review: h.handNumber)));

  Widget _head(String text, String about) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: context.skin.title.copyWith(fontSize: 22)),
          const SizedBox(height: 3),
          Text(about,
              style: TextStyle(color: context.skin.dim, height: 1.4)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.skin, v = h.view!, c = widget.app.config;
    return Scaffold(
      appBar: AppBar(
        title: Text('Hand ${h.handNumber}',
            style: s.title.copyWith(fontSize: 22)),
        actions: [
          IconButton(
              tooltip: 'Earlier hand',
              onPressed: _i > 0 ? () => _go(-1) : null,
              icon: const Icon(Icons.chevron_left)),
          IconButton(
              tooltip: 'Later hand',
              onPressed: _i < widget.hands.length - 1 ? () => _go(1) : null,
              icon: const Icon(Icons.chevron_right)),
        ],
      ),
      body: PageColumn([
        Row(children: [
          for (final x in v.hole)
            Padding(
                padding: const EdgeInsets.only(right: 5),
                child: PlayingCard(x, width: v.hole.length > 2 ? 36 : 50)),
          const SizedBox(width: 14),
          Expanded(
            child: Wrap(spacing: 4, runSpacing: 4, children: [
              for (final x in v.board) PlayingCard(x, width: 34),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        SizedBox(height: 52, child: WinnerStrip(h, c)),
        const SizedBox(height: 10),
        Pill('Play it again on the table', onTap: _replay),
        _head('The pot', 'Every chip in the middle, and how much of it was yours.'),
        _pot(s),
        if (_problem != null)
          Padding(
              padding: const EdgeInsets.only(top: 20), child: Text(_problem!)),
        if (_found case final a?) ...[
          if (a.odds.isNotEmpty) ...[
            _head(
                'Your chances',
                'How often this hand wins from each point, against what the others '
                    'likely held${a.odds.any((o) => o.truth != null) ? ', and against what they turned out to have' : ''}.'),
            _odds(a, s),
          ],
          _head('Your decisions',
              'A quick read of each from win odds and the betting so far. Solve one for a proper answer.'),
          for (final (i, d) in a.decisions.indexed) _decision(i, d, s),
          if (a.decisions.isEmpty)
            Text('You had nothing to decide.', style: TextStyle(color: s.dim)),
        ] else if (_problem == null && h.me >= 0 && v.hole.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 28),
            child: LinearProgressIndicator(
                minHeight: 3, color: s.accent, backgroundColor: s.line),
          ),
      ]),
    );
  }

  Widget _pot(Skin s) {
    final steps = replay(h);
    final top = steps.fold(1, (m, f) => max(m, f.view!.pot));
    double x(int i) => steps.length < 2 ? 0 : i / (steps.length - 1);
    return LineChart(
      steps: true,
      height: 130,
      top: amount(top, widget.app.config, h.view!.rules),
      below: const ['Deal', 'End'],
      lines: [
        ChartLine(s.accent, label: 'Pot', fill: true, [
          for (final (i, f) in steps.indexed) Offset(x(i), f.view!.pot / top)
        ]),
        if (h.me >= 0)
          ChartLine(s.color('high'), label: 'Yours', [
            for (final (i, f) in steps.indexed)
              Offset(x(i), f.view!.seats[h.me].committed / top)
          ]),
      ],
    );
  }

  static const _streets = {
    Street.preflop: 'Before the flop', Street.flop: 'Flop', //
    Street.turn: 'Turn', Street.river: 'River',
  };

  Widget _odds(HandAnalysis a, Skin s) {
    final o = a.odds, wide = max(1, o.length - 1);
    if (o.length == 1) {
      return FactRows([
        ('Against likely hands', percent(o.single.guess)),
        if (o.single.truth case final t?) ('Against their real cards', percent(t)),
      ]);
    }
    return LineChart(
      dots: true,
      height: 150,
      top: '100%',
      below: [for (final p in o) _streets[p.street]!],
      lines: [
        ChartLine(s.accent, label: 'Against likely hands', [
          for (final (i, p) in o.indexed) Offset(i / wide, p.guess)
        ]),
        ChartLine(s.color('low'), label: 'Against their real cards', dashed: true, [
          for (final (i, p) in o.indexed)
            if (p.truth case final t?) Offset(i / wide, t)
        ]),
      ].where((l) => l.points.isNotEmpty).toList(),
    );
  }

  Widget _decision(int i, JudgedDecision j, Skin s) {
    final d = j.decision, v = d.view, c = widget.app.config, l = v.legal!;
    String chips(num n) => amount(n, c, v.rules);
    String name(Act a) => switch (a.kind) {
          ActKind.fold => 'Fold',
          ActKind.check => 'Check',
          ActKind.call => 'Call ${chips(l.callCost)}',
          ActKind.raise =>
            '${v.currentBet == 0 ? 'Bet' : 'Raise to'} ${chips(a.to)}',
        };
    final (words, color) = j.agreement >= .3
        ? ('In line', s.color('high'))
        : j.agreement >= .08
            ? ('Sometimes right', s.dim)
            : ('Unusual', s.color('low'));
    final full = _solved[i], shown = full ?? j.quick;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
          color: s.surface, borderRadius: BorderRadius.circular(s.radius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('You ${name(d.act).toLowerCase()}',
                  style: const TextStyle(
                      fontSize: 16.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                  '${_streets[v.street]}, ${chips(v.pot)} in the pot'
                  '${l.callCost > 0 ? ', ${chips(l.callCost)} to call' : ''}',
                  style: TextStyle(color: s.dim, fontSize: 13)),
            ]),
          ),
          Text(words,
              style: TextStyle(color: color, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
              child: Text('Wins ${percent(j.quick.equity)}',
                  style: s.number.copyWith(fontSize: 14))),
          if (d.needed > 0)
            Text('needs ${percent(d.needed)} to call',
                style: s.number.copyWith(fontSize: 14, color: s.dim)),
        ]),
        const SizedBox(height: 4),
        FrequencyChart([
          for (final o in shown.options) (name(o.act), o.act, o.frequency, o.ev)
        ], c.get('look.charts'), chips),
        const SizedBox(height: 4),
        if (full != null)
          Text(
              '${full.method.label}'
              '${full.error == null ? '' : ', within ${(full.error! * 100).toStringAsFixed(2)}% of the pot'}'
              '. ${full.method.doc}.',
              style: TextStyle(color: s.dim, fontSize: 13, height: 1.4))
        else
          Align(
            alignment: Alignment.centerLeft,
            child: Pill(_solving == i ? 'Solving' : 'Solve this spot',
                height: 40,
                expand: false,
                onTap: _solving >= 0 ? null : () => _solve(i, d)),
          ),
      ]),
    );
  }
}
