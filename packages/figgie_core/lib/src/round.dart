import 'dart:math';

import 'package:cards/cards.dart';

import 'deck.dart';
import 'rules.dart';

class IllegalOrder implements Exception {
  const IllegalOrder(this.message);
  final String message;
  @override
  String toString() => message;
}

enum OrderKind { bid, offer, buy, sell, cancelBid, cancelOffer }

/// Something a player asks the market to do. [price] is the quote for a bid
/// or offer. For buy and sell it is the price seen on screen: if the quote has
/// changed for the worse since, nothing happens.
class Order {
  const Order(this.kind, this.suit, [this.price = 0]);
  const Order.bid(this.suit, this.price) : kind = OrderKind.bid;
  const Order.offer(this.suit, this.price) : kind = OrderKind.offer;
  const Order.buy(this.suit, this.price) : kind = OrderKind.buy;
  const Order.sell(this.suit, this.price) : kind = OrderKind.sell;
  final OrderKind kind;
  final int suit, price;

  Map<String, Object> toJson() => {
        'kind': kind.name,
        'suit': suitNames[suit],
        if (price > 0) 'price': price,
      };
  @override
  String toString() => '${kind.name} ${suitNames[suit]} $price';
}

class Quote {
  const Quote(this.price, this.seat);
  final int price, seat;
  Map<String, Object> toJson() => {'price': price, 'seat': seat};
  static Quote? read(Object? j) =>
      j is Map ? Quote(j['price'] as int, j['seat'] as int) : null;
}

enum EventKind { bid, offer, cancel, trade }

/// One public line of the tape. In a trade [seat] is whoever acted, and
/// [buyer] and [seller] are set.
class TapeEvent {
  const TapeEvent(this.index, this.kind, this.suit, this.price, this.seat,
      {this.buyer = -1, this.seller = -1, this.card, this.ms = 0});

  /// Position in the round's full tape, from 0.
  final int index;
  final EventKind kind;
  final int suit, price, seat, buyer, seller;

  /// The card that changed hands, in a trade.
  final Card? card;

  /// When it happened, in milliseconds of trading.
  final int ms;

  Map<String, Object> toJson() => {
        'i': index,
        'kind': kind.name,
        'suit': suitNames[suit],
        'price': price,
        'seat': seat,
        if (kind == EventKind.trade) 'buyer': buyer,
        if (kind == EventKind.trade) 'seller': seller,
        if (card != null) 'card': cardName(card!),
        'ms': ms,
      };
  factory TapeEvent.fromJson(Map<String, Object?> j) => TapeEvent(
        j['i'] as int,
        EventKind.values.byName(j['kind'] as String),
        parseSuit(j['suit'] as String),
        j['price'] as int,
        j['seat'] as int,
        buyer: j['buyer'] as int? ?? -1,
        seller: j['seller'] as int? ?? -1,
        card: j['card'] == null ? null : parseCard(j['card'] as String),
        ms: j['ms'] as int,
      );
}

/// How the pot was shared.
class Settlement {
  const Settlement(this.goalCards, this.cardPay, this.bonus);

  /// Per seat: goal cards held, chips paid for them, and share of the bonus.
  final List<int> goalCards, cardPay, bonus;
  int total(int seat) => cardPay[seat] + bonus[seat];

  Map<String, Object> toJson() =>
      {'goalCards': goalCards, 'cardPay': cardPay, 'bonus': bonus};
  factory Settlement.fromJson(Map<String, Object?> j) => Settlement(
      (j['goalCards'] as List).cast(),
      (j['cardPay'] as List).cast(),
      (j['bonus'] as List).cast());
}

/// One round of trading. Immutable: [apply] returns a new round.
class Round {
  const Round._({
    required this.rules,
    required this.deck,
    required this.dealt,
    required this.hands,
    required this.holding,
    required this.cash,
    required this.startCash,
    required this.bids,
    required this.offers,
    required this.tape,
    required this.floor,
    required this.settlement,
    required this.oddFrom,
  });

  /// [cash] is what each player has before the ante. [oddFrom] is the seat
  /// first in line for chips that do not divide evenly between tied players.
  factory Round.deal(RoundRules rules, List<int> cash, Random random,
      {int oddFrom = 0}) {
    final deck = allDecks[random.nextInt(12)];
    return Round.fixed(
        rules, cash, deck, dealHands(deck, rules.players, random),
        oddFrom: oddFrom, random: random);
  }

