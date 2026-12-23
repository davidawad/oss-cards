import 'dart:math';

import 'package:flutter/services.dart';
import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart';

import 'bits.dart';
import 'skin.dart';

String signed(int n) => '${n > 0 ? '+' : ''}${commas(n)}';
String _signed1(double x) {
  final t = x.abs() >= 100 ? commas(x.round()) : x.toStringAsFixed(1);
  return x > 0 && t != '0.0' ? '+$t' : t == '-0.0' ? '0.0' : t;
}

String _share(double? x) => x == null ? 'None yet' : '${_signed1(x * 100)}%';

String _time(double seconds) {
  final m = (seconds / 60).round();
  return m < 1
      ? 'under a minute'
      : m < 60
          ? '$m min'
          : '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}';
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', //
  'September', 'October', 'November', 'December',
];
String _day(DateTime d) => '${d.day} ${_months[d.month - 1]}, '
    '${d.hour}:${d.minute.toString().padLeft(2, '0')}';

/// What one hand is called in this game, and what wins are measured in.
class StatWords {
  const StatWords({this.hand = 'hand', this.unit = 'big blind'});
  final String hand, unit;
  String count(int n) => '${commas(n)} $hand${n == 1 ? '' : 's'}';
}

typedef MoreStats = List<StatGroup> Function(List<Played> plays);

/// Whether a result means anything yet, in one sentence.
String verdict(Stats s, StatWords w) {
  final r = s.range;
  if (r == null || s.hands.length < 30) {
    return 'Too few ${w.hand}s to say how good this is.';
  }
  final span = 'The true rate is probably between ${_signed1(r.$1)} and ${_signed1(r.$2)}.';
  return s.sure ? 'More than luck. $span' : 'This could still be luck. $span';
}

/// The figures every game shares.
StatGroup headline(Stats s, StatWords w) {
  Played? best = s.best, worst = s.worst;
  return StatGroup('Results', [
    StatRow('Win rate', s.rate == null ? 'None yet' : _signed1(s.rate!),
        '${w.unit[0].toUpperCase()}${w.unit.substring(1)}s won per 100 ${w.hand}s. ${verdict(s, w)}'),
    StatRow('Return on buy-ins', _share(s.roi),
        'Profit as a share of the chips you brought to the table. Often called ROI.'),
    StatRow('Return on risk', _share(s.returnOnRisk),
        'Profit as a share of every chip you put in the middle.'),
    StatRow('${w.hand[0].toUpperCase()}${w.hand.substring(1)}s won',
        s.wonShare == null ? 'None yet' : '${(s.wonShare! * 100).round()}%',
        'Won or shared, out of all you were dealt.'),
    StatRow('Profit an hour',
        s.perHour == null ? 'None yet' : signed(s.perHour!.round()),
        'Chips for each hour of play, without pauses.'),
    StatRow('Best ${w.hand}', best == null ? 'None yet' : signed(best.net),
        'The most you won at once.'),
    StatRow('Worst ${w.hand}', worst == null ? 'None yet' : signed(worst.net),
        'The most you lost at once.'),
    StatRow('Biggest pot', s.biggestPot == 0 ? 'None yet' : commas(s.biggestPot),
        'The most chips in the middle in any ${w.hand} you were dealt.'),
    StatRow('Longest slide', commas(s.downswing),
        'The furthest you fell from your best point.'),
  ]);
}

/// Balance, graph, figures and past sessions.
class StatsPage extends StatefulWidget {
  const StatsPage({
    super.key,
    required this.ledger,
    required this.changes,
    required this.onTopUp,
    required this.onReset,
    this.current,
    this.more,
    this.words = const StatWords(),
    this.problem,
    this.now,
    this.hands,
  });

  /// Every hand of a session, to go under its figures.
  final Widget Function(Session)? hands;
  final Ledger ledger;

  /// Fires when the ledger changes.
  final Listenable changes;
  final void Function(int chips) onTopUp;
  final VoidCallback onReset;

  /// The session being played, if any.
  final String? current;
  final MoreStats? more;
  final StatWords words;

  /// Why results are not being saved, when they are not.
  final String? problem;
  final DateTime Function()? now;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  String _picked = 'now';

