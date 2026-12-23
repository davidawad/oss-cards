import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import '../amount.dart';
import '../app.dart';
import '../charts/charts_view.dart';
import '../charts/hands_view.dart';
import '../charts/ranges_view.dart';

/// Runs one analysis at a time and drops answers to decisions already made.
class StudyModel extends ChangeNotifier {
  StudyModel(this.link);
  final TableLink link;
  Analysis? answer;
  HandView? view;
  StudySettings? asked;
  String? problem;
  double? error;
  int iterations = 0;
  bool _busy = false, _disposed = false;
  int _job = 0, _turn = -1;
  bool get busy => _busy;

  Future<void> run(StudySettings s) async {
    final state = link.state;
    if (state == null || !state.myTurn) return;
    final job = ++_job;
    _turn = state.turn;
    view = state.view;
    asked = s;
    answer = null;
    problem = null;
    error = null;
    iterations = 0;
    _busy = true;
    notifyListeners();
    try {
      final a = await link.study(s, onProgress: (n, e) {
        if (job != _job || _disposed) return false;
        iterations = n;
        error = e;
        notifyListeners();
        return true;
      });
      if (job != _job || _disposed) return;
      answer = a;
    } on Object catch (e) {
      if (job != _job || _disposed) return;
      problem = 'This spot could not be analysed: $e';
    }
    _busy = false;
    notifyListeners();
  }

