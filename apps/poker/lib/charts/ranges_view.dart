import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Card, Key;
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:table_kit/table_kit.dart';

import '../amount.dart';
import 'hand_grid.dart';
import 'preflop.dart';

String percent(double x) =>
    x > 0 && x < .01 ? '<1%' : '${(x * 100).round()}%';

/// One starting hand across all its suits.
class HandLine {
  HandLine(int actions)
      : mix = List.filled(actions, 0),
        ev = List.filled(actions, 0);

  /// How often it is held, 0 to 1.
  double weight = 0;

  /// How often each action is taken, and the chips it is worth.
  final List<double> mix, ev;
}

/// Groups the 1326 two-card hands into the 169 squares of the grid.
Map<String, HandLine> linesOf(Strategy s) {
  final out = <String, HandLine>{}, reach = s.reach[s.player];
  for (final (h, combo) in s.hands.indexed) {
    final r = reach[h];
    if (r <= 0) continue;
    final n = handClassOf(combo);
    final line = out.putIfAbsent(n, () => HandLine(s.actions.length));
    line.weight += r / combosOf(n);
    final f = s.frequencies(h), ev = s.evs(h);
    for (var a = 0; a < f.length; a++) {
      line.mix[a] += r * f[a];
      line.ev[a] += r * ev[a];
    }
  }
  for (final e in out.entries) {
    final total = e.value.weight * combosOf(e.key);
    for (var a = 0; a < s.actions.length; a++) {
      e.value.mix[a] /= total;
      e.value.ev[a] /= total;
    }
  }
  return out;
}

Map<String, double> weightsOf(Range r) {
  final out = <String, double>{};
  for (var i = 0; i < comboCount; i++) {
    final n = handClassOf(i);
    out[n] = (out[n] ?? 0) + r[i] / combosOf(n);
  }
  return out;
}

/// The solver's whole plan, not only for the hand held: what every hand does,
/// how often it is held, and what each choice is worth.
class RangesView extends StatefulWidget {
  const RangesView(this.answer, this.view, this.config, {super.key});
  final Analysis answer;
  final HandView view;
  final Config config;
  @override
  State<RangesView> createState() => _RangesViewState();
}

