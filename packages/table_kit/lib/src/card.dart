import 'dart:math';

import 'package:cards/cards.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'skin.dart';

/// Suit outlines in a unit square: clubs, diamonds, hearts, spades.
Path suitPath(int suit) => _suits[suit] ??= _outline(suit);
final Map<int, Path> _suits = {};

/// Joins parts into one outline. Drawing overlapping parts as a single path
/// leaves holes where they run in opposite directions.
Path _join(List<Path> parts) =>
    parts.reduce((a, b) => Path.combine(PathOperation.union, a, b));

Path _outline(int suit) {
  final p = Path();
  switch (suit) {
    case 0:
      return _join([
        for (final (x, y) in [(.5, .27), (.26, .57), (.74, .57)])
          Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: .225)),
        Path()..addRect(const Rect.fromLTRB(.4, .4, .6, .68)),
        _stem(),
      ]);
    case 1:
      p
        ..moveTo(.5, .02)
        ..quadraticBezierTo(.64, .28, .87, .5)
        ..quadraticBezierTo(.64, .72, .5, .98)
        ..quadraticBezierTo(.36, .72, .13, .5)
        ..quadraticBezierTo(.36, .28, .5, .02);
    case 2:
      p
        ..moveTo(.5, .95)
        ..cubicTo(.4, .77, .05, .58, .05, .31)
        ..cubicTo(.05, .1, .2, .05, .28, .05)
        ..cubicTo(.4, .05, .48, .14, .5, .24)
        ..cubicTo(.52, .14, .6, .05, .72, .05)
        ..cubicTo(.8, .05, .95, .1, .95, .31)
        ..cubicTo(.95, .58, .6, .77, .5, .95);
    default:
      p
        ..moveTo(.5, .03)
        ..cubicTo(.58, .21, .94, .37, .94, .61)
        ..cubicTo(.94, .77, .82, .82, .74, .82)
        ..cubicTo(.65, .82, .57, .76, .54, .68)
        ..lineTo(.46, .68)
        ..cubicTo(.43, .76, .35, .82, .26, .82)
        ..cubicTo(.18, .82, .06, .77, .06, .61)
        ..cubicTo(.06, .37, .42, .21, .5, .03);
      return _join([p, _stem()]);
  }
  return p;
}

Path _stem() => Path()
  ..moveTo(.47, .6)
  ..quadraticBezierTo(.46, .88, .32, .97)
  ..lineTo(.68, .97)
  ..quadraticBezierTo(.54, .88, .53, .6)
  ..close();

Color suitColor(Look l, int suit) => l.skin.color(switch (suit) {
      0 => l.fourColour ? 'green' : 'black',
      1 => l.fourColour ? 'blue' : 'red',
      2 => 'red',
      _ => 'black',
    });

class SuitMark extends StatelessWidget {
  const SuitMark(this.suit, this.size, {super.key, this.color});
  final int suit;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => CustomPaint(
      size: Size.square(size),
      painter: _SuitPainter(suit, color ?? suitColor(context.look, suit),
          context.skin.choice('suits') == 'outline'));
}

class _SuitPainter extends CustomPainter {
  _SuitPainter(this.suit, this.color, this.outline);
  final int suit;
  final Color color;
  final bool outline;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width, s.height);
    if (!outline) {
      c.drawPath(suitPath(suit), Paint()..color = color);
      return;
    }
    c.drawPath(
        suitPath(suit),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = .075);
  }

  @override
  bool shouldRepaint(_SuitPainter o) =>
      o.suit != suit || o.color != color || o.outline != outline;
}

/// A playing card. A null [card] shows the back. Every size is a share of
/// [width], and every colour and measure comes from the theme.
class PlayingCard extends StatelessWidget {
  const PlayingCard(this.card,
      {super.key, required this.width, this.dim = false, this.shade = 0});

