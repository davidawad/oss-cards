import 'dart:math';

import 'package:pool_core/pool_core.dart';

/// How a CPU plays: how well it aims, how much it thinks, what it values.
class Skill {
  const Skill({
    this.aim = 0.5,
    this.power = 0.05,
    this.care = 40,
    this.position = 0.7,
    this.english = 0.5,
    this.safety = 0.5,
    this.mistakes = 0.02,
  });

  /// Aim error, in degrees (one standard deviation), and power error as a
  /// share of the stroke.
  final double aim, power;

  /// How many shots it weighs up before choosing.
  final int care;

  /// How much it plays for the next shot, 0 to 1, and how freely it uses
  /// spin to do so.
  final double position, english;

  /// How readily it plays safe over taking on a hard shot.
  final double safety;

  /// Chance of throwing a shot away.
  final double mistakes;

  Skill copy(
          {double? aim,
          double? power,
          int? care,
          double? position,
          double? english,
          double? safety,
          double? mistakes}) =>
      Skill(
          aim: aim ?? this.aim,
          power: power ?? this.power,
          care: care ?? this.care,
          position: position ?? this.position,
          english: english ?? this.english,
          safety: safety ?? this.safety,
          mistakes: mistakes ?? this.mistakes);
}

/// What a CPU has decided to do.
class Decision {
  const Decision(this.shot, {this.call, this.place});
  final Shot shot;

  /// The pocket named for the eight.
  final int? call;

  /// Where the cue ball goes first, when it is in hand.
  final (double, double)? place;
}

class _Cand {
  _Cand(this.shot, this.call, this.score);
  final Shot shot;
  final int? call;
  double score;
}

/// Looks at the table and picks a shot. It works by trying shots out on a copy
/// of the game, so it follows the rules it is judged by.
class Brain {
  Brain(this.skill, {int seed = 0}) : _rng = Random(seed);
  final Skill skill;
  final Random _rng;

  double _gauss() {
    final u = 1 - _rng.nextDouble(), v = _rng.nextDouble();
    return sqrt(-2 * log(u)) * cos(2 * pi * v);
  }

  Decision decide(PoolGame g) {
    var game = g;
    (double, double)? place;
    if (g.inHand) {
      place = _placement(g);
      game = g.copy()..placeCue(place.$1, place.$2);
    }
    if (game.breaking) return Decision(_breakShot(game), place: place);
    final pick = _choose(game);
    return Decision(pick.shot, call: pick.call, place: place);
  }

  /// Applies the CPU's own clumsiness to a shot it has chosen.
  Shot _fumble(Shot s) {
    if (_rng.nextDouble() < skill.mistakes) {
      return Shot(s.angle + (_rng.nextDouble() - .5) * 0.6,
          (s.power * (0.4 + _rng.nextDouble())).clamp(0.05, 1.0),
          side: s.side, top: s.top);
    }
    final da = _gauss() * skill.aim * pi / 180;
    final dp = _gauss() * skill.power;
    return Shot(s.angle + da, (s.power + dp * s.power).clamp(0.04, 1.0),
        side: s.side, top: s.top, boost: s.boost);
  }

  Shot _breakShot(PoolGame g) {
    // Aim at the head ball, from wherever the cue ball is.
    final apex = g.onTable
        .reduce((a, b) => (a.x - g.cue.x).abs() < (b.x - g.cue.x).abs() ? a : b);
    final a = atan2(apex.y - g.cue.y, apex.x - g.cue.x);
    return _fumble(Shot(a, 0.88 + 0.12 * (1 - skill.aim / 3).clamp(0.0, 1.0),
        top: 0.1));
  }

  // ---- candidate shots ---------------------------------------------------

  /// Where each pocket is aimed at: a little inside the mouth.
  (double, double) _mouth(TableSpec spec, int p) {
    final (px, py) = spec.pockets[p];
    final side = p == 1 || p == 4;
    if (side) return (px, py + (py == 0 ? 0.015 : -0.015));
    final ix = px == 0 ? 1.0 : -1.0, iy = py == 0 ? 1.0 : -1.0;
    return (px + ix * 0.035, py + iy * 0.035);
  }

  bool _clear(PoolGame g, double x1, double y1, double x2, double y2,
      {Set<int> skip = const {}}) {
    final dx = x2 - x1, dy = y2 - y1;
    final len2 = dx * dx + dy * dy;
    if (len2 < 1e-12) return true;
    for (final b in g.balls) {
      if (!b.live || skip.contains(b.id)) continue;
      final t = (((b.x - x1) * dx + (b.y - y1) * dy) / len2).clamp(0.0, 1.0);
      final cx = x1 + dx * t - b.x, cy = y1 + dy * t - b.y;
      if (cx * cx + cy * cy < (2 * ballRadius * 0.97) * (2 * ballRadius * 0.97)) {
        return false;
      }
    }
    return true;
  }

