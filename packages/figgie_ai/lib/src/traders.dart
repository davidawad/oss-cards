import 'dart:math';

import 'package:figgie_core/figgie_core.dart';

import 'odds.dart';

/// How a CPU trades. Each seat picks its own.
enum Trader {
  counter('Card counter',
      'Exact odds over the twelve decks, and the race for the bonus'),
  reader('Table reader',
      'Counts cards, then guesses what other players\' prices give away'),
  collector('Collector', 'Picks a suit early and tries to own it'),
  sniper('Sniper', 'Never quotes; waits, then takes mispriced cards'),
  maker('Market maker', 'Quotes both sides and lives off the gap'),
  fundamentalist('Fundamentalist',
      'Counts cards; each step towards a majority is worth more'),
  trend('Trend follower', 'Knows only whether prices are rising or falling'),
  copycat('Copycat', 'Trades around the average of other players\' quotes'),
  noise('Noise', 'Quotes at random around the best bid');

  const Trader(this.label, this.doc);
  final String label, doc;
}

/// One trader's dials.
class TraderSettings {
  const TraderSettings({
    this.trader = Trader.reader,
    this.edge = 1,
    this.spread = 3,
    this.boldness = 0.5,
    this.trust = 0.6,
    this.growth = 1.3,
    this.memory = 4,
    this.mistakes = 0,
    this.quotes = 1,
  });

  /// The most bids, and the most offers, it keeps standing at once. Without a
  /// limit the quickest quoter ends up making the whole market.
  final int quotes;
  final Trader trader;

  /// Chips of profit wanted before taking a quote, and the gap it quotes.
  final double edge, spread;

  /// 0 to 1. 0.5 trusts its values; more pays up, less holds back.
  final double boldness;

  /// Table reader: how far prices may move its odds, 0 to 1.
  final double trust;

  /// Fundamentalist: how much more each card towards a majority is worth.
  final double growth;

  /// Copycat: how many recent quotes it averages.
  final int memory;

  /// Chance of a random order instead.
  final double mistakes;
}

/// One CPU's mind for one round. Sees only its own [RoundView].
abstract class Mind {
  Mind(this.dials, this.random);
  factory Mind.of(TraderSettings d, Random r) => switch (d.trader) {
        Trader.counter => _Counter(d, r),
        Trader.reader => _Reader(d, r),
        Trader.collector => _Collector(d, r),
        Trader.sniper => _Sniper(d, r),
        Trader.maker => _Maker(d, r),
        Trader.fundamentalist => _Fundamentalist(d, r),
        Trader.trend => _Trend(d, r),
        Trader.copycat => _Copycat(d, r),
        Trader.noise => _Noise(d, r),
      };

  final TraderSettings dials;
  final Random random;
  int _read = 0;

  /// Decisions since the last trade. Nothing happening makes it keener.
  int _idle = 0;

  /// The next order, or null to wait. [done] is the share of the round gone.
  Order? decide(RoundView v, double done) {
    // The tape may have been cut short; anything missed is simply not known.
    _idle++;
    for (final e in v.tape) {
      if (e.index >= _read) {
        _read = e.index + 1;
        if (e.kind == EventKind.trade) _idle = 0;
        if (e.seat != v.me || e.kind == EventKind.trade) see(v, e);
      }
    }
    final o = random.nextDouble() < dials.mistakes ? _any(v) : think(v, done);
    return o == null || !allowed(v, o) || _tooMany(v, o) ? null : o;
  }

  /// Whether [o] would leave more quotes standing than this player keeps.
  bool _tooMany(RoundView v, Order o) {
    final s = o.suit, bid = v.bids[s], offer = v.offers[s];
    return switch (o.kind) {
      OrderKind.bid => !(offer != null && o.price >= offer.price) &&
          bid?.seat != v.me &&
          !_room(v.bids, v.me),
      OrderKind.offer => !(bid != null && o.price <= bid.price) &&
          offer?.seat != v.me &&
          !_room(v.offers, v.me),
      _ => false,
    };
  }

