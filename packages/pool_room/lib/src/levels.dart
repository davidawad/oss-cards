import 'package:game_room/game_room.dart';
import 'package:pool_ai/pool_ai.dart';

/// A CPU opponent made up from a number: how well it aims and plays.
Map<String, Object?> madePoolCpu(int seed, String level) {
  final at = levelFor(seed, level);
  final s = skillFor(at, seed);
  double r(double v, int d) => double.parse(v.toStringAsFixed(d));
  return {
    'cpu.aim': r(s.aim, 2),
    'cpu.power': r(s.power, 3),
    'cpu.care': s.care,
    'cpu.position': r(s.position, 2),
    'cpu.english': r(s.english, 2),
    'cpu.safety': r(s.safety, 2),
    'cpu.mistakes': r(s.mistakes, 3),
    'cpu.seconds': r(1.0 + Dice(seed ^ 0x6a11).unit * 1.6, 1),
  };
}
