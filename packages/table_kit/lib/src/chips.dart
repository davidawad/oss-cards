import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart';

import 'card.dart' show suitPath;
import 'skin.dart';

/// One player's chip design, small enough to send as text:
/// pattern.fill.ink.mark, for example blocks.C2402F.F7F3EA.spade.
class ChipSpec {
  const ChipSpec(this.pattern, this.fill, this.ink, this.mark);
  final String pattern, fill, ink, mark;

  static const patterns = {
    'blocks': 'Blocks', 'stripes': 'Stripes', 'dots': 'Dots', //
    'wedges': 'Wedges', 'ring': 'Ring', 'plain': 'Plain',
  };
  static const marks = {
    'spade': 'Spade', 'heart': 'Heart', 'diamond': 'Diamond', //
    'club': 'Club', 'star': 'Star', 'crown': 'Crown', 'none': 'None',
  };
  static const colours = [
    ('#B4372A', '#F7F3EA'), ('#2559A0', '#F7F3EA'), ('#2A7A47', '#F7F3EA'), //
    ('#1B1E22', '#E2B867'), ('#6B3FA0', '#F3E6FF'), ('#D9822B', '#2A1608'),
    ('#F2EDE2', '#B4372A'), ('#0F7C86', '#E9FBFC'), ('#C44A7E', '#FFF0F6'),
    ('#E3C34B', '#2B2408'),
  ];

  /// A design from a number, for anyone who has not made their own.
  factory ChipSpec.made(int seed) {
    final d = Dice(seed ^ 0x5A5A);
    final (fill, ink) = d.pick(colours);
    return ChipSpec(d.pick(patterns.keys.toList()), fill, ink,
        d.pick(marks.keys.toList()));
  }

  /// Reads what another device sent; anything odd becomes a made-up chip.
  factory ChipSpec.parse(String text, {int seed = 0}) {
    final p = text.split('.');
    if (p.length != 4 ||
        !patterns.containsKey(p[0]) ||
        readHex(p[1]) == null ||
        readHex(p[2]) == null ||
        !marks.containsKey(p[3])) {
      return ChipSpec.made(seed);
    }
    return ChipSpec(p[0], readHex(p[1])!, readHex(p[2])!, p[3]);
  }

  ChipSpec copy({String? pattern, String? fill, String? ink, String? mark}) =>
      ChipSpec(pattern ?? this.pattern, fill ?? this.fill, ink ?? this.ink,
          mark ?? this.mark);

  @override
  String toString() =>
      '$pattern.${fill.substring(1)}.${ink.substring(1)}.$mark';
  @override
  bool operator ==(Object other) =>
      other is ChipSpec && "$other" == "$this";
  @override
  int get hashCode => '$this'.hashCode;
}

/// Chip values for a table, smallest first, and the look of each: one colour
/// for every size, climbing from the small blind to well past the buy-in.
class ChipLadder {
  ChipLadder(Skin s, int smallBlind, int buyIn)
      : specs = [
          for (var i = 1; i <= 6; i++)
            ChipSpec('blocks', hexOf(s.color('chip$i')), hexOf(s.color('chipInk')),
                i == 6 ? 'crown' : i == 5 ? 'star' : 'none')
        ],
        values = _values(smallBlind, buyIn);
  final List<ChipSpec> specs;
  final List<int> values;

  static List<int> _values(int small, int buyIn) {
    var unit = max(1, small);
    // Deep stacks start higher, or a stack would be all top chips.
    while (buyIn > unit * 10000) {
      unit *= 10;
    }
    return [for (final m in const [1, 5, 20, 100, 500, 2000]) unit * m];
  }

  /// Chips that make up [amount], largest first: a handful of every size
  /// where that fits in [most], otherwise as few as possible.
  List<ChipSpec> of(int amount, {int most = 14}) {
    if (amount <= 0) return const [];
    List<ChipSpec> count({required bool spread}) {
      final out = <ChipSpec>[];
      var left = amount;
      for (var i = values.length - 1; i >= 0; i--) {
        var n = left ~/ values[i];
        if (spread && n > 0 && i > 0) n--;
        left -= n * values[i];
        for (var k = 0; k < n; k++) {
          out.add(specs[i]);
        }
      }
      return out.isEmpty ? [specs.first] : out;
    }

    final many = count(spread: true);
    return many.length <= most
        ? many
        : count(spread: false).take(most).toList();
  }
}