  /// Every straight-in or cut shot at a legal ball that looks makeable, with
  /// a rough score for how hard it is.
  List<(Ball, int, double, double)> _openShots(PoolGame g) {
    final out = <(Ball, int, double, double)>[];
    final cue = g.cue;
    for (final id in g.targets) {
      final t = g.ball(id);
      for (var p = 0; p < 6; p++) {
        final (mx, my) = _mouth(g.spec, p);
        final tx = mx - t.x, ty = my - t.y;
        final tl = sqrt(tx * tx + ty * ty);
        if (tl < 1e-6) continue;
        final ux = tx / tl, uy = ty / tl;
        // Where the cue ball has to be to send the ball that way.
        final gx = t.x - ux * 2 * ballRadius, gy = t.y - uy * 2 * ballRadius;
        if (!g.spec.onCloth(gx, gy, ballRadius * 0.5)) continue;
        final cx = gx - cue.x, cy = gy - cue.y;
        final cl = sqrt(cx * cx + cy * cy);
        if (cl < 1e-6) continue;
        final cos0 = (cx * ux + cy * uy) / cl;
        if (cos0 < 0.2) continue;
        if (!_clear(g, cue.x, cue.y, gx, gy, skip: {cueBall, id})) continue;
        if (!_clear(g, t.x, t.y, mx, my, skip: {id, cueBall})) continue;
        // Harder with distance and with a thinner cut.
        final difficulty = (cl + tl) * (1 + 3 * (1 - cos0)) + 0.4 * (1 - cos0) / max(cos0, .2);
        out.add((t, p, atan2(cy, cx), difficulty));
      }
    }
    out.sort((a, b) => a.$4.compareTo(b.$4));
    return out;
  }

  /// How easy the best shot on the table is, 0 to 1, from geometry alone.
  double _ease(PoolGame g) {
    var best = 0.0;
    for (final (_, _, _, d) in _openShots(g)) {
      best = max(best, 1 / (1 + d * 1.4));
    }
    return best;
  }

  /// A power that should get the object ball to the pocket.
  double _power(PoolGame g, Ball t, int p, double ghostDist) {
    final (mx, my) = _mouth(g.spec, p);
    final d = sqrt(pow(mx - t.x, 2) + pow(my - t.y, 2));
    final vObj = sqrt(2 * 0.11 * d) + 0.45;
    final v = vObj / 0.9 + 0.12 * ghostDist + 0.25;
    return (v / Shot.hardest).clamp(0.06, 1.0);
  }

  _Cand _choose(PoolGame g) {
    final shots = _openShots(g);
    final cands = <_Cand>[];
    final limit = min(shots.length, skill.care.clamp(1, 60));
    for (var i = 0; i < limit; i++) {
      final (t, p, angle, _) = shots[i];
      final eight = g.onEight && t.id == 8 && g.options.callEight;
      final base = _power(g, t, p, 0.6);
      final spins = <(double, double)>[(0, 0)];
      if (skill.position > 0.2) spins.addAll([(0, 0.55), (0, -0.55)]);
      if (skill.english > 0.4) spins.addAll([(0.4, 0), (-0.4, 0)]);
      for (final (side, top) in spins) {
        for (final m in const [0.85, 1.0, 1.25]) {
          final s = Shot(angle, (base * m).clamp(0.05, 1.0), side: side, top: top);
          final c = _evaluate(g, s, eight ? p : null);
          if (c != null) cands.add(c);
        }
      }
    }
    cands.sort((a, b) => b.score.compareTo(a.score));
    final good = cands.where((c) => c.score > 20).toList();
    final needSafe = good.isEmpty ||
        (good.first.score < 60 && _rng.nextDouble() < skill.safety * 0.7);
    if (!needSafe) return _pickFrom(good);
    final safe = _safety(g);
    if (safe != null && (good.isEmpty || safe.score > good.first.score)) return safe;
    if (good.isNotEmpty) return _pickFrom(good);
    // Nothing sensible: hit the nearest legal ball and hope.
    return _anything(g);
  }

  /// Easy players do not always find the best of what they see.
  _Cand _pickFrom(List<_Cand> cands) {
    final n = max(1, (cands.length * (1.2 - skill.position)).round());
    final pool = cands.take(min(n, cands.length)).toList();
    final i = skill.care >= 40 ? 0 : _rng.nextInt(min(pool.length, 3));
    final c = pool[i];
    return _Cand(_fumble(c.shot), c.call, c.score);
  }

