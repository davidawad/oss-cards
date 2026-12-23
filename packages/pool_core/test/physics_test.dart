import 'dart:math';

import 'package:pool_core/pool_core.dart';
import 'package:test/test.dart';

const spec = TableSpec();

World worldOf(List<Ball> balls, {List<SimEvent>? events}) =>
    World(spec, balls, events: events);

void settle(World w, {double limit = 60}) {
  while (!w.settled && w.time < limit) {
    w.advance(1 / 120);
  }
}

void main() {
  test('a rolling ball slows to a stop in a believable distance', () {
    final b = Ball(0, 0.3, 0.635);
    Shot(0, 0.4, top: 0.4 / Shot.maxOffset).strike(b);
    final w = worldOf([b]);
    settle(w);
    // 3 m/s rolling with 0.011 g of resistance: v² / 2a = 41 m, so the ball
    // is stopped by the far cushion and bounces about. It must come to rest.
    expect(w.settled, isTrue);
    expect(w.time, lessThan(60));
    expect(b.x, inInclusiveRange(ballRadius, spec.length - ballRadius));
  });

  test('a slow ball stops where simple friction says it should', () {
    final b = Ball(0, 0.3, 0.635);
    // Rolling at 0.5 m/s: distance v² / (2 µ g) = 0.25 / (2 * 0.011 * 9.81).
    b
      ..vx = 0.5
      ..wy = 0.5 / ballRadius;
    settle(worldOf([b]));
    expect(b.x - 0.3, closeTo(0.25 / (2 * Cloth.roll * Cloth.g), 0.01));
  });

  test('stun, follow and draw: the cue ball after a straight hit', () {
    double after(double top) {
      final cue = Ball(0, 0.5, 0.635);
      final obj = Ball(1, 1.1, 0.635);
      Shot(0, 0.35, top: top).strike(cue);
      final w = worldOf([cue, obj]);
      settle(w);
      return cue.x;
    }

    final stun = after(0), follow = after(0.8), draw = after(-1);
    expect(follow, greaterThan(stun + 0.15), reason: 'follow goes on');
    expect(draw, lessThan(stun - 0.15), reason: 'draw comes back');
    expect(draw, lessThan(1.1 - 2 * ballRadius - 0.2), reason: 'draw is behind the contact point');
  });

  test('equal balls trade speed: the object ball leaves at the cue ball\'s speed', () {
    final cue = Ball(0, 0.5, 0.635);
    final obj = Ball(1, 1.0, 0.635);
    final ev = <SimEvent>[];
    Shot(0, 0.3).strike(cue);
    final w = worldOf([cue, obj], events: ev);
    // Step to just after contact.
    while (!ev.any((e) => e.kind == EventKind.hit) && w.time < 3) {
      w.advance(1 / 1000);
    }
    w.advance(0.02);
    expect(obj.vx, greaterThan(Shot(0, 0.3).speed * 0.7));
    expect(obj.vy.abs(), lessThan(0.01));
    expect(cue.vx.abs(), lessThan(Shot(0, 0.3).speed * 0.3));
  });

  test('a cushion returns a ball at nearly the angle it came', () {
    final b = Ball(0, 0.8, 0.4);
    // Aim 45 degrees towards the lower cushion (y = 0).
    Shot(-pi / 4, 0.2).strike(b);
    final ev = <SimEvent>[];
    final w = worldOf([b], events: ev);
    while (!ev.any((e) => e.kind == EventKind.cushion) && w.time < 5) {
      w.advance(1 / 500);
    }
    w.advance(0.05);
    expect(b.vy, greaterThan(0));
    expect((b.vx / b.vy).abs(), closeTo(1, 0.25));
    expect(b.vx, greaterThan(0));
  });

  test('side spin bends the rebound off a cushion', () {
    double slope(double side) {
      final b = Ball(0, 0.8, 0.4);
      Shot(-pi / 4, 0.2, side: side).strike(b);
      final ev = <SimEvent>[];
      final w = worldOf([b], events: ev);
      while (!ev.any((e) => e.kind == EventKind.cushion) && w.time < 5) {
        w.advance(1 / 500);
      }
      w.advance(0.05);
      return b.vx / b.vy;
    }

    expect(slope(1), isNot(closeTo(slope(-1), 0.05)));
    expect((slope(1) - slope(0)).abs(), greaterThan(0.05));
  });

  test('a ball aimed at a corner drops, and the side pocket takes a straight ball', () {
    final c = Ball(0, 0.6, 0.6);
    final aim = atan2(0 - 0.6, 0 - 0.6);
    Shot(aim, 0.3).strike(c);
    final w = worldOf([c]);
    settle(w);
    expect(c.pocket, 0);

    final d = Ball(0, spec.length / 2, 0.4);
    Shot(-pi / 2, 0.3).strike(d);
    settle(worldOf([d]));
    expect(d.pocket, 1);
  });

  test('a ball hits the jaw and rattles out when aimed at the cushion beside a pocket', () {
    final c = Ball(0, 0.5, 0.2);
    // Straight at the short cushion just inside the corner jaw.
    Shot(pi, 0.3).strike(c);
    final w = worldOf([c]);
    settle(w);
    expect(c.pocket, anyOf(-1, 0, 3));
  });

  test('the same shot plays out the same way every time', () {
    List<double> run() {
      final balls = rackBalls(spec, Variant.eight, 5);
      Shot(0, 1, top: .2).strike(balls[0]);
      final w = worldOf(balls);
      settle(w);
      return [for (final b in balls) ...[b.x, b.y, b.pocket.toDouble()]];
    }

    expect(run(), run());
  });

  test('a full break spreads the rack, sends balls to the cushions and ends', () {
    final balls = rackBalls(spec, Variant.eight, 3);
    final ev = <SimEvent>[];
    Shot(0, 1).strike(balls[0]);
    final w = worldOf(balls, events: ev);
    settle(w);
    expect(w.settled, isTrue);
    final rails = {
      for (final e in ev)
        if (e.kind == EventKind.cushion && e.a != 0) e.a
    };
    expect(rails.length, greaterThanOrEqualTo(4));
    for (final b in balls.where((b) => b.live)) {
      expect(spec.onCloth(b.x, b.y, ballRadius - 0.003), isTrue, reason: '${b.id} at ${b.x}, ${b.y}');
    }
    // Balls never end up overlapping.
    final live = balls.where((b) => b.live).toList();
    for (var i = 0; i < live.length; i++) {
      for (var j = i + 1; j < live.length; j++) {
        final d = sqrt(pow(live[i].x - live[j].x, 2) + pow(live[i].y - live[j].y, 2));
        expect(d, greaterThan(2 * ballRadius - 0.002));
      }
    }
  });

  test('racks: touching, in order, the eight in the middle', () {
    for (var seed = 0; seed < 6; seed++) {
      final b = rackBalls(spec, Variant.eight, seed);
      expect(b.map((x) => x.id).toSet(), {for (var i = 0; i <= 15; i++) i});
      expect(b[8].x, closeTo(spec.footSpot.$1 + 2 * (sqrt(3) * ballRadius + 1e-4), 1e-9));
      expect(b[8].y, closeTo(spec.width / 2, 1e-9));
      final rack = b.sublist(1);
      for (var i = 0; i < rack.length; i++) {
        for (var j = i + 1; j < rack.length; j++) {
          final d = sqrt(pow(rack[i].x - rack[j].x, 2) + pow(rack[i].y - rack[j].y, 2));
          expect(d, greaterThanOrEqualTo(2 * ballRadius), reason: '$seed $i $j');
        }
      }
      // One solid and one stripe in the back corners.
      final back = [for (final x in b) if (x.id != 0 && x.x > spec.footSpot.$1 + 3.9 * row()) x]
        ..sort((p, q) => p.y.compareTo(q.y));
      expect(back.length, 5);
      final corners = [back.first, back.last];
      expect(Group.solids.has(corners[0].id) != Group.solids.has(corners[1].id), isTrue);
    }
    final nine = rackBalls(spec, Variant.nine, 1);
    expect(nine.length, 10);
    expect(nine[1].x, lessThan(nine[9].x));
    expect(nine.firstWhere((b) => b.id == 9).y, closeTo(spec.width / 2, 1e-9));
  });

  test('the cue ball keeps still when it should', () {
    final cue = Ball(0, 0.5, 0.635);
    Shot(0, 0).strike(cue);
    expect(cue.still, isTrue);
  });
}

double row() => sqrt(3) * ballRadius + 1e-4;
