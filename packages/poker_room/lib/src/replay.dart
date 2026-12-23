import 'package:game_room/game_room.dart' show Remark;
import 'package:poker_core/poker_core.dart';

import 'state.dart';
import 'tracker.dart';

/// One line of what went on: something done in a hand, or something said.
class Happening {
  const Happening(this.hand, {this.event, this.said});
  final int hand;
  final HandEvent? event;
  final Remark? said;
}

/// Hands seen at this table, for looking back. Keeps only what this viewer
/// was allowed to see.
class HandHistory {
  HandHistory({this.keep = 300});
  final int keep;

  /// The last state of each hand, oldest first. The newest may be unfinished.
  final List<TableState> hands = [];

  /// Set when several people share this device: nobody's own cards are kept
  /// unless they were shown.
  bool shared = false;

  /// Everything done and said, in the order it reached this device.
  final List<Happening> moments = [];
  int _momentHand = 0, _momentLog = 0, _heard = 0;

  void _note(TableState s) {
    if (s.handNumber != _momentHand) {
      _momentHand = s.handNumber;
      _momentLog = 0;
    }
    for (final e in s.log.skip(_momentLog)) {
      moments.add(Happening(s.handNumber, event: e));
    }
    _momentLog = s.log.length > _momentLog ? s.log.length : _momentLog;
    for (final r in s.talk) {
      if (r.id <= _heard) continue;
      _heard = r.id;
      moments.add(Happening(s.handNumber, said: r));
    }
    if (moments.length > 3000) moments.removeRange(0, moments.length - 3000);
  }

  void see(TableState s) {
    _note(s);
    if (s.view == null) return;
    if (hands.isNotEmpty && hands.last.handNumber == s.handNumber) {
      // The table keeps a finished hand on screen; its log only ever grows.
      if (s.log.length >= hands.last.log.length) hands.last = s;
    } else {
      hands.add(s);
      if (hands.length > keep) hands.removeAt(0);
    }
  }

  List<TableState> replayOf(TableState s) => replay(s, hideOwn: shared);

  final Map<String, (SeatStats, int)> _stats = {};

  /// What each seat's public play says about it, over finished hands. Only
  /// hands not counted before are read.
  SeatStats statsOf(int seat, String name) {
    var (out, upTo) = _stats['$seat $name'] ?? (SeatStats(), 0);
    for (final h in hands.reversed.takeWhile((h) => h.handNumber > upTo).toList().reversed) {
      if (!h.settled) break;
      if (seat < h.seats.length && h.seats[seat]?.name == name) out.add(h, seat);
      upTo = h.handNumber;
    }
    _stats['$seat $name'] = (out, upTo);
    return out;
  }
}

/// A hand played again: one state for every step, drawn like a live table.
/// Cards that came out by the end are open from the start.
List<TableState> replay(TableState s, {bool hideOwn = false}) {
  final v = s.view;
  if (v == null) return const [];
  final n = v.seats.length;
  final known = <int, List<Card>>{};
  for (final e in s.log) {
    if (e.type == 'show' || e.type == 'deal' && !(hideOwn && e.seat == s.me)) {
      if (e.cards.isNotEmpty) known[e.seat!] = e.cards;
    }
  }
  final stack = [
    for (var i = 0; i < n; i++)
      v.seats[i].stack + v.seats[i].committed - v.payouts[i]
  ];
  final bet = List.filled(n, 0), committed = List.filled(n, 0);
  final won = List.filled(n, 0), folded = List.filled(n, false);
  final board = <Card>[], log = <HandEvent>[], out = <TableState>[];
  var street = Street.preflop, current = 0, settled = false, open = false;

  const quiet = {'ante', 'smallBlind', 'bigBlind', 'straddle', 'deal', 'refund'};
  const acts = {'fold', 'check', 'call', 'bet', 'raise'};
  void frame(int next) {
    final to = next < s.log.length ? s.log[next] : null;
    out.add(TableState(
      version: out.length,
      phase: open || settled ? Phase.reveal : Phase.playing,
      handNumber: s.handNumber,
      me: s.me,
      seats: s.seats,
      view: HandView(
        rules: v.rules,
        me: s.me,
        button: v.button,
        seats: [
          for (var i = 0; i < n; i++)
            SeatView(
                stack: stack[i],
                bet: bet[i],
                committed: committed[i],
                folded: folded[i],
                dealt: v.seats[i].dealt,
                hole: v.seats[i].dealt ? known[i] : null)
        ],
        board: [...board],
        street: settled ? Street.done : street,
        toAct: to != null && acts.contains(to.type) ? to.seat! : -1,
        currentBet: current,
        pot: committed.fold(0, (a, b) => a + b),
        pots: const [],
        payouts: [...won],
        legal: null,
      ),
      log: [...log],
      turn: 0,
      boardShown: board.length,
      settled: settled,
      paused: false,
    ));
  }

  void pay(int i, int amount, {bool live = true}) {
    stack[i] -= amount;
    committed[i] += amount;
    if (live) bet[i] += amount;
  }

  for (final (k, e) in s.log.indexed) {
    final i = e.seat ?? -1;
    log.add(e);
    switch (e.type) {
      case 'ante':
        pay(i, e.amount, live: false);
      case 'smallBlind' || 'bigBlind' || 'straddle' || 'call':
        pay(i, e.amount);
        if (bet[i] > current) current = bet[i];
      case 'bet' || 'raise':
        pay(i, e.amount - bet[i]);
        current = e.amount;
      case 'fold':
        folded[i] = true;
      case 'board':
        board.addAll(e.cards);
        street = Street.values[street.index + 1];
        bet.fillRange(0, n, 0);
        current = 0;
      case 'refund':
        stack[i] += e.amount;
        committed[i] -= e.amount;
        bet[i] = bet[i] > e.amount ? bet[i] - e.amount : 0;
      case 'show':
        open = true;
      case 'win':
        settled = true;
        won[i] += e.amount;
        stack[i] += e.amount;
    }
    // Blinds and the deal are one step, and so are all shown hands and pots.
    final after = k + 1 < s.log.length ? s.log[k + 1].type : null;
    if (quiet.contains(e.type) && (after == null || quiet.contains(after))) {
      if (after != null) continue;
    } else if (e.type == 'refund') {
      continue;
    }
    if (after == e.type && (e.type == 'show' || e.type == 'win')) continue;
    frame(k + 1);
  }
  return out;
}

