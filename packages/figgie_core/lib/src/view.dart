import 'package:cards/cards.dart';

import 'deck.dart';
import 'round.dart';
import 'rules.dart';

/// Everything one seat may know. Until the round is settled it holds no other
/// hand, no deck and no goal suit.
class RoundView {
  const RoundView({
    required this.rules,
    required this.me,
    required this.hand,
    required this.dealt,
    required this.holding,
    required this.cash,
    required this.startCash,
    required this.cards,
    required this.net,
    required this.floor,
    required this.bids,
    required this.offers,
    required this.tape,
    required this.tapeLength,
    this.reveal,
  });

  /// [me] is -1 for a spectator. [tail] keeps only the latest quotes; trades
  /// are always all there.
  factory RoundView.of(Round r, int me, {int tail = 1 << 30}) {
    final n = r.rules.players;
    final from = r.tape.length > tail ? r.tape.length - tail : 0;
    return RoundView(
      rules: r.rules,
      me: me,
      hand: me < 0 ? const [0, 0, 0, 0] : r.hands[me],
      dealt: me < 0 ? const [0, 0, 0, 0] : r.dealt[me],
      holding: me < 0 ? const [] : r.holding[me],
      cash: r.cash,
      startCash: r.startCash,
      cards: [for (final h in r.hands) h.fold(0, (a, b) => a + b)],
      net: [
        for (var p = 0; p < n; p++) [for (var s = 0; s < 4; s++) r.net(p, s)]
      ],
      floor: r.floor,
      bids: r.bids,
      offers: r.offers,
      tape: [
        for (final e in r.tape)
          if (e.index >= from || e.kind == EventKind.trade) e
      ],
      tapeLength: r.tape.length,
      reveal: r.over ? Reveal(r.deck, r.dealt, r.hands, r.holding, r.settlement!) : null,
    );
  }

  final RoundRules rules;
  final int me;

  /// This seat's cards per suit now, and as dealt.
  final List<int> hand, dealt;

  /// This seat's actual cards. The numbers mean nothing in the rules.
  final List<Card> holding;

  /// Public per seat: chips, how many cards, cards gained per suit since the
  /// deal, and the fewest per suit they must have been dealt.
  final List<int> cash, cards;

  /// Chips each seat had before this round's ante.
  final List<int> startCash;
  final List<List<int>> net, floor;
  final List<Quote?> bids, offers;

  /// Every trade and the latest quotes; [tapeLength] counts every event.
  final List<TapeEvent> tape;
  final int tapeLength;
  final Reveal? reveal;

  List<TapeEvent> get trades =>
      [for (final e in tape) if (e.kind == EventKind.trade) e];

  Map<String, Object?> toJson() => {
        'rules': rules.toJson(),
        'me': me,
        'hand': _named(hand),
        'dealt': _named(dealt),
        'holding': [for (final c in holding) cardName(c)],
        'cash': cash,
        'startCash': startCash,
        'cards': cards,
        'net': net.map(_named).toList(),
        'floor': floor.map(_named).toList(),
        'market': {
          for (var s = 0; s < 4; s++)
            suitNames[s]: {
              'bid': bids[s]?.toJson(),
              'offer': offers[s]?.toJson(),
            }
        },
        'tape': [for (final e in tape) e.toJson()],
        'tapeLength': tapeLength,
        'reveal': reveal?.toJson(),
      };

  factory RoundView.fromJson(Map<String, Object?> j) {
    final market = j['market'] as Map;
    return RoundView(
      rules: RoundRules.fromJson((j['rules'] as Map).cast()),
      me: j['me'] as int,
      hand: _read(j['hand']),
      dealt: _read(j['dealt']),
      holding: _cards(j['holding']),
      cash: (j['cash'] as List).cast(),
      startCash: (j['startCash'] as List).cast(),
      cards: (j['cards'] as List).cast(),
      net: [for (final x in j['net'] as List) _read(x)],
      floor: [for (final x in j['floor'] as List) _read(x)],
      bids: [for (final s in suitNames) Quote.read((market[s] as Map)['bid'])],
      offers: [
        for (final s in suitNames) Quote.read((market[s] as Map)['offer'])
      ],
      tape: [
        for (final e in j['tape'] as List) TapeEvent.fromJson((e as Map).cast())
      ],
      tapeLength: j['tapeLength'] as int,
      reveal: j['reveal'] == null
          ? null
          : Reveal.fromJson((j['reveal'] as Map).cast()),
    );
  }
}

Map<String, int> _named(List<int> x) =>
    {for (var s = 0; s < 4; s++) suitNames[s]: x[s]};
List<Card> _cards(Object? j) =>
    [for (final c in j as List) parseCard(c as String)];
List<int> _read(Object? j) => [for (final s in suitNames) (j as Map)[s] as int];

/// What is turned over at the end.
class Reveal {
  const Reveal(
      this.deck, this.dealt, this.hands, this.holding, this.settlement);
  final Deck deck;
  final List<List<int>> dealt, hands;
  final List<List<Card>> holding;
  final Settlement settlement;

  Map<String, Object> toJson() => {
        'goal': suitNames[deck.goal],
        'twelve': suitNames[deck.twelve],
        'eight': suitNames[deck.eight],
        'dealt': dealt.map(_named).toList(),
        'hands': hands.map(_named).toList(),
        'holding': [
          for (final h in holding) [for (final c in h) cardName(c)]
        ],
        'settlement': settlement.toJson(),
      };
  factory Reveal.fromJson(Map<String, Object?> j) {
    final twelve = parseSuit(j['twelve'] as String);
    final eight = parseSuit(j['eight'] as String);
    return Reveal(
      allDecks.firstWhere((d) => d.twelve == twelve && d.eight == eight),
      [for (final x in j['dealt'] as List) _read(x)],
      [for (final x in j['hands'] as List) _read(x)],
      [for (final x in j['holding'] as List) _cards(x)],
      Settlement.fromJson((j['settlement'] as Map).cast()),
    );
  }
}