  /// This session, until there is none.
  String get _span =>
      _picked == 'now' && widget.current == null ? 'all' : _picked;
  Ledger get _l => widget.ledger;

  List<Session> _sessions() => switch (_span) {
        'now' => [?_l.session(widget.current ?? '')],
        'week' => [
            for (final s in _l.sessions)
              if ((widget.now ?? DateTime.now)().difference(s.start).inHours < 7 * 24)
                s
          ],
        _ => _l.sessions,
      };

  Future<void> _add() async {
    final field = TextEditingController(text: '10000');
    final n = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add chips'),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(9),
          ],
          decoration: const InputDecoration(
              helperText: 'It is play money, so take what you like.'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, int.tryParse(field.text)),
              child: const Text('Add')),
        ],
      ),
    );
    if (n != null && n > 0) widget.onTopUp(n);
  }

  Future<void> _more(String what) async {
    if (what == 'csv') {
      await Clipboard.setData(ClipboardData(text: _l.csv()));
      if (mounted) {
        say(context, '${widget.words.count(_l.plays.length)} copied as a spreadsheet');
      }
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Start over?'),
        content: const Text('Your balance, sessions and figures begin again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep them')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Start over')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _picked = 'all');
    widget.onReset();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.changes,
        builder: (context, _) {
          final s = context.skin, w = widget.words;
          final sessions = _sessions();
          final ids = {for (final x in sessions) x.id};
          final plays = [for (final p in _l.plays) if (ids.contains(p.session)) p];
          final stats =
              Stats(plays, bought: sessions.fold(0, (t, x) => t + x.bought));
          final playing = _l.atTable > 0;
          return Scaffold(
            appBar: AppBar(
              backgroundColor: s.bg,
              title: Text('Your results', style: s.title.copyWith(fontSize: 22)),
              actions: [
                PopupMenuButton<String>(
                  tooltip: 'More',
                  onSelected: _more,
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                        value: 'csv', child: Text('Copy as a spreadsheet')),
                    // The chips on the table belong to the running game.
                    PopupMenuItem(
                        value: 'reset',
                        enabled: !playing,
                        child: const Text('Start over')),
                  ],
                ),
              ],
            ),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                  children: [
                    Row(children: [
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(commas(_l.balance),
                                  semanticsLabel: 'Balance ${_l.balance} chips',
                                  style: s.number.copyWith(fontSize: 38)),
                              Text(
                                  playing
                                      ? 'chips, and ${commas(_l.atTable)} at the table'
                                      : 'chips',
                                  style: TextStyle(color: s.dim)),
                            ]),
                      ),
                      Pill('Add chips', height: 44, expand: false, onTap: _add),
                    ]),
                    if (widget.problem != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(widget.problem!),
                      ),
                    const SizedBox(height: 20),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final (id, label) in [
                        if (widget.current != null) ('now', 'This session'),
                        ('week', 'Last 7 days'),
                        ('all', 'All time'),
                      ])
                        Tag(label,
                            on: id == _span,
                            onTap: () => setState(() => _picked = id)),
                    ]),
                    const SizedBox(height: 20),
                    if (plays.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 30),
                        child: Text(
                            'Your results show up here once a ${w.hand} is finished.',
                            style: TextStyle(color: s.dim)),
                      )
                    else ...[
                      _Figures(stats, plays, w, widget.more),
                      const _Title('Sessions'),
                      for (final x in sessions)
                        _SessionLine(x, w,
                            onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                    builder: (_) => SessionSummary(
                                        session: x,
                                        plays: _l.playsOf(x.id),
                                        more: widget.more,
                                        hands: widget.hands,
                                        words: w)))),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 6),
        child: Text(text, style: context.skin.title.copyWith(fontSize: 21)),
      );
}