  void clear({required int unlessTurn}) {
    if (_turn == unlessTurn) return;
    _job++;
    _busy = false;
    answer = null;
    view = null;
    problem = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

enum StudyTab {
  spot('This spot'),
  charts('Charts'),
  ranges('Ranges'),
  hands('Hands');

  const StudyTab(this.label);
  final String label;
}

class StudySheet extends StatefulWidget {
  const StudySheet(this.app, this.model, this.state, {super.key});
  final App app;
  final StudyModel model;
  final TableState Function() state;
  @override
  State<StudySheet> createState() => _StudySheetState();
}

class _StudySheetState extends State<StudySheet> {
  final _size = DraggableScrollableController();
  bool _deep = false;
  late StudyTab _tab = _first();

  /// The answer on your turn; otherwise whatever is worth reading meanwhile.
  StudyTab _first() {
    final wanted = widget.app.config.get<String>('study.opensOn');
    if (wanted != 'auto') return StudyTab.values.byName(wanted);
    final v = widget.state().view;
    if (widget.state().myTurn || widget.model.answer != null) return StudyTab.spot;
    return v == null || v.board.isEmpty ? StudyTab.charts : StudyTab.hands;
  }

  void _show(StudyTab t) {
    setState(() => _tab = t);
    // The grids want the height.
    if (t == StudyTab.spot || !_size.isAttached || _size.size > .9) return;
    final time = context.look.time(220);
    time == Duration.zero
        ? _size.jumpTo(.94)
        : _size.animateTo(.94, duration: time, curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _size.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.model,
        builder: (context, _) {
          final s = context.skin, m = widget.model;
          return DraggableScrollableSheet(
            controller: _size,
            expand: false,
            initialChildSize: _tab == StudyTab.spot ? .62 : .94,
            maxChildSize: .94,
            minChildSize: .3,
            builder: (context, scroll) => Column(children: [
              SizedBox(
                width: double.infinity,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 14),
                  child: Row(children: [
                    for (final t in StudyTab.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Tag(t.label, on: t == _tab, onTap: () => _show(t)),
                      ),
                  ]),
                ),
              ),
              Expanded(
                child: ListView(
                  // Each tab starts from its own top.
                  key: ValueKey(_tab),
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                  children: switch (_tab) {
                    StudyTab.spot => _spot(m, s),
                    StudyTab.charts => [ChartsView(state: widget.state())],
                    StudyTab.ranges => _ranges(m, s),
                    StudyTab.hands => [
                        HandsView(
                            widget.state().view?.rules.variant ??
                                widget.app.config.variant,
                            state: widget.state())
                      ],
                  },
                ),
              ),
            ]),
          );
        },
      );

  List<Widget> _progress(StudyModel m, Skin s) => [
        Text('Solving', style: s.title.copyWith(fontSize: 28)),
        const SizedBox(height: 14),
        LinearProgressIndicator(
            minHeight: 3, backgroundColor: s.line, color: s.accent),
        const SizedBox(height: 10),
        Text(
            m.error == null
                ? 'Working through the hands'
                : 'Error ${(m.error! * 100).toStringAsFixed(2)}% of the pot after ${m.iterations} rounds',
            style: s.number.copyWith(color: s.dim, fontSize: 13)),
      ];

  List<Widget> _spot(StudyModel m, Skin s) {
    final a = m.answer, v = m.view;
    return [
      if (m.problem != null) Text(m.problem!),
      if (v == null && m.problem == null)
        Text(
            'Open this on your turn to see the best play. Charts and Hands '
            'are here at any time.',
            style: TextStyle(color: s.dim, height: 1.45)),
      if (m.busy) ..._progress(m, s),
      if (m.busy && _deep && v != null) ..._methods(v, widget.app.config, s),
      if (a != null && v != null) ..._answer(a, v, s),
    ];
  }

  List<Widget> _ranges(StudyModel m, Skin s) {
    final a = m.answer, v = m.view;
    return [
      if (m.problem != null) Text(m.problem!),
      if (m.busy) ..._progress(m, s),
      if (a != null && v != null) RangesView(a, v, widget.app.config),
      if (v == null && m.problem == null)
        Text(
            'On your turn this shows what every hand in your range does here, '
            'and what each choice is worth.',
            style: TextStyle(color: s.dim, height: 1.45)),
    ];
  }

  List<Widget> _answer(Analysis a, HandView v, Skin s) {
    final c = widget.app.config;
    final best = a.best;
    String name(Act x) => switch (x.kind) {
          ActKind.fold => 'Fold',
          ActKind.check => 'Check',
          ActKind.call => 'Call ${amount(v.legal!.callCost, c, v.rules)}',
          ActKind.raise =>
            '${v.currentBet == 0 ? 'Bet' : 'Raise to'} ${amount(x.to, c, v.rules)}',
        };
    final mixed = a.options.where((o) => o.frequency > .15).length > 1;
    return [
      Text(name(best.act), style: s.title.copyWith(fontSize: 32)),
      const SizedBox(height: 6),
      Text(
          '${a.method.label}'
          '${a.error == null ? '' : ', within ${(a.error! * 100).toStringAsFixed(2)}% of the pot'}'
          '. ${a.method.doc}.${mixed && a.error != null ? ' More than one play is fine here.' : ''}'
          '${a.gain == null ? '' : ' Against these habits it wins ${(a.gain! * 100).toStringAsFixed(1)}% of the pot more than balanced play.'}',
          style: TextStyle(color: s.dim, height: 1.45)),
      const SizedBox(height: 20),
      FrequencyChart(
          [for (final o in a.options) (name(o.act), o.act, o.frequency, o.ev)],
          c.get('look.charts'),
          (x) => amount(x, c, v.rules)),
      const SizedBox(height: 16),
      Row(children: [
        _fact(s, 'Your win odds', percent(a.equity)),
        if (!v.legal!.canCheck)
          _fact(s, 'Odds needed to call',
              percent(v.legal!.callCost / (v.pot + v.legal!.callCost))),
        _fact(s, 'Pot', amount(v.pot, c, v.rules)),
      ]),
      const SizedBox(height: 20),
      Pill(_deep ? 'Less' : 'Other methods',
          onTap: () => setState(() => _deep = !_deep)),
      if (_deep) ..._methods(v, c, s),
    ];
  }

  Widget _fact(Skin s, String k, String x) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(x, style: s.number.copyWith(fontSize: 18)),
          Text(k, style: TextStyle(color: s.dim, fontSize: 12)),
        ]),
      );

  /// Ask again another way: a different method, or against observed habits.
  List<Widget> _methods(HandView v, Config c, Skin s) {
    final now = widget.model.asked ?? c.study;
    final state = widget.state();
    final rivals = [
      for (final (i, x) in v.seats.indexed)
        if (i != v.me && x.live) i
    ];
    final foe = rivals.length == 1 ? state.seats[rivals.single] : null;
    String times(double x) => '${x.toStringAsFixed(1)}x';
    void ask(StudySettings to) => widget.model.run(to);

    return [
      const SizedBox(height: 20),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in Engine.values)
          if (e != Engine.solver ||
              rivals.length == 1 && v.rules.variant.holeCards == 2)
            Tag(e.label,
                on: now.engine == e, onTap: () => ask(now.using(e))),
      ]),
      const SizedBox(height: 8),
      Text('${now.engine.doc}.', style: TextStyle(color: s.dim, fontSize: 13)),
      if (foe != null && foe.seen >= 15) ...[
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Tag('Balanced', on: !now.exploit, onTap: () => ask(c.study.balanced(now.engine))),
          Tag('Exploit ${foe.name}',
              on: now.exploit,
              onTap: () => ask(now.using(now.engine, against: foe.habit))),
        ]),
        const SizedBox(height: 8),
        Text(
            'Over ${foe.seen} decisions ${foe.name} folds ${times(foe.habit.fold)}, '
            'calls ${times(foe.habit.call)} and raises ${times(foe.habit.raise)} '
            'as often as an ordinary player.',
            style: TextStyle(color: s.dim, fontSize: 13, height: 1.4)),
      ],
    ];
  }
}

