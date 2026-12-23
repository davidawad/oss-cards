import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:game_config/game_config.dart' show Config;
import 'package:material_ui/material_ui.dart' hide Table, Key;
import 'package:pool_core/pool_core.dart';
import 'package:pool_room/pool_room.dart';
import 'package:table_kit/table_kit.dart' show readHex, colourOf;

import '../app.dart' show LooksOf;
import '../paint/balls.dart';
import '../paint/common.dart';
import '../paint/cue.dart';
import '../paint/table.dart';

/// What the player at this device is lining up. The table reads it to draw the
/// cue; the controls beside it write to it.
class AimModel extends ChangeNotifier {
  double angle = 0, power = 0, side = 0, top = 0;

  /// The pocket named for the eight, and a powerup picked for this shot.
  int? called;
  bool calledByHand = false;
  String powerup = '';

  /// The cue ball held in the air while it is being placed, in table metres.
  (double, double)? hand;

  /// A suggestion from the hint button.
  Aim? hint;

  void set({double? angle, double? power, double? side, double? top}) {
    this.angle = angle ?? this.angle;
    this.power = power ?? this.power;
    this.side = side ?? this.side;
    this.top = top ?? this.top;
    notifyListeners();
  }

  void touch() => notifyListeners();

  void reset({bool notify = true}) {
    power = 0;
    side = 0;
    top = 0;
    called = null;
    calledByHand = false;
    powerup = '';
    hand = null;
    hint = null;
    if (notify) notifyListeners();
  }
}

/// One shot being played back from its record.
class _Replay {
  _Replay(this.rec, TableSpec spec, Map<int, List<double>> orient)
      : events = <SimEvent>[] {
    for (final (id, x, y, pocket) in rec.before) {
      final b = Ball(id, x, y)..pocket = pocket;
      final q = orient[id] ?? BallArt.rest(id);
      b
        ..qw = q[0]
        ..qx = q[1]
        ..qy = q[2]
        ..qz = q[3];
      balls.add(b);
    }
    world = World(spec.scaled(rec.pockets), balls, events: events, trackTurn: true);
    rec.shot.strike(balls.firstWhere((b) => b.id == 0));
    // The strike is applied at the end of the cue's thrust: hold the cue ball.
    cue = balls.firstWhere((b) => b.id == 0);
    held = (cue.vx, cue.vy, cue.wx, cue.wy, cue.wz);
    cue.stop();
  }

  final ShotRecord rec;
  final List<SimEvent> events;
  final List<Ball> balls = [];
  late final World world;
  late final Ball cue;
  late (double, double, double, double, double) held;
  double strike = 0;
  int seen = 0;
  bool released = false;
  final Map<int, double> drops = {};
  final List<Offset> trail = [];

  static const thrust = 0.22;

  bool get done => released && (world.settled || world.time > rec.duration + 1);
}

/// The table in play: balls, the cue, the aiming line, and the touches that
/// control them.
class Felt extends StatefulWidget {
  const Felt({
    super.key,
    required this.state,
    required this.model,
    required this.config,
    required this.onPlace,
    required this.onSound,
    required this.onSkip,
    required this.cueOf,
    this.interactive = true,
  });

  final TableState state;
  final AimModel model;
  final Config config;

  /// Puts the cue ball down at table coordinates.
  final void Function(double x, double y) onPlace;
  final void Function(String event, double gain) onSound;

  /// The player tapped the table to hurry the balls along.
  final VoidCallback onSkip;

  /// The cue of the player in a seat.
  final CueSpec Function(int seat) cueOf;
  final bool interactive;

  @override
  State<Felt> createState() => _FeltState();
}

