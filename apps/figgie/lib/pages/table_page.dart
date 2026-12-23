import 'dart:async';
import 'dart:math';

import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:flutter/services.dart';
import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:table_kit/table_kit.dart';

import '../app.dart';
import 'market.dart';
import 'report_page.dart';
import 'reveal.dart';
import 'study_sheet.dart';
import 'tape.dart';
import 'ticker.dart';

/// Suits from top to bottom: partners of one colour sit together.
const rowOrder = [3, 0, 2, 1];

class TablePage extends StatefulWidget {
  const TablePage(this.app, this.game, {super.key});
  final App app;
  final Game game;
  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  late TableState _s = widget.game.link.state;
  late final StreamSubscription<TableState> _sub;
  late final Timer _second;
  late int _price = _c.get('play.price');
  int _suit = rowOrder.first;

  /// Exact odds per suit, kept until the facts change.
  String _oddsKey = '';
  List<double> _odds = const [0, 0, 0, 0];

  Config get _c => widget.app.config;
  TableLink get _link => widget.game.link;

  @override
  void initState() {
    super.initState();
    _sub = _link.states.listen((s) {
      if (!mounted) return;
      final newRound = s.round != _s.round;
      final bell = _s.phase == Phase.trading && s.phase == Phase.reveal;
      widget.game.history.see(s);
      _notice(_s, s);
      setState(() => _s = s);
      if ((bell || newRound) && _c.get<bool>('motion.haptics')) {
        HapticFeedback.mediumImpact();
      }
    });
    _second = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted || _s.paused || _s.phase == Phase.waiting) return;
      final secs = (_s.remaining.inMilliseconds / 1000).ceil();
      if (_s.phase == Phase.trading && !_s.byTurns && secs != _tick && secs > 0 && secs <= 10) {
        widget.app.sounds.play('tick');
      }
      _tick = secs;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    _second.cancel();
    super.dispose();
  }

  int _tick = 0;
  final _air = GlobalKey<ChipAirState>();

  /// Where each player was last drawn, for chips to fly between.
  Offset Function(int seat)? _seatAt;

  /// Sounds and flying chips for whatever just happened.
  void _notice(TableState old, TableState now) {
    final play = widget.app.sounds.play, v = now.view;
    if (now.phase == Phase.trading && old.round != now.round) play('start');
    if (old.phase == Phase.trading && now.phase == Phase.reveal) {
      play('bell');
      if (v != null && v.me >= 0 && v.cash[v.me] > v.startCash[v.me]) {
        play('over');
      }
    }
    if (now.byTurns && now.canTrade && old.toAct != now.toAct) play('turn');
    if (v == null || now.phase != Phase.trading) return;
    final seen = old.round == now.round ? old.view?.trades.length ?? 0 : 0;
    for (final e in v.trades.skip(seen)) {
      play(e.buyer == v.me
          ? 'buy'
          : e.seller == v.me
              ? 'sell'
              : 'trade');
      final at = _seatAt, who = now.seats[e.buyer];
      if (at == null || who == null) continue;
      final chip = ChipSpec.parse(who.chip, seed: seedOf(who.name));
      _air.currentState?.launch(tripsOf(
          List.filled(chipCount(e.price, 4).clamp(1, 6), chip),
          at(e.buyer),
          at(e.seller)));
    }
  }

  Future<void> _send(Order o) async {
    try {
      await _link.act(o);
      if (_c.get<bool>('motion.haptics')) HapticFeedback.selectionClick();
    } on Exception catch (e) {
      // Prices move under a finger; say so briefly and carry on.
      widget.app.sounds.play('refused');
      if (mounted) say(context, _sentence('$e'));
    }
  }

  static String _sentence(String t) =>
      '${t[0].toUpperCase()}${t.substring(1)}${t.endsWith('.') ? '' : '.'}';

  List<double> _goalOdds(RoundView v) {
    final f = Facts.of(v);
    if (f.key != _oddsKey) {
      _oddsKey = f.key;
      _odds = goalOdds(deckOdds(f));
    }
    return _odds;
  }

  /// The last remark this player has had the chat open for.
  int _read = 0;

  AvatarSpec _faceOf(int seat, String name) {
    final info = _s.seats.elementAtOrNull(seat);
    return AvatarSpec.parse(info?.name == name ? info!.avatar : '',
        seed: seedOf(name));
  }

  Future<void> _chat() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ChatSheet(
          said: () => _s.talk,
          changes: _link.states,
          me: _s.me,
          faceOf: _faceOf,
          onSay: _link.say),
    );
    if (mounted) setState(() => _read = _s.talk.lastOrNull?.id ?? 0);
  }

  void _pause() => widget.game.table?.pause(!_s.paused);

  Future<void> _endTurn() async {
    try {
      await _link.endTurn();
    } on Exception catch (e) {
      if (mounted) say(context, _sentence('$e'));
    }
  }

  void _report() {
    final all = widget.game.history.rounds;
    if (all.isEmpty) return;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ReportPage(all)));
  }

  Future<void> _menu() async {
    final leave = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _TableMenu(widget.app, widget.game, _s),
    );
    if (leave == true) await _leave();
  }

  Future<void> _leave() => leaveTable(context, widget.app);

  void _sheet(Widget child) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => child);

  @override
  Widget build(BuildContext context) {
    final v = _s.view;
    final Widget body;
    if (_s.phase == Phase.waiting || v == null) {
      body = _lobby();
    } else if (v.reveal != null) {
      body = RevealView(
        state: _s,
        onNext: widget.game.table == null || _s.phase == Phase.finished
            ? null
            : widget.game.table!.next,
        onLeave: _leave,
        onReport: widget.game.history.rounds.isEmpty ? null : _report,
      );
    } else {
      body = _market(v);
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) _menu();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(children: [_top(v), Expanded(child: body)]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _top(RoundView? v) {
    final s = context.skin;
    final left = _s.remaining, trading = _s.phase == Phase.trading;
    final secs = (left.inMilliseconds / 1000).ceil();
    final share = _s.length == Duration.zero
        ? 0.0
        : (left.inMilliseconds / _s.length.inMilliseconds).clamp(0.0, 1.0);
    final turns = trading && _s.byTurns;
    final hurry = trading && !turns && secs <= 15;
    return Column(children: [
      SizedBox(
        height: 50,
        child: Row(children: [
          IconButton(
              tooltip: 'Table menu',
              onPressed: _menu,
              icon: Icon(Icons.menu, color: s.dim)),
          TalkButton(
              fresh: (_s.talk.lastOrNull?.id ?? 0) > _read, onTap: _chat),
          Expanded(
            child: Text(
              _link.lost
                  ? 'Reconnecting'
                  : _s.paused
                      ? 'Paused'
                      : turns
                          ? _s.canTrade
                              ? 'Your turn'
                              : '${_s.seats[max(0, _s.toAct)]?.name.split(' ').last ?? ''}, round ${_s.lap} of ${_s.laps}'
                          : trading
                          ? '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}'
                          : 'Round ${max(1, _s.round)}',
              textAlign: TextAlign.center,
              style: s.number.copyWith(
                  fontSize: 21, color: hurry ? s.color('low') : s.text),
            ),
          ),
          if (widget.game.table != null && _s.phase != Phase.finished)
            IconButton(
                tooltip: _s.paused ? 'Resume' : 'Pause',
                onPressed: _pause,
                icon: Icon(_s.paused ? Icons.play_arrow : Icons.pause,
                    color: _s.paused ? s.accent : s.dim)),
          IconButton(
              tooltip: 'Study the odds',
              onPressed: trading && v != null && v.me >= 0
                  ? () => _sheet(StudySheet(_link))
                  : null,
              icon: Icon(Icons.insights,
                  color: trading ? s.accent : s.dim)),
        ]),
      ),
      SizedBox(
        height: 2,
        child: trading
            ? LinearProgressIndicator(
                value: turns ? (_s.lap - 1) / _s.laps : share,
                minHeight: 2,
                color: hurry ? s.color('low') : s.accent,
                backgroundColor: s.line)
            : ColoredBox(color: s.line, child: const SizedBox.expand()),
      ),
      if (v != null && trading && _c.get<bool>('look.ticker'))
        PriceTicker(_s,
            onTap: () => _sheet(TapeSheet(() => _link.state, _link))),
    ]);
  }

  Widget _lobby() {
    final s = context.skin, t = widget.game.table, d = widget.game.doors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(t == null ? 'Waiting for the host to start' : 'Waiting for players',
              textAlign: TextAlign.center,
              style: s.title.copyWith(fontSize: 26)),
          const SizedBox(height: 8),
          Text(
              '${_s.seats.nonNulls.length} of ${_s.seats.length} chairs taken',
              style: TextStyle(color: s.dim)),
          const SizedBox(height: 20),
          if (d.open) DoorCard(d),
          if (d.problem != null)
            Text(d.problem!, style: TextStyle(color: s.dim)),
          if (t != null) ...[
            const SizedBox(height: 14),
            Pill('Fill with CPUs', strong: true, onTap: t.fill),
          ],
        ]),
      ),
    );
  }

  Widget _market(RoundView v) => LayoutBuilder(builder: (context, box) {
        final tight = box.maxHeight < 640;
        final hand = tight ? 56.0 : 84.0, w = box.maxWidth;
        final others = [
          for (var i = 0; i < v.rules.players; i++) if (i != v.me) i
        ];
        _seatAt = (seat) => seat == v.me
            ? Offset(w / 2, box.maxHeight - 150 - hand / 2)
            : Offset(
                12 + (w - 24) * (others.indexOf(seat) + .5) / others.length, 36);
        return Stack(children: [
          Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(children: [
            _players(v),
            Expanded(
              child: TapeGlance(_s,
                  onTap: () => _sheet(TapeSheet(() => _link.state, _link))),
            ),
            MarketBoard(
              style: _c.get('look.market'),
              tight: tight,
              picked: _suit,
              onPick: (suit) => setState(() => _suit = suit),
              markets: [
                for (final suit in rowOrder)
                  SuitMarket(_s, suit, _price, _send,
                      odds: _c.get<bool>('study.auto') && v.me >= 0
                          ? _goalOdds(v)[suit]
                          : null)
              ],
            ),
            if (v.me >= 0)
              Padding(
                padding: EdgeInsets.fromLTRB(4, tight ? 0 : 4, 4, tight ? 6 : 10),
                child: Semantics(
                  label: 'Your hand',
                  container: true,
                  child: HandFan(v.holding,
                      height: hand,
                      order: rowOrder,
                      deal: _s.round,
                      picked: _suit,
                      onPick: (suit) => setState(() => _suit = suit)),
                ),
              ),
            _dial(v, tight),
          ]),
          ),
          Positioned.fill(child: ChipAir(key: _air, radius: 8)),
          if (_c.get<bool>('talk.bubbles'))
            Positioned(
              right: 10,
              top: 82,
              child: TalkBubbles(_s.talk, faceOf: _faceOf, onTap: _chat),
            ),
        ]);
      });

  Widget _players(RoundView v) {
    final s = context.skin, l = context.look;
    final last = v.trades.lastOrNull;
    return Row(children: [
      for (var i = 0; i < v.rules.players; i++)
        if (i != v.me)
          Expanded(
            child: AnimatedContainer(
              duration: l.time(200),
              height: _c.get<bool>('look.nets') ? 64 : 50,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: s.surface,
                borderRadius: BorderRadius.circular(s.radius * .8),
                border: Border.all(
                    color: _s.toAct == i
                        ? s.accent
                        : last != null && (last.buyer == i || last.seller == i)
                            ? s.dim
                            : s.line,
                    width: _s.toAct == i ? 2 : 1),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Row(children: [
                if (_s.seats[i] case final who?
                    when _c.get<String>('look.faces') != 'none')
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Avatar(
                        AvatarSpec.parse(who.avatar, seed: seedOf(who.name)),
                        name: who.name,
                        size: 28),
                  ),
                Expanded(child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(_s.seats[i]?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            color: s.dim,
                            fontWeight: FontWeight.w600)),
                    Text(commas(v.cash[i]),
                        semanticsLabel: '${v.cash[i]} chips',
                        style: s.number.copyWith(fontSize: 14.5)),
                  ])),
              ]),
                if (_c.get<bool>('look.nets')) ...[
                  const SizedBox(height: 3),
                  NetLine(v.net[i]),
                ],
              ]),
            ),
          ),
    ]);
  }

  /// Says what the dial's price will really do: quote, or trade at the price
  /// already on screen.
  Widget _dialButton(RoundView v, bool buying) {
    final bid = v.bids[_suit], offer = v.offers[_suit];
    final cash = v.cash[v.me], held = v.hand[_suit];
    final facing = buying ? offer : bid, beside = buying ? bid : offer;
    final crosses = facing != null &&
        (buying ? _price >= facing.price : _price <= facing.price);
    final better = beside == null ||
        (buying ? _price > beside.price : _price < beside.price);
    final p = crosses ? facing.price : _price;
    final ok = _s.canTrade &&
        (buying ? cash >= p : held > 0) &&
        (crosses ? facing.seat != v.me : better);
    final order = crosses
        ? (buying ? Order.buy(_suit, p) : Order.sell(_suit, p))
        : (buying ? Order.bid(_suit, p) : Order.offer(_suit, p));
    final verb = crosses
        ? (buying ? 'Buy' : 'Sell')
        : (buying ? 'Bid' : 'Offer');
    return Pill('$verb $p', height: 50, onTap: ok ? () => _send(order) : null);
  }

  /// Any price for the chosen suit, within a thumb's reach.
  Widget _dial(RoundView v, bool tight) {
    final s = context.skin;
    if (v.me < 0) return const SizedBox();
    final cash = v.cash[v.me], top = max(1, min(v.rules.maxPrice, 999));
    void to(int p) => setState(() => _price = p.clamp(1, top));
    Widget step(IconData icon, String tip, int by) => SizedBox(
          width: 46,
          height: 46,
          child: _HoldButton(
            tooltip: tip,
            onStep: () => to(_price + by),
            child: Icon(icon, color: s.text),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
          color: s.surface, borderRadius: BorderRadius.circular(s.radius)),
      child: Column(children: [
        Row(children: [
          SuitMark(_suit, 20, color: _onSurface(s, _suit)),
          const SizedBox(width: 4),
          step(Icons.remove, 'Lower price', -1),
          SizedBox(
            width: 50,
            child: Text('$_price',
                textAlign: TextAlign.center,
                textScaler: TextScaler.noScaling,
                semanticsLabel: 'price $_price',
                style: s.number.copyWith(fontSize: 26)),
          ),
          step(Icons.add, 'Higher price', 1),
          const Spacer(),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('Your chips',
                style: TextStyle(
                    fontSize: 12, color: s.dim, fontWeight: FontWeight.w600)),
            Text(commas(cash), style: s.number.copyWith(fontSize: 19)),
          ]),
          const SizedBox(width: 4),
        ]),
        SizedBox(height: tight ? 6 : 8),
        Row(children: [
          Expanded(child: _dialButton(v, true)),
          const SizedBox(width: 8),
          Expanded(child: _dialButton(v, false)),
          if (_s.byTurns) ...[
            const SizedBox(width: 8),
            Expanded(
                child: Pill('End turn',
                    height: 50,
                    strong: true,
                    onTap: _s.canTrade ? _endTurn : null)),
          ],
        ]),
      ]),
    );
  }
}