  /// Plays [s] on a copy and scores what comes of it.
  _Cand? _evaluate(PoolGame g, Shot s, int? call) {
    final c = g.copy();
    final me = c.turn;
    final o = c.shoot(s, call: call);
    var score = 0.0;
    if (c.winner == me) return _Cand(s, call, 10000);
    if (c.winner >= 0) return _Cand(s, call, -10000);
    if (o.foul) return _Cand(s, call, -500 - (o.scratched ? 100 : 0));
    final mine = [for (final n in o.potted) if (g.targets.contains(n) || n == 9) n];
    if (mine.isEmpty) return null; // Not a shot that pots anything of ours.
    score += 100 + 12 * mine.length;
    if (c.turn == me) {
      // Still at the table: how good is what is left.
      if (skill.position > 0) score += 60 * skill.position * _ease(c);
    } else {
      score -= 80;
    }
    // Do not leave the cue ball where it can drop next.
    return _Cand(s, call, score);
  }

  /// A quiet shot that hits a legal ball, and leaves little for the opponent.
  _Cand? _safety(PoolGame g) {
    _Cand? best;
    final tries = min(g.targets.length, 6);
    final ids = g.targets.take(tries).toList();
    for (final id in ids) {
      final t = g.ball(id);
      final a0 = atan2(t.y - g.cue.y, t.x - g.cue.x);
      for (final da in const [-0.08, 0.0, 0.08]) {
        for (final pw in const [0.22, 0.32, 0.45, 0.6]) {
          final s = Shot(a0 + da, pw, top: -0.2);
          final c = g.copy();
          final me = c.turn;
          final o = c.shoot(s);
          if (o.foul || c.winner >= 0) continue;
          var score = -40.0;
          if (c.turn == me) {
            score = 40 + 30 * _ease(c);
          } else {
            score -= 100 * _ease(c);
          }
          if (best == null || score > best.score) best = _Cand(s, null, score);
        }
      }
    }
    if (best == null) return null;
    return _Cand(_fumble(best.shot), null, best.score);
  }

  _Cand _anything(PoolGame g) {
    final ids = g.targets.toList();
    final t = g.ball(ids[_rng.nextInt(ids.length)]);
    final a = atan2(t.y - g.cue.y, t.x - g.cue.x);
    return _Cand(_fumble(Shot(a, 0.4)), null, -100);
  }

  /// Where to put the cue ball: somewhere that leaves an easy shot.
  (double, double) _placement(PoolGame g) {
    final spec = g.spec;
    if (g.breaking) {
      final y = spec.width * (0.35 + 0.3 * _rng.nextDouble());
      return g.nearestPlace(spec.headString - 0.12, y);
    }
    final spots = <(double, double)>[];
    final probe = g.copy();
    for (final id in g.targets) {
      final t = g.ball(id);
      for (var p = 0; p < 6; p++) {
        final (mx, my) = _mouth(spec, p);
        final dx = mx - t.x, dy = my - t.y;
        final l = sqrt(dx * dx + dy * dy);
        if (l < 1e-6) continue;
        for (final back in const [0.3, 0.5, 0.8]) {
          final x = t.x - dx / l * (2 * ballRadius + back);
          final y = t.y - dy / l * (2 * ballRadius + back);
          if (g.canPlace(x, y)) spots.add((x, y));
        }
      }
    }
    for (var i = 0; i < 12; i++) {
      final (x, y) = g.nearestPlace(_rng.nextDouble() * spec.length, _rng.nextDouble() * spec.width);
      spots.add((x, y));
    }
    (double, double)? best;
    var bestEase = -1.0;
    final n = skill.care >= 40 ? spots.length : max(3, skill.care);
    spots.shuffle(_rng);
    for (final (x, y) in spots.take(n)) {
      probe.cue
        ..x = x
        ..y = y;
      final e = _ease(probe);
      if (e > bestEase) {
        bestEase = e;
        best = (x, y);
      }
    }
    return best ?? g.nearestPlace(spec.headSpot.$1, spec.headSpot.$2);
  }
}

/// A CPU's skill from a level name, with a little variety by [seed].
Skill skillFor(String level, int seed) => skillForLevel(level, seed);

Skill skillForLevel(String level, int seed) {
  final r = Random(seed ^ 0x5a17);
  double j(double a, double b) => a + r.nextDouble() * (b - a);
  return switch (level) {
    'easy' => Skill(aim: j(2.0, 3.0), power: j(.12, .2), care: 4, position: 0, english: 0, safety: .1, mistakes: j(.08, .16)),
    'medium' => Skill(aim: j(.9, 1.4), power: j(.06, .1), care: 14, position: j(.2, .5), english: .2, safety: .35, mistakes: j(.02, .06)),
    'hard' => Skill(aim: j(.35, .6), power: j(.03, .05), care: 40, position: j(.6, .85), english: .6, safety: .5, mistakes: j(0, .02)),
    _ => Skill(aim: j(.1, .2), power: .015, care: 60, position: 1, english: 1, safety: .6, mistakes: 0),
  };
}
