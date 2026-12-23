import 'dart:math';

import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';

import 'state.dart';

/// One decision a player made, exactly as they faced it.
class Decision {
  Decision(this.view, this.log, this.act);
  final HandView view;
  final List<HandEvent> log;
  final Act act;

  /// How often a call must win to pay for itself; 0 when it was free.
  double get needed {
    final cost = view.legal!.callCost;
    return cost == 0 ? 0 : cost / (view.pot + cost);
  }
}

/// A finished hand put back together from what one viewer saw, and played
/// again by the real rules. Cards nobody saw are filled in at random: they
/// change nothing that any view or decision shows.
List<Decision> decisionsOf(TableState s, int seat) {
  final v = s.view!, rules = v.rules, n = v.seats.length;
  final stacks = [
    for (final (i, x) in v.seats.indexed)
      x.dealt ? x.stack + x.committed - v.payouts[i] : 0
  ];
  final order = [
    for (var k = 1; k <= n; k++)
      if (stacks[(v.button + k) % n] > 0) (v.button + k) % n
  ];
  final known = <int, List<Card>>{
    for (final e in s.log)
      if ((e.type == 'deal' || e.type == 'show') && e.cards.isNotEmpty)
        e.seat!: e.cards
  };
  final used = {...v.board, for (final h in known.values) ...h};
  final spare = [
    for (final c in fullDeck(lowRank: rules.variant.lowRank))
      if (!used.contains(c)) c
  ]..shuffle(Random(s.handNumber));
  final k = rules.variant.holeCards;
  final holes = {
    for (final i in order)
      i: known[i] ?? [for (var c = 0; c < k; c++) spare.removeLast()]
  };
  final deck = [
    for (var c = 0; c < k; c++)
      for (final i in order) holes[i]![c],
    ...v.board,
    ...spare,
  ];
  final out = <Decision>[], log = <HandEvent>[];
  void note(List<HandEvent> events) => log.addAll([
        for (final e in events)
          e.type == 'deal' && e.seat != seat
              ? HandEvent('deal', seat: e.seat)
              : e
      ]);
  var (:hand, :events) = Hand.start(rules, stacks, v.button, deck);
  note(events);
  for (final e in s.log) {
    final act = switch (e.type) {
      'fold' => const Act.fold(),
      'check' => const Act.check(),
      'call' => const Act.call(),
      'bet' || 'raise' => Act.raiseTo(e.amount),
      _ => null,
    };
    if (act == null) continue;
    if (hand.over || hand.toAct != e.seat) return out;
    if (e.seat == seat) {
      out.add(Decision(HandView.of(hand, seat), [...log], act));
    }
    try {
      (:hand, :events) = hand.apply(act);
    } on IllegalAct {
      return out;
    }
    note(events);
  }
  return out;
}

/// A decision with a quick read of it.
class JudgedDecision {
  const JudgedDecision(this.decision, this.quick, this.agreement);
  final Decision decision;
  final Analysis quick;

  /// How often the quick read makes the play that was made, 0 to 1.
  final double agreement;
}

/// How likely the hand was to win at one point.
class WinPoint {
  const WinPoint(this.street, this.guess, this.truth);
  final Street street;

  /// Against the hands others likely held, going by how they had bet.
  final double guess;

  /// Against the cards they turned over. Null when nobody did.
  final double? truth;
}

class HandAnalysis {
  const HandAnalysis(this.decisions, this.odds);
  final List<JudgedDecision> decisions;
  final List<WinPoint> odds;
}

/// Goes over one seat's hand. Quick enough to run whenever a hand is opened.
HandAnalysis analyseHand(TableState s, int seat, {int samples = 1200}) {
  final rnd = Random(s.handNumber), v = s.view!;
  final judged = <JudgedDecision>[], odds = <WinPoint>[];
  final shown = {
    for (final e in s.log)
      if (e.type == 'show' && e.seat != seat) e.seat!: e.cards
  };
  final two = v.rules.variant.holeCards == 2;
  for (final d in decisionsOf(s, seat)) {
    final a = quickAnalysis(d.view, d.log, samples: samples, random: rnd);
    var same = 0.0;
    for (final o in a.options) {
      if (o.act.kind == d.act.kind) same += o.frequency;
    }
    judged.add(JudgedDecision(d, a, same));
    if (odds.isNotEmpty && odds.last.street == d.view.street) continue;
    // Only players who were still in, and only if all of them showed.
    final rivals = [
      for (final (i, x) in d.view.seats.indexed)
        if (i != seat && x.live) i
    ];
    final live = [
      for (final i in rivals)
        if (!v.seats[i].folded) i
    ];
    double? truth;
    if (two && live.isNotEmpty && live.every(shown.containsKey)) {
      truth = equity(
        variant: v.rules.variant,
        hole: d.view.hole,
        board: d.view.board,
        opponents: [
          for (final i in live)
            emptyRange()..[comboOf(shown[i]![0], shown[i]![1])] = 1
        ],
        random: rnd,
        samples: samples,
      );
    }
    odds.add(WinPoint(d.view.street, a.equity, truth));
  }
  return HandAnalysis(judged, odds);
}