  bool _room(List<Quote?> side, int me) =>
      side.where((q) => q?.seat == me).length < dials.quotes;

  void see(RoundView v, TapeEvent e) {}
  Order? think(RoundView v, double done);

  /// Whether the market would accept [o], so a CPU never wastes a turn.
  static bool allowed(RoundView v, Order o) {
    final s = o.suit, me = v.me;
    final bid = v.bids[s], offer = v.offers[s];
    final cash = v.cash[me];
    final fine = o.price >= 1 && o.price <= v.rules.maxPrice;
    return switch (o.kind) {
      OrderKind.bid => fine &&
          cash >= o.price &&
          (offer != null && o.price >= offer.price
              ? offer.seat != me
              : bid == null || o.price > bid.price),
      OrderKind.offer => fine &&
          v.hand[s] > 0 &&
          (bid != null && o.price <= bid.price
              ? bid.seat != me
              : offer == null || o.price < offer.price),
      OrderKind.buy =>
        offer != null && offer.seat != me && cash >= offer.price,
      OrderKind.sell => bid != null && bid.seat != me && v.hand[s] > 0,
      OrderKind.cancelBid => bid?.seat == me,
      OrderKind.cancelOffer => offer?.seat == me,
    };
  }

  Order _any(RoundView v) {
    final s = random.nextInt(4);
    return switch (random.nextInt(4)) {
      0 => Order.bid(s, 1 + random.nextInt(9)),
      1 => Order.offer(s, 2 + random.nextInt(12)),
      2 => Order.buy(s, v.offers[s]?.price ?? 0),
      _ => Order.sell(s, v.bids[s]?.price ?? 0),
    };
  }

  List<int> get _suits => [0, 1, 2, 3]..shuffle(random);

  /// Boldness as a multiplier: 0.7 to 1.3.
  double get _bold => 0.7 + 0.6 * dials.boldness;

  /// The best quote worth taking, by profit over [buy] and [sell].
  Order? take(RoundView v, double Function(int, int) buy,
      double Function(int, int) sell, double edge) {
    Order? best;
    var gain = max(.01, edge * (1 - min(1, _idle * .1)));
    for (final s in _suits) {
      final offer = v.offers[s], bid = v.bids[s];
      if (offer != null && offer.seat != v.me && offer.price <= v.cash[v.me]) {
        final g = buy(s, offer.seat) - offer.price;
        if (g >= gain) {
          gain = g;
          best = Order.buy(s, offer.price);
        }
      }
      if (bid != null && bid.seat != v.me && v.hand[s] > 0) {
        final g = bid.price - sell(s, bid.seat);
        if (g >= gain) {
          gain = g;
          best = Order.sell(s, bid.price);
        }
      }
    }
    return best;
  }

  /// Works one quote: hold the best bid without passing [buy], or the best
  /// offer without passing [sell]. Starts wide and closes in as time runs out,
  /// or as nobody trades.
  Order? quote(RoundView v, double Function(int) buy, double Function(int) sell,
      double done) {
    final near = min(1.0, done + _idle * .14);
    // Waiting also wears down the profit it holds out for.
    final half = dials.spread / 2 * (1 - .8 * min(1, _idle * .1));
    for (final s in _suits) {
      for (final side in random.nextBool() ? const [0, 1] : const [1, 0]) {
        final bid = v.bids[s], offer = v.offers[s];
        if (side == 0) {
          var top = (buy(s) - half).floor();
          top = min(top, v.cash[v.me]);
          if (offer != null) top = min(top, offer.price - 1);
          if (bid?.seat == v.me) {
            if (bid!.price > top + 1) return Order(OrderKind.cancelBid, s);
            final up = (top * (0.5 + 0.5 * near)).round();
            if (up > bid.price && up <= top) return Order.bid(s, up);
            continue;
          }
          if (!_room(v.bids, v.me)) continue;
          final open = max(1, (top * (0.5 + 0.5 * near)).round());
          final p = bid == null ? open : max(open, bid.price + 1);
          if (top >= 1 && p <= top) return Order.bid(s, p);
        } else if (v.hand[s] > 0) {
          var low = max(1, (sell(s) + half).ceil());
          if (bid != null) low = max(low, bid.price + 1);
          if (offer?.seat == v.me) {
            if (offer!.price < low - 1) return Order(OrderKind.cancelOffer, s);
            final down = max(low, (low * (1.6 - 0.6 * near)).round());
            if (down < offer.price) return Order.offer(s, down);
            continue;
          }
          if (!_room(v.offers, v.me)) continue;
          final open = max(low, (low * (1.6 - 0.6 * near)).round());
          final p = offer == null ? open : min(open, offer.price - 1);
          if (p >= low) return Order.offer(s, p);
        }
      }
    }
    return null;
  }
}

