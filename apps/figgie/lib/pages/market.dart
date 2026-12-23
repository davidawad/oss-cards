import 'dart:math';

import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:table_kit/table_kit.dart';

/// Everything a row needs to know about one suit, and what tapping does.
class SuitMarket {
  SuitMarket(this.state, this.suit, this.first, this.send, {this.odds});
  final TableState state;
  final int suit;

  /// The price to open with when nobody has quoted.
  final int first;
  final void Function(Order) send;

  /// Chance of being the goal, when the player wants to see it.
  final double? odds;

  RoundView get v => state.view!;
  String get name => suitNames[suit];
  bool get live => state.canTrade;
  int get cash => v.me < 0 ? 0 : v.cash[v.me];
  int get held => v.hand[suit];
  int get net => v.me < 0 ? 0 : v.net[v.me][suit];
  Quote? get bid => v.bids[suit];
  Quote? get ask => v.offers[suit];
  int? get gap => bid == null || ask == null ? null : ask!.price - bid!.price;
  int? get last =>
      v.trades.where((e) => e.suit == suit).lastOrNull?.price;

  String who(int seat) {
    if (seat == v.me) return 'You';
    final n = state.seats[seat]?.name ?? '';
    return n.length > 9 ? n.split(' ').last : n;
  }

  // Beating the best quote by one, or opening one.
  int get bidTo => bid == null ? first : bid!.price + 1;
  bool get canBid =>
      live &&
      bid?.seat != v.me &&
      cash >= bidTo &&
      (ask == null || bidTo < ask!.price);
  int get askTo => ask == null ? first : ask!.price - 1;
  bool get canAsk =>
      live &&
      ask?.seat != v.me &&
      held > 0 &&
      askTo >= 1 &&
      (bid == null || askTo > bid!.price);

  bool get bidMine => bid != null && bid!.seat == v.me;
  bool get askMine => ask != null && ask!.seat == v.me;
  bool get canHit => live && bid != null && (bidMine || held > 0);
  bool get canLift => live && ask != null && (askMine || cash >= ask!.price);

  void raiseBid() => send(Order.bid(suit, bidTo));
  void lowerAsk() => send(Order.offer(suit, askTo));
  void hit() => send(bidMine
      ? Order(OrderKind.cancelBid, suit)
      : Order.sell(suit, bid!.price));
  void lift() => send(askMine
      ? Order(OrderKind.cancelOffer, suit)
      : Order.buy(suit, ask!.price));

  String get bidLabel => bid == null
      ? 'no bid for $name'
      : bidMine
          ? 'cancel your bid of ${bid!.price} for $name'
          : 'Sell $name at ${bid!.price}, to ${who(bid!.seat)}';
  String get askLabel => ask == null
      ? 'no offer for $name'
      : askMine
          ? 'cancel your offer of ${ask!.price} for $name'
          : 'Buy $name at ${ask!.price}, from ${who(ask!.seat)}';
}

Color _inkOn(Color c) =>
    c.computeLuminance() > .18 ? const Color(0xFF111111) : Colors.white;

/// A tappable price: what it does, how much, and whose it is.
class _Price extends StatelessWidget {
  const _Price(this.m, {required this.buying, required this.height, this.big = 24});
  final SuitMarket m;
  final bool buying;
  final double height, big;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final q = buying ? m.ask : m.bid;
    final mine = buying ? m.askMine : m.bidMine;
    final can = buying ? m.canLift : m.canHit;
    final color = s.color(buying ? 'high' : 'low');
    final fill = q == null
        ? Colors.transparent
        : mine
            ? s.raised
            : can
                ? color
                : color.withValues(alpha: .26);
    final ink = q == null
        ? s.dim
        : mine || !can
            ? s.text
            : _inkOn(color);
    final verb = q == null
        ? (buying ? 'No offer' : 'No bid')
        : mine
            ? 'Cancel'
            : buying
                ? 'Buy'
                : 'Sell';
    return Semantics(
      button: q != null,
      enabled: can,
      label: buying ? m.askLabel : m.bidLabel,
      excludeSemantics: true,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(s.radius * .7),
            side: BorderSide(color: q == null ? s.line : Colors.transparent)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: can ? (buying ? m.lift : m.hit) : null,
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: q == null
                      ? Text(verb,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(color: ink, fontSize: 12.5))
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          Text('${q.price}',
                              textScaler: TextScaler.noScaling,
                              style: s.number.copyWith(
                                  fontSize: big, height: 1.05, color: ink)),
                          Text(mine ? 'Yours, cancel' : '$verb, ${m.who(q.seat)}',
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                  fontSize: 11.5,
                                  color: ink.withValues(alpha: .82),
                                  fontWeight: FontWeight.w600)),
                        ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Beats the best price by one: up for a bid, down for an offer.
class _Nudge extends StatelessWidget {
  const _Nudge(this.m, {required this.buying, required this.height, this.words = false});
  final SuitMarket m;