/// How many chips stand for [amount]: more for bigger bets, never a mountain.
int chipCount(num amount, num bigBlind) => amount <= 0
    ? 0
    : (1.5 + 1.7 * log(1 + amount / max(1, bigBlind)) / ln2).round().clamp(1, 14);

void _mark(Canvas c, String mark, Paint p) {
  switch (mark) {
    case 'star':
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final a = -pi / 2 + i * pi / 5, r = i.isEven ? .5 : .21;
        final o = Offset(.5 + cos(a) * r, .5 + sin(a) * r);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      c.drawPath(path..close(), p);
    case 'crown':
      c.drawPath(
          Path()
            ..moveTo(.05, .25)
            ..lineTo(.28, .5)
            ..lineTo(.5, .12)
            ..lineTo(.72, .5)
            ..lineTo(.95, .25)
            ..lineTo(.85, .85)
            ..lineTo(.15, .85)
            ..close(),
          p);
    case 'club' || 'diamond' || 'heart' || 'spade':
      c.drawPath(
          suitPath(const ['club', 'diamond', 'heart', 'spade'].indexOf(mark)), p);
  }
}

/// Draws the top of a chip of radius [r] around the origin.
void paintChipTop(Canvas c, ChipSpec s, double r) {
  final fill = Paint()..color = colourOf(s.fill);
  final ink = Paint()..color = colourOf(s.ink);
  c.drawCircle(Offset.zero, r, fill);
  void around(int n, void Function() one) {
    for (var i = 0; i < n; i++) {
      c.save();
      c.rotate(i * 2 * pi / n);
      one();
      c.restore();
    }
  }

  final rim = Rect.fromCircle(center: Offset.zero, radius: r * .87);
  switch (s.pattern) {
    case 'blocks':
      around(6, () => c.drawArc(rim, -.2, .4, false,
          Paint()..color = ink.color..style = PaintingStyle.stroke..strokeWidth = r * .26));
    case 'stripes':
      around(12, () => c.drawArc(rim, -.07, .14, false,
          Paint()..color = ink.color..style = PaintingStyle.stroke..strokeWidth = r * .26));
    case 'dots':
      around(8, () => c.drawCircle(Offset(r * .84, 0), r * .085, ink));
    case 'wedges':
      around(4, () => c.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: r), -.39, .78, true, ink));
    case 'ring':
      c.drawCircle(Offset.zero, r * .84,
          Paint()..color = ink.color..style = PaintingStyle.stroke..strokeWidth = r * .09);
  }
  c
    ..drawCircle(Offset.zero, r * .62, fill)
    ..drawCircle(Offset.zero, r * .62,
        Paint()..color = ink.color..style = PaintingStyle.stroke..strokeWidth = r * .06);
  if (s.mark != 'none') {
    c
      ..save()
      ..translate(-r * .36, -r * .36)
      ..scale(r * .72);
    _mark(c, s.mark, ink);
    c.restore();
  }
  c.drawCircle(Offset.zero, r - .4,
      Paint()..color = const Color(0x40000000)..style = PaintingStyle.stroke..strokeWidth = .8);
}

/// How flat a chip lies: the height of its face for each unit of width.
const _tilt = .52;
const _thick = .26;

/// A lying chip with its edge, centred on [at].
void paintChip(Canvas c, ChipSpec s, Offset at, double r) {
  final h = r * _thick;
  final fill = colourOf(s.fill);
  final face = Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 2 * _tilt);
  final side = Path()
    ..addOval(face.shift(Offset(0, h)))
    ..addRect(Rect.fromLTRB(-r, 0, r, h));
  c
    ..save()
    ..translate(at.dx, at.dy)
    ..drawPath(side, Paint()..color = Color.lerp(fill, const Color(0xFF000000), .32)!);
  if (s.pattern != 'plain' && s.pattern != 'ring') {
    final ink = Paint()
      ..color = Color.lerp(colourOf(s.ink), const Color(0xFF000000), .2)!;
    c
      ..save()
      ..clipPath(side);
    for (final x in const [-.62, 0.0, .62]) {
      c.drawRect(Rect.fromLTWH(r * x - r * .11, 0, r * .22, r), ink);
    }
    c.restore();
  }
  c
    ..save()
    ..scale(1, _tilt);
  paintChipTop(c, s, r);
  c
    ..restore()
    ..restore();
}

