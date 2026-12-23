import 'dart:math';

import 'package:cards/cards.dart';

import 'evaluate.dart';
import 'pots.dart';
import 'rules.dart';

enum Street { preflop, flop, turn, river, done }

enum ActKind { fold, check, call, raise }

/// One decision. [to] is the total street bet after a bet or raise.
class Act {
  const Act.fold() : kind = ActKind.fold, to = 0;
  const Act.check() : kind = ActKind.check, to = 0;
  const Act.call() : kind = ActKind.call, to = 0;
  const Act.raiseTo(this.to) : kind = ActKind.raise;
  final ActKind kind;
  final int to;

  Map<String, Object> toJson() =>
      {'kind': kind.name, if (kind == ActKind.raise) 'to': to};
  factory Act.fromJson(Map<String, Object?> j) => switch (j['kind']) {
        'fold' => const Act.fold(),
        'check' => const Act.check(),
        'call' => const Act.call(),
        'raise' || 'bet' when j['to'] is int => Act.raiseTo(j['to'] as int),
        'raise' || 'bet' => throw const FormatException(
            'raise needs an integer "to": the total street bet'),
        final k => throw FormatException(
            'unknown action "$k" (fold, check, call, raise)'),
      };
  @override
  String toString() => kind == ActKind.raise ? 'raise to $to' : kind.name;
}

