import 'dart:async';
import 'dart:math';

import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Card, Key, Table;
import 'package:poker_core/poker_core.dart' show HandEvent;
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import '../amount.dart';
import 'review.dart' show eventInWords, eventLook;

/// What a player last did on this street: an icon, a word and a colour.
class Deed {
  const Deed(this.id, this.icon, this.words, this.color);

  /// Changes with every action, so each one animates once.
  final String id;
  final IconData icon;
  final String words;
  final Color color;

  static Deed? of(TableState state, int seat, Config c, Skin s) {
    final from = state.log.lastIndexWhere((e) => e.type == 'board') + 1;
    for (var i = state.log.length - 1; i >= from; i--) {
      final e = state.log[i];
      if (e.seat != seat) continue;
      final v = state.view!;
      final n = amount(e.amount, c, v.rules);
      final id = '${state.handNumber}-$i';
      final all = v.seats[seat].allIn;
      return switch (e.type) {
        'fold' => Deed(id, Icons.close, 'Fold', s.scale(0)),
        'check' => Deed(id, Icons.check, 'Check', s.scale(.5)),
        'call' || 'bet' || 'raise' when all =>
          Deed(id, Icons.local_fire_department, 'All in', s.scale(1)),
        'call' => Deed(id, Icons.done_all, 'Call $n', s.scale(.5)),
        'bet' => Deed(id, Icons.arrow_upward, 'Bet $n', s.scale(1)),
        'raise' => Deed(
            id, Icons.keyboard_double_arrow_up, 'Raise $n', s.scale(1)),
        _ => null,
      };
    }
    return null;
  }
}

Color _inkOn(Color c) =>
    contrast(c, const Color(0xFF111111)) > contrast(c, const Color(0xFFFFFFFF))
        ? const Color(0xFF111111)
        : const Color(0xFFFFFFFF);

/// A small label that pops onto a player: what they did, or that it is their
/// turn.
class SeatBadge extends StatelessWidget {
  const SeatBadge.deed(Deed this._deed, {super.key}) : _mine = false;
  const SeatBadge.turn({super.key, required bool mine})
      : _deed = null,
        _mine = mine;
  final Deed? _deed;
  final bool _mine;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, d = _deed;
    final back = d?.color ?? s.accent;
    final ink = _inkOn(back);
    final body = Container(
      padding: const EdgeInsets.fromLTRB(6, 2, 8, 2),
      decoration: BoxDecoration(
          color: back, borderRadius: BorderRadius.circular(11)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (d == null && !_mine)
          _Dots(ink)
        else
          Icon(d?.icon ?? Icons.arrow_drop_down, size: 13, color: ink),
        const SizedBox(width: 3),
        Text(d?.words ?? (_mine ? 'Your turn' : 'Thinking'),
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
                fontSize: 11.5,
                height: 1.25,
                color: ink,
                fontWeight: FontWeight.w700)),
      ]),
    );
    return TweenAnimationBuilder<double>(
      key: ValueKey(d?.id ?? 'turn'),
      tween: Tween(begin: .3, end: 1),
      duration: context.look.time(260),
      curve: Curves.easeOutBack,
      builder: (_, t, child) => Transform.scale(scale: t, child: child),
      child: body,
    );
  }
}

/// Three dots taking turns, for a player who is thinking.
class _Dots extends StatefulWidget {
  const _Dots(this.ink);
  final Color ink;
  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.look.reduced ? _run.stop() : _run.repeat();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _run,
        builder: (_, _) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 3.6,
              height: 3.6,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.ink.withValues(
                      alpha: .35 +
                          .65 *
                              max(0, cos((_run.value - i / 3) * 2 * pi)))),
            ),
        ]),
      );
}

/// A ring that spreads once from a player when they act.
class Ripple extends StatelessWidget {
  const Ripple({super.key, required this.id, required this.color, required this.child});
  final String? id;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.look.time(620);
    if (id == null || t == Duration.zero) return child;
    return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            key: ValueKey(id),
            tween: Tween(begin: 0, end: 1),
            duration: t,
            curve: Curves.easeOut,
            builder: (_, x, _) => x >= 1
                ? const SizedBox.shrink()
                : Transform.scale(
                    scale: 1 + x * .95,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: color.withValues(alpha: 1 - x),
                            width: 4 * (1 - x) + .5),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ]);
  }
}

/// Light turning slowly behind whoever won.
class SunRays extends StatefulWidget {
  const SunRays({super.key, required this.size});
  final double size;
  @override
  State<SunRays> createState() => _SunRaysState();
}

class _SunRaysState extends State<SunRays> with SingleTickerProviderStateMixin {
  late final _run =
      AnimationController(vsync: this, duration: const Duration(seconds: 16));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.look.reduced ? _run.stop() : _run.repeat();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: context.look.time(520),
            curve: Curves.easeOutCubic,
            builder: (_, t, child) => Opacity(
                opacity: t,
                child: Transform.scale(scale: .5 + .5 * t, child: child)),
            child: CustomPaint(
                size: Size.square(widget.size),
                painter: _RayPainter(_run, context.skin.color('win'))),
          ),
        ),
      );
}

class _RayPainter extends CustomPainter {
  _RayPainter(this.turn, this.color) : super(repaint: turn);
  final Animation<double> turn;
  final Color color;