  /// A round with a known deal, for tests and replays.
  factory Round.fixed(
      RoundRules rules, List<int> cash, Deck deck, List<List<int>> hands,
      {int oddFrom = 0, Random? random}) {
    if (cash.length != rules.players || hands.length != rules.players) {
      throw ArgumentError('this round needs ${rules.players} players');
    }
    if (cash.any((c) => c < rules.ante)) {
      throw ArgumentError('every player must cover the ante of ${rules.ante}');
    }
    for (var s = 0; s < 4; s++) {
      if (hands.fold(0, (n, h) => n + h[s]) != deck.count(s)) {
        throw ArgumentError('the hands do not match the deck');
      }
    }
    if (hands.any((h) => h.fold(0, (a, b) => a + b) != rules.handSize)) {
      throw ArgumentError('every player gets ${rules.handSize} cards');
    }
    final fixed = List<List<int>>.unmodifiable(
        hands.map((h) => List<int>.unmodifiable(h)));
    return Round._(
      rules: rules,
      deck: deck,
      dealt: fixed,
      hands: fixed,
      holding: numberCards(fixed, random ?? Random(1)),
      startCash: List.unmodifiable(cash),
      cash: [for (final c in cash) c - rules.ante],
      bids: const [null, null, null, null],
      offers: const [null, null, null, null],
      tape: const [],
      floor: List.filled(rules.players, const [0, 0, 0, 0]),
      settlement: null,
      oddFrom: oddFrom,
    );
  }

  final RoundRules rules;

  /// Secret until settled, like [dealt] and everyone else's [hands].
  final Deck deck;
  final List<List<int>> dealt, hands;

  /// Each player's actual cards: those dealt, then those bought, in order.
  final List<List<Card>> holding;
  final List<int> cash, startCash;

  /// The single best quote per suit.
  final List<Quote?> bids, offers;
  final List<TapeEvent> tape;

  /// Public knowledge: the fewest cards of each suit each player must have
  /// been dealt, proved by what they sold or offered.
  final List<List<int>> floor;
  final Settlement? settlement;
  final int oddFrom;
  bool get over => settlement != null;

  /// Cards [seat] has gained in [suit] since the deal. Public.
  int net(int seat, int suit) => hands[seat][suit] - dealt[seat][suit];

  Round apply(int seat, Order o, {int ms = 0}) {
    if (over) throw const IllegalOrder('the round is over');
    if (seat < 0 || seat >= rules.players) {
      throw const IllegalOrder('no such seat');
    }
    final suit = o.suit;
    final bid = bids[suit], offer = offers[suit];
    final name = suitNames[suit];
    void price() {
      if (o.price < 1 || o.price > rules.maxPrice) {
        throw IllegalOrder('prices run from 1 to ${rules.maxPrice}');
      }
    }

    void canPay(int p) {
      if (cash[seat] < p) throw IllegalOrder('you have only ${cash[seat]}');
    }

    void canDeliver() {
      if (hands[seat][suit] == 0) throw IllegalOrder('you have no $name');
    }

    switch (o.kind) {
      case OrderKind.bid:
        price();
        canPay(o.price);
        if (offer != null && o.price >= offer.price) {
          if (offer.seat == seat) {
            throw const IllegalOrder('that would buy from yourself');
          }
          return _trade(seat, suit, offer.price, seat, offer.seat, ms);
        }
        if (bid != null && o.price <= bid.price) {
          throw IllegalOrder('a bid must beat ${bid.price}');
        }
        return _quote(EventKind.bid, seat, suit, o.price, ms);
      case OrderKind.offer:
        price();
        canDeliver();
        if (bid != null && o.price <= bid.price) {
          if (bid.seat == seat) {
            throw const IllegalOrder('that would sell to yourself');
          }
          return _trade(seat, suit, bid.price, bid.seat, seat, ms);
        }
        if (offer != null && o.price >= offer.price) {
          throw IllegalOrder('an offer must be under ${offer.price}');
        }
        return _quote(EventKind.offer, seat, suit, o.price, ms);
      case OrderKind.buy:
        if (offer == null) throw IllegalOrder('nobody is selling $name');
        if (offer.seat == seat) {
          throw const IllegalOrder('that is your own offer');
        }
        if (o.price > 0 && offer.price > o.price) {
          throw IllegalOrder('the price moved to ${offer.price}');
        }
        canPay(offer.price);
        return _trade(seat, suit, offer.price, seat, offer.seat, ms);
      case OrderKind.sell:
        if (bid == null) throw IllegalOrder('nobody is buying $name');
        if (bid.seat == seat) {
          throw const IllegalOrder('that is your own bid');
        }
        if (bid.price < o.price) {
          throw IllegalOrder('the price moved to ${bid.price}');
        }
        canDeliver();
        return _trade(seat, suit, bid.price, bid.seat, seat, ms);
      case OrderKind.cancelBid:
        if (bid?.seat != seat) throw const IllegalOrder('you have no bid there');
        return _copy(
            bids: [...bids]..[suit] = null,
            event: TapeEvent(
                tape.length, EventKind.cancel, suit, bid!.price, seat,
                ms: ms));
      case OrderKind.cancelOffer:
        if (offer?.seat != seat) {
          throw const IllegalOrder('you have no offer there');
        }
        return _copy(
            offers: [...offers]..[suit] = null,
            event: TapeEvent(
                tape.length, EventKind.cancel, suit, offer!.price, seat,
                ms: ms));
    }
  }

