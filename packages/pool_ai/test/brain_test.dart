
import 'package:pool_ai/pool_ai.dart';
import 'package:pool_core/pool_core.dart';
import 'package:test/test.dart';

const spec = TableSpec();

/// One game, two CPUs, up to [limit] shots. Returns the winner or -1.
int play(Skill a, Skill b, int seed, {int limit = 300, Variant v = Variant.eight}) {
  final g = PoolGame(spec, v, seed: seed);
  final brains = [Brain(a, seed: seed), Brain(b, seed: seed + 1)];
  for (var n = 0; n < limit && g.winner < 0; n++) {
    final d = brains[g.turn].decide(g);
    if (d.place != null) g.placeCue(d.place!.$1, d.place!.$2);
    g.shoot(d.shot, call: d.call);
  }
  return g.winner;
}

void main() {
  test('a CPU breaks, and is never asked for the impossible', () {
    for (var s = 0; s < 6; s++) {
      final g = PoolGame(spec, Variant.eight, seed: s);
      final brain = Brain(skillFor('hard', s), seed: s);
      final d = brain.decide(g);
      expect(d.place, isNotNull);
      expect(g.canPlace(d.place!.$1, d.place!.$2), isTrue);
      g.placeCue(d.place!.$1, d.place!.$2);
      expect(d.shot.power, greaterThan(0.8));
      g.shoot(d.shot);
    }
  });

  test('a good player pots a simple shot', () {
    var made = 0;
    for (var s = 0; s < 20; s++) {
      final g = PoolGame(spec, Variant.nine, seed: s);
      g.breaking = false;
      g.inHand = false;
      for (final b in g.balls) {
        if (b.id == 0) {
          b
            ..x = 1.2 + s * .01
            ..y = 0.7;
        } else if (b.id == 1) {
          b
            ..x = 0.8
            ..y = 0.9;
        } else {
          b.pocket = 0;
        }
      }
      final brain = Brain(const Skill(aim: 0.1, power: 0.01, care: 60, mistakes: 0), seed: s);
      final d = brain.decide(g);
      final o = g.copy().shoot(d.shot);
      if (o.potted.contains(1)) made++;
    }
    expect(made, greaterThanOrEqualTo(18));
  });

  test('stronger CPUs beat weaker ones over a handful of games', () {
    var strongWins = 0, played = 0;
    for (var s = 0; s < 8; s++) {
      final strongFirst = s.isEven;
      final w = strongFirst
          ? play(skillFor('hard', s), skillFor('easy', s), s)
          : play(skillFor('easy', s), skillFor('hard', s), s);
      if (w < 0) continue;
      played++;
      if (w == (strongFirst ? 0 : 1)) strongWins++;
    }
    expect(played, greaterThanOrEqualTo(5), reason: 'games finish');
    expect(strongWins / played, greaterThan(0.7));
  });

  test('games between CPUs end, in both rules', () {
    final w = [for (var s = 0; s < 3; s++) play(skillFor('medium', s), skillFor('medium', s + 9), s + 40, v: s.isEven ? Variant.eight : Variant.nine)];
    expect(w.where((x) => x >= 0).length, greaterThanOrEqualTo(2), reason: '$w');
  });

  test('ball in hand puts the cue ball somewhere legal with a shot on', () {
    final g = PoolGame(spec, Variant.eight, seed: 5);
    g.placeCue(.5, .6);
    g.shoot(const Shot(0, 1));
    g.inHand = true;
    g.behindLine = false;
    g.groups = [Group.solids, Group.stripes];
    final d = Brain(skillFor('expert', 1), seed: 1).decide(g);
    expect(d.place, isNotNull);
    expect(g.canPlace(d.place!.$1, d.place!.$2), isTrue);
    expect(d.shot.power, inInclusiveRange(0.03, 1.0));
    expect(d.shot.angle.isFinite, isTrue);
  });
}