class _RangesViewState extends State<RangesView> {
  String? _tab, _cell;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, c = widget.config;
    final a = widget.answer, v = widget.view, st = a.strategy;
    final quiet = TextStyle(color: s.dim, fontSize: 13, height: 1.45);
    if (a.myRange == null) {
      return Text(
          'The grid shows two-card hands, so it is not available in '
          '${v.rules.variant.label}. This spot still gives the best play.',
          style: quiet.copyWith(fontSize: 14));
    }
    final tabs = [
      if (st != null) 'Strategy',
      'Your range',
      if (a.theirRange != null) 'Their range',
    ];
    final tab = tabs.contains(_tab) ? _tab! : tabs.first;
    final held = handClassOf(comboOf(v.hole[0], v.hole[1]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          tab == 'Strategy'
              ? 'What every hand does'
              : tab == 'Your range'
                  ? 'What you could hold'
                  : 'What they could hold',
          style: s.title.copyWith(fontSize: 28)),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final t in tabs)
          Tag(t,
              on: t == tab,
              onTap: () => setState(() {
                    _tab = t;
                    _cell = null;
                  })),
      ]),
      const SizedBox(height: 16),
      if (tab == 'Strategy')
        ..._strategy(st!, held, s, c, quiet)
      else
        ..._range(tab == 'Your range' ? a.myRange! : a.theirRange!,
            tab == 'Your range' ? held : null, s, quiet),
      const SizedBox(height: 14),
      Text(
          [
            if (st == null)
              'Only the exact solver knows what every hand does. It needs two '
                  'players left in the hand.',
            'Ranges are a model of what this betting usually means, not a fact.',
            if (st != null)
              '${a.method.label}: ${a.method.doc.toLowerCase()}. '
                  '${commas(a.nodes)} positions, ${commas(a.iterations)} rounds.',
          ].join(' '),
          style: quiet),
    ]);
  }

  List<Widget> _strategy(
      Strategy st, String held, Skin s, Config c, TextStyle quiet) {
    final v = widget.view, lines = linesOf(st);
    final raises = [for (final to in st.actions) if (to > v.currentBet) to];
    String chips(num x) => amount(x, c, v.rules);
    String name(int to) => to < 0
        ? 'Fold'
        : to > v.currentBet
            ? '${v.currentBet == 0 ? 'Bet' : 'Raise to'} ${chips(to)}'
            : v.legal!.canCheck
                ? 'Check'
                : 'Call';
    String short(int to) => to < 0
        ? 'Fold'
        : to > v.currentBet
            ? '${v.currentBet == 0 ? 'B' : 'R'} ${chips(to).replaceAll(' bb', '')}'
            : v.legal!.canCheck
                ? 'Chk'
                : 'Call';
    Color colour(int to) {
      if (to < 0) return s.scale(0);
      if (to <= v.currentBet) return s.scale(.5);
      // The largest size ends the scale; smaller ones come before it.
      final k = raises.indexOf(to), n = max(1, raises.length - 1);
      return s.scale(raises.length < 2 ? 1 : .7 + .3 * k / n);
    }

    // One fixed shape, so a column of values lines up.
    final inBlinds = c.get<String>('look.units') != 'chips';
    String worth(double x) {
      final n = inBlinds ? x / v.rules.bigBlind : x;
      final t = n.abs() < 100 ? n.toStringAsFixed(1) : commas(n.round());
      return switch (t) {
        '0.0' || '-0.0' => '0.0',
        _ when n > 0 => '+$t',
        _ => t,
      };
    }

    final reach = st.reach[st.player];
    final total = reach.fold(0.0, (x, y) => x + y), overall = st.overall();
    final pick = _cell ?? held, line = lines[pick];
    final values = c.get<bool>('study.gridValues');
    return [
      SplitBar([
        for (final (i, to) in st.actions.indexed)
          (name(to), colour(to), overall[i] * total, overall[i]),
      ]),
      const SizedBox(height: 16),
      HandGrid(
        held: held,
        selected: _cell,
        onTap: (h) => setState(() => _cell = h == _cell ? null : h),
        cells: {
          for (final MapEntry(key: n, value: l) in lines.entries)
            n: GridCell([
              for (final (i, to) in st.actions.indexed)
                if (l.mix[i] > .003) (colour(to), l.mix[i])
            ], weight: l.weight, lines: [
              if (values)
                for (final (i, to) in st.actions.indexed)
                  if (to >= 0) (short(to), worth(l.ev[i]))
            ])
        },
      ),
      const SizedBox(height: 14),
      if (line == null || line.weight < .003)
        Text('$pick is not in this range.', style: quiet)
      else
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
              color: s.raised, borderRadius: BorderRadius.circular(s.radius)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(pick, style: s.number.copyWith(fontSize: 17)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    'held ${percent(line.weight.clamp(0, 1))} of the time'
                    '${pick == held ? ', and this is yours' : ''}',
                    style: TextStyle(color: s.dim, fontSize: 13)),
              ),
              Text('Worth', style: TextStyle(color: s.dim, fontSize: 12)),
            ]),
            const SizedBox(height: 6),
            for (final (i, to) in st.actions.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                        color: colour(to),
                        borderRadius: BorderRadius.circular(3)),
                  ),
                  Expanded(
                      child: Text(name(to),
                          style: TextStyle(
                              color: s.text, fontWeight: FontWeight.w600))),
                  SizedBox(
                      width: 54,
                      child: Text(percent(line.mix[i]),
                          textAlign: TextAlign.right, style: s.number)),
                  SizedBox(
                      width: 74,
                      child: Text(worth(line.ev[i]),
                          textAlign: TextAlign.right,
                          style: s.number.copyWith(
                              color: s.dim, fontWeight: FontWeight.w500))),
                ]),
              ),
          ]),
        ),
      const SizedBox(height: 10),
      Text(
          'Taller colour means the hand is held more often. Worth is the '
          'average ${inBlinds ? 'big blinds' : 'chips'} '
          'won from here on, so folding is 0. Your hand is outlined; tap any other.',
          style: quiet),
    ];
  }

  List<Widget> _range(Range r, String? held, Skin s, TextStyle quiet) {
    final w = weightsOf(r), total = r.fold(0.0, (a, b) => a + b);
    return [
      HandGrid(
        held: held,
        selected: _cell,
        onTap: (h) => setState(() => _cell = h == _cell ? null : h),
        cells: {
          for (final e in w.entries)
            e.key: GridCell([(s.accent, 1)], weight: e.value)
        },
      ),
      const SizedBox(height: 12),
      Text(
          _cell == null
              ? '${SplitBar.hands(total)} of 1,326 hands. Tap one to see how likely it is.'
              : '$_cell: held ${percent((w[_cell] ?? 0).clamp(0, 1))} as often as possible.',
          style: s.number.copyWith(fontSize: 13.5)),
    ];
  }
}
