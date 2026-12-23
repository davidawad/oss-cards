import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';

/// What a chart says to do with a hand.
enum Play {
  value('v'),
  bluff('b'),
  call('c'),

  /// Played so far, and now let go.
  fold('f'),

  /// Never in this range to begin with.
  out('.');

  const Play(this.code);
  final String code;
}

/// The decision a chart is about.
enum Moment {
  open('First in', 'First to raise'),
  raised('Raised', 'Facing a raise'),
  reraised('Re-raised', 'Your raise was raised'),
  limped('Limped', 'Your call was raised');

  const Moment(this.short, this.label);
  final String short, label;

  String name(Play p) => switch ((this, p)) {
        (open, Play.value) => 'Raise',
        (open, Play.bluff) => 'Raise as a bluff',
        (open, Play.call) => 'Just call',
        (raised || limped, Play.value) => 'Re-raise',
        (reraised, Play.value) => 'Raise again',
        (_, Play.bluff) => '${name(Play.value)} as a bluff',
        (_, Play.call) => 'Call',
        (_, Play.fold) => 'Fold now',
        (open, Play.out) => 'Fold',
        (raised, Play.out) => 'Fold',
        (_, Play.out) => 'Not in this range',
      };
}

/// Seats at a nine-handed table, first to act before the flop to last.
const chartSeats = ['UTG', 'UTG+1', 'UTG+2', 'LJ', 'HJ', 'CO', 'BTN', 'SB', 'BB'];
const _seatNames = {
  'UTG': 'first to act',
  'UTG+1': 'second to act',
  'UTG+2': 'third to act',
  'LJ': 'the lojack',
  'HJ': 'the hijack',
  'CO': 'the cutoff',
  'BTN': 'the button',
  'SB': 'the small blind',
  'BB': 'the big blind',
};
String seatName(String code) => _seatNames[code]!;

class PreflopChart {
  PreflopChart._(this.moment, this.me, this.foe, this._cells);
  final Moment moment;

  /// The seats this chart covers. A raise from either of two seats can share
  /// one chart.
  final List<String> me, foe;
  final String _cells;

  /// Column [x], row [y]: suited hands above the diagonal.
  Play at(int x, int y) => _byCode[_cells[y * 13 + x]]!;
  static final _byCode = {for (final p in Play.values) p.code: p};

  Play of(String hand) {
    final (x, y) = cellOf(hand);
    return at(x, y);
  }

  /// How many of the 1326 hands take each play.
  late final Map<Play, int> hands = () {
    final n = {for (final p in Play.values) p: 0};
    for (var y = 0; y < 13; y++) {
      for (var x = 0; x < 13; x++) {
        n.update(at(x, y), (t) => t + combosAt(x, y));
      }
    }
    return n;
  }();
}

int combosAt(int x, int y) => x == y ? 6 : x > y ? 4 : 12;

/// How many ways to hold "AKs", "77" or "T9o".
int combosOf(String hand) => hand.length == 2 ? 6 : hand.endsWith('s') ? 4 : 12;

/// "AKs" to its column and row.
(int, int) cellOf(String hand) {
  final a = 12 - rankChars.indexOf(hand[0]), b = 12 - rankChars.indexOf(hand[1]);
  return hand.endsWith('s') ? (b, a) : (a, b);
}

String handAt(int x, int y) {
  final a = rankChars[12 - (x < y ? x : y)], b = rankChars[12 - (x < y ? y : x)];
  return x == y ? '$a$b' : '$a$b${x > y ? 's' : 'o'}';
}

class ChartBook {
  ChartBook(this.charts, this.source);
  final List<PreflopChart> charts;
  final String source;

  factory ChartBook.parse(String json) {
    final j = jsonDecode(json) as Map<String, Object?>;
    List<String> seats(Object? v) => (v as List).cast();
    return ChartBook([
      for (final Map<Object?, Object?> c in (j['charts'] as List).cast())
        PreflopChart._(Moment.values.byName(c['when'] as String),
            seats(c['me']), seats(c['foe']), c['cells'] as String)
    ], j['source'] as String);
  }

  /// The charts once [load] has finished.
  static ChartBook? loaded;

  /// Null when this build ships without the charts.
  static Future<ChartBook?> load() async {
    try {
      return loaded ??= ChartBook.parse(
          await rootBundle.loadString('assets/charts/preflop.json'));
    } on Error {
      return null; // No such asset.
    }
  }

  PreflopChart? find(Moment m, String me, [String? foe]) => charts
      .where((c) =>
          c.moment == m &&
          c.me.contains(me) &&
          (foe == null || c.foe.isEmpty || c.foe.contains(foe)))
      .firstOrNull;

  List<String> seatsOf(Moment m) => [
        for (final s in chartSeats)
          if (find(m, s) != null) s
      ];
  List<String> foesOf(Moment m, String me) => [
        for (final s in chartSeats)
          if (charts.any((c) =>
              c.moment == m && c.me.contains(me) && c.foe.contains(s)))
            s
      ];
}

