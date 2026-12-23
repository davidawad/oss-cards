enum Variant {
  holdem('Texas hold\'em', 2),
  shortDeck('Short deck', 2),
  omaha('Omaha', 4),
  omaha5('Five-card Omaha', 5);

  const Variant(this.label, this.holeCards);
  final String label;
  final int holeCards;
  bool get isShort => this == Variant.shortDeck;
  bool get exactlyTwo => holeCards > 2;
  int get lowRank => isShort ? 4 : 0;
  int get deckSize => 52 - lowRank * 4;

  /// Seats the deck can serve with five board cards.
  int get maxSeats => ((deckSize - 5) ~/ holeCards).clamp(2, 10);
}

enum Betting {
  noLimit('No limit'),
  potLimit('Pot limit'),
  fixedLimit('Fixed limit');

  const Betting(this.label);
  final String label;
}

class Rules {
  const Rules({
    this.variant = Variant.holdem,
    this.betting = Betting.noLimit,
    this.smallBlind = 1,
    this.bigBlind = 2,
    this.ante = 0,
    this.straddle = false,
    this.raiseCap = 4,
  });
  final Variant variant;
  final Betting betting;
  final int smallBlind, bigBlind, ante;

  /// The seat after the big blind posts twice the big blind (3+ players).
  final bool straddle;

  /// Fixed limit only: bets and raises allowed per street.
  final int raiseCap;

  Map<String, Object> toJson() => {
        'variant': variant.name,
        'betting': betting.name,
        'smallBlind': smallBlind,
        'bigBlind': bigBlind,
        'ante': ante,
        'straddle': straddle,
        'raiseCap': raiseCap,
      };
  factory Rules.fromJson(Map<String, Object?> j) => Rules(
        variant: Variant.values.byName(j['variant'] as String),
        betting: Betting.values.byName(j['betting'] as String),
        smallBlind: j['smallBlind'] as int,
        bigBlind: j['bigBlind'] as int,
        ante: j['ante'] as int,
        straddle: j['straddle'] as bool,
        raiseCap: j['raiseCap'] as int,
      );
}