/// Shared by every trader that counts cards.
abstract class _Counting extends Mind {
  _Counting(super.dials, super.random);
  String _key = '';
  List<double> _decks = const [];

  /// Exact deck odds, recomputed only when the facts change.
  List<double> decks(RoundView v) {
    final f = Facts.of(v);
    if (f.key != _key) {
      _key = f.key;
      _decks = deckOdds(f);
    }
    return _decks;
  }

  /// Early on the race is open; near the end the exact rule applies.
  Worth worth(RoundView v, List<double> decks, double done) => Worth(v, decks,
      sharpness: done > 0.92 ? null : 1.5 + 5 * done);
}

class _Counter extends _Counting {
  _Counter(super.dials, super.random);
  @override
  Order? think(RoundView v, double done) {
    final w = worth(v, decks(v), done);
    return take(v, (s, p) => _bold * w.buy(s, seat: p),
            (s, p) => _bold * w.sell(s, seat: p), dials.edge) ??
        quote(v, (s) => _bold * w.buy(s), (s) => _bold * w.sell(s), done);
  }
}

/// Counts cards, then lets other players' most telling prices shift the odds.
/// A heuristic: whoever believes in a suit bids it up, and nobody who does
/// sells it cheap. The idea follows figgie-bot (MIT); the numbers here are
/// simple and untuned.
class _Reader extends _Counting {
  _Reader(super.dials, super.random);

  /// Per suit and seat: the most each has bid or paid, the least each has
  /// asked or taken.
  final List<Map<int, int>> _high = [{}, {}, {}, {}], _low = [{}, {}, {}, {}];

  @override
  void see(RoundView v, TapeEvent e) {
    void high(int seat) {
      if (seat != v.me) {
        _high[e.suit][seat] = max(_high[e.suit][seat] ?? 0, e.price);
      }
    }

    void low(int seat) {
      if (seat != v.me) {
        _low[e.suit][seat] = min(_low[e.suit][seat] ?? 999, e.price);
      }
    }

    switch (e.kind) {
      case EventKind.bid:
        high(e.seat);
      case EventKind.offer:
        low(e.seat);
      case EventKind.trade:
        high(e.buyer);
        low(e.seller);
      case EventKind.cancel:
    }
  }

  @override
  List<double> decks(RoundView v) {
    final base = super.decks(v);
    final pull = [
      for (var s = 0; s < 4; s++)
        () {
          // One vote per player, each capped, so a lone bluff counts little.
          var x = 0.0;
          for (final p in _high[s].values) {
            x += ((p - 8) * (p > 8 ? .22 : .04)).clamp(-.6, 1.1);
          }
          for (final p in _low[s].values) {
            x += ((p - 5) * (p < 5 ? .18 : .03)).clamp(-.9, .3);
          }
          return x * dials.trust;
        }()
    ];
    final out = [
      for (final (i, d) in allDecks.indexed) base[i] * exp(pull[d.goal])
    ];
    final sum = out.fold(0.0, (a, b) => a + b);
    return [for (final x in out) x / sum];
  }

