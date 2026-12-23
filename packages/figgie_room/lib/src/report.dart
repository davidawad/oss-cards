import 'package:cards/cards.dart' show Card;
import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';

import 'state.dart';

/// Finished rounds at this table, for looking back. A guest's view may leave
/// out older quotes, so events are gathered as they come.
class RoundHistory {
  final List<RoundReport> rounds = [];
  final Map<int, TapeEvent> _tape = {};
  int _round = 0;

  void see(TableState s) {
    final v = s.view;
    if (v == null) return;
    if (s.round != _round) {
      _round = s.round;
      _tape.clear();
    }
    for (final e in v.tape) {
      _tape[e.index] = e;
    }
    if (v.reveal != null && (rounds.isEmpty || rounds.last.number != s.round)) {
      rounds.add(RoundReport(
          s, [for (final i in _tape.keys.toList()..sort()) _tape[i]!]));
      if (rounds.length > 100) rounds.removeAt(0);
    }
  }
}

/// One player's round in numbers.
class PlayerReport {
  int bought = 0, spent = 0, sold = 0, received = 0, quotes = 0;
  int goalCards = 0, cardPay = 0, bonus = 0, net = 0;
  int get trading => received - spent;
  double? get averageBuy => bought == 0 ? null : spent / bought;
  double? get averageSell => sold == 0 ? null : received / sold;
}

/// How one suit traded.
class SuitReport {
  final List<TapeEvent> trades = [];
  int? get low => _pick((a, b) => a < b);
  int? get high => _pick((a, b) => a > b);
  int? get last => trades.lastOrNull?.price;
  double? get average => trades.isEmpty
      ? null
      : trades.fold(0, (n, e) => n + e.price) / trades.length;
  int? _pick(bool Function(int, int) better) => trades.isEmpty
      ? null
      : trades.map((e) => e.price).reduce((a, b) => better(b, a) ? b : a);
}

/// A finished round, taken apart.
class RoundReport {
  RoundReport(this.end, this.tape);

  Map<String, Object?> toJson() =>
      {'end': end.toJson(), 'tape': [for (final e in tape) e.toJson()]};
  factory RoundReport.fromJson(Map<String, Object?> j) => RoundReport(
      TableState.fromJson((j['end'] as Map).cast()), [
        for (final e in j['tape'] as List) TapeEvent.fromJson((e as Map).cast())
      ]);

  /// The table when the hands were turned over.
  final TableState end;

  /// Every event, or as many as this viewer was sent.
  final List<TapeEvent> tape;

  int get number => end.round;
  RoundView get view => end.view!;
  Reveal get reveal => view.reveal!;
  int get goal => reveal.deck.goal;
  List<TapeEvent> get trades =>
      [for (final e in tape) if (e.kind == EventKind.trade) e];

  /// Whether every step is known, so any moment can be shown again.
  bool get complete => steps.length == tape.length + 1;

  /// The round after each event, starting with the deal: played again from
  /// the known hands by the same rules.
  late final List<Round> steps = _replay();
  List<Round> _replay() {
    var r = Round.fixed(view.rules, view.startCash, reveal.deck, reveal.dealt);
    final out = [r];
    try {
      for (final e in tape) {
        r = r.apply(
            e.seat,
            switch (e.kind) {
              EventKind.bid => Order.bid(e.suit, e.price),
              EventKind.offer => Order.offer(e.suit, e.price),
              EventKind.trade => e.seat == e.buyer
                  ? Order.buy(e.suit, e.price)
                  : Order.sell(e.suit, e.price),
              EventKind.cancel => Order(
                  r.bids[e.suit]?.seat == e.seat &&
                          r.bids[e.suit]?.price == e.price
                      ? OrderKind.cancelBid
                      : OrderKind.cancelOffer,
                  e.suit),
            },
            ms: e.ms);
        out.add(r);
      }
    } on IllegalOrder {
      // A quote is missing; what comes before it is still right.
    }
    return List.unmodifiable(out);
  }

  late final List<PlayerReport> players = () {
    final out = [for (var i = 0; i < view.rules.players; i++) PlayerReport()];
    for (final e in tape) {
      if (e.kind == EventKind.trade) {
        out[e.buyer]
          ..bought += 1
          ..spent += e.price;
        out[e.seller]
          ..sold += 1
          ..received += e.price;
      } else if (e.kind != EventKind.cancel) {
        out[e.seat].quotes++;
      }
    }
    final pay = reveal.settlement;
    for (final (i, p) in out.indexed) {
      p
        ..goalCards = pay.goalCards[i]
        ..cardPay = pay.cardPay[i]
        ..bonus = pay.bonus[i]
        ..net = view.cash[i] - view.startCash[i];
    }
    return out;
  }();

  late final List<SuitReport> suits = () {
    final out = [for (var s = 0; s < 4; s++) SuitReport()];
    for (final e in trades) {
      out[e.suit].trades.add(e);
    }
    return out;
  }();

  /// What a trade was worth to its buyer, knowing the goal and leaving the
  /// bonus for the most cards aside. The seller's side is the opposite.
  int hindsight(TapeEvent e) => (e.suit == goal ? view.rules.cardPay : 0) - e.price;

  /// The viewer's trades with what each gained or cost in hindsight.
  List<(TapeEvent, int)> get mine => [
        for (final e in trades)
          if (e.buyer == view.me)
            (e, hindsight(e))
          else if (e.seller == view.me)
            (e, -hindsight(e))
      ];

  /// The exact chance of each suit being the goal, from the viewer's seat,
  /// at the deal and after each trade: milliseconds and four odds.
  late final List<(int, List<double>)> odds = [
    if (view.me >= 0)
      for (final (i, r) in steps.indexed)
        if (i == 0 || r.tape.last.kind == EventKind.trade)
          (
            i == 0 ? 0 : r.tape.last.ms,
            goalOdds(deckOdds(Facts.of(RoundView.of(r, view.me))))
          )
  ];

  /// The table as this viewer saw it after [step] events.
  TableState at(int step) => TableState(
        version: step,
        phase: Phase.reveal,
        round: end.round,
        rounds: end.rounds,
        me: end.me,
        seats: end.seats,
        view: RoundView.of(steps[step], view.me),
        length: end.length,
        left: Duration.zero,
        paused: true,
      );

  /// The cards a player ended with.
  List<Card> holding(int seat) => reveal.holding[seat];
}