  @override
  void paint(Canvas c, Size z) {
    final r = z.width / 2;
    final glow = Paint()
      ..shader = RadialGradient(colors: [
        color.withValues(alpha: .62),
        color.withValues(alpha: .28),
        color.withValues(alpha: 0),
      ], stops: const [0, .45, 1]).createShader(
          Rect.fromCircle(center: Offset.zero, radius: r));
    c
      ..translate(r, r)
      ..rotate(turn.value * 2 * pi);
    const n = 14;
    for (var i = 0; i < n; i++) {
      final a = i * 2 * pi / n, wide = (i.isEven ? .5 : .28) * pi / n;
      final far = r * (i.isEven ? 1 : .8);
      c.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(cos(a - wide) * far, sin(a - wide) * far)
            ..lineTo(cos(a + wide) * far, sin(a + wide) * far)
            ..close(),
          glow);
    }
  }

  @override
  bool shouldRepaint(_RayPainter o) => o.color != color;
}

/// A ribbon that crosses the table once with the winner's name.
class WinBanner extends StatelessWidget {
  const WinBanner(this.words, {super.key});
  final String words;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, t = context.look.time(2600);
    if (t == Duration.zero) return const SizedBox.shrink();
    final color = s.color('win');
    return IgnorePointer(
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: t,
          builder: (_, x, child) {
            // In quickly, a slow drift while it is read, then out.
            final slide = x < .16
                ? -1.1 * (1 - Curves.easeOutCubic.transform(x / .16))
                : x < .84
                    ? (x - .16) / .68 * .03
                    : .03 + 1.1 * Curves.easeInCubic.transform((x - .84) / .16);
            return x >= 1
                ? const SizedBox.shrink()
                : ClipRect(
                    child: FractionalTranslation(
                        translation: Offset(slide, 0), child: child));
          },
          child: Container(
            height: 58,
            width: double.infinity,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [
                color.withValues(alpha: 0),
                color,
                color,
                color.withValues(alpha: 0),
              ], stops: const [0, .16, .84, 1]),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 60),
                child: Text(words,
                    maxLines: 1,
                    style: s.title.copyWith(
                        fontSize: 27,
                        color: _inkOn(color),
                        fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Says what others just did: each new line comes in at the top and pushes the
/// last ones down until they are gone. While it is this player's turn the
/// lines stay, for anyone who looked away.
class ActionFeed extends StatefulWidget {
  const ActionFeed(this.state, this.config, {super.key, this.most = 3});
  final TableState state;
  final Config config;
  final int most;

  /// Height of one line.
  static const row = 33.0;
  @override
  State<ActionFeed> createState() => _ActionFeedState();
}

class _ActionFeedState extends State<ActionFeed> {
  /// Newest first: an id, and the line.
  final _lines = <(String, HandEvent, String)>[];
  int _hand = 0, _read = 0;
  Timer? _rest;
  bool _quiet = false;
  static const _tell = {'fold', 'check', 'call', 'bet', 'raise', 'board'};

  @override
  void initState() {
    super.initState();
    _hand = widget.state.handNumber;
    _read = widget.state.log.length;
  }

  @override
  void didUpdateWidget(ActionFeed old) {
    super.didUpdateWidget(old);
    final s = widget.state;
    if (s.handNumber != _hand) {
      _hand = s.handNumber;
      _read = 0;
      _lines.clear();
    }
    final fresh = s.log.skip(_read).toList();
    for (final (i, e) in fresh.indexed) {
      if (!_tell.contains(e.type) || e.seat == s.me && s.me >= 0) continue;
      final words = e.type == 'board'
          ? switch (e.cards.length) { 3 => 'The flop', _ => e.label == 'turn' ? 'The turn' : 'The river' }
          : eventInWords(s, e, widget.config);
      _lines.insert(0, ('$_hand-${_read + i}', e, words));
      _quiet = false;
    }
    if (s.log.length > _read) _read = s.log.length;
    if (_lines.length > widget.most + 1) {
      _lines.removeRange(widget.most + 1, _lines.length);
    }
    _rest?.cancel();
    if (!s.myTurn && !_quiet) {
      _rest = Timer(const Duration(milliseconds: 2600), () {
        if (mounted) setState(() => _quiet = true);
      });
    }
  }

  @override
  void dispose() {
    _rest?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin, l = context.look;
    return IgnorePointer(
      child: AnimatedOpacity(
        duration: l.time(400),
        opacity: _quiet || widget.state.settled ? 0 : 1,
        child: SizedBox(
          height: ActionFeed.row * widget.most,
          child: ClipRect(
            child: Stack(children: [
              for (final (i, (id, e, words)) in _lines.indexed)
                AnimatedPositioned(
                  key: ValueKey(id),
                  duration: l.time(280),
                  curve: Curves.easeOutCubic,
                  top: i * ActionFeed.row,
                  left: 0,
                  right: 0,
                  height: ActionFeed.row,
                  child: AnimatedOpacity(
                    duration: l.time(280),
                    opacity: i >= widget.most ? 0 : const [1.0, .55, .28][min(i, 2)],
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: -1, end: 0),
                      duration: l.time(280),
                      curve: Curves.easeOutBack,
                      builder: (_, y, child) => Transform.translate(
                          offset: Offset(0, y * ActionFeed.row), child: child),
                      child: Center(
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _line(e, words, i == 0, s))),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _line(HandEvent e, String words, bool newest, Skin s) {
    final (icon, color) = eventLook(e, s);
    final loud = newest && const {'bet', 'raise'}.contains(e.type);
    final back = loud ? color : s.surface;
    final ink = loud ? _inkOn(color) : s.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
          color: back.withValues(alpha: loud ? 1 : .88),
          borderRadius: BorderRadius.circular(16)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != Icons.circle) ...[
          Icon(icon, size: 16, color: loud ? ink : color),
          const SizedBox(width: 6),
        ],
        Text(words,
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
                color: ink, fontSize: 14.5, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}
