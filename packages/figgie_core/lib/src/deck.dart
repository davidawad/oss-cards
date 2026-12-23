import 'dart:math';

import 'package:cards/cards.dart';

/// Suits are numbered as in `cards`: clubs, diamonds, hearts, spades.
const suitNames = ['clubs', 'diamonds', 'hearts', 'spades'];

/// The other suit of the same colour.
int partnerOf(int suit) => 3 - suit;

/// Reads "spades", "Spade" or "s".
int parseSuit(String text) {
  final t = text.trim().toLowerCase();
  final i = t.length == 1
      ? suitChars.indexOf(t)
      : suitNames.indexWhere((n) => n == t || n == '${t}s');
  if (i < 0) throw FormatException('no suit "$text" (${suitNames.join(', ')})');
  return i;
}

/// One of the twelve possible forty-card decks.
class Deck {
  const Deck._(this.twelve, this.eight);

  /// The suit with twelve cards, and the one with eight. The rest have ten.
  final int twelve, eight;

  /// Pays at the end: the same colour as the twelve-card suit.
  int get goal => partnerOf(twelve);
  int count(int suit) => suit == twelve
      ? 12
      : suit == eight
          ? 8
          : 10;
  List<int> get counts => [for (var s = 0; s < 4; s++) count(s)];
}

const deckSize = 40;

/// All twelve decks, equally likely.
const List<Deck> allDecks = [
  Deck._(0, 1), Deck._(0, 2), Deck._(0, 3), //
  Deck._(1, 0), Deck._(1, 2), Deck._(1, 3), //
  Deck._(2, 0), Deck._(2, 1), Deck._(2, 3), //
  Deck._(3, 0), Deck._(3, 1), Deck._(3, 2),
];

/// Turns counts per suit into real cards. The numbers are only for show: each
/// suit's are drawn at random from all thirteen, so a high one says nothing
/// about how many cards its suit has. Cards are in the order dealt.
List<List<Card>> numberCards(List<List<int>> hands, Random random) {
  final ranks = [
    for (var s = 0; s < 4; s++)
      [for (var r = 0; r < 13; r++) r]..shuffle(random)
  ];
  final next = List.filled(4, 0);
  return [
    for (final h in hands)
      [
        for (var s = 0; s < 4; s++)
          for (var i = 0; i < h[s]; i++) ranks[s][next[s]++] * 4 + s
      ]
  ];
}

/// Deals [deck] evenly. The result is each player's cards per suit.
List<List<int>> dealHands(Deck deck, int players, Random random) {
  final cards = [
    for (var s = 0; s < 4; s++)
      for (var i = 0; i < deck.count(s); i++) s
  ]..shuffle(random);
  final hands = List.generate(players, (_) => List.filled(4, 0));
  for (final (i, s) in cards.indexed) {
    hands[i % players][s]++;
  }
  return hands;
}