  /// Greys the card a little, from 0 to 1, and still leaves it easy to read.
  final double shade;
  final Card? card;
  final double width;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final l = context.look, s = l.skin;
    final w = width, h = width * s.cardRatio, c = card;
    final corner = BorderRadius.circular(s.cardCorner(w));
    final edge = s.size('cardBorder') * w;
    final shadow = s.size('cardShadow');
    return Semantics(
      label: c == null ? 'face-down card' : _spoken(c),
      excludeSemantics: true,
      child: Opacity(
        opacity: dim ? .38 : 1,
        child: Container(
          width: w,
          height: h,
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: edge == 0 && shade == 0
              ? null
              : BoxDecoration(
                  color: shade == 0
                      ? null
                      : const Color(0xFF000000).withValues(alpha: shade),
                  borderRadius: corner,
                  border: edge == 0
                      ? null
                      : Border.all(
                          color: s.color('cardLine'), width: max(.5, edge))),
          decoration: BoxDecoration(
            color: c != null
                ? s.color('card')
                : s.color(s.size('backMargin') > 0 ? 'backEdge' : 'backFill'),
            borderRadius: corner,
            boxShadow: shadow == 0
                ? null
                : [
                    BoxShadow(
                        color: Colors.black.withValues(alpha: shadow),
                        blurRadius: w * .12,
                        offset: Offset(0, w * .04))
                  ],
          ),
          child: c == null
              ? CustomPaint(
                  painter: _BackPainter(s.back, s.color('backFill'),
                      s.color('backInk'), s.size('backMargin'), s.cardCorner(w)))
              : _face(l, c, w, h),
        ),
      ),
    );
  }

  static Widget _face(Look l, Card c, double w, double h) {
    final s = l.skin, suit = suitOf(c);
    final ink = suitColor(l, suit);
    final rank = rankOf(c) == 8 ? s.choice('ten') : rankChars[rankOf(c)];
    final big = s.size('rankSize'), pip = s.size('suitSize');
    Widget text(double size, Color color) => Text(rank,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
            fontFamily: s.cardFont,
            fontSize: size * big,
            height: 1,
            letterSpacing: rank == '10' ? -size * big * .1 : 0,
            fontWeight: FontWeight.w700,
            color: color));
    Widget mark(double size, [Color? color]) =>
        SuitMark(suit, size * pip, color: color ?? ink);
    Widget index(double letter, double small) =>
        Column(mainAxisSize: MainAxisSize.min, children: [
          text(w * letter, ink),
          SizedBox(height: w * .03),
          mark(w * small),
        ]);
    // A full pip layout is unreadable on the small cards beside each seat.
    final deck = s.deck == 'pips' && w < 44 ? 'classic' : s.deck;
    switch (deck) {
      case 'bold':
        final on = s.color('faceInk');
        return ColoredBox(
          color: ink,
          child: Stack(children: [
            Positioned(left: w * .1, top: w * .1, child: text(w * .66, on)),
            Positioned(right: w * .1, bottom: w * .1, child: mark(w * .34, on)),
          ]),
        );
      case 'quiet':
        return Stack(children: [
          Positioned(left: w * .12, top: w * .12, child: text(w * .5, ink)),
          Positioned(left: w * .14, bottom: w * .14, child: mark(w * .28)),
        ]);
      case 'letter':
        return Stack(children: [
          Align(
              alignment: const Alignment(0, .5),
              child: text(w * (rank == '10' ? .7 : .84), ink)),
          Positioned(right: w * .09, top: w * .09, child: mark(w * .26)),
        ]);
      case 'corners':
      case 'pips':
        final corner = index(deck == 'pips' ? .2 : .34, deck == 'pips' ? .12 : .17);
        // Round corners need the letters further in.
        final edge = (deck == 'pips' ? .035 : .06) + max(0, s.size('cardRadius') - .16) * .5;
        return Stack(children: [
          Positioned(left: w * edge, top: w * .07, child: corner),
          Positioned(
              right: w * edge,
              bottom: w * .07,
              child: RotatedBox(quarterTurns: 2, child: corner)),
          if (deck == 'corners')
            Center(child: mark(w * .34))
          else
            ..._pips(rankOf(c), w, h, text, mark, ink),
        ]);
      default:
        return Stack(children: [
          Positioned(left: w * .09, top: w * .09, child: index(.38, .22)),
          Positioned(right: w * .09, bottom: w * .1, child: mark(w * .52)),
        ]);
    }
  }

  /// The traditional spots, upside down in the lower half.
  static List<Widget> _pips(
      int rank,
      double w,
      double h,
      Widget Function(double, Color) text,
      Widget Function(double, [Color?]) mark,
      Color ink) {
    if (rank == 12) return [Center(child: mark(w * .56))];
    if (rank > 8) return [Center(child: text(w * .74, ink))];
    final n = rank + 2;
    const l = -1.0, m = 0.0, r = 1.0;
    final spots = <(double, double)>[
      if (n <= 3) ...[(m, 0), (m, 1)],
      if (n == 3 || n == 5 || n == 9) (m, .5),
      if (n >= 4) ...[(l, 0), (r, 0), (l, 1), (r, 1)],
      if (n >= 6 && n <= 8) ...[(l, .5), (r, .5)],
      if (n == 7 || n == 8) (m, .25),
      if (n == 8) (m, .75),
      if (n >= 9) ...[(l, 1 / 3), (r, 1 / 3), (l, 2 / 3), (r, 2 / 3)],
      if (n == 10) ...[(m, 1 / 6), (m, 5 / 6)],
    ];
    final size = w * .17, top = h * .14, room = h * .72;
    return [
      for (final (x, y) in spots)
        Positioned(
          left: w * (.5 + x * .17) - w * .2,
          top: top + room * y - w * .2,
          width: w * .4,
          height: w * .4,
          child: Center(
              child: RotatedBox(
                  quarterTurns: y > .5 ? 2 : 0, child: mark(size))),
        ),
    ];
  }
}

