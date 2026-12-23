import 'package:figgie_core/figgie_core.dart';

import 'odds.dart';

/// One suit in the study panel.
class SuitStudy {
  const SuitStudy(this.goal, this.buy, this.sell, this.lead);

  /// Chance this suit is the goal.
  final double goal;

  /// What one more card would add, and what one fewer would cost, if trading
  /// stopped right after. [sell] is null when none are held.
  final double buy;
  final double? sell;

  /// Chance of holding the most of it now, alone or tied, if it is the goal.
  final double lead;
  Map<String, Object?> toJson() =>
      {'goalChance': goal, 'buyWorth': buy, 'sellCosts': sell, 'leadChance': lead};
}

/// Exact card counting for one seat. Not a strategy: Figgie has no known
/// solution. The odds use only the cards dealt to this seat and what trades
/// and offers prove; the values assume trading stops after this card.
class Study {
  const Study(this.suits, this.decks, this.standing);
  final List<SuitStudy> suits;
  final List<double> decks;

  /// Expected payout from the pot if trading stopped now.
  final double standing;

  static const note =
      'Exact odds from your cards and what trades and offers prove. '
      'Values assume trading stops after this card. '
      'What prices hint at, and what players have not offered, is left out.';

  factory Study.of(RoundView v) {
    if (v.me < 0) throw ArgumentError('a spectator has no cards to count');
    final decks = deckOdds(Facts.of(v));
    final goal = goalOdds(decks);
    final w = Worth(v, decks, exact: true);
    return Study([
      for (var s = 0; s < 4; s++)
        SuitStudy(
          goal[s],
          w.buy(s, seat: v.offers[s]?.seat == v.me ? -1 : v.offers[s]?.seat ?? -1),
          v.hand[s] == 0
              ? null
              : w.sell(s, seat: v.bids[s]?.seat == v.me ? -1 : v.bids[s]?.seat ?? -1),
          _lead(v, decks, s),
        )
    ], decks, [
      for (var s = 0; s < 4; s++) w.hold(s, v.hand[s])
    ].fold(0.0, (a, b) => a + b));
  }

  static double _lead(RoundView v, List<double> decks, int s) {
    var sum = 0.0, all = 0.0;
    for (final (i, d) in allDecks.indexed) {
      if (d.goal != s || decks[i] < 1e-9) continue;
      all += decks[i];
      for (final x in exactSplits(v, i)) {
        if (x.held.every((y) => y <= v.hand[s]) && v.hand[s] > 0) {
          sum += decks[i] * x.chance;
        }
      }
    }
    return all > 0 ? sum / all : 0;
  }

  Map<String, Object?> toJson() => {
        'note': note,
        'suits': {
          for (var s = 0; s < 4; s++) suitNames[s]: suits[s].toJson(),
        },
        'expectedPayoutNow': standing,
      };
}