/// The numbers players read each other by. All from public actions.
class SeatStats {
  int hands = 0, played = 0, raised = 0, bets = 0, calls = 0;
  int flops = 0, showdowns = 0, wins = 0, net = 0;

  /// Hands this seat has turned over, newest last.
  final List<(int, List<Card>, String)> shown = [];

  void add(TableState s, int seat) {
    final v = s.view!;
    if (!v.seats[seat].dealt) return;
    hands++;
    final p = playedOf(s, seat, at: DateTime(2000), seconds: 0);
    num f(String k) => p.facts[k] ?? 0;
    if (f('vpip') > 0) played++;
    if (f('pfr') > 0) raised++;
    if (f('sawFlop') > 0) flops++;
    if (f('showdown') > 0) showdowns++;
    if (p.won) wins++;
    net += p.net;
    var early = true;
    for (final e in s.log) {
      if (e.type == 'board') early = false;
      if (e.seat != seat) continue;
      if (e.type == 'show') shown.add((s.handNumber, e.cards, e.label));
      if (early) continue;
      if (e.type == 'bet' || e.type == 'raise') bets++;
      if (e.type == 'call') calls++;
    }
  }

  double get vpip => hands == 0 ? 0 : played / hands;
  double get pfr => hands == 0 ? 0 : raised / hands;

  /// Bets and raises for each call after the flop. Null before any call.
  double? get aggression => calls == 0 ? null : bets / calls;

  /// One plain word for the style, once there is enough to go on.
  String get style {
    if (hands < 12) return '';
    final loose = vpip > .38, tight = vpip < .2;
    final pushy = pfr > vpip * .55;
    return loose
        ? (pushy ? 'Loose and aggressive' : 'Loose and passive')
        : tight
            ? (pushy ? 'Tight and aggressive' : 'Tight and passive')
            : (pushy ? 'Balanced, likes to raise' : 'Balanced, prefers to call');
  }
}

/// A few words on how a sitting is going, from what each hand made and what
/// was brought to the table. Empty when there is nothing to remark on.
String moodOf(List<int> nets, int brought) {
  if (nets.isEmpty || brought <= 0) return '';
  final total = nets.fold(0, (a, b) => a + b);
  int run(bool Function(int) good) =>
      nets.reversed.takeWhile(good).length;
  final up = run((n) => n > 0), down = run((n) => n < 0);
  final last = nets.last;
  if (up >= 5) return 'On fire';
  if (up >= 3) return 'Hot streak';
  if (last >= brought * .9) return 'Doubled up';
  if (last <= -brought * .5) return 'That one hurt';
  if (total >= brought * 2) return 'Running the table';
  if (total >= brought * .5) return 'Crushing it';
  if (down >= 6) return 'Ice cold';
  if (down >= 4) return 'Cold spell';
  if (total <= -brought * .6) return 'Digging out';
  if (up == 2) return 'Warming up';
  if (nets.length >= 8 && total > 0) return 'Grinding it out';
  if (nets.length >= 8 && total.abs() < brought * .03) return 'Treading water';
  return '';
}