String _spoken(Card c) =>
    '${const ['two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'jack', 'queen', 'king', 'ace'][rankOf(c)]} of '
    '${const ['clubs', 'diamonds', 'hearts', 'spades'][suitOf(c)]}';

class _BackPainter extends CustomPainter {
  _BackPainter(this.style, this.fill, this.ink, this.margin, this.corner);
  final String style;
  final Color fill, ink;

  /// The margin as a share of the width, and the card's corner in pixels.
  final double margin, corner;

  @override
  void paint(Canvas canvas, Size z) {
    if (margin > 0) {
      final m = z.width * margin;
      final inner = RRect.fromRectAndRadius(
          (Offset.zero & z).deflate(m), Radius.circular(max(0, corner - m)));
      canvas
        ..drawRRect(inner, Paint()..color = fill)
        ..clipRRect(inner);
    }
    final solid = Paint()..color = ink;
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = z.width * .022;
    final step = z.width / 6, centre = z.center(Offset.zero);
    switch (style) {
      case 'weave':
        for (var x = -z.height; x < z.width + z.height; x += step) {
          canvas
            ..drawLine(Offset(x, 0), Offset(x + z.height, z.height), line)
            ..drawLine(Offset(x, 0), Offset(x - z.height, z.height), line);
        }
      case 'lines':
        for (var y = step * .3; y < z.height; y += step * .6) {
          canvas.drawLine(Offset(0, y), Offset(z.width, y), line);
        }
      case 'dots':
        for (var y = step / 2; y < z.height; y += step) {
          for (var x = step / 2; x < z.width; x += step) {
            canvas.drawCircle(Offset(x, y), z.width * .025, solid);
          }
        }
      case 'checks':
        for (var y = 0; y * step < z.height; y++) {
          for (var x = y % 2; x < 6; x += 2) {
            canvas.drawRect(Rect.fromLTWH(x * step, y * step, step, step), solid);
          }
        }
      case 'rings':
        for (var r = step * .5; r < z.height * .75; r += step * .75) {
          canvas.drawCircle(centre, r, line);
        }
      case 'suits':
        final gap = z.width / 4;
        for (var y = 0; y * gap < z.height; y++) {
          for (var x = 0; x < 4; x++) {
            canvas
              ..save()
              ..translate(x * gap + gap * .22, y * gap + gap * .22)
              ..scale(gap * .56)
              ..drawPath(suitPath((x + y * 2) % 4), solid)
              ..restore();
          }
        }
      case 'rays':
        for (var i = 0; i < 24; i++) {
          final a = i * pi / 12;
          canvas.drawLine(
              centre, centre + Offset(cos(a), sin(a)) * z.height, line);
        }
        canvas.drawCircle(centre, z.width * .16, Paint()..color = fill);
    }
  }

  @override
  bool shouldRepaint(_BackPainter o) =>
      o.style != style ||
      o.fill != fill ||
      o.ink != ink ||
      o.margin != margin ||
      o.corner != corner;
}

/// Turns over when [card] goes from hidden to known, and flies in from
/// [from] (in card widths) the first time it appears.
class DealtCard extends StatefulWidget {
  const DealtCard(this.card,
      {super.key,
      required this.width,
      this.from = Offset.zero,
      this.delay = 0,
      this.flipIn = false,
      this.dim = false,
      this.shade = 0});
  final double shade;
  final Card? card;
  final double width;
  final Offset from;
  final int delay;

  /// Board cards arrive face down and turn over.
  final bool flipIn, dim;
  @override
  State<DealtCard> createState() => _DealtCardState();
}