/// The chart that fits a hand in progress, and every way it does not.
class ChartSpot {
  const ChartSpot(this.moment, this.me, this.foe, this.notes);
  final Moment moment;
  final String me;
  final String? foe;

  /// Plain sentences: where this table differs from what the chart assumes.
  final List<String> notes;

  /// Null before a hand is dealt to this player.
  static ChartSpot? of(TableState s) {
    final v = s.view;
    if (v == null || s.me < 0 || !v.seats[s.me].dealt) return null;
    final notes = <String>[];
    final dealt = [
      for (var k = 0; k < v.seats.length; k++)
        if (v.seats[(v.button + k) % v.seats.length].dealt)
          (v.button + k) % v.seats.length
    ];
    final headsUp = dealt.length == 2;
    // Counted back from the button, which is where position comes from.
    String seat(int i) {
      final k = dealt.indexOf(i);
      if (headsUp) return k == 0 ? 'SB' : 'BB';
      if (k == 1) return 'SB';
      if (k == 2) return 'BB';
      final back = (dealt.length - k) % dealt.length;
      return chartSeats[(6 - back).clamp(0, 6)];
    }

    final me = seat(s.me);
    final end = s.log.indexWhere((e) => e.type == 'board');
    final moves = [
      for (final e in end < 0 ? s.log : s.log.sublist(0, end))
        if (const {'fold', 'call', 'bet', 'raise'}.contains(e.type)) e
    ];
    final raises = [
      for (final (i, e) in moves.indexed)
        if (e.type == 'raise' || e.type == 'bet') i
    ];
    int by(int i) => moves[i].seat!;
    bool called(int from, int to, {bool me = false}) => moves
        .sublist(from, to)
        .any((e) => e.type == 'call' && (e.seat == s.me) == me);

    var moment = Moment.open;
    String? foe;
    if (raises.isEmpty || by(raises.first) == s.me && raises.length == 1) {
      final upTo = raises.isEmpty ? moves.length : raises.first;
      if (called(0, upTo)) {
        notes.add('Someone called before you, and the chart is for a pot '
            'nobody has entered.');
      } else if (me == 'BB') {
        notes.add('Nobody has raised, so there is nothing to decide yet.');
      }
    } else {
      // The last raise that this player has to answer or did answer.
      final mine = raises.where((i) => by(i) == s.me).firstOrNull;
      final last = raises.length;
      if (mine != null && mine == raises.first) {
        moment = Moment.reraised;
        foe = seat(by(raises[1]));
        if (last > 2 && by(raises[2]) != s.me || last > 3) {
          notes.add('There have been more raises than the charts cover.');
        } else if (called(raises[0], raises[1])) {
          notes.add('Someone called your raise first, which the chart leaves out.');
        }
      } else {
        foe = seat(by(raises.first));
        if (called(0, raises.first, me: true)) {
          if (me == 'SB' && foe == 'BB') {
            moment = Moment.limped;
          } else {
            moment = Moment.raised;
            notes.add('You called before the raise. The charts cover that only '
                'from the small blind against the big blind.');
          }
        } else {
          moment = Moment.raised;
          if (last > 1 && mine == null) {
            notes.add('There was a second raise before you. The charts cover '
                'only one, so play far fewer hands than this.');
          } else if (last > 2) {
            notes.add('There have been more raises than the charts cover.');
          } else if (called(raises.first,
              mine ?? (raises.length > 1 ? raises[1] : moves.length))) {
            notes.add('Someone has called the raise too, which the chart leaves out.');
          }
        }
      }
    }

    final r = v.rules;
    if (r.variant != Variant.holdem) {
      notes.insert(0,
          'These charts are for Texas hold\'em and do not fit ${r.variant.label}.');
    }
    if (r.betting != Betting.noLimit) {
      notes.add('The charts assume no-limit betting.');
    }
    if (r.straddle && !headsUp) notes.add('The charts assume no straddle.');
    if (headsUp) {
      notes.add('With two players the button is also the small blind. This is '
          'the closest chart: the small blind after everyone else folds.');
    }
    if (dealt.length > 9 && seat(s.me) == 'UTG' &&
        dealt.length - dealt.indexOf(s.me) > 6) {
      notes.add('With ten players you act even earlier, so play a little tighter.');
    }
    int whole(int i) => v.seats[i].stack + v.seats[i].committed;
    final rivals = [
      for (final i in dealt)
        if (i != s.me) whole(i)
    ];
    final deep = rivals.isEmpty
        ? 0
        : rivals.reduce((a, b) => a > b ? a : b).clamp(0, whole(s.me));
    // Winnings are already in the stack once a hand is over.
    if (!s.settled && deep < 50 * r.bigBlind) {
      notes.add('Stacks here are ${(deep / r.bigBlind).round()} big blinds. '
          'The charts fit 50 or more.');
    }
    return ChartSpot(moment, me, foe, notes);
  }
}
