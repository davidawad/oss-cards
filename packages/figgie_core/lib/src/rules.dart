import 'deck.dart';

/// The money and size of one round. The official game is 4 or 5 players, a
/// pot of 200, and 10 for each goal card.
class RoundRules {
  const RoundRules({
    this.players = 4,
    int pot = 200,
    int cardPay = 10,
    this.maxPrice = 999,
  })  : assert(players == 4 || players == 5),
        ante = pot ~/ players,
        _cardPay = cardPay;

  final int players;

  /// What each player puts in. The pot is this times the players, so it is
  /// always whole.
  final int ante;
  final int _cardPay;

  /// A sanity limit on quotes; the official rules have none.
  final int maxPrice;

  int get pot => ante * players;
  int get handSize => deckSize ~/ players;

  /// Paid per goal card, held down so ten goal cards never exceed the pot.
  int get cardPay => _cardPay * 10 <= pot ? _cardPay : pot ~/ 10;

  /// What is left of the pot for whoever holds the most goal cards.
  int bonus(Deck d) => pot - cardPay * d.count(d.goal);

  Map<String, Object> toJson() => {
        'players': players,
        'pot': pot,
        'cardPay': cardPay,
        'maxPrice': maxPrice,
      };
  factory RoundRules.fromJson(Map<String, Object?> j) => RoundRules(
        players: j['players'] as int,
        pot: j['pot'] as int,
        cardPay: j['cardPay'] as int,
        maxPrice: j['maxPrice'] as int,
      );
}