class IllegalAct implements Exception {
  const IllegalAct(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What the seat to act may do.
class Legal {
  const Legal({
    required this.canCheck,
    required this.callCost,
    required this.minRaiseTo,
    required this.maxRaiseTo,
  });
  final bool canCheck;

  /// Chips needed to call, already capped by the stack. 0 when checking.
  final int callCost;

  /// Both 0 when raising is not allowed.
  final int minRaiseTo, maxRaiseTo;
  bool get canRaise => maxRaiseTo > 0;

  Map<String, Object> toJson() => {
        'canCheck': canCheck,
        'callCost': callCost,
        'canRaise': canRaise,
        'minRaiseTo': minRaiseTo,
        'maxRaiseTo': maxRaiseTo,
      };
  factory Legal.fromJson(Map<String, Object?> j) => Legal(
        canCheck: j['canCheck'] as bool,
        callCost: j['callCost'] as int,
        minRaiseTo: j['minRaiseTo'] as int,
        maxRaiseTo: j['maxRaiseTo'] as int,
      );

  /// The nearest legal act to [a], so a sloppy player can never stall a table.
  Act coerce(Act a) => switch (a.kind) {
        ActKind.fold => canCheck ? const Act.check() : a,
        ActKind.check => canCheck ? a : const Act.fold(),
        ActKind.call => canCheck ? const Act.check() : a,
        ActKind.raise => canRaise
            ? Act.raiseTo(a.to.clamp(minRaiseTo, maxRaiseTo))
            : canCheck
                ? const Act.check()
                : const Act.call(),
      };
}

class Seat {
  const Seat({
    required this.stack,
    this.bet = 0,
    this.committed = 0,
    this.folded = false,
    this.acted = false,
    this.hole = const [],
    this.dealt = true,
  });
  final int stack;

  /// Chips in front this street, and in total this hand (antes included).
  final int bet, committed;
  final bool folded, acted, dealt;
  final List<Card> hole;

  bool get live => dealt && !folded;
  bool get allIn => live && stack == 0;
  bool get canAct => live && stack > 0;

  Seat copy({int? stack, int? bet, int? committed, bool? folded, bool? acted}) =>
      Seat(
        stack: stack ?? this.stack,
        bet: bet ?? this.bet,
        committed: committed ?? this.committed,
        folded: folded ?? this.folded,
        acted: acted ?? this.acted,
        hole: hole,
        dealt: dealt,
      );

  Seat pay(int amount, {bool live = true}) => copy(
        stack: stack - amount,
        bet: live ? bet + amount : bet,
        committed: committed + amount,
      );
}

/// Something that happened, for animation, logs and remote players.
class HandEvent {
  const HandEvent(this.type,
      {this.seat, this.amount = 0, this.cards = const [], this.label = ''});

  /// ante, smallBlind, bigBlind, straddle, deal, fold, check, call, bet,
  /// raise, board, refund, show, win.
  final String type;
  final int? seat;
  final int amount;
  final List<Card> cards;
  final String label;

  Map<String, Object?> toJson() => {
        'type': type,
        if (seat != null) 'seat': seat,
        if (amount != 0) 'amount': amount,
        if (cards.isNotEmpty) 'cards': cards.map(cardName).toList(),
        if (label.isNotEmpty) 'label': label,
      };
  factory HandEvent.fromJson(Map<String, Object?> j) => HandEvent(
        j['type'] as String,
        seat: j['seat'] as int?,
        amount: j['amount'] as int? ?? 0,
        cards: [
          for (final c in j['cards'] as List? ?? const []) parseCard(c as String)
        ],
        label: j['label'] as String? ?? '',
      );
}

typedef Step = ({Hand hand, List<HandEvent> events});

/// One hand of poker. Immutable: [apply] returns a new hand.
class Hand {
  const Hand._({
    required this.rules,
    required this.seats,
    required this.button,
    required this.deck,
    required this.board,
    required this.street,
    required this.toAct,
    required this.currentBet,
    required this.lastRaise,
    required this.raises,
    required this.payouts,
    required this.shown,
  });

  final Rules rules;
  final List<Seat> seats;
  final int button;

  /// Cards not yet dealt. Never leaves the dealer.
  final List<Card> deck;
  final List<Card> board;
  final Street street;

  /// Seat to act, or -1 when the hand is over.
  final int toAct;
  final int currentBet;

  /// Size of the last full bet or raise: the minimum next raise.
  final int lastRaise;
  final int raises;

  /// Chips each seat won, set when the hand is over.
  final List<int> payouts;
  final Set<int> shown;

  bool get over => street == Street.done;
  int get pot => seats.fold(0, (s, p) => s + p.committed);
  List<Pot> get pots => buildPots(
      [for (final s in seats) s.committed], [for (final s in seats) s.live]);

  /// Deals a new hand. Seats with no chips sit out. [deck] is already
  /// shuffled; the first cards are dealt first.
  static Step start(Rules rules, List<int> stacks, int button, List<Card> deck) {
    final n = stacks.length;
    final players = [for (var i = 0; i < n; i++) if (stacks[i] > 0) i];
    if (players.length < 2) {
      throw ArgumentError('a hand needs two seats with chips');
    }
    if (stacks[button] <= 0) throw ArgumentError('the button has no chips');
    final need = players.length * rules.variant.holeCards + 5;
    if (deck.length < need) {
      throw ArgumentError(
          '${rules.variant.label} seats ${rules.variant.maxSeats} at most');
    }
    int next(int i) {
      do {
        i = (i + 1) % n;
      } while (stacks[i] <= 0);
      return i;
    }

    final order = [next(button)];
    while (order.length < players.length) {
      order.add(next(order.last));
    }
    final k = rules.variant.holeCards;
    final seats = [
      for (var i = 0; i < n; i++)
        stacks[i] > 0
            ? Seat(stack: stacks[i], hole: [
                for (var c = 0; c < k; c++)
                  deck[c * order.length + order.indexOf(i)]
              ])
            : const Seat(stack: 0, dealt: false)
    ];
    final events = <HandEvent>[];
    void post(String type, int i, int amount, {bool live = true}) {
      final a = min(amount, seats[i].stack);
      if (a == 0) return;
      seats[i] = seats[i].pay(a, live: live);
      events.add(HandEvent(type, seat: i, amount: a));
    }

    if (rules.ante > 0) {
      for (final i in order) {
        post('ante', i, rules.ante, live: false);
      }
    }
    final headsUp = players.length == 2;
    final sb = headsUp ? button : order[0];
    final bb = next(sb);
    post('smallBlind', sb, rules.smallBlind);
    post('bigBlind', bb, rules.bigBlind);
    var open = rules.bigBlind, last = bb;
    if (rules.straddle && !headsUp) {
      last = next(bb);
      open = rules.bigBlind * 2;
      post('straddle', last, open);
    }
    for (final i in order) {
      events.add(HandEvent('deal', seat: i, cards: seats[i].hole));
    }
    return Hand._(
      rules: rules,
      seats: seats,
      button: button,
      deck: deck.sublist(players.length * k),
      board: const [],
      street: Street.preflop,
      toAct: last,
      currentBet: open,
      lastRaise: open,
      raises: 1,
      payouts: List.filled(n, 0),
      shown: const {},
    )._advance(events);
  }

  Hand _copy({
    List<Seat>? seats,
    List<Card>? deck,
    List<Card>? board,
    Street? street,
    int? toAct,
    int? currentBet,
    int? lastRaise,
    int? raises,
    List<int>? payouts,
    Set<int>? shown,
  }) =>
      Hand._(
        rules: rules,
        button: button,
        seats: seats ?? this.seats,
        deck: deck ?? this.deck,
        board: board ?? this.board,
        street: street ?? this.street,
        toAct: toAct ?? this.toAct,
        currentBet: currentBet ?? this.currentBet,
        lastRaise: lastRaise ?? this.lastRaise,
        raises: raises ?? this.raises,
        payouts: payouts ?? this.payouts,
        shown: shown ?? this.shown,
      );

  bool _needsToAct(int i) {
    final s = seats[i];
    if (!s.canAct) return false;
    var othersCanAct = false, highest = 0;
    for (var j = 0; j < seats.length; j++) {
      if (j == i || !seats[j].live) continue;
      othersCanAct |= seats[j].canAct;
      highest = max(highest, seats[j].bet);
    }
    // Alone against all-in players: only a real bet needs an answer.
    if (!othersCanAct) return s.bet < highest;
    return !s.acted || s.bet < currentBet;
  }

  Legal get legal {
    if (toAct < 0) throw const IllegalAct('the hand is over');
    final s = seats[toAct];
    final toCall = max(0, currentBet - s.bet);
    final none = Legal(
        canCheck: toCall == 0,
        callCost: min(toCall, s.stack),
        minRaiseTo: 0,
        maxRaiseTo: 0);
    final allIn = s.bet + s.stack;
    // A short all-in does not reopen the betting for a seat that has acted.
    final reopened = !s.acted || toCall >= lastRaise;
    final someoneToCall = [
      for (var j = 0; j < seats.length; j++)
        if (j != toAct && seats[j].canAct) j
    ].isNotEmpty;
    if (allIn <= currentBet || !reopened || !someoneToCall) return none;
    final int cap;
    switch (rules.betting) {
      case Betting.noLimit:
        cap = allIn;
      case Betting.potLimit:
        cap = min(allIn, currentBet + pot + toCall);
      case Betting.fixedLimit:
        if (raises >= rules.raiseCap) return none;
        cap = min(allIn, currentBet + lastRaise);
    }
    return Legal(
      canCheck: none.canCheck,
      callCost: none.callCost,
      minRaiseTo: min(currentBet + lastRaise, cap),
      maxRaiseTo: cap,
    );
  }

  Step apply(Act act) {
    final l = legal;
    final i = toAct;
    final s = seats[i];
    final HandEvent event;
    final Seat after;
    var bet = currentBet, full = lastRaise, count = raises;
    switch (act.kind) {
      case ActKind.fold:
        after = s.copy(folded: true, acted: true);
        event = HandEvent('fold', seat: i);
      case ActKind.check:
        if (!l.canCheck) throw IllegalAct('cannot check: ${l.callCost} to call');
        after = s.copy(acted: true);
        event = HandEvent('check', seat: i);
      case ActKind.call:
        if (l.canCheck) throw const IllegalAct('nothing to call');
        after = s.pay(l.callCost).copy(acted: true);
        event = HandEvent('call', seat: i, amount: l.callCost);
      case ActKind.raise:
        if (!l.canRaise) throw const IllegalAct('raising is not allowed here');
        if (act.to < l.minRaiseTo || act.to > l.maxRaiseTo) {
          throw IllegalAct(
              'raise to ${l.minRaiseTo}..${l.maxRaiseTo}, not ${act.to}');
        }
        after = s.pay(act.to - s.bet).copy(acted: true);
        event = HandEvent(currentBet == 0 ? 'bet' : 'raise',
            seat: i, amount: act.to);
        full = max(full, act.to - currentBet);
        bet = act.to;
        count++;
    }
    return _copy(
      seats: [...seats]..[i] = after,
      currentBet: bet,
      lastRaise: full,
      raises: count,
    )._advance([event]);
  }

  /// Moves to the next decision, dealing streets and settling as needed.
  Step _advance(List<HandEvent> events) {
    final n = seats.length;
    if (seats.where((s) => s.live).length == 1) return _settle(events);
    for (var k = 1; k <= n; k++) {
      final i = (toAct + k) % n;
      if (_needsToAct(i)) return (hand: _copy(toAct: i), events: events);
    }
    if (street == Street.river) return _settle(events);
    final take = street == Street.preflop ? 3 : 1;
    final cards = deck.sublist(0, take);
    final nextStreet = Street.values[street.index + 1];
    final big = nextStreet.index >= Street.turn.index &&
        rules.betting == Betting.fixedLimit;
    return _copy(
      seats: [for (final s in seats) s.copy(bet: 0, acted: false)],
      deck: deck.sublist(take),
      board: [...board, ...cards],
      street: nextStreet,
      toAct: button,
      currentBet: 0,
      lastRaise: rules.bigBlind * (big ? 2 : 1),
      raises: 0,
    )._advance([
      ...events,
      HandEvent('board', cards: cards, label: nextStreet.name),
    ]);
  }

  Step _settle(List<HandEvent> before) {
    final events = [...before];
    final n = seats.length;
    final out = [...seats];
    final won = List.filled(n, 0);
    // Return the part of the top bet nobody matched.
    final sorted = [for (final s in seats) s.committed]..sort();
    final extra = sorted[n - 1] - sorted[n - 2];
    if (extra > 0) {
      final i = seats.indexWhere((s) => s.committed == sorted[n - 1]);
      out[i] = out[i].copy(
        stack: out[i].stack + extra,
        committed: out[i].committed - extra,
        bet: max(0, out[i].bet - extra),
      );
      events.add(HandEvent('refund', seat: i, amount: extra));
    }
    final live = [for (var i = 0; i < n; i++) if (out[i].live) i];
    final contested = live.length > 1;
    final strength = {
      if (contested)
        for (final i in live) i: strengthOf(rules.variant, out[i].hole, board)
    };
    String label(int i) => contested
        ? classOf(strength[i]!, shortDeck: rules.variant.isShort).label
        : '';
    if (contested) {
      for (final i in live) {
        events.add(
            HandEvent('show', seat: i, cards: out[i].hole, label: label(i)));
      }
    }
    final pots = buildPots(
        [for (final s in out) s.committed], [for (final s in out) s.live]);
    for (final pot in pots) {
      final best = contested
          ? pot.eligible.map((i) => strength[i]!).reduce(max)
          : 0;
      // Odd chips go to the first winners left of the button.
      final winners = [
        for (var k = 1; k <= n; k++)
          if (pot.eligible.contains((button + k) % n) &&
              (!contested || strength[(button + k) % n] == best))
            (button + k) % n
      ];
      for (final (k, i) in winners.indexed) {
        final share = pot.amount ~/ winners.length +
            (k < pot.amount % winners.length ? 1 : 0);
        won[i] += share;
        events.add(HandEvent('win', seat: i, amount: share, label: label(i)));
      }
    }
    for (var i = 0; i < n; i++) {
      out[i] = out[i].copy(stack: out[i].stack + won[i]);
    }
    return (
      hand: _copy(
        seats: out,
        street: Street.done,
        toAct: -1,
        payouts: won,
        shown: contested ? live.toSet() : const {},
      ),
      events: events
    );
  }
}