/// One chip seen from above.
class ChipFace extends StatelessWidget {
  const ChipFace(this.spec, {super.key, required this.size});
  final ChipSpec spec;
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
      size: Size.square(size), painter: _FacePainter(spec));
}

class _FacePainter extends CustomPainter {
  _FacePainter(this.s);
  final ChipSpec s;
  @override
  void paint(Canvas c, Size z) {
    c.translate(z.width / 2, z.height / 2);
    paintChipTop(c, s, z.width / 2);
  }

  @override
  bool shouldRepaint(_FacePainter o) => o.s != s;
}

/// Chips in stacks, each size on its own. [mess] from 0 to 1 is how untidy
/// they are: uneven stacks, chips out of line, one that rolled off. The same
/// [seed] always falls the same way, so nothing jumps when a pile grows.
class ChipPile extends StatelessWidget {
  const ChipPile(this.chips, {super.key, this.radius = 9, this.mess = 0, this.seed = 1});
  final List<ChipSpec> chips;
  final double radius, mess;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final (placed, size) = _place(chips, radius, mess.clamp(0, 1), seed);
    return ExcludeSemantics(
      child: CustomPaint(size: size, painter: _PilePainter(placed, radius)),
    );
  }

  static (List<(ChipSpec, Offset)>, Size) _place(
      List<ChipSpec> chips, double r, double mess, int seed) {
    if (chips.isEmpty) return (const [], Size.zero);
    double roll(int i, int salt) => Dice(seed * 131 + i * 17 + salt).unit;
    int tall(int column) => mess == 0
        ? 5
        : (5 + (roll(column, 1) - .5) * 5 * mess).round().clamp(2, 8);
    final out = <(double, ChipSpec, Offset)>[];
    var x = r, column = 0, high = 0;
    // One chip off to the side, now and then.
    final stray = chips.length > 3 && roll(0, 9) < mess * .75;
    final n = stray ? chips.length - 1 : chips.length;
    double front(int c) => (roll(c, 2) - .5) * r * .7 * mess;
    for (var i = 0; i < n; i++) {
      if (i > 0 && (chips[i] != chips[i - 1] || high >= tall(column))) {
        column++;
        high = 0;
        x += r * 2 + 1.5 + roll(column, 3) * r * .3 * mess;
      }
      final slip = high == 0 ? 0.0 : (roll(i, 4) - .5) * r * .62 * mess;
      out.add((
        front(column),
        chips[i],
        Offset(x + slip, front(column) - high * r * _thick)
      ));
      high++;
    }
    if (stray) {
      out.add((
        r * .8,
        chips.last,
        Offset(x + r * (1.1 + roll(1, 5) * .5), r * .5 + roll(2, 5) * r * .2)
      ));
    }
    // Nearer stacks are drawn over farther ones.
    final order = [for (var i = 0; i < out.length; i++) i]
      ..sort((a, b) {
        final d = out[a].$1.compareTo(out[b].$1);
        return d != 0 ? d : a - b;
      });
    var left = double.infinity, top = double.infinity, right = 0.0, bottom = 0.0;
    for (final (_, _, p) in out) {
      left = min(left, p.dx - r);
      right = max(right, p.dx + r);
      top = min(top, p.dy - r * _tilt);
      bottom = max(bottom, p.dy + r * _tilt + r * _thick);
      if (bottom == 0 && p.dy < 0) bottom = p.dy + r * _tilt + r * _thick;
    }
    return (
      [for (final i in order) (out[i].$2, out[i].$3 - Offset(left, top))],
      Size(right - left, bottom - top)
    );
  }
}

class _PilePainter extends CustomPainter {
  _PilePainter(this.chips, this.r);
  final List<(ChipSpec, Offset)> chips;
  final double r;
  @override
  void paint(Canvas c, Size z) {
    for (final (s, p) in chips) {
      paintChip(c, s, p, r);
    }
  }