  /// The side it quotes on: a bid to buy, or an offer to sell.
  final bool buying;
  final double height;
  final bool words;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final can = buying ? m.canBid : m.canAsk;
    final price = buying ? m.bidTo : m.askTo;
    final verb = buying ? 'Bid' : 'Offer';
    return Semantics(
      button: true,
      enabled: can,
      label: '$verb $price for ${m.name}',
      excludeSemantics: true,
      child: Opacity(
        opacity: can ? 1 : .28,
        child: Material(
          color: s.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(s.radius * .7),
              side: BorderSide(color: s.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: can ? (buying ? m.raiseBid : m.lowerAsk) : null,
            child: SizedBox(
              height: height,
              child: words
                  ? Center(
                      child: Text(can ? '$verb $price' : verb,
                          textScaler: TextScaler.noScaling,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)))
                  : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(buying ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                          size: 20, color: s.accent),
                      Text(can ? '$price' : '',
                          textScaler: TextScaler.noScaling,
                          style: s.number.copyWith(fontSize: 14, height: 1)),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The suit itself: its mark, how many you hold, and how that has changed.
class _SuitTile extends StatelessWidget {
  const _SuitTile(this.m, {required this.picked, required this.onPick, required this.height, this.wide = false});
  final SuitMarket m;
  final bool picked, wide;
  final VoidCallback onPick;
  final double height;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, l = context.look;
    final quiet = s.color('black').withValues(alpha: .62);
    final under = m.odds != null
        ? '${(m.odds! * 100).round()}% goal'
        : m.net == 0
            ? 'in hand'
            : '${m.net > 0 ? '+' : ''}${m.net}';
    final count = Row(mainAxisSize: MainAxisSize.min, children: [
      SuitMark(m.suit, 21),
      const SizedBox(width: 6),
      TweenAnimationBuilder<double>(
        key: ValueKey('${m.suit}-${m.state.round}-${m.held}'),
        tween: Tween(begin: 1.5, end: 1),
        duration: l.time(280),
        curve: Curves.easeOutBack,
        builder: (_, x, child) => Transform.scale(scale: x, child: child),
        child: Text('${m.held}',
            textScaler: TextScaler.noScaling,
            style: s.number.copyWith(
                fontSize: 22, height: 1.1, color: suitColor(l, m.suit))),
      ),
    ]);
    final note = Text(under,
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: 11, height: 1.15, color: quiet));
    return Semantics(
      button: true,
      selected: picked,
      label: '${m.name}, you hold ${m.held}',
      excludeSemantics: true,
      child: Material(
        color: s.color('card'),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(s.radius * .7),
            side: BorderSide(
                color: picked ? s.accent : s.color('cardLine'),
                width: picked ? 3 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPick,
          child: SizedBox(
            height: height,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: wide
                      ? Row(children: [count, const SizedBox(width: 10), note])
                      : Column(mainAxisSize: MainAxisSize.min, children: [count, note]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All four suits, drawn one of three ways.
class MarketBoard extends StatelessWidget {
  const MarketBoard(
      {super.key,
      required this.style,
      required this.markets,
      required this.picked,
      required this.onPick,
      required this.tight});
  final String style;
  final List<SuitMarket> markets;
  final int picked;
  final void Function(int) onPick;
  final bool tight;

  @override
  Widget build(BuildContext context) => switch (style) {
        'tiles' => _tiles(context),
        'buttons' => _buttons(),
        _ => _spread(context),
      };

  /// Bid, gap and ask side by side, over a price scale all suits share.
  Widget _spread(BuildContext context) {
    final s = context.skin;
    final h = tight ? 46.0 : 54.0;
    var top = 10;
    for (final m in markets) {
      for (final p in [m.bid?.price, m.ask?.price, m.last]) {
        if (p != null) top = max(top, p);
      }
    }
    // Steps, so the scale does not twitch with every quote.
    top = [10, 15, 20, 30, 50, 80, 120, 200, 400, 1000]
        .firstWhere((x) => x >= top, orElse: () => top);
    final head = TextStyle(
        color: s.dim, fontSize: 11.5, fontWeight: FontWeight.w600);
    Widget cell(int flex, Widget child) => Expanded(flex: flex, child: child);
    const gap = SizedBox(width: 5);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(children: [
          const SizedBox(width: 62),
          gap,
          const SizedBox(width: 34),
          gap,
          cell(10, Text('Bid', textAlign: TextAlign.center, style: head)),
          SizedBox(
              width: 44,
              child: Text('Gap', textAlign: TextAlign.center, style: head)),
          cell(10, Text('Ask', textAlign: TextAlign.center, style: head)),
          gap,
          const SizedBox(width: 34),
        ]),
      ),
      for (final m in markets)
        Padding(
          padding: EdgeInsets.only(bottom: tight ? 4 : 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 62,
                child: _SuitTile(m,
                    picked: picked == m.suit,
                    onPick: () => onPick(m.suit),
                    height: h + 9)),
            gap,
            Expanded(
              child: Column(children: [
                Row(children: [
                  SizedBox(
                      width: 34, child: _Nudge(m, buying: true, height: h)),
                  gap,
                  cell(10, _Price(m, buying: false, height: h)),
                  SizedBox(
                    width: 44,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(m.gap == null ? '–' : '${m.gap}',
                          textScaler: TextScaler.noScaling,
                          semanticsLabel: m.gap == null
                              ? 'no spread in ${m.name}'
                              : 'spread of ${m.gap} in ${m.name}',
                          style: s.number.copyWith(
                              fontSize: 17,
                              color: m.gap == null ? s.dim : s.text)),
                      if (m.last case final p?)
                        FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('last $p',
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(fontSize: 10.5, color: s.dim))),
                    ]),
                  ),
                  cell(10, _Price(m, buying: true, height: h)),
                  gap,
                  SizedBox(
                      width: 34, child: _Nudge(m, buying: false, height: h)),
                ]),
                SizedBox(
                  height: 9,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _TrackPainter(m.bid?.price, m.ask?.price, m.last,
                        top, s.line, s.color('low'), s.color('high'), s.dim),
                  ),
                ),
              ]),
            ),
          ]),
        ),
    ]);
  }

  /// Two by two, each suit a trading ticket: sell on the left, buy on the
  /// right, the gap between them.
  Widget _tiles(BuildContext context) {
    final s = context.skin;
    final h = tight ? 46.0 : 60.0;
    Widget tile(SuitMarket m) => Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
              color: s.surface, borderRadius: BorderRadius.circular(s.radius)),
          child: Column(children: [
            _SuitTile(m,
                picked: picked == m.suit,
                onPick: () => onPick(m.suit),
                height: tight ? 30 : 36,
                wide: true),
            const SizedBox(height: 5),
            Stack(alignment: Alignment.center, children: [
              Row(children: [
                Expanded(child: _Price(m, buying: false, height: h, big: 26)),
                const SizedBox(width: 4),
                Expanded(child: _Price(m, buying: true, height: h, big: 26)),
              ]),
              if (m.gap != null)
                IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                        color: s.bg, borderRadius: BorderRadius.circular(9)),
                    child: Text('${m.gap}',
                        textScaler: TextScaler.noScaling,
                        semanticsLabel: 'spread of ${m.gap}',
                        style: s.number.copyWith(fontSize: 13)),
                  ),
                ),
            ]),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(
                  child: _Nudge(m, buying: true, height: tight ? 28 : 34, words: true)),
              const SizedBox(width: 4),
              Expanded(
                  child: _Nudge(m, buying: false, height: tight ? 28 : 34, words: true)),
            ]),
          ]),
        );
    return Column(children: [
      for (var i = 0; i < markets.length; i += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(children: [
            Expanded(child: tile(markets[i])),
            const SizedBox(width: 7),
            Expanded(child: tile(markets[i + 1])),
          ]),
        ),
    ]);
  }

  /// One wide row per suit, everything a button.
  Widget _buttons() {
    final h = tight ? 58.0 : 68.0;
    const gap = SizedBox(width: 5);
    return Column(children: [
      for (final m in markets)
        Padding(
          padding: EdgeInsets.only(bottom: tight ? 5 : 7),
          child: Row(children: [
            Expanded(flex: 6, child: _Nudge(m, buying: true, height: h)),
            gap,
            Expanded(flex: 10, child: _Price(m, buying: false, height: h)),
            gap,
            Expanded(
                flex: 8,
                child: _SuitTile(m,
                    picked: picked == m.suit,
                    onPick: () => onPick(m.suit),
                    height: h)),
            gap,
            Expanded(flex: 10, child: _Price(m, buying: true, height: h)),
            gap,
            Expanded(flex: 6, child: _Nudge(m, buying: false, height: h)),
          ]),
        ),
    ]);
  }
}

