// Written by bin/gen_hand_odds.dart. Do not edit.
import 'package:poker_core/poker_core.dart';

/// Deals ending in each [HandClass], worst first, with the best five by
/// the river. Hold'em and short deck are every possible deal; Omaha is
/// 24000000 random deals.
const handCounts = <Variant, List<int>>{
  Variant.holdem: [23294460, 58627800, 31433400, 6461620, 6180020, 4047644, 3473184, 224848, 41584],
  Variant.shortDeck: [233100, 2316600, 3157056, 607200, 1169940, 175560, 633024, 44640, 10560],
  Variant.omaha: [718160, 6348787, 8846496, 2106286, 2706269, 1612711, 1524951, 115086, 21254],
  Variant.omaha5: [187159, 4000823, 9025977, 2319301, 3657344, 2307600, 2294682, 171967, 35147],
};