  Round _quote(EventKind kind, int seat, int suit, int price, int ms) => _copy(
        bids: kind == EventKind.bid
            ? ([...bids]..[suit] = Quote(price, seat))
            : null,
        offers: kind == EventKind.offer
            ? ([...offers]..[suit] = Quote(price, seat))
            : null,
        // An offer proves the player holds one.
        floor: kind == EventKind.offer ? _prove(seat, suit) : null,
        event: TapeEvent(tape.length, kind, suit, price, seat, ms: ms),
      );

  /// One card changes hands and every quote in every suit is cancelled.
  Round _trade(int by, int suit, int price, int buyer, int seller, int ms) {
    final h = [...hands];
    h[buyer] = [...h[buyer]]..[suit] += 1;
    h[seller] = [...h[seller]]..[suit] -= 1;
    // A seller passes on the card bought last. Everyone has seen that one, so
    // the numbers never tell more than who bought and sold how many.
    final card = holding[seller].lastWhere((x) => suitOf(x) == suit);
    final held = [...holding];
    held[seller] = [...held[seller]]..remove(card);
    held[buyer] = [...held[buyer], card];
    return _copy(
      floor: _prove(seller, suit),
      hands: h,
      holding: held,
      cash: [...cash]
        ..[buyer] -= price
        ..[seller] += price,
      bids: const [null, null, null, null],
      offers: const [null, null, null, null],
      event: TapeEvent(tape.length, EventKind.trade, suit, price, by,
          buyer: buyer, seller: seller, card: card, ms: ms),
    );
  }

  /// [seat] holds a card of [suit] now, so was dealt at least 1 - net.
  List<List<int>> _prove(int seat, int suit) {
    final least = 1 - net(seat, suit);
    if (least <= floor[seat][suit]) return floor;
    return [...floor]..[seat] = ([...floor[seat]]..[suit] = least);
  }

  Round _copy({
    List<List<int>>? hands,
    List<List<Card>>? holding,
    List<int>? cash,
    List<Quote?>? bids,
    List<Quote?>? offers,
    List<List<int>>? floor,
    TapeEvent? event,
    Settlement? settlement,
  }) =>
      Round._(
        rules: rules,
        deck: deck,
        dealt: dealt,
        startCash: startCash,
        oddFrom: oddFrom,
        hands: hands ?? this.hands,
        holding: holding ?? this.holding,
        cash: cash ?? this.cash,
        bids: bids ?? this.bids,
        offers: offers ?? this.offers,
        floor: floor ?? this.floor,
        tape: event == null ? tape : [...tape, event],
        settlement: settlement,
      );

  /// Ends trading and pays the whole pot. Tied leaders split the bonus; chips
  /// that do not divide go one each to the tied players, starting from
  /// [oddFrom] and moving round the table. The official rules do not say.
  Round settle() {
    if (over) throw const IllegalOrder('the round is already settled');
    final n = rules.players;
    final goal = [for (final h in hands) h[deck.goal]];
    final pay = [for (final g in goal) g * rules.cardPay];
    final bonus = List.filled(n, 0);
    final most = goal.reduce(max);
    final leaders = [
      for (var k = 0; k < n; k++)
        if (goal[(oddFrom + k) % n] == most) (oddFrom + k) % n
    ];
    final left = rules.bonus(deck);
    for (final (k, i) in leaders.indexed) {
      bonus[i] =
          left ~/ leaders.length + (k < left % leaders.length ? 1 : 0);
    }
    return _copy(
      bids: const [null, null, null, null],
      offers: const [null, null, null, null],
      cash: [for (var i = 0; i < n; i++) cash[i] + pay[i] + bonus[i]],
      settlement: Settlement(goal, pay, bonus),
    );
  }
}
