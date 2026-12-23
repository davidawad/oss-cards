import 'dart:math';

import 'ball.dart';
import 'geometry.dart';

/// Things that happen in a shot, in order, for the rules and for sounds.
enum EventKind {
  /// Two balls meet. [SimEvent.a] and [SimEvent.b] are their ids.
  hit,

  /// A ball meets a cushion. [SimEvent.a] is the ball.
  cushion,

  /// A ball drops. [SimEvent.a] is the ball, [SimEvent.b] the pocket.
  pocket,

  /// A ball is lost off the table. [SimEvent.a] is the ball.
  off,
}

class SimEvent {
  const SimEvent(this.time, this.kind, this.a, this.b, this.speed);
  final double time;
  final EventKind kind;
  final int a, b;

  /// How hard it was, as speed along the line of impact.
  final double speed;
  @override
  String toString() => '${time.toStringAsFixed(3)} ${kind.name} $a $b';
}

/// The constants of the cloth, the cushions and the balls. They are fixed, so
/// a shot plays out the same everywhere.
abstract final class Cloth {
  static const g = 9.81;

  /// Sliding friction between ball and cloth, and rolling resistance.
  static const slide = 0.20, roll = 0.011;

  /// Side spin dies away at this many radians per second squared.
  static const spinDecay = 36.0;

  /// Ball against ball, and ball against cushion.
  static const ballBounce = 0.955, cushionBounce = 0.80, jawBounce = 0.55;
  static const cushionGrip = 0.16;

  /// Below this a ball is taken to have stopped.
  static const rest = 0.0015;

  /// Rolling balls take 1 / 0.4 R² of spin for each unit of push.
  static const inertia = 0.4 * ballRadius * ballRadius;
}

/// A table with balls on it, moving. Call [advance] to let time pass.
class World {
  World(this.spec, this.balls,
      {this.events, this.trackTurn = false, this.maxStep = 1 / 240})
      : _tips = spec.jawTips,
        _cushions = spec.cushions;

  final TableSpec spec;
  final List<Ball> balls;

  /// When set, everything that happens is added here.
  final List<SimEvent>? events;
  final bool trackTurn;
  final double maxStep;
  final List<(double, double)> _tips;
  final List<Cushion> _cushions;

  /// Seconds since the shot.
  double time = 0;

  bool get settled {
    for (final b in balls) {
      if (b.live && !b.still) return false;
    }
    return true;
  }

  /// Lets [dt] seconds pass, in as many small steps as the speeds call for.
  void advance(double dt) {
    var left = dt;
    while (left > 1e-12) {
      var vmax = 0.0;
      for (final b in balls) {
        if (!b.live) continue;
        final s = b.vx * b.vx + b.vy * b.vy;
        if (s > vmax) vmax = s;
      }
      vmax = sqrt(vmax);
      // Two balls closing at twice this must not cross more than a third of
      // a radius in one step.
      final fast = vmax <= 0 ? maxStep : ballRadius * 0.33 / (2 * vmax);
      final h = min(left, min(maxStep, max(fast, 1 / 6000)));
      _step(h);
      left -= h;
      time += h;
    }
  }

  void _step(double h) {
    for (final b in balls) {
      if (b.live && !b.still) _cloth(b, h);
    }
    _drops(false);
    for (var pass = 0; pass < 3; pass++) {
      if (!_collide()) break;
    }
    _rails();
    _drops(true);
  }

  /// Friction with the cloth: slide until the ball rolls, then roll to rest.
  void _cloth(Ball b, double h) {
    const r = ballRadius;
    var ux = b.vx - r * b.wy, uy = b.vy + r * b.wx;
    var us = sqrt(ux * ux + uy * uy);
    if (us > 1e-4) {
      // Sliding. Slip falls by 3.5 µ g every second.
      final rate = 3.5 * Cloth.slide * Cloth.g;
      final k = min(1.0, us / (rate * h));
      final dux = ux / us, duy = uy / us;
      final push = Cloth.slide * Cloth.g * h * k;
      b.vx -= dux * push;
      b.vy -= duy * push;
      final turn = 2.5 * Cloth.slide * Cloth.g / r * h * k;
      b.wx -= duy * turn;
      b.wy += dux * turn;
    } else {
      // Rolling. Resistance slows it, and the spin follows the speed.
      final s = b.speed;
      if (s <= Cloth.rest) {
        b.vx = b.vy = b.wx = b.wy = 0;
      } else {
        final ns = max(0.0, s - Cloth.roll * Cloth.g * h);
        b.vx *= ns / s;
        b.vy *= ns / s;
        b.wy = b.vx / r;
        b.wx = -b.vy / r;
        if (ns <= Cloth.rest) b.vx = b.vy = b.wx = b.wy = 0;
      }
    }
    if (b.wz != 0) {
      final d = Cloth.spinDecay * h;
      b.wz = b.wz.abs() <= d ? 0 : b.wz - d * b.wz.sign;
    }
    b.x += b.vx * h;
    b.y += b.vy * h;
    if (trackTurn) b.turn(h);
  }

