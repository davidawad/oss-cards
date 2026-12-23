/// Cards, decks and shuffling.
library;

import 'dart:math';

/// A card is an int 0..51: `rank * 4 + suit`, rank 0 = deuce .. 12 = ace.
typedef Card = int;

const rankChars = '23456789TJQKA';
const suitChars = 'cdhs';

int rankOf(Card c) => c >> 2;
int suitOf(Card c) => c & 3;
String cardName(Card c) => '${rankChars[rankOf(c)]}${suitChars[suitOf(c)]}';

Card parseCard(String s) {
  final r = s.length == 2 ? rankChars.indexOf(s[0].toUpperCase()) : -1;
  final u = s.length == 2 ? suitChars.indexOf(s[1].toLowerCase()) : -1;
  if (r < 0 || u < 0) throw FormatException('not a card: "$s" (want e.g. Ah)');
  return r * 4 + u;
}

/// Parses "AhKd" or "Ah Kd".
List<Card> parseCards(String s) {
  final t = s.replaceAll(RegExp(r'\s'), '');
  if (t.length.isOdd) throw FormatException('odd number of characters: "$s"');
  return [for (var i = 0; i < t.length; i += 2) parseCard(t.substring(i, i + 2))];
}

String cardNames(Iterable<Card> cs) => cs.map(cardName).join(' ');

/// The unshuffled deck; [lowRank] is 0 for 52 cards, 4 (a six) for short deck.
List<Card> fullDeck({int lowRank = 0}) =>
    [for (var c = lowRank * 4; c < 52; c++) c];

/// A fresh shuffled copy. The caller supplies the randomness.
List<Card> shuffled(List<Card> deck, Random random) =>
    [...deck]..shuffle(random);