class _FeltState extends State<Felt> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _repaint = ValueNotifier<int>(0);
  Duration _last = Duration.zero;
  _Replay? _replay;
  int _shotSeen = 0;
  final Map<int, List<double>> _orient = {};
  double _shown = 0, _pull = 0.05;
  final bool _animating = false;
  TableView? _view;
  double _t = 0;

  TableState get s => widget.state;
  AimModel get m => widget.model;
  Config get c => widget.config;

  @override
  void initState() {
    super.initState();
    _shotSeen = s.shot?.id ?? 0;
    _shown = m.angle;
    _ticker = createTicker(_frame)..start();
    m.addListener(_changed);
  }

  @override
  void dispose() {
    m.removeListener(_changed);
    _ticker.dispose();
    super.dispose();
  }

  void _changed() => _repaint.value++;

  @override
  void didUpdateWidget(Felt old) {
    super.didUpdateWidget(old);
    final shot = s.shot;
    if (shot != null && shot.id != _shotSeen) {
      _shotSeen = shot.id;
      // A game that started under another shot has nothing to play back.
      if (s.pool != null && s.phase == Phase.playing) {
        final old = _replay;
        if (old != null) _finish(old);
        // With reduced motion the balls simply arrive where they stopped.
        _replay = c.get<bool>('motion.reduced') ? null : _Replay(shot, s.spec, _orient);
        m.reset(notify: false);
      }
    }
    _repaint.value++;
  }

  void _finish(_Replay r) {
    for (final b in r.balls) {
      _orient[b.id] = [b.qw, b.qx, b.qy, b.qz];
    }
  }

  // ---- animation ----------------------------------------------------------------

  void _frame(Duration now) {
    final dt = min(0.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    _t += dt;
    var changed = false;
    final r = _replay;
    if (r != null) {
      changed = true;
      if (!r.released) {
        r.strike += dt;
        if (r.strike >= _Replay.thrust) {
          r.released = true;
          final (vx, vy, wx, wy, wz) = r.held;
          r.cue
            ..vx = vx
            ..vy = vy
            ..wx = wx
            ..wy = wy
            ..wz = wz;
          widget.onSound('cue', .5 + r.rec.shot.power * .5);
        }
      } else {
        r.world.advance(dt * r.rec.speed.clamp(.25, 20));
        _sounds(r);
        if (r.rec.shot.power > 0 && r.trail.length < 400) {
          r.trail.add(Offset(r.cue.x, r.cue.y));
        }
        if (r.done) {
          _finish(r);
          _replay = null;
        }
      }
    }
    // Ease the cue towards whatever it should point at.
    final target = _targetAngle;
    if (target != null) {
      final d = _wrap(target - _shown);
      if (d.abs() > 1e-4) {
        _shown += d * min(1.0, dt * 9);
        changed = true;
      } else {
        _shown = target;
      }
    }
    final wantPull = _wantPull;
    if ((wantPull - _pull).abs() > 1e-4) {
      _pull += (wantPull - _pull) * min(1.0, dt * 10);
      changed = true;
    }
    final pulse = s.myTurn && (s.pool?.onEight ?? false);
    if (changed || pulse || _animating) _repaint.value++;
  }

  static double _wrap(double a) {
    while (a > pi) {
      a -= 2 * pi;
    }
    while (a < -pi) {
      a += 2 * pi;
    }
    return a;
  }

  double? get _targetAngle {
    if (s.myTurn && (s.pool?.inHand ?? true) == false) return m.angle;
    final a = s.aim;
    return a != null && !s.myTurn ? a.angle : null;
  }

  double get _wantPull {
    final power = s.myTurn ? m.power : (s.aim?.power ?? 0);
    return 0.035 + power * 0.22;
  }

  void _sounds(_Replay r) {
    final breaking = (s.pool?.shots.fold<int>(0, (a, b) => a + b) ?? 0) == 1;
    var played = 0;
    while (r.seen < r.events.length && played < 4) {
      final e = r.events[r.seen++];
      switch (e.kind) {
        case EventKind.hit:
          final first = r.seen == 1 || r.events.indexWhere((x) => x.kind == EventKind.hit) == r.seen - 1;
          widget.onSound(breaking && first ? 'break' : e.speed > 2.2 ? 'hitHard' : 'hit',
              (e.speed / 4).clamp(.2, 1));
          played++;
        case EventKind.cushion:
          if (e.speed > .25) {
            widget.onSound('rail', (e.speed / 3).clamp(.15, 1));
            played++;
          }
        case EventKind.pocket:
          r.drops[e.a] = r.world.time;
          widget.onSound('pocket', .9);
          played++;
        case EventKind.off:
          r.drops[e.a] = r.world.time;
      }
    }
  }

  /// Plays the rest of the shot at once.
  void _skipReplay() {
    final r = _replay;
    if (r == null) return;
    if (!r.released) {
      r.released = true;
      final (vx, vy, wx, wy, wz) = r.held;
      r.cue
        ..vx = vx
        ..vy = vy
        ..wx = wx
        ..wy = wy
        ..wz = wz;
    }
    for (var i = 0; i < 4000 && !r.world.settled && r.world.time < r.rec.duration + 1; i++) {
      r.world.advance(1 / 60);
    }
    _finish(r);
    _replay = null;
    widget.onSkip();
    _repaint.value++;
  }

  // ---- gestures -------------------------------------------------------------------

  bool get _aiming => s.myTurn && s.pool != null && !s.pool!.inHand;
  bool get _placing => s.myTurn && s.pool != null && s.pool!.inHand;

  double? _startAngle, _startFinger;
  bool _absolute = false, _dragging = false;

  double _fingerAngle(Offset p) {
    final cue = s.pool!.cue, v = _view!;
    final (tx, ty) = v.toTable(p);
    return atan2(ty - cue.y, tx - cue.x);
  }

  void _down(Offset p) {
    if (!widget.interactive || _view == null || s.pool == null) return;
    if (_placing) {
      _dragging = true;
      m.hand = s.pool!.nearestPlace(_view!.toTable(p).$1, _view!.toTable(p).$2);
      m.touch();
    } else if (_aiming) {
      _dragging = true;
      final cueScreen = _view!.toScreen(s.pool!.cue.x, s.pool!.cue.y);
      _absolute = (p - cueScreen).distance < _view!.ball * 3.5;
      _startAngle = m.angle;
      _startFinger = _fingerAngle(p);
      if (_absolute) m.set(angle: _fingerAngle(p));
    }
  }

  void _move(Offset p) {
    if (!_dragging || _view == null || s.pool == null) return;
    if (_placing) {
      final (x, y) = _view!.toTable(p);
      m.hand = s.pool!.nearestPlace(x, y);
      m.touch();
    } else if (_aiming) {
      final sens = (c.get<double>('play.sensitivity')).clamp(.2, 3.0);
      final a = _absolute
          ? _fingerAngle(p)
          : _startAngle! + _wrap(_fingerAngle(p) - _startFinger!) * sens;
      m.set(angle: _wrap(a));
    }
  }

  void _up(Offset p, {bool tap = false}) {
    if (tap && _replay != null) return _skipReplay();
    if (!widget.interactive || _view == null || s.pool == null) {
      _dragging = false;
      return;
    }
    final v = _view!;
    if (_placing) {
      final (x, y) = tap ? v.toTable(p) : (m.hand ?? v.toTable(p));
      final (px, py) = s.pool!.nearestPlace(x, y);
      m.hand = null;
      _dragging = false;
      HapticFeedback.selectionClick();
      widget.onPlace(px, py);
      return;
    }
    _dragging = false;
    if (!_aiming) return;
    if (tap) {
      // A pocket for the eight, or a quick aim at the spot touched.
      if (s.pool!.onEight && s.pool!.options.callEight) {
        final (tx, ty) = v.toTable(p);
        for (var i = 0; i < 6; i++) {
          final (px, py) = s.spec.pockets[i];
          if ((px - tx) * (px - tx) + (py - ty) * (py - ty) < 0.11 * 0.11) {
            m.called = i;
            m.calledByHand = true;
            m.touch();
            HapticFeedback.selectionClick();
            return;
          }
        }
      }
      m.set(angle: _fingerAngle(p));
    }
  }

  // ---- drawing --------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final look = c.tableLook, spec = s.pool?.spec ?? s.spec;
    return LayoutBuilder(builder: (context, box) {
      _view = TableView.fit(spec, box.biggest, pad: 6);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) => _down(d.localPosition),
        onPanUpdate: (d) => _move(d.localPosition),
        onPanEnd: (d) => _up(Offset.zero),
        onPanCancel: () => _dragging = false,
        onTapUp: (d) => _up(d.localPosition, tap: true),
        child: ClipRect(child: Stack(fit: StackFit.expand, children: [
          RepaintBoundary(
              child: CustomPaint(painter: TablePainter(look, spec, pad: 6, bare: true), size: box.biggest)),
          CustomPaint(painter: _PlayPainter(this, _view!), size: box.biggest),
        ])),
      );
    });
  }
}

