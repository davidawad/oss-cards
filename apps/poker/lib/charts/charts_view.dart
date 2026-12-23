import 'package:material_ui/material_ui.dart' hide Card, Key;
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import 'hand_grid.dart';
import 'preflop.dart';

/// Where each play sits on the theme's scale, from folding to raising. A hand
/// that was never in the range has no place on it.
Color playColor(Skin s, Moment m, Play p) => switch (p) {
      Play.value => s.scale(1),
      Play.bluff => s.scale(.75),
      Play.call => s.scale(.5),
      Play.fold => s.scale(0),
      Play.out => m.name(p) == 'Fold' ? s.scale(0) : s.raised,
    };

/// The published preflop charts: choose the moment and the seats, or let the
/// hand in progress choose them.
class ChartsView extends StatefulWidget {
  const ChartsView({super.key, this.state});

  /// The table to match, when one is open.
  final TableState? state;
  @override
  State<ChartsView> createState() => _ChartsViewState();
}

class _ChartsViewState extends State<ChartsView> {
  ChartBook? _book = ChartBook.loaded;
  bool _loaded = false, _following = true;
  Moment _moment = Moment.open;
  String _me = 'BTN', _foe = 'CO';
  String? _cell;

  @override
  void initState() {
    super.initState();
    if (_book != null) return _follow();
    ChartBook.load().then((b) {
      if (!mounted) return;
      setState(() {
        _book = b;
        _loaded = true;
        _follow();
      });
    });
  }

  @override
  void didUpdateWidget(ChartsView old) {
    super.didUpdateWidget(old);
    if (_following) _follow();
  }

  ChartSpot? get _spot =>
      widget.state == null ? null : ChartSpot.of(widget.state!);

  bool _exists(ChartSpot x) => _book!.find(x.moment, x.me, x.foe) != null;

  void _follow() {
    final spot = _spot;
    if (_book == null || spot == null) return;
    if (_exists(spot)) {
      _moment = spot.moment;
      _me = spot.me;
      _foe = spot.foe ?? _foe;
    } else {
      // The big blind never raises first; show the seat before it.
      _moment = Moment.open;
      _me = spot.me == 'BB' ? 'SB' : spot.me;
    }
  }

  void _pick({Moment? moment, String? me, String? foe}) => setState(() {
        final b = _book!;
        _following = false;
        _moment = moment ?? _moment;
        _me = me ?? _me;
        _foe = foe ?? _foe;
        final mine = b.seatsOf(_moment);
        if (!mine.contains(_me)) _me = mine.last;
        final foes = b.foesOf(_moment, _me);
        if (foes.isNotEmpty && !foes.contains(_foe)) _foe = foes.last;
      });

  @override
  Widget build(BuildContext context) {
    final s = context.skin, b = _book;
    if (b == null) {
      return Text(_loaded ? 'This version comes without charts.' : '',
          style: TextStyle(color: s.dim));
    }
    final spot = _spot;
    final chart = b.find(_moment, _me, _moment == Moment.open ? null : _foe)!;
    final hole = widget.state?.view?.hole ?? const [];
    final held =
        hole.length == 2 ? handClassOf(comboOf(hole[0], hole[1])) : null;
    final onHand = spot != null &&
        _exists(spot) &&
        chart == b.find(spot.moment, spot.me, spot.foe);
    final hand = _cell ?? (onHand ? held : null);
    final foes = b.foesOf(_moment, _me);
    final quiet = TextStyle(color: s.dim, fontSize: 13, height: 1.45);
    final where = switch (_moment) {
      Moment.open => 'From ${seatName(_me)}, nobody in yet',
      Moment.raised => 'From ${seatName(_me)}, after a raise by ${seatName(_foe)}',
      Moment.reraised =>
        'You raised from ${seatName(_me)}, then ${seatName(_foe)} raised',
      Moment.limped =>
        'You called from ${seatName(_me)}, then ${seatName(_foe)} raised',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (hand != null)
        Text('$hand: ${_moment.name(chart.of(hand)).toLowerCase()}',
            style: s.title.copyWith(fontSize: 28))
      else
        Text(_moment.label, style: s.title.copyWith(fontSize: 28)),
      const SizedBox(height: 6),
      Text('$where.', style: TextStyle(color: s.dim, height: 1.45)),
      if (spot != null && !_following)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => setState(() {
              _following = true;
              _cell = null;
              _follow();
            }),
            child: Text('Back to this hand',
                style: TextStyle(color: s.accent, fontWeight: FontWeight.w600)),
          ),
        ),
      if (spot != null && _following)
        for (final note in [
          if (!_exists(spot) && spot.notes.isEmpty)
            'No chart covers this exact spot. This is the nearest.',
          ...spot.notes,
        ])
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 8),
                child: Icon(Icons.info_outline, size: 15, color: s.accent),
              ),
              Expanded(child: Text(note, style: quiet.copyWith(color: s.text))),
            ]),
          ),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in Moment.values)
          Tag(m.short, on: m == _moment, onTap: () => _pick(moment: m)),
      ]),
      _Seats('You', b.seatsOf(_moment), _me, (x) => _pick(me: x)),
      if (foes.isNotEmpty)
        _Seats('Raiser', foes, _foe, (x) => _pick(foe: x)),
      const SizedBox(height: 16),
      HandGrid(
        held: held,
        selected: _cell,
        describe: (h) => 'You hold $h: ${_moment.name(chart.of(h))}.',
        onTap: (h) => setState(() => _cell = h == _cell ? null : h),
        cells: {
          for (var y = 0; y < 13; y++)
            for (var x = 0; x < 13; x++)
              if (chart.at(x, y) != Play.out ||
                  _moment.name(Play.out) == 'Fold')
                handAt(x, y): GridCell([(playColor(s, chart.moment, chart.at(x, y)), 1)])
        },
      ),
      const SizedBox(height: 16),
      SplitBar([
        for (final p in Play.values)
          (
            _moment.name(p),
            playColor(s, chart.moment, p),
            chart.hands[p]!.toDouble(),
            chart.hands[p]! / 1326
          ),
      ]),
      const SizedBox(height: 16),
      Text(
          '${held == null ? 'Tap a hand to see its play.' : 'Your hand is outlined. Tap any other to see its play.'} '
          'Pairs run down the middle, suited hands sit above them.\n'
          'A published default from PokerCoaching.com for no-limit hold\'em, '
          '100 big blinds deep with an ante. It was not solved for this table.',
          style: quiet),
    ]);
  }
}

/// The nine seats in the order they act, so a choice is also a place at the
/// table. Seats without a chart stay put and fade.
class _Seats extends StatelessWidget {
  const _Seats(this.label, this.from, this.now, this.choose);
  final String label, now;
  final List<String> from;
  final ValueChanged<String> choose;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    Widget seat(String x) {
      final on = x == now, open = from.contains(x);
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          enabled: open,
          label: '$label: ${seatName(x)}',
          excludeSemantics: true,
          child: InkWell(
            onTap: open ? () => choose(x) : null,
            child: Container(
              height: 40,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              color: on ? s.accent : null,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(x,
                    style: s.number.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: on
                            ? s.onAccent
                            : open
                                ? s.text
                                : s.dim.withValues(alpha: .4))),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: s.dim, fontSize: 12.5)),
        const SizedBox(height: 5),
        Material(
          color: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(s.radius),
              side: BorderSide(color: s.line)),
          child: Row(children: [for (final x in chartSeats) seat(x)]),
        ),
      ]),
    );
  }
}