/// Where bid and ask stand on the scale, with the last trade marked.
class _TrackPainter extends CustomPainter {
  _TrackPainter(this.bid, this.ask, this.last, this.top, this.track,
      this.bidInk, this.askInk, this.lastInk);
  final int? bid, ask, last;
  final int top;
  final Color track, bidInk, askInk, lastInk;

  @override
  void paint(Canvas c, Size z) {
    final y = z.height - 3.5;
    double x(int p) => 3 + (z.width - 6) * (p / top).clamp(0, 1);
    Paint line(Color k, double w) => Paint()
      ..color = k
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(3, y), Offset(z.width - 3, y), line(track, 2));
    if (bid != null && ask != null) {
      c.drawLine(Offset(x(bid!), y), Offset(x(ask!), y),
          line(lastInk.withValues(alpha: .7), 4));
    }
    if (last != null) {
      c.drawLine(Offset(x(last!), y - 3), Offset(x(last!), y + 3), line(lastInk, 1.5));
    }
    if (bid != null) c.drawCircle(Offset(x(bid!), y), 3.4, Paint()..color = bidInk);
    if (ask != null) c.drawCircle(Offset(x(ask!), y), 3.4, Paint()..color = askInk);
  }

  @override
  bool shouldRepaint(_TrackPainter o) =>
      o.bid != bid || o.ask != ask || o.last != last || o.top != top;
}

/// How many of each suit a player has gained or lost since the deal. Anyone
/// could work this out from the trades.
class NetLine extends StatelessWidget {
  const NetLine(this.net, {super.key});
  final List<int> net;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(children: [
        for (final suit in const [3, 0, 2, 1])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Opacity(
              opacity: net[suit] == 0 ? .35 : 1,
              child: Row(children: [
                SuitMark(suit, 10,
                    color: suit == 0 || suit == 3 ? s.text : s.color('red')),
                const SizedBox(width: 2),
                Text(net[suit] == 0 ? '0' : '${net[suit] > 0 ? '+' : ''}${net[suit]}',
                    textScaler: TextScaler.noScaling,
                    semanticsLabel: '${net[suit]} ${suitNames[suit]}',
                    style: s.number.copyWith(
                        fontSize: 11.5,
                        color: net[suit] > 0
                            ? s.color('high')
                            : net[suit] < 0
                                ? s.color('low')
                                : s.dim)),
              ]),
            ),
          ),
      ]),
    );
  }
}