Color actColor(Skin s, Act a) => s.scale(switch (a.kind) {
      ActKind.fold => 0,
      ActKind.raise => 1,
      _ => .5,
    });

/// Action frequencies as bars, a ring, or plain numbers.
class FrequencyChart extends StatelessWidget {
  const FrequencyChart(this.rows, this.style, this.money, {super.key});
  final List<(String, Act, double, double?)> rows;
  final String style;
  final String Function(num) money;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final values = Column(children: [
      for (final (name, act, f, ev) in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(children: [
            Row(children: [
              Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                      color: actColor(s, act), shape: BoxShape.circle)),
              Expanded(
                  child: Text(name,
                      style: const TextStyle(fontWeight: FontWeight.w600))),
              if (ev != null)
                Text('${ev > 0 ? '+' : ''}${money(ev.abs() < 1e-6 ? 0 : ev)}',
                    semanticsLabel: 'worth ${money(ev)}',
                    style: s.number.copyWith(
                        color: s.dim, fontWeight: FontWeight.w500)),
              SizedBox(
                  width: 56,
                  child: Text(percent(f),
                      textAlign: TextAlign.right, style: s.number)),
            ]),
            if (style == 'bars')
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                      value: f,
                      minHeight: 6,
                      color: actColor(s, act),
                      backgroundColor: s.raised),
                ),
              ),
          ]),
        ),
    ]);
    if (style != 'ring') return values;
    return Row(children: [
      CustomPaint(
          size: const Size.square(104),
          painter: _RingPainter(
              [for (final (_, a, f, _) in rows) (actColor(s, a), f)], s.raised)),
      const SizedBox(width: 20),
      Expanded(child: values),
    ]);
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.parts, this.track);
  final List<(Color, double)> parts;
  final Color track;
  @override
  void paint(Canvas c, Size z) {
    final r = (Offset.zero & z).deflate(9);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14;
    c.drawArc(r, 0, 2 * pi, false, p..color = track);
    var a = -pi / 2;
    for (final (color, f) in parts) {
      final sweep = f * 2 * pi;
      if (f > .004) {
        c.drawArc(r, a + .02, max(.01, sweep - .04), false, p..color = color);
      }
      a += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => true;
}
