import 'package:game_config/game_config.dart';
import 'package:poker_core/poker_core.dart';
import 'package:table_kit/table_kit.dart';

/// Chips, or big blinds when the player prefers them.
String amount(num chips, Config c, Rules rules) {
  if (c.get<String>('look.units') == 'chips') return commas(chips.round());
  final bb = chips / rules.bigBlind;
  final s = bb.abs() >= 100 ? bb.toStringAsFixed(0) : bb.toStringAsFixed(1);
  return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s} bb';
}
