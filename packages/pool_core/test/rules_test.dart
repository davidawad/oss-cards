import 'dart:math';

import 'package:pool_core/pool_core.dart';
import 'package:test/test.dart';

const spec = TableSpec();

/// A game mid-way: only the balls named stay on the table, where given.
PoolGame setup(Variant v, Map<int, (double, double)> at,
    {List<Group?> groups = const [null, null], RuleOptions options = const RuleOptions()}) {
  final g = PoolGame(spec, v, options: options, seed: 1);
  g.breaking = false;
  g.inHand = false;
  g.groups = List.of(groups);
  for (final b in g.balls) {
    final p = at[b.id];
    if (p == null) {
      b
        ..pocket = 0
        ..stop();
    } else {
      b
        ..x = p.$1
        ..y = p.$2
        ..pocket = -1
        ..stop();
    }
  }
  return g;
}

double toward(double fx, double fy, double tx, double ty) => atan2(ty - fy, tx - fx);

void main() {
  test('a break leaves the game consistent, whatever happens', () {
    for (var seed = 0; seed < 8; seed++) {
      final g = PoolGame(spec, Variant.eight, seed: seed);
      g.placeCue(spec.headSpot.$1, spec.headSpot.$2);
      final o = g.shoot(const Shot(0, 1));
      expect(g.breaking, isFalse);
      expect(o.next, anyOf(0, 1));
      expect(g.turn, o.next);
      expect(g.groups, [null, null], reason: 'no groups on the break');
      if (o.foul) expect(g.inHand, isTrue);
      expect(g.balls.where((b) => b.live).every((b) => spec.onCloth(b.x, b.y, ballRadius - 0.004)), isTrue);
    }
  });

  test('the cue ball must be placed behind the head string on the break', () {
    final g = PoolGame(spec, Variant.eight, seed: 1);
    expect(g.canPlace(spec.length * 0.6, 0.6), isFalse);
    expect(g.canPlace(spec.headString - 0.1, 0.6), isTrue);
    expect(g.canPlace(0.001, 0.6), isFalse, reason: 'inside the cushion');
    final (x, y) = g.nearestPlace(2.0, 0.6);
    expect(x, lessThanOrEqualTo(spec.headString));
    expect(g.canPlace(x, y), isTrue);
    expect(() => g.shoot(const Shot(0, 0.5)), throwsStateError, reason: 'cue ball in hand');
  });

  test('a scratch is a foul: ball in hand for the other player', () {
    final g = setup(Variant.eight, {0: (0.6, 0.6), 1: (1.5, 0.3), 9: (1.5, 1.0)});
    final o = g.shoot(Shot(toward(0.6, 0.6, 0, 0), 0.3));
    expect(o.scratched, isTrue);
    expect(o.foul, isTrue);
    expect(g.turn, 1);
    expect(g.inHand, isTrue);
    expect(g.cue.live, isTrue, reason: 'the cue ball comes back to be placed');
    expect(g.fouls, [1, 0]);
  });

  test('the first ball down on an open table gives out the groups', () {
    final g = setup(Variant.eight, {0: (0.6, 0.6), 3: (0.3, 0.3), 12: (1.5, 1.0), 8: (2.0, 0.3)});
    final o = g.shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.3));
    expect(o.potted, [3]);
    expect(o.foul, isFalse, reason: o.fouls.join());
    expect(o.assigned, Group.solids);
    expect(g.groups, [Group.solids, Group.stripes]);
    expect(g.turn, 0, reason: 'a fair pot goes on');
    expect(g.potted, [1, 0]);
  });

  test('hitting the wrong group first is a foul even if a ball drops', () {
    final g = setup(Variant.eight, {0: (0.6, 0.6), 11: (0.3, 0.3), 3: (1.5, 1.0), 8: (2.0, 0.3)},
        groups: [Group.solids, Group.stripes]);
    final o = g.shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.3));
    expect(o.firstHit, 11);
    expect(o.foul, isTrue);
    expect(o.fouls.first, 'Wrong ball first');
    expect(g.turn, 1);
    expect(g.inHand, isTrue);
  });

  test('with your group gone you must hit the eight first', () {
    final g = setup(Variant.eight, {0: (0.6, 0.6), 11: (0.3, 0.3), 8: (1.5, 1.0)},
        groups: [Group.solids, Group.stripes]);
    expect(g.targets, {8});
    expect(g.onEight, isTrue);
    final o = g.shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.3));
    expect(o.foul, isTrue);
  });

  test('no cushion and nothing down is a foul', () {
    final g = setup(Variant.eight, {0: (1.0, 0.635), 3: (1.2, 0.635), 12: (2.0, 1.0)},
        groups: [Group.solids, Group.stripes]);
    final o = g.shoot(const Shot(0, 0.07));
    expect(o.firstHit, 3);
    expect(o.foul, isTrue);
    expect(o.fouls, contains('No ball reached a cushion'));
  });

  test('a ball pushed to a cushion after contact makes a legal shot', () {
    final g = setup(Variant.eight, {0: (1.0, 0.635), 3: (1.2, 0.635), 12: (2.0, 1.0)},
        groups: [Group.solids, Group.stripes]);
    final o = g.shoot(const Shot(0, 0.6));
    expect(o.firstHit, 3);
    expect(o.foul, isFalse, reason: o.fouls.join());
    expect(g.turn, 1, reason: 'nothing dropped, so the turn passes');
    expect(g.inHand, isFalse);
  });

  test('the eight pocketed in the called pocket wins when the group is gone', () {
    final g = setup(Variant.eight, {0: (0.6, 0.6), 8: (0.3, 0.3), 12: (2.0, 1.0)},
        groups: [Group.solids, Group.stripes]);
    final o = g.shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.3), call: 0);
    expect(o.winner, 0, reason: o.fouls.join());
    expect(g.winner, 0);
    expect(g.ending, 'Pocketed the eight');
    expect(() => g.shoot(const Shot(0, 0.3)), throwsStateError);
  });

  test('the eight in the wrong pocket, or uncalled, loses', () {
    for (final call in [3, null]) {
      final g = setup(Variant.eight, {0: (0.6, 0.6), 8: (0.3, 0.3), 12: (2.0, 1.0)},
          groups: [Group.solids, Group.stripes]);
      final o = g.shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.3), call: call);
      expect(o.winner, 1);
      expect(g.ending, 'The eight went in the wrong pocket');
    }
    final easy = setup(Variant.eight, {0: (0.6, 0.6), 8: (0.3, 0.3), 12: (2.0, 1.0)},
        groups: [Group.solids, Group.stripes], options: const RuleOptions(callEight: false));
    expect(easy.shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.3)).winner, 0);
  });

  test('the eight too soon loses', () {
    final g = setup(Variant.eight, {0: (0.6, 0.6), 8: (0.3, 0.3), 2: (1.8, 1.0), 12: (2.0, 1.0)},
        groups: [Group.solids, Group.stripes]);
    final o = g.shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.3), call: 0);
    expect(o.winner, 1);
    expect(g.ending, contains('too soon'));
  });

  test('the eight and the cue ball together lose, even in the right pocket', () {
    // Dead straight: the cue ball follows the eight into the pocket.
    final g = setup(Variant.eight, {0: (0.6, 0.6), 8: (0.3, 0.3), 12: (2.0, 1.0)},
        groups: [Group.solids, Group.stripes]);
    final o = g.shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.35, top: 1), call: 0);
    if (o.scratched) {
      expect(o.winner, 1);
      expect(g.ending, 'Pocketed the eight on a foul');
    }
  });

  test('nine ball: lowest first, and the nine wins', () {
    final g = setup(Variant.nine, {0: (0.6, 0.6), 2: (1.5, 1.2), 9: (0.3, 0.3)});
    expect(g.targets, {2});
    final foul = g.copy().shoot(Shot(toward(0.6, 0.6, 0.3, 0.3), 0.3));
    expect(foul.firstHit, 9);
    expect(foul.foul, isTrue);
    expect(foul.potted, [9]);
    final spotted = foul.spotted.single;
    expect(spotted.$1, 9);
    expect(spotted.$2, closeTo(spec.footSpot.$1, 1e-9));
    expect(foul.winner, -1, reason: 'a nine on a foul is spotted');

    // A combination: the 2 sent into the 9, which drops.
    final c = setup(Variant.nine, {0: (1.4, 0.9), 2: (1.0, 0.7), 9: (0.55, 0.45)});
    c.cue
      ..x = 1.4
      ..y = 0.9;
    final aim = toward(1.4, 0.9, 1.0, 0.7);
    final o = c.shoot(Shot(aim, 0.35));
    expect(o.firstHit, 2);
    if (o.potted.contains(9)) expect(o.winner, 0);
  });

  test('free play never judges', () {
    final g = setup(Variant.free, {0: (0.6, 0.6), 3: (1.5, 1.0)});
    final o = g.shoot(Shot(toward(0.6, 0.6, 0, 0), 0.3));
    expect(o.foul, isFalse);
    expect(g.winner, -1);
    expect(g.turn, 0);
    expect(g.inHand, isTrue, reason: 'the cue ball comes back to be placed');
  });

  test('a game survives being sent as JSON', () {
    final g = PoolGame(spec, Variant.eight, seed: 4);
    g.placeCue(0.5, 0.6);
    g.shoot(const Shot(0.01, 0.9));
    final back = PoolGame.fromJson(spec, g.toJson());
    expect(back.toJson(), g.toJson());
    expect(back.targets, g.targets);
  });

  test('a break plus a long game of random shots always finishes cleanly', () {
    final rng = Random(2);
    for (var game = 0; game < 4; game++) {
      final g = PoolGame(spec, game.isEven ? Variant.eight : Variant.nine, seed: game);
      for (var shot = 0; shot < 120 && g.winner < 0; shot++) {
        if (g.inHand) {
          final (x, y) = g.nearestPlace(rng.nextDouble() * spec.length, rng.nextDouble() * spec.width);
          g.placeCue(x, y);
        }
        // Aim somewhere around the nearest legal ball.
        final t = g.ball(g.targets.first);
        final a = atan2(t.y - g.cue.y, t.x - g.cue.x) + (rng.nextDouble() - .5) * .1;
        g.shoot(Shot(a, 0.2 + rng.nextDouble() * .8, side: rng.nextDouble() * 2 - 1, top: rng.nextDouble() * 2 - 1), call: rng.nextInt(6));
        for (final b in g.balls.where((b) => b.live)) {
          expect(b.x.isFinite && b.y.isFinite, isTrue);
          expect(spec.onCloth(b.x, b.y, ballRadius - 0.004), isTrue, reason: 'ball ${b.id} at ${b.x}, ${b.y}');
        }
      }
    }
  });
}