class _PlayPainter extends CustomPainter {
  _PlayPainter(this.f, this.v) : super(repaint: f._repaint);
  final _FeltState f;
  final TableView v;

  TableState get s => f.s;
  AimModel get m => f.m;

  @override
  void paint(Canvas canvas, Size size) {
    final pool = s.pool;
    if (pool == null) return;
    final c = f.c;
    final set = c.ballSet;
    final numbers = c.get<bool>('look.numbers'), shine = c.get<bool>('look.shadows');
    final r = f._replay;
    final k = v.scale;

    // The kitchen, while the cue ball is in hand behind the line.
    if (s.myTurn && pool.inHand && pool.behindLine) {
      final x = v.toScreen(pool.spec.headString, 0).dx;
      canvas.drawRect(Rect.fromLTRB(v.cloth.left, v.cloth.top, x, v.cloth.bottom),
          Paint()..color = Colors.white.withValues(alpha: .06));
      canvas.drawLine(Offset(x, v.cloth.top), Offset(x, v.cloth.bottom),
          Paint()
            ..color = Colors.white.withValues(alpha: .35)
            ..strokeWidth = 1.5);
    }

    // Pockets to choose from for the eight.
    final needCall = s.myTurn && pool.onEight && pool.options.callEight && r == null;
    if (needCall) _pocketMarkers(canvas, pool);

    // The guide, under the balls.
    if (r == null && f._aiming && c.get<String>('play.guide') != 'off') _guide(canvas, pool);
    if (r == null && f._aiming && m.hint != null) _hintLine(canvas, pool, m.hint!);

    // Trail of the cue ball.
    if (r != null) _trail(canvas, r);

    // Balls.
    final live = <(int, double, double, List<double>, double)>[];
    if (r != null) {
      for (final b in r.balls) {
        final drop = r.drops[b.id];
        if (!b.live && drop == null) continue;
        var scale = 1.0;
        var x = b.x, y = b.y;
        if (drop != null) {
          final t = (r.world.time - drop) / .28;
          if (t >= 1) continue;
          scale = 1 - t;
          final (px, py) = pool.spec.pockets[b.pocket.clamp(0, 5)];
          x = px;
          y = py;
        }
        live.add((b.id, x, y, [b.qw, b.qx, b.qy, b.qz], scale));
      }
    } else {
      for (final b in pool.balls) {
        if (!b.live) continue;
        if (b.id == 0 && pool.inHand && s.myTurn && m.hand != null) continue;
        live.add((b.id, b.x, b.y, f._orient[b.id] ?? BallArt.rest(b.id), 1.0));
      }
    }
    // The cue ball while it is being carried.
    if (r == null && pool.inHand && s.myTurn) {
      final (hx, hy) = m.hand ?? pool.spec.headSpot;
      live.add((0, hx, hy, f._orient[0] ?? BallArt.rest(0), 1.0));
    }
    for (final (id, x, y, q, sc) in live) {
      final p = v.toScreen(x, y);
      BallArt.paint(canvas, p, v.ball * sc, id, set, q,
          numbers: numbers, shine: shine, shadow: shine && sc > .9);
    }
    if (r == null && pool.inHand && s.myTurn && m.hand == null) {
      final p = v.toScreen(pool.spec.headSpot.$1, pool.spec.headSpot.$2);
      canvas.drawCircle(p, v.ball * 1.5, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: .35 + .25 * sin(f._t * 4)));
    }