  @override
  Order? think(RoundView v, double done) {
    final w = worth(v, decks(v), done);
    return take(v, (s, p) => _bold * w.buy(s, seat: p),
            (s, p) => _bold * w.sell(s, seat: p), dials.edge) ??
        quote(v, (s) => _bold * w.buy(s), (s) => _bold * w.sell(s), done);
  }
}

/// Takes only, and is pickier the more time is left.
class _Sniper extends _Counting {
  _Sniper(super.dials, super.random);
  @override
  Order? think(RoundView v, double done) {
    final w = worth(v, decks(v), done);
    return take(
        v,
        (s, p) => _bold * w.buy(s, seat: p),
        (s, p) => _bold * w.sell(s, seat: p),
        dials.edge + 3 * (1 - done));
  }
}

/// Commits to its likeliest suit, buys until nobody can pass it, and sells
/// everything else.
class _Collector extends _Counting {
  _Collector(super.dials, super.random);
  int _pick = -1;

  @override
  Order? think(RoundView v, double done) {
    final d = decks(v), odds = goalOdds(d);
    final best = [0, 1, 2, 3].reduce((a, b) => odds[b] > odds[a] ? b : a);
    if (_pick < 0 && (odds[best] > .45 || done > .12)) _pick = best;
    // Change course only on strong evidence.
    if (_pick >= 0 && odds[_pick] < .12 && odds[best] > .5) _pick = best;
    final w = worth(v, d, done);
    double buy(int s) {
      if (s != _pick) return _bold * w.buy(s) * .5;
      final need = 6 - v.hand[s]; // Six of ten or twelve is out of reach.
      final push = need <= 0 ? 1.0 : 1.25 + .1 * max(0, 5 - need);
      return _bold * max(w.buy(s) * push, need > 0 ? 9 * odds[s] + 3 : 0);
    }

    double sell(int s) =>
        s == _pick ? max(buy(s) + 4, w.sell(s) * 1.4) : w.sell(s) * .8;
    return take(v, (s, _) => buy(s), (s, _) => sell(s), dials.edge) ??
        quote(v, buy, sell, done);
  }
}

/// Quotes round a blend of recent prices and its own count, leaning against
/// whatever it has piled up.
class _Maker extends _Counting {
  _Maker(super.dials, super.random);
  final List<double> _last = List.filled(4, double.nan);

  @override
  void see(RoundView v, TapeEvent e) {
    if (e.kind != EventKind.trade) return;
    final x = _last[e.suit];
    _last[e.suit] = x.isNaN ? e.price.toDouble() : x * .6 + e.price * .4;
  }

  @override
  Order? think(RoundView v, double done) {
    final w = worth(v, decks(v), done);
    double fair(int s) {
      final own = (w.buy(s) + (v.hand[s] > 0 ? w.sell(s) : w.buy(s))) / 2;
      final mid = _last[s].isNaN ? own : own * .55 + _last[s] * .45;
      return max(1, _bold * mid - .6 * (v.hand[s] - v.dealt[s]));
    }

    return quote(v, fair, fair, .6 + .4 * done) ??
        take(v, (s, _) => fair(s), (s, _) => fair(s),
            dials.edge + dials.spread);
  }
}

/// Algorithm 2 of "Figgie" agents in arXiv 2110.00879: buy or sell at random,
/// at a random price on the right side of the value.
mixin _RandomLimit on Mind {
  Order? limit(RoundView v, double buy, double sell, int s) {
    if (random.nextBool()) {
      final p = random.nextDouble() * buy;
      final offer = v.offers[s];
      return offer != null && p >= offer.price
          ? Order.buy(s, offer.price)
          : Order.bid(s, p.round());
    }
    final p = sell + random.nextDouble() * sell;
    final bid = v.bids[s];
    return bid != null && p <= bid.price
        ? Order.sell(s, bid.price)
        : Order.offer(s, max(1, p.round()));
  }
}