  /// Ball against ball. True when anything was resolved.
  bool _collide() {
    var any = false;
    final n = balls.length;
    for (var i = 0; i < n; i++) {
      final a = balls[i];
      if (!a.live) continue;
      for (var j = i + 1; j < n; j++) {
        final b = balls[j];
        if (!b.live) continue;
        final dx = b.x - a.x, dy = b.y - a.y;
        if (dx > 2 * ballRadius || dx < -2 * ballRadius) continue;
        final d2 = dx * dx + dy * dy;
        if (d2 >= 4 * ballRadius * ballRadius) continue;
        if (a.still && b.still) continue;
        any = true;
        var d = sqrt(d2);
        double nx, ny;
        if (d < 1e-9) {
          nx = 1;
          ny = 0;
          d = 0;
        } else {
          nx = dx / d;
          ny = dy / d;
        }
        // Closing speed along the line between the centres.
        final vn = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny;
        if (vn < 0) {
          final j2 = -(1 + Cloth.ballBounce) * vn / 2;
          a.vx -= j2 * nx;
          a.vy -= j2 * ny;
          b.vx += j2 * nx;
          b.vy += j2 * ny;
          events?.add(SimEvent(time, EventKind.hit, a.id, b.id, -vn));
        }
        // Push them apart so they no longer overlap.
        final over = (2 * ballRadius - d) / 2 + 1e-9;
        a.x -= nx * over;
        a.y -= ny * over;
        b.x += nx * over;
        b.y += ny * over;
      }
    }
    return any;
  }

  /// Ball against cushion faces and the posts at the pocket jaws.
  void _rails() {
    const r = ballRadius;
    final l = spec.length, w = spec.width;
    for (final b in balls) {
      if (!b.live) continue;
      if (b.x > r + 0.03 && b.x < l - r - 0.03 && b.y > r + 0.03 && b.y < w - r - 0.03) {
        continue;
      }
      for (final c in _cushions) {
        final along = c.axis == 0 ? b.x : b.y;
        if (along < c.lo || along > c.hi) continue;
        final across = c.axis == 0 ? b.y : b.x;
        final depth = (across - c.at) * c.side;
        if (depth >= r) continue;
        final vn = (c.axis == 0 ? b.vy : b.vx) * c.side;
        if (vn < 0) {
          _bounce(b, c.axis == 0 ? 0.0 : c.side * 1.0, c.axis == 0 ? c.side * 1.0 : 0.0,
              vn, Cloth.cushionBounce);
        }
        final push = r - depth;
        if (c.axis == 0) {
          b.y += c.side * push;
        } else {
          b.x += c.side * push;
        }
      }
      for (final (tx, ty) in _tips) {
        final dx = b.x - tx, dy = b.y - ty;
        final d2 = dx * dx + dy * dy;
        if (d2 >= r * r) continue;
        final d = sqrt(d2);
        if (d < 1e-9) continue;
        final nx = dx / d, ny = dy / d;
        final vn = b.vx * nx + b.vy * ny;
        if (vn < 0) _bounce(b, nx, ny, vn, Cloth.jawBounce);
        b.x = tx + nx * r;
        b.y = ty + ny * r;
      }
    }
  }

  /// Rebounds [b] off a face whose normal (pointing into the table) is
  /// ([nx], [ny]). Side spin grips the cushion and bends the rebound.
  void _bounce(Ball b, double nx, double ny, double vn, double e) {
    // Fast balls lose more to the cushion than slow ones.
    final bounce = max(0.5, e - 0.012 * (-vn));
    final jn = -(1 + bounce) * vn;
    b.vx += jn * nx;
    b.vy += jn * ny;
    final tx = -ny, ty = nx;
    final ut = b.vx * tx + b.vy * ty - ballRadius * b.wz;
    final jt = (-ut / 3.5).clamp(-Cloth.cushionGrip * jn, Cloth.cushionGrip * jn);
    b.vx += jt * tx;
    b.vy += jt * ty;
    b.wz -= 2.5 * jt / ballRadius;
    events?.add(SimEvent(time, EventKind.cushion, b.id, -1, -vn));
  }

  /// Balls whose centres have crossed a pocket's mouth drop out of play; any
  /// that have somehow left the cloth altogether are lost.
  void _drops(bool last) {
    final l = spec.length, w = spec.width;
    for (final b in balls) {
      if (!b.live) continue;
      final p = spec.pocketAt(b.x, b.y);
      if (p >= 0) {
        b.pocket = p;
        final (px, py) = spec.pockets[p];
        b.x = px;
        b.y = py;
        final s = b.speed;
        b.stop();
        events?.add(SimEvent(time, EventKind.pocket, b.id, p, s));
      } else if (last && (b.x < -0.3 || b.x > l + 0.3 || b.y < -0.3 || b.y > w + 0.3)) {
        b.pocket = 6;
        b.stop();
        events?.add(SimEvent(time, EventKind.off, b.id, -1, 0));
      }
    }
  }
}