/// Profit, graph, and every figure in one or two columns.
class _Figures extends StatelessWidget {
  const _Figures(this.stats, this.plays, this.words, this.more,
      {this.total = true});
  final bool total;
  final Stats stats;
  final List<Played> plays;
  final StatWords words;
  final MoreStats? more;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final groups = [headline(stats, words), ...?more?.call(plays)];
    Widget group(StatGroup g) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Title(g.title),
          for (final r in g.rows) _Row(r),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            if (total) ...[
              Text(signed(stats.net), style: s.number.copyWith(fontSize: 26)),
              const SizedBox(width: 10),
            ],
            Expanded(
                child: Text(
                    '${total ? 'over ' : ''}${words.count(stats.hands.length)}',
                    style: TextStyle(color: s.dim))),
          ]),
      const SizedBox(height: 12),
      RunGraph(stats.series, hand: words.hand),
      LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 700 || groups.length < 2) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final g in groups) group(g)]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: group(groups.first)),
          const SizedBox(width: 44),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final g in groups.skip(1)) group(g)])),
        ]);
      }),
    ]);
  }
}

class _Row extends StatelessWidget {
  const _Row(this.r);
  final StatRow r;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(r.doc,
                  style: TextStyle(color: s.dim, fontSize: 13, height: 1.35)),
            ]),
          ),
          const SizedBox(width: 16),
          Text(r.value,
              style: r.value.startsWith('None')
                  ? TextStyle(color: s.dim)
                  : s.number.copyWith(fontSize: 17)),
        ]),
      ),
    );
  }
}

class _SessionLine extends StatelessWidget {
  const _SessionLine(this.x, this.words, {required this.onTap});
  final Session x;
  final StatWords words;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: s.surface,
        borderRadius: BorderRadius.circular(s.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Expanded(
                child:
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(x.game,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                      '${x.open ? 'Playing now' : _day(x.start)}, ${words.count(x.hands)}',
                      style: TextStyle(color: s.dim, fontSize: 13)),
                ]),
              ),
              Text(signed(x.profit), style: s.number.copyWith(fontSize: 17)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// How one session went. Shown on leaving a table, and from the list.
class SessionSummary extends StatelessWidget {
  const SessionSummary(
      {super.key,
      required this.session,
      required this.plays,
      this.more,
      this.words = const StatWords(),
      this.hands,
      this.onDone});

  /// Every hand of the session, to go under the figures.
  final Widget Function(Session)? hands;
  final Session session;
  final List<Played> plays;
  final MoreStats? more;
  final StatWords words;

  /// Shows a button at the bottom; without it the page has a back arrow.
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, x = session;
    final stats = Stats(plays, bought: x.bought);
    final others = [
      if (x.people > 1) '${x.people - 1} other${x.people == 2 ? '' : 's'}',
      if (x.cpus > 0) '${x.cpus} CPU${x.cpus == 1 ? '' : 's'}',
    ].join(' and ');
    return Scaffold(
      appBar: AppBar(
        backgroundColor: s.bg,
        automaticallyImplyLeading: onDone == null,
        title: Text(
            x.open
                ? 'So far'
                : onDone == null
                    ? 'Session'
                    : 'You left the table',
            style: s.title.copyWith(fontSize: 22)),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Column(children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  children: [
                    Text(
                        '${x.game}${others.isEmpty ? '' : ', against $others'}. '
                        '${_time(x.seconds)[0].toUpperCase()}${_time(x.seconds).substring(1)} of play.',
                        style: TextStyle(color: s.dim)),
                    const SizedBox(height: 18),
                    Row(children: [
                      _big(s, 'Brought', commas(x.bought)),
                      _big(s, x.open ? 'Have' : 'Took away',
                          commas(x.stack + x.returned)),
                      _big(s, 'Profit', signed(x.profit), strong: true),
                    ]),
                    const SizedBox(height: 22),
                    if (plays.isEmpty)
                      Text('You left before a ${words.hand} was finished.',
                          style: TextStyle(color: s.dim))
                    else
                      _Figures(stats, plays, words, more, total: false),
                    if (hands != null && plays.isNotEmpty) ...[
                      _Title('Every ${words.hand}'),
                      const SizedBox(height: 6),
                      hands!(x),
                    ],
                  ],
                ),
              ),
              if (onDone != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                  child: Pill('Done', strong: true, height: 60, onTap: onDone),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _big(Skin s, String label, String value, {bool strong = false}) =>
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value,
                style: s.number.copyWith(
                    fontSize: 26, color: strong ? s.accent : s.text)),
          ),
          Text(label, style: TextStyle(color: s.dim)),
        ]),
      );
}