    // The cue.
    if (pool.winner < 0 && pool.cue.live && !(pool.inHand && r == null)) {
      _cue(canvas, pool, r, k);
    }
    // A last word on the board: where each ball finished.
    if (r != null && r.strike < _Replay.thrust) {
      // nothing: the cue thrust is drawn above
    }
  }

  void _cue(Canvas canvas, PoolGame pool, _Replay? r, double k) {
    final seat = r?.rec.seat ?? s.toAct;
    final spec = f.widget.cueOf(seat);
    double angle, pull;
    Offset at;
    if (r != null) {
      if (r.released) return _cueFollowThrough(canvas, r, spec, k);
      final t = (r.strike / _Replay.thrust).clamp(0.0, 1.0);
      final e = Curves.easeIn.transform(t);
      angle = r.rec.shot.angle;
      final start = 0.035 + r.rec.shot.power * 0.22;
      pull = start + (0.0 - start) * e;
      final b = r.balls.firstWhere((b) => b.id == 0);
      at = v.toScreen(b.x, b.y);
    } else {
      final b = pool.cue;
      at = v.toScreen(b.x, b.y);
      angle = f._shown;
      pull = f._pull;
    }
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(-angle);
    // The tip sits a little behind the ball's edge, by the pull.
    canvas.translate(-(v.ball + 0.006 * k + pull * k), 0);
    paintCue(canvas, spec, 1.42 * k * spec.length, thickness: 1.7);
    canvas.restore();
  }

  void _cueFollowThrough(Canvas canvas, _Replay r, CueSpec spec, double k) {
    final b = r.cue;
    final dt = r.world.time;
    if (dt > .35) return;
    final back = (0.0 + dt * 0.9).clamp(0.0, 0.3);
    final at = v.toScreen(r.rec.before.firstWhere((e) => e.$1 == 0).$2, r.rec.before.firstWhere((e) => e.$1 == 0).$3);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(-r.rec.shot.angle);
    canvas.translate(-(v.ball + 0.006 * k - dt * k * 0.08), 0);
    canvas.saveLayer(null, Paint()..color = Colors.white.withValues(alpha: (1 - dt / .35).clamp(0.0, 1.0)));
    paintCue(canvas, spec, 1.42 * k * spec.length, thickness: 1.7);
    canvas.restore();
    canvas.restore();
    if (back < 0 || b.x.isNaN) return;
  }

  void _trail(Canvas canvas, _Replay r) {
    final style = f.widget.cueOf(r.rec.seat);
    if (style.trail == 'none' || r.trail.length < 2) return;
    final col = rgb(style.trailColour);
    final n = r.trail.length;
    for (var i = 1; i < n; i++) {
      final t = i / n;
      final a = v.toScreen(r.trail[i - 1].dx, r.trail[i - 1].dy), b = v.toScreen(r.trail[i].dx, r.trail[i].dy);
      switch (style.trail) {
        case 'rainbow':
          canvas.drawLine(a, b, Paint()
            ..strokeWidth = v.ball * .9 * t
            ..strokeCap = StrokeCap.round
            ..color = HSVColor.fromAHSV(t * .8, (i * 9) % 360, .9, 1).toColor());
        case 'comet':
          canvas.drawLine(a, b, Paint()
            ..strokeWidth = v.ball * 1.4 * t
            ..strokeCap = StrokeCap.round
            ..color = col.withValues(alpha: t * .55));
        case 'smoke':
          canvas.drawCircle(b, v.ball * (1.5 - t), Paint()..color = col.withValues(alpha: .05 + t * .06));
        case 'bubbles':
          if (i % 7 == 0) {
            canvas.drawCircle(b + Offset(hash(i) * 6 - 3, hash(i, 2) * 6 - 3), v.ball * (.3 + hash(i, 3) * .4),
                Paint()
                  ..style = PaintingStyle.stroke
                  ..color = col.withValues(alpha: t * .8));
          }
        case 'embers':
          if (i % 3 == 0) {
            canvas.drawCircle(b + Offset(hash(i, 4) * 8 - 4, -hash(i, 5) * 10 * (1 - t)), max(.8, v.ball * .12),
                Paint()..color = col.withValues(alpha: t));
          }
        default:
          if (i % 2 == 0) {
            canvas.drawPath(starPath(b + Offset(hash(i, 4) * 10 - 5, hash(i, 5) * 10 - 5), v.ball * (.2 + hash(i, 6) * .35)),
                Paint()..color = col.withValues(alpha: t));
          }
      }
    }
  }

  void _pocketMarkers(Canvas canvas, PoolGame pool) {
    for (var i = 0; i < 6; i++) {
      final (px, py) = pool.spec.pockets[i];
      final p = v.toScreen(px, py);
      final on = m.called == i;
      final pulse = .5 + .5 * sin(f._t * 5);
      canvas.drawCircle(p, v.scale * (on ? .075 : .068 + .006 * pulse), Paint()
        ..style = on ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = (on ? const Color(0xFFFFD23F) : Colors.white).withValues(alpha: on ? .75 : .45 + .3 * pulse));
    }
  }

  // ---- the guide --------------------------------------------------------------------

  /// Where a ray from [from] along [angle] goes, bouncing off the cushions.
  List<Offset> _bounces(TableSpec spec, double x, double y, double angle, double length, int bounces) {
    final pts = [Offset(x, y)];
    var dx = cos(angle), dy = sin(angle), left = length;
    final lx = spec.length - ballRadius, ly = spec.width - ballRadius;
    for (var i = 0; i <= bounces && left > 0; i++) {
      var t = double.infinity;
      if (dx > 1e-9) t = min(t, (lx - x) / dx);
      if (dx < -1e-9) t = min(t, (ballRadius - x) / dx);
      if (dy > 1e-9) t = min(t, (ly - y) / dy);
      if (dy < -1e-9) t = min(t, (ballRadius - y) / dy);
      final run = min(t, left);
      x += dx * run;
      y += dy * run;
      left -= run;
      pts.add(Offset(x, y));
      if (run < t) break;
      if (x >= lx - 1e-6 || x <= ballRadius + 1e-6) dx = -dx;
      if (y >= ly - 1e-6 || y <= ballRadius + 1e-6) dy = -dy;
    }
    return pts;
  }

  void _line(Canvas canvas, List<Offset> pts, Paint p, {bool dash = false}) {
    if (pts.length < 2) return;
    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final o = v.toScreen(pts[i].dx, pts[i].dy);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    if (!dash) return canvas.drawPath(path, p);
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 11) {
        canvas.drawPath(metric.extractPath(d, min(metric.length, d + 6)), p);
      }
    }
  }

  void _guide(Canvas canvas, PoolGame pool) {
    final mode = f.c.get<String>('play.guide');
    final sight = m.powerup == 'sight';
    final long = mode == 'long' || sight;
    final ang = m.angle;
    final g = aimGuide(pool.spec, pool.balls, ang, objectLength: long ? 1.6 : .55, cueLength: .32);
    final col = f.c.get<String>('look.guideColour');
    final base = col == 'theme' ? Colors.white : (readHex(col) != null ? colourOf(readHex(col)!) : Colors.white);
    final line = Paint()
      ..color = base.withValues(alpha: .85)
      ..strokeWidth = 1.7
      ..style = PaintingStyle.stroke;
    final cue = pool.cue;
    final contact = Offset(g.contact.$1, g.contact.$2);
    if (g.hit == null) {
      // Straight to a cushion, and on if the guide is long.
      _line(canvas, _bounces(pool.spec, cue.x, cue.y, ang, long ? 2.4 : 1.0, sight ? 2 : (long ? 1 : 0)), line, dash: true);
      return;
    }
    _line(canvas, [Offset(cue.x, cue.y), contact], line, dash: true);
    canvas.drawCircle(v.toScreen(contact.dx, contact.dy), v.ball, line..strokeWidth = 1.6);
    final target = pool.ball(g.hit!);
    final oa = g.objectAngle!;
    // The struck ball's line, with its bounces when the sight is up.
    _line(canvas, _bounces(pool.spec, target.x, target.y, oa, long ? 1.7 : .6, sight ? 2 : 0),
        Paint()
          ..color = base.withValues(alpha: .6)
          ..strokeWidth = 1.7
          ..style = PaintingStyle.stroke);
    if (g.cueEnd != null) {
      _line(canvas, [contact, Offset(g.cueEnd!.$1, g.cueEnd!.$2)],
          Paint()
            ..color = base.withValues(alpha: .45)
            ..strokeWidth = 1.3
            ..style = PaintingStyle.stroke);
    }
    // The eight: name the pocket it is heading for, unless the player has.
    if (pool.onEight && pool.options.callEight && g.hit == 8 && !m.calledByHand) {
      final p = _pocketAlong(pool.spec, target.x, target.y, oa);
      if (p != m.called) {
        m.called = p;
        WidgetsBinding.instance.addPostFrameCallback((_) => m.touch());
      }
    }
  }

  int? _pocketAlong(TableSpec spec, double x, double y, double angle) {
    final dx = cos(angle), dy = sin(angle);
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < 6; i++) {
      final (px, py) = spec.pockets[i];
      final rx = px - x, ry = py - y;
      final along = rx * dx + ry * dy;
      if (along <= 0) continue;
      final off = (rx * dy - ry * dx).abs();
      final reach = (i == 1 || i == 4) ? .075 : .09;
      if (off < reach + along * 0.02 && along < bestD) {
        bestD = along;
        best = i;
      }
    }
    return best;
  }

  void _hintLine(Canvas canvas, PoolGame pool, Aim a) {
    final cue = pool.cue;
    _line(canvas, _bounces(pool.spec, cue.x, cue.y, a.angle, .5 + a.power * 1.6, 0),
        Paint()
          ..color = const Color(0xFFFFD23F).withValues(alpha: .9)
          ..strokeWidth = 3
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_PlayPainter old) => true;
}