class _DealtCardState extends State<DealtCard> with TickerProviderStateMixin {
  late final _fly = AnimationController(vsync: this);
  late final _flip = AnimationController(vsync: this);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final l = context.look;
    _fly.duration = l.time(320);
    _flip.duration = l.time(300);
    if (_fly.duration == Duration.zero) {
      _fly.value = 1;
      _flip.value = widget.card == null ? 0 : 1;
      return;
    }
    if (widget.card != null && !widget.flipIn) _flip.value = 1;
    Future.delayed(l.time(widget.delay), () async {
      if (!mounted) return;
      await _fly.forward().orCancel.catchError((_) {});
      if (mounted && widget.card != null) _flip.forward();
    });
  }

  @override
  void didUpdateWidget(DealtCard old) {
    super.didUpdateWidget(old);
    if (widget.card == null) {
      _flip.value = 0;
    } else if (old.card == null) {
      _flip.duration == Duration.zero ? _flip.value = 1 : _flip.forward();
    }
  }

  @override
  void dispose() {
    _fly.dispose();
    _flip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([_fly, _flip]),
        builder: (context, _) {
          final t = Curves.easeOutCubic.transform(_fly.value);
          final a = Curves.easeInOut.transform(_flip.value) * pi;
          final front = a > pi / 2;
          return Opacity(
            opacity: min(1, _fly.value * 4),
            child: Transform.translate(
              offset: widget.from * widget.width * (1 - t),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .0012)
                  ..rotateZ((1 - t) * -.5)
                  ..rotateY(front ? a - pi : a),
                child: PlayingCard(front ? widget.card : null,
                    width: widget.width,
                    dim: widget.dim,
                    shade: widget.shade),
              ),
            ),
          );
        },
      );
}

/// A card small enough to sit in a sentence: its number and suit on a scrap
/// of card. Without a number it stands for the whole suit.
class CardTag extends StatelessWidget {
  const CardTag(int this._card, {super.key, this.size = 14}) : _suit = null;
  const CardTag.suit(int this._suit, {super.key, this.size = 14}) : _card = null;
  final int? _card, _suit;

  /// Height of the number.
  final double size;

  @override
  Widget build(BuildContext context) {
    final l = context.look, s = l.skin, c = _card;
    final suit = _suit ?? suitOf(c!);
    final rank = c == null
        ? ''
        : rankOf(c) == 8
            ? s.choice('ten')
            : rankChars[rankOf(c)];
    return Container(
      padding: EdgeInsets.symmetric(horizontal: size * .32, vertical: size * .12),
      decoration: BoxDecoration(
        color: s.color('card'),
        borderRadius: BorderRadius.circular(
            min(size * .4, s.size('cardRadius') * size * 2)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (rank.isNotEmpty) ...[
          Text(rank,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                  fontFamily: s.cardFont,
                  fontSize: size,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: suitColor(l, suit))),
          SizedBox(width: size * .14),
        ],
        SuitMark(suit, size * .82),
      ]),
    );
  }
}

/// "seven of spades", for reading aloud.
String spokenCard(Card c) => _spoken(c);

/// A hand of cards, grouped by suit and overlapping as much as it must.
/// Tapping a card picks its suit, which stands a little higher.
class HandFan extends StatelessWidget {
  const HandFan(this.cards,
      {super.key,
      required this.height,
      required this.order,
      required this.deal,
      this.picked = -1,
      this.onPick});
  final List<Card> cards;
  final double height;

  /// Suits from left to right.
  final List<int> order;

  /// Changes with every new deal, so cards arrive again.
  final Object deal;
  final int picked;
  final void Function(int suit)? onPick;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const lift = 7.0, gap = 7.0;
        final sorted = [...cards]..sort((a, b) {
            final s = order.indexOf(suitOf(a)) - order.indexOf(suitOf(b));
            return s != 0 ? s : b.compareTo(a);
          });
        if (sorted.isEmpty) {
          return SizedBox(
              height: height,
              child: Center(
                  child: Text('No cards left',
                      style: TextStyle(color: context.skin.dim))));
        }
        final w = (height - lift) / context.skin.cardRatio;
        final groups = {for (final c in sorted) suitOf(c)}.length;
        final room = box.maxWidth - w - gap * (groups - 1);
        final step = sorted.length < 2
            ? 0.0
            : min(w + 3, room / (sorted.length - 1));
        var x = (box.maxWidth -
                (w + step * (sorted.length - 1) + gap * (groups - 1))) /
            2;
        final at = <Card, double>{};
        for (final (i, c) in sorted.indexed) {
          if (i > 0) {
            x += step + (suitOf(c) != suitOf(sorted[i - 1]) ? gap : 0);
          }
          at[c] = x;
        }
        return SizedBox(
          height: height,
          child: Stack(clipBehavior: Clip.none, children: [
            for (final (i, c) in sorted.indexed)
              AnimatedPositioned(
                key: ValueKey('$deal-$c'),
                duration: context.look.time(220),
                curve: Curves.easeOutCubic,
                left: at[c],
                top: suitOf(c) == picked ? 0 : lift,
                child: GestureDetector(
                  onTap: onPick == null ? null : () => onPick!(suitOf(c)),
                  child: DealtCard(c,
                      width: w, from: const Offset(0, -2.4), delay: i * 22),
                ),
              ),
          ]),
        );
      });
}