/// The running total, hand by hand. Touch or point at it to read one off.
class RunGraph extends StatefulWidget {
  const RunGraph(this.series, {super.key, this.height = 150, this.hand = 'hand'});

  /// Starts at 0 before the first hand.
  final List<int> series;
  final double height;
  final String hand;
  @override
  State<RunGraph> createState() => _RunGraphState();
}

class _RunGraphState extends State<RunGraph> {
  int? _at;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, v = widget.series;
    if (v.length < 2) return const SizedBox();
    final high = v.reduce(max), low = v.reduce(min);
    final small = TextStyle(color: s.dim, fontSize: 12);
    final at = _at?.clamp(1, v.length - 1);
    return Semantics(
      label: 'Running total: ends at ${signed(v.last)}, '
          'highest ${signed(high)}, lowest ${signed(low)}',
      excludeSemantics: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, box) {
          void to(Offset p) => setState(() =>
              _at = (p.dx / box.maxWidth * (v.length - 1)).round());
          return MouseRegion(
            onHover: (e) => to(e.localPosition),
            onExit: (_) => setState(() => _at = null),
            child: GestureDetector(
              onTapDown: (d) => to(d.localPosition),
              onHorizontalDragUpdate: (d) => to(d.localPosition),
              onHorizontalDragEnd: (_) => setState(() => _at = null),
              child: CustomPaint(
                size: Size(box.maxWidth, widget.height),
                painter: _GraphPainter(v, at, high, low, s.accent, s.line, s.bg),
              ),
            ),
          );
        }),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
              child: Text(
                  at == null
                      ? 'High ${signed(high)}, low ${signed(low)}'
                      : 'After ${widget.hand} $at',
                  style: small)),
          Text(signed(at == null ? v.last : v[at]),
              style: s.number.copyWith(fontSize: 13)),
        ]),
      ]),
    );
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(
      this.v, this.at, this.high, this.low, this.ink, this.line, this.back);
  final List<int> v;
  final int? at;
  final int high, low;
  final Color ink, line, back;

  @override
  void paint(Canvas c, Size z) {
    const pad = 6.0;
    final room = z.height - 2 * pad, span = max(1, high - low);
    Offset p(int i) => Offset(z.width * i / (v.length - 1),
        pad + room * (high - v[i]) / span);
    final zero = pad + room * high / span;
    c.drawLine(Offset(0, zero), Offset(z.width, zero), Paint()..color = line);

    // Thousands of hands share a few hundred pixels: keep each pixel's
    // highest and lowest, so no spike is lost.
    final path = Path()..moveTo(p(0).dx, p(0).dy);
    final step = max(1, v.length / z.width);
    if (step == 1) {
      for (var i = 1; i < v.length; i++) {
        path.lineTo(p(i).dx, p(i).dy);
      }
    } else {
      for (var x = 0.0; x < v.length; x += step) {
        var top = x.floor(), bottom = top;
        for (var i = top; i < min(v.length, (x + step).ceil()); i++) {
          if (v[i] > v[top]) top = i;
          if (v[i] < v[bottom]) bottom = i;
        }
        for (final i in [min(top, bottom), max(top, bottom)]) {
          path.lineTo(p(i).dx, p(i).dy);
        }
      }
      path.lineTo(p(v.length - 1).dx, p(v.length - 1).dy);
    }
    c
      ..drawPath(
          Path.from(path)
            ..lineTo(z.width, zero)
            ..lineTo(0, zero)
            ..close(),
          Paint()..color = ink.withValues(alpha: .1))
      ..drawPath(
          path,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round);
    final i = at;
    if (i == null) return;
    c
      ..drawLine(Offset(p(i).dx, 0), Offset(p(i).dx, z.height), Paint()..color = line)
      ..drawCircle(p(i), 6, Paint()..color = back)
      ..drawCircle(p(i), 4, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_GraphPainter o) =>
      o.v != v || o.at != at || o.ink != ink || o.line != line;
}