  @override
  bool shouldRepaint(_PilePainter o) =>
      o.r != r ||
      o.chips.length != chips.length ||
      [for (var i = 0; i < chips.length; i++) o.chips[i] == chips[i]].contains(false);
}

/// One chip's trip across the table.
class ChipTrip {
  const ChipTrip(ChipSpec this.spec, this.from, this.to, {this.delay = 0});

  /// A face-down card thrown across instead.
  const ChipTrip.card(this.from, this.to, {this.delay = 0}) : spec = null;
  final ChipSpec? spec;
  final Offset from, to;

  /// Milliseconds at normal speed.
  final int delay;
}

/// Trips for [chips], leaving one after another and landing a little apart.
List<ChipTrip> tripsOf(List<ChipSpec> chips, Offset from, Offset to,
        {int start = 0}) =>
    [
      for (final (i, c) in chips.take(8).indexed)
        ChipTrip(c, from + Offset((i % 3 - 1) * 5.0, (i % 2) * 4.0),
            to + Offset((i * 7 % 5 - 2) * 3.0, (i * 5 % 3 - 1) * 3.0),
            delay: start + i * 45),
    ];

/// Draws chips in flight above the table. Call [ChipAirState.launch].
class ChipAir extends StatefulWidget {
  const ChipAir({super.key, this.radius = 9});
  final double radius;
  @override
  State<ChipAir> createState() => ChipAirState();
}

class ChipAirState extends State<ChipAir> with SingleTickerProviderStateMixin {
  static const flight = 380;
  final _live = <(ChipTrip, Duration)>[];
  final _now = ValueNotifier(Duration.zero);
  late final Ticker _ticker = createTicker(_tick);

  void launch(List<ChipTrip> trips) {
    final l = context.look;
    if (trips.isEmpty || l.time(1000) == Duration.zero) return;
    if (!_ticker.isActive) {
      _now.value = Duration.zero;
      _ticker.start();
    }
    for (final t in trips) {
      _live.add((t, _now.value + l.time(t.delay)));
    }
  }

  void _tick(Duration t) {
    _now.value = t;
    final each = context.look.time(flight);
    _live.removeWhere((x) => t > x.$2 + each);
    if (_live.isEmpty) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
              size: Size.infinite,
              painter: _AirPainter(_live, _now, context.look.time(flight),
                  widget.radius,
                  context.skin.color('backFill'),
                  context.skin.color('backInk'))),
        ),
      );
}

class _AirPainter extends CustomPainter {
  _AirPainter(this.live, this.now, this.each, this.r, this.back, this.pattern)
      : super(repaint: now);
  final Color back, pattern;
  final List<(ChipTrip, Duration)> live;
  final ValueNotifier<Duration> now;
  final Duration each;
  final double r;

  @override
  void paint(Canvas c, Size z) {
    for (final (t, start) in live) {
      final u = (now.value - start).inMicroseconds / max(1, each.inMicroseconds);
      if (u < 0 || u > 1) continue;
      final k = Curves.easeInOutCubic.transform(u);
      final lift = sin(pi * u) * (14 + (t.to - t.from).distance * .1);
      final p = Offset.lerp(t.from, t.to, k)!;
      final spec = t.spec;
      if (spec == null) {
        final card = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: r * 2.6, height: r * 3.6),
            Radius.circular(r * .35));
        c
          ..save()
          ..translate(p.dx, p.dy - lift)
          ..rotate(u * 5 + start.inMilliseconds % 7)
          ..drawRRect(card, Paint()..color = back)
          ..drawRRect(
              card.deflate(r * .35),
              Paint()
                ..color = pattern
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.4)
          ..restore();
        continue;
      }
      c.drawOval(
          Rect.fromCenter(
              center: p + Offset(0, r * .5), width: r * 2, height: r * .9),
          Paint()..color = Colors.black.withValues(alpha: .22));
      paintChip(c, spec, p - Offset(0, lift), r);
    }
  }

  @override
  bool shouldRepaint(_AirPainter o) => true;
}