/// The paper's card counter: each card towards a majority is worth a fixed
/// factor more than the one before.
class _Fundamentalist extends _Counting with _RandomLimit {
  _Fundamentalist(super.dials, super.random);

  double _value(RoundView v, List<double> decks, int s, int have) {
    var sum = 0.0;
    for (final (i, d) in allDecks.indexed) {
      if (d.goal != s) continue;
      final need = d.count(s) ~/ 2 + 1, r = max(1.001, dials.growth);
      final step = have < 0 || have >= need
          ? 0.0
          : v.rules.bonus(d) * (1 - r) / (1 - pow(r, need)) * pow(r, have);
      sum += decks[i] * (v.rules.cardPay + step);
    }
    return _bold * sum;
  }

  @override
  Order? think(RoundView v, double done) {
    final d = decks(v), s = random.nextInt(4);
    return limit(
        v, _value(v, d, s, v.hand[s]), _value(v, d, s, v.hand[s] - 1), s);
  }
}

/// The paper's bottom-feeder: a suit is worth the average of the latest
/// quotes other players made for it.
class _Copycat extends Mind with _RandomLimit {
  _Copycat(super.dials, super.random);
  final List<List<int>> _bids = [[], [], [], []], _offers = [[], [], [], []];

  @override
  void see(RoundView v, TapeEvent e) {
    final list = switch (e.kind) {
      EventKind.bid => _bids[e.suit],
      EventKind.offer => _offers[e.suit],
      _ => null,
    };
    if (list == null) return;
    list.add(e.price);
    if (list.length > dials.memory) list.removeAt(0);
  }

  @override
  Order? think(RoundView v, double done) {
    final s = random.nextInt(4);
    if (_bids[s].isEmpty || _offers[s].isEmpty) return null;
    double mean(List<int> x) => x.fold(0, (a, b) => a + b) / x.length;
    final value = _bold * (mean(_bids[s]) + mean(_offers[s])) / 2;
    return limit(v, value, value, s);
  }
}

/// Buys what is rising and sells what is falling. Ignores its cards' odds.
class _Trend extends Mind {
  _Trend(super.dials, super.random);
  final List<double> _fast = List.filled(4, double.nan);
  final List<double> _slow = List.filled(4, double.nan);

  @override
  void see(RoundView v, TapeEvent e) {
    if (e.kind != EventKind.trade) return;
    double mix(double x, double k) =>
        x.isNaN ? e.price.toDouble() : x + (e.price - x) * k;
    _fast[e.suit] = mix(_fast[e.suit], .5);
    _slow[e.suit] = mix(_slow[e.suit], .15);
  }

  @override
  Order? think(RoundView v, double done) {
    double fair(int s) => _fast[s].isNaN
        ? 6
        : max(1, _bold * (_fast[s] + 2 * (_fast[s] - _slow[s])));
    // Nobody pays for a trend after the bell.
    final keen = 1 - .5 * done;
    return take(v, (s, _) => fair(s) * keen, (s, _) => fair(s), dials.edge) ??
        quote(v, (s) => fair(s) * keen, fair, done);
  }
}

/// The paper's noise trader: the best bid times e to the power of a normal
/// draw. With no bid it starts from a plain guess.
class _Noise extends Mind with _RandomLimit {
  _Noise(super.dials, super.random);
  @override
  Order? think(RoundView v, double done) {
    if (random.nextDouble() < .5) return null;
    final s = random.nextInt(4);
    final z = sqrt(-2 * log(1 - random.nextDouble())) *
        cos(2 * pi * random.nextDouble());
    final value = min(40.0, (v.bids[s]?.price ?? 5) * exp(z * dials.boldness));
    return limit(v, value, value, s);
  }
}