/// Suit colours are made for white cards; on a dark surface black suits need
/// the text colour.
Color _onSurface(Skin s, int suit) =>
    suit == 0 || suit == 3 ? s.text : s.color('red');
Color suitOnSurface(BuildContext context, int suit) =>
    _onSurface(context.skin, suit);

/// Steps once on a tap and keeps stepping while held.
class _HoldButton extends StatefulWidget {
  const _HoldButton(
      {required this.onStep, required this.child, required this.tooltip});
  final VoidCallback onStep;
  final Widget child;
  final String tooltip;
  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  Timer? _timer;
  void _stop() => _timer?.cancel();
  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onLongPressStart: (_) => _timer = Timer.periodic(
            const Duration(milliseconds: 70), (_) => widget.onStep()),
        onLongPressEnd: (_) => _stop(),
        onLongPressCancel: _stop,
        child: Semantics(
          button: true,
          label: widget.tooltip,
          child: InkResponse(
              onTap: widget.onStep, child: Center(child: widget.child)),
        ),
      );
}

class _TableMenu extends StatelessWidget {
  const _TableMenu(this.app, this.game, this.state);
  final App app;
  final Game game;
  final TableState state;
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (game.doors.open) DoorCard(game.doors),
          if (game.doors.problem != null) Text(game.doors.problem!),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: Text('Sound', style: TextStyle(color: context.skin.dim))),
            for (final (label, on) in const [('On', true), ('Off', false)])
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Tag(label, on: app.config.get<bool>('sound.on') == on,
                    onTap: () {
                  app.set('sound.on', on);
                  Navigator.pop(context);
                }),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: Text('Market', style: TextStyle(color: context.skin.dim))),
            for (final e in const {
              'spread': 'Spread', 'tiles': 'Tiles', 'buttons': 'Buttons' //
            }.entries)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Tag(e.value, on: app.config['look.market'] == e.key,
                    onTap: () {
                  app.set('look.market', e.key);
                  Navigator.pop(context);
                }),
              ),
          ]),
          const SizedBox(height: 6),
          if (game.history.rounds.isNotEmpty)
            MenuLine(Icons.candlestick_chart_outlined, 'Past rounds', () {
              final nav = Navigator.of(context)..pop();
              nav.push(MaterialPageRoute<void>(
                  builder: (_) => ReportPage(game.history.rounds)));
            }),
          MenuLine(Icons.school_outlined, 'Tutorial', () {
            final nav = Navigator.of(context)..pop();
            openTutorial(nav.context, app);
          }),
          MenuLine(Icons.menu_book_outlined, 'Rulebook', () {
            final nav = Navigator.of(context)..pop();
            nav.push(MaterialPageRoute<void>(builder: (_) => app.rulebook()));
          }),
          MenuLine(Icons.palette_outlined, 'Colours and fonts', () {
            final nav = Navigator.of(context)..pop();
            nav.push(MaterialPageRoute<void>(builder: (_) => ThemesPage(app)));
          }),
          MenuLine(Icons.show_chart, 'Results', () {
            final nav = Navigator.of(context)..pop();
            nav.push(MaterialPageRoute<void>(builder: (_) => app.statsPage()));
          }),
          MenuLine(Icons.tune, 'Settings', () {
            final nav = Navigator.of(context)..pop();
            nav.push(MaterialPageRoute<void>(
                builder: (_) => SettingsPage(app)));
          }),
          MenuLine(Icons.logout, app.banked ? 'Cash out and leave' : 'Leave table',
              () => Navigator.pop(context, true), strong: true),
        ]),
      ),
    );
  }
}
