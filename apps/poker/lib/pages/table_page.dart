import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:poker_ai/poker_ai.dart' show quickAnalysis;
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import '../amount.dart';
import '../app.dart';
import '../charts/charts_page.dart';
import 'hand_report.dart';
import 'hud.dart';
import 'moments.dart';
import 'review.dart';
import 'rulebook.dart';
import 'study_sheet.dart';

/// On its own so the job carries nothing of the page with it.
Future<double> _winChance(Map<String, Object?> json) => Isolate.run(() {
      final t = TableState.fromJson(json);
      return quickAnalysis(t.view!, t.log, samples: 700).equity;
    });

class TablePage extends StatefulWidget {
  const TablePage(this.app, this.game, {super.key, this.review});

  /// A past hand to open on.
  final int? review;
  final App app;
  final Game game;
  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  late TableState _now = widget.game.link.state!;

  /// The table on screen: live, or a moment of a past hand.
  TableState get _s => _past == null ? _now : _past![_step];
  List<TableState>? _past;
  int _step = 0, _pastHand = 0;
  Timer? _reel;
  HandHistory get _history => widget.game.history;
  late final StreamSubscription<TableState> _sub;
  late final _study = StudyModel(widget.game.link);
  bool _raising = false, _sent = false;
  int _raiseTo = 0;

  Config get _c => widget.app.config;

  @override
  void initState() {
    super.initState();
    _sub = widget.game.link.states.listen(_onState);
    if (widget.review case final n?) {
      _past = _history.replayOf(
          _history.hands.firstWhere((h) => h.handNumber == n));
      _pastHand = n;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _onState(_now));
  }

  /// The last turn of this player's that work was started for.
  (int, int)? _begun;

  void _onState(TableState s) {
    if (!mounted) return;
    final newTurn = s.turn != _now.turn || s.handNumber != _now.handNumber;
    if (widget.game.link case final LocalLink l) {
      _history.shared = l.seats.length > 1;
    }
    _history.see(s);
    if (_past == null) {
      _moveChips(_now, s);
      _hear(s);
    }
    if (newTurn && s.myTurn) widget.app.sounds.play('turn');
    setState(() {
      _now = s;
      if (newTurn) _raising = _sent = false;
    });
    if (newTurn || !s.myTurn) _study.clear(unlessTurn: s.turn);
    // Not `newTurn`: the page may open when it is already this player's turn.
    if (s.myTurn && (s.handNumber, s.turn) != _begun) {
      _begun = (s.handNumber, s.turn);
      if (_c.get<bool>('motion.haptics')) HapticFeedback.lightImpact();
      _weigh(s);
      if (_c.get<bool>('study.auto')) _study.run(_c.study);
    }
  }

  @override
  void dispose() {
    _reel?.cancel();
    _sub.cancel();
    _study.dispose();
    super.dispose();
  }

  final _air = GlobalKey<ChipAirState>();

  /// Where things were last drawn, for chips to fly between.
  Offset Function(int seat)? _seatAt;
  Offset _centre = Offset.zero, _potAt = Offset.zero, _muckAt = Offset.zero;

  double get _chip => (MediaQuery.sizeOf(context).width < 380 ? 7.0 : 8.5) * _c.get<double>('look.chipSize');
  bool get _chips => _c.get<String>('look.chips') != 'none';

  double get _mess => _c.get('look.mess');

  /// Chip sizes for this table, from its blinds and buy-in.
  ChipLadder get _ladder => ChipLadder(
      context.skin,
      _s.view?.rules.smallBlind ?? 1,
      _table == null
          ? 100 * (_s.view?.rules.bigBlind ?? 1)
          : _c.get('table.stack'));

  /// A pile that falls its own way for every seat and hand.
  Widget _heap(List<ChipSpec> chips, int salt, {double? radius}) => ChipPile(
      chips,
      radius: radius ?? _chip,
      mess: _mess,
      seed: _s.handNumber * 97 + salt);

  /// The chips that stand for [amount] in front of a seat.
  List<ChipSpec> _pile(int seat, int amount) {
    if (amount <= 0 || !_chips) return const [];
    if (_c.get<String>('look.chips') == 'value') {
      return _ladder.of(amount, most: 10);
    }
    final info = _s.seats[seat];
    final mine = ChipSpec.parse(info?.chip ?? '', seed: seedOf(info?.name ?? ''));
    final big = _s.view?.rules.bigBlind ?? 1;
    return List.filled(min(10, chipCount(amount, big)), mine);
  }

  /// The pot, made of everyone's chips in proportion to what they put in.
  List<ChipSpec> _potPile(HandView v, int pot) {
    if (pot <= 0 || !_chips) return const [];
    if (_c.get<String>('look.chips') == 'value') return _ladder.of(pot, most: 16);
    final n = chipCount(pot, v.rules.bigBlind);
    final all = v.seats.fold(0, (t, x) => t + x.committed);
    return [
      for (final (i, x) in v.seats.indexed)
        if (x.committed > 0)
          ..._pile(i, x.committed)
              .take(max(1, (n * x.committed / max(1, all)).round()))
    ];
  }

  static int _betOf(TableState s, int i) {
    final v = s.view;
    return v != null && s.phase == Phase.playing && v.seats[i].dealt
        ? v.seats[i].bet
        : 0;
  }

  Offset _betSpot(Offset seat) => Offset.lerp(
      seat + const Offset(0, 4),
      _centre,
      (_centre - seat).dy.abs() < 60
          ? .5
          : (seat.dx - _centre.dx).abs() < 4
              ? .34
              : .42)!;

  int _heardHand = 0, _heard = 0;

  /// Plays whatever has happened since the last look.
  void _hear(TableState s) {
    if (s.handNumber != _heardHand) _heard = 0;
    _heardHand = s.handNumber;
    final v = s.view, fresh = s.log.skip(_heard).toList();
    _heard = s.log.length;
    if (v == null || fresh.isEmpty) return;
    final sounds = widget.app.sounds, l = context.look;
    // A flurry of cards, not one sound for each of twelve.
    final dealt = min(4, fresh.where((e) => e.type == 'deal').length);
    for (var i = 0; i < dealt; i++) {
      final wait = l.time(i * 95);
      i == 0 || wait == Duration.zero
          ? (i == 0 ? sounds.play('deal') : null)
          : Timer(wait, () => sounds.play('deal'));
    }
    for (final t in {for (final e in fresh) _soundOf(e, v)}.nonNulls) {
      sounds.play(t);
    }
    if (fresh.any((e) => e.type == 'win') && s.me >= 0 && v.payouts[s.me] > 0 ||
        s.phase == Phase.finished && _now.phase != Phase.finished) {
      sounds.play('over');
    }
  }

  static String? _soundOf(HandEvent e, HandView v) => switch (e.type) {
        'board' => 'board',
        'check' => 'check',
        'fold' => 'fold',
        'win' => 'win',
        'call' || 'bet' || 'raise' =>
          v.seats[e.seat!].allIn ? 'allIn' : 'bet',
        _ => null,
      };

  /// Sends chips from seats to their bets, bets to the pot, and the pot to
  /// whoever won it.
  void _moveChips(TableState old, TableState now) {
    final at = _seatAt, air = _air.currentState, v = now.view;
    if (at == null || air == null || v == null) return;
    if (old.seats.length != now.seats.length) return;
    final fresh = old.handNumber != now.handNumber;
    final trips = <ChipTrip>[];
    for (var i = 0; i < now.seats.length; i++) {
      if (now.seats[i] == null) continue;
      final was = fresh ? 0 : _betOf(old, i), bet = _betOf(now, i);
      if (bet > was) {
        trips.addAll(tripsOf(_pile(i, bet - was), at(i), _betSpot(at(i))));
      } else if (bet == 0 && was > 0) {
        trips.addAll(tripsOf(_pile(i, was), _betSpot(at(i)), _potAt));
      }
      if (i != now.me &&
          !fresh &&
          v.seats[i].folded &&
          !(old.view?.seats[i].folded ?? true)) {
        for (var k = 0; k < v.rules.variant.holeCards; k++) {
          trips.add(ChipTrip.card(at(i) + Offset(k * 9 - 4, -26), _muckAt, delay: k * 70));
        }
      }
      if (now.settled && !old.settled && v.payouts[i] > 0) {
        trips.addAll(tripsOf(_potPile(v, v.payouts[i]), _potAt, at(i)));
      }
    }
    air.launch(trips);
  }

  Table? get _table => widget.game.table;
  void _pause() {
    if (_past != null) _live();
    _table?.pause(!_now.paused);
  }

  /// Opens past hands to choose one from.
  Future<void> _lookBack() async {
    if (!_now.paused) _table?.pause(true);
    final n = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => PastHands(_history, _c),
    );
    if (n != null && mounted) _open(n);
  }

  void _open(int hand, {bool atEnd = false}) {
    final h = _history.hands.where((x) => x.handNumber == hand).firstOrNull;
    if (h == null) return;
    final steps = _history.replayOf(h);
    if (steps.isEmpty) return;
    _reel?.cancel();
    setState(() {
      _past = steps;
      _pastHand = hand;
      _step = atEnd ? steps.length - 1 : 0;
      _raising = false;
    });
  }

  void _live() {
    _reel?.cancel();
    if (widget.game.past) return Navigator.of(context).pop();
    setState(() => _past = null);
  }

  void _toStep(int to, {bool byHand = true}) {
    final past = _past;
    if (past == null || to < 0 || to >= past.length) return;
    if (byHand) _reel?.cancel();
    final from = _step;
    if (to == from + 1) {
      _moveChips(past[from], past[to]);
      if (_soundOf(past[to].log.last, past[to].view!) case final x?) {
        widget.app.sounds.play(x);
      }
    }
    setState(() => _step = to);
  }

  /// Plays the hand from here, or from the start again once it is over.
  void _roll() {
    if (_reel?.isActive ?? false) return setState(() => _reel!.cancel());
    if (_step == _past!.length - 1) _toStep(0);
    final beat = context.look.time(1050);
    setState(() => _reel = Timer.periodic(
            beat == Duration.zero ? const Duration(milliseconds: 60) : beat, (t) {
          if (_past == null || _step >= _past!.length - 1) {
            t.cancel();
            if (mounted) setState(() {});
          } else {
            _toStep(_step + 1, byHand: false);
          }
        }));
  }

  void _analysePast() {
    final done = [for (final h in _history.hands) if (h.settled) h];
    if (done.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => HandReport(widget.app, done, _pastHand)));
  }

  void _otherHand(int by) {
    final all = _history.hands, i = all.indexWhere((h) => h.handNumber == _pastHand);
    final to = i + by;
    if (i >= 0 && to >= 0 && to < all.length) _open(all[to].handNumber);
  }

  void _meet(int seat) {
    final info = _s.seats[seat];
    if (info == null) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) =>
          PlayerSheet(_s, seat, _history.statsOf(seat, info.name), _c),
    );
  }

  /// The winning five, best first, once cards have been shown.
  Set<Card> _winners = const {};
  String _winnersOf = '';
  Set<Card> get _winning {
    final s = _s, v = s.view;
    if (v == null ||
        !s.settled ||
        v.board.length < 5 ||
        !s.log.any((e) => e.type == 'show')) {
      return const {};
    }
    final key = '${s.handNumber}';
    if (key != _winnersOf) {
      _winnersOf = key;
      _winners = {
        for (var i = 0; i < v.payouts.length; i++)
          if (v.payouts[i] > 0 && v.seats[i].hole != null)
            ...bestFive(v.rules.variant, v.seats[i].hole!, v.board)
      };
    }
    return _winners;
  }

  /// The other person on this device whose turn it is, if any.
  int? get _handover => switch (widget.game.link) {
        final LocalLink l => l.handover,
        _ => null,
      };

  void _take(int seat) {
    final link = widget.game.link as LocalLink..take(seat);
    _onState(link.state);
  }

  Future<void> _act(Act a) async {
    final l = _now.view!.legal!;
    final me = _now.view!.seats[_now.me];
    final all = a.kind == ActKind.raise && a.to == me.bet + me.stack ||
        a.kind == ActKind.call && l.callCost == me.stack;
    if (all && _c.get<bool>('play.confirmAllIn')) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Go all in?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Not yet')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('All in')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    if (_sent || !_now.myTurn) return;
    setState(() => _sent = true);
    try {
      await widget.game.link.act(a);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _sent = false);
      say(context, '$e');
    }
  }

  void _openStudy() {
    if (_now.myTurn && !_study.busy && _study.answer == null) {
      _study.run(_c.study);
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 760),
      builder: (_) => StudySheet(widget.app, _study, () => _now),
    );
  }

  Future<void> _menu() async {
    final go = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => _TableMenu(widget.app, widget.game, _now),
    );
    if (!mounted) return;
    if (go == 'leave') await leaveTable(context, widget.app);
    if (go == 'past') await _lookBack();
    if (go == 'events' && mounted) _events();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final next = _handover;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) widget.game.past ? Navigator.of(context).pop() : _menu();
      },
      child: _keys(Scaffold(
        body: SafeArea(
          child: next != null && !_now.paused ? _pass(next) : Column(
            children: [
              SizedBox(
                height: 58,
                child: Row(children: [
                  widget.game.past
                      ? IconButton(
                          tooltip: 'Back',
                          onPressed: _live,
                          icon: Icon(Icons.arrow_back, color: s.dim))
                      : IconButton(
                          tooltip: 'Table menu',
                          onPressed: _menu,
                          icon: Icon(Icons.menu, color: s.dim)),
                  if (!widget.game.past)
                    TalkButton(
                        fresh: (_now.talk.lastOrNull?.id ?? 0) > _read,
                        onTap: _chat),
                  Expanded(
                    child: InkWell(
                      onTap: widget.game.past || _now.view == null ? null : _events,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(_headline(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: _now.myTurn && _past == null
                                      ? s.accent
                                      : s.text,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15)),
                          Text(_subline(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: s.dim, fontSize: 12)),
                          ?_fortune(s),
                        ])),
                  ),
                  if (_table != null && _now.phase != Phase.finished)
                    IconButton(
                        tooltip: _now.paused ? 'Resume' : 'Pause',
                        onPressed: _pause,
                        icon: Icon(_now.paused ? Icons.play_arrow : Icons.pause,
                            color: _now.paused ? s.accent : s.dim)),
                  if (_past != null && !widget.game.past && _s.me >= 0)
                    IconButton(
                        tooltip: 'Analyse this hand',
                        onPressed: _analysePast,
                        icon: Icon(Icons.query_stats, color: s.accent)),
                  if (!widget.game.past)
                    ListenableBuilder(
                      listenable: _study,
                      builder: (context, _) => IconButton(
                        tooltip: 'Study this decision',
                        onPressed: _now.view == null ? null : _openStudy,
                        icon: Badge(
                          // Ready to read, with no waiting.
                          isLabelVisible: _now.myTurn && _study.answer != null,
                          smallSize: 8,
                          backgroundColor: s.color('high'),
                          child: Icon(Icons.insights,
                              color: _now.myTurn ? s.accent : s.dim),
                        ),
                      ),
                    ),
                ]),
              ),
              Expanded(
                  child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _waiting ? _table!.next : null,
                      child: _felt())),
              _bottom(),
            ],
          ),
        ),
      )),
    );
  }

  /// The space bar pauses, for anyone at a keyboard.
  Widget _keys(Widget child) => CallbackShortcuts(
        bindings: {
          if (_table != null)
            const SingleActivator(LogicalKeyboardKey.space): _pause,
          if (_past != null) ...{
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _toStep(_step + 1),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _toStep(_step - 1),
          },
        },
        child: Focus(autofocus: true, child: child),
      );

  /// Hides everything while the device changes hands.
  Widget _pass(int seat) {
    final s = context.skin, name = _s.seats[seat]?.name ?? '';
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Pass to $name',
              textAlign: TextAlign.center,
              style: s.title.copyWith(fontSize: 32)),
          const SizedBox(height: 10),
          Text('Cards stay hidden until you tap.',
              style: TextStyle(color: s.dim)),
          const SizedBox(height: 28),
          Pill('I am $name', strong: true, onTap: () => _take(seat)),
        ]),
      ),
    );
  }

  String _headline() {
    final link = widget.game.link;
    if (link is RemoteLink && link.lost) return 'Lost the host. Reconnecting';
    if (_past != null) return 'Looking back at hand $_pastHand';
    if (_now.paused) return 'Paused';
    final v = _s.view;
    if (v == null) return _c.variant.label;
    if (_s.phase == Phase.finished) return 'Game over';
    if (_s.settled) return 'Hand over';
    if (_s.phase == Phase.reveal) return 'Showdown';
    final street = switch (_s.boardShown) {
      0 => 'Before the flop',
      3 => 'Flop',
      4 => 'Turn',
      _ => 'River',
    };
    if (_s.myTurn) return '$street, your turn';
    final who = v.toAct < 0 ? null : _s.seats[v.toAct]?.name.split(' ').last;
    return who == null ? street : '$street, $who to act';
  }

  /// The hand, the blinds and when they rise, and how this sitting is going.
  String _subline() {
    final r = _s.view?.rules ?? _c.rules();
    final bits = [
      if (_s.handNumber > 0) 'Hand ${_s.handNumber}${_limit()}',
      'Blinds ${commas(r.smallBlind)} / ${commas(r.bigBlind)}'
          '${r.ante > 0 ? ' ante ${commas(r.ante)}' : ''}',
    ];
    final every = _c.get<int>('table.blindUpHands');
    if (_table != null && every > 0 && _s.handNumber > 0) {
      final left = every - (_s.handNumber - 1) % every;
      bits.add('up in $left');
    }
    return bits.join('  ·  ');
  }

  /// What this sitting has made so far, as chips and as a share of what was
  /// brought, and a word on how it is going.
  Widget? _fortune(Skin s) {
    if (_s.me < 0 || _history.shared || widget.game.past) return null;
    final nets = [
      for (final h in _history.hands)
        if (h.settled && h.me >= 0 && h.view!.seats[h.me].dealt)
          h.view!.payouts[h.me] - h.view!.seats[h.me].committed
    ];
    final net = nets.fold(0, (a, b) => a + b);
    if (nets.isEmpty) return null;
    if (net == 0) {
      return Text('Even so far', style: TextStyle(color: s.dim, fontSize: 12.5));
    }
    final sitting = widget.app.store.ledger.session(widget.game.sitting ?? '');
    final brought = sitting?.bought ?? _c.get<int>('table.stack');
    final share = 100 * net / max(1, brought);
    final mood = moodOf(nets, brought);
    final sign = net > 0 ? '+' : '';
    return Text(
      '$sign${amount(net, _c, _s.view?.rules ?? _c.rules())}'
      '  $sign${share.toStringAsFixed(share.abs() < 10 ? 1 : 0)}%'
      '${mood.isEmpty ? '' : '  ·  $mood'}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: s.number.copyWith(
          fontSize: 12.5,
          color: net > 0
              ? s.color('win')
              : net < 0
                  ? s.color('low')
                  : s.dim),
    );
  }

  double? _chance;
  int _chanceTurn = -1;

  /// Works out how often this hand wins, away from the screen's thread.
  Future<void> _weigh(TableState s) async {
    if (!_c.get<bool>('look.chance')) return;
    final json = s.toJson();
    try {
      final x = await _winChance(json);
      if (!mounted || _now.turn != s.turn) return;
      setState(() {
        _chance = x;
        _chanceTurn = s.turn;
      });
    } on Object catch (e) {
      // Only a hint: the table works the same without it.
      debugPrint('win chance: $e');
    }
  }

  /// The hand is over and the next one waits for this player.
  bool get _waiting =>
      _past == null &&
      _table != null &&
      !_now.paused &&
      _now.phase == Phase.between &&
      (_c.get<bool>('play.tap') || !_c.get<bool>('play.autoDeal'));

  /// The last remark this player has had the chat open for.
  int _read = 0;

  AvatarSpec _faceOf(int seat, String name) {
    final info = _now.seats.elementAtOrNull(seat);
    return AvatarSpec.parse(info?.name == name ? info!.avatar : '',
        seed: seedOf(name));
  }

  void _events() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 560),
        builder: (_) =>
            EventList(_history, _c, widget.game.link.states.map((s) => _history.see(s)),
                faceOf: _faceOf),
      );

  Future<void> _chat() async {
    _read = _now.talk.lastOrNull?.id ?? 0;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => ChatSheet(
          said: () => _now.talk,
          changes: widget.game.link.states,
          me: _now.me,
          faceOf: _faceOf,
          onSay: widget.game.link.say),
    );
    if (mounted) setState(() => _read = _now.talk.lastOrNull?.id ?? 0);
  }

  String _limit() {
    final n = _table == null ? 0 : _c.get<int>('table.hands');
    return n > 0 ? ' of $n' : '';
  }

  Widget _felt() => LayoutBuilder(builder: (context, box) {
        final s = context.skin, l = context.look;
        final w = box.maxWidth, h = box.maxHeight;
        final n = _s.seats.length;
        final me = max(0, _s.me);
        final v = _s.view;
        final wide = w > h * 1.15;
        final (side, top) = _places(n - 1, wide);
        final plateW = (w * (n > 7 ? .225 : .28)).clamp(76.0, 118.0);
        // With three seats a side the board has to fit between them.
        final room = side == 3 || wide ? w - 2 * plateW - 18 : w - 40;
        // Taller cards get narrower, so the table keeps its shape.
        final cardW = min((wide ? 74.0 : 58.0) * 1.4 / s.cardRatio, room / 5.45);
        final half = cardW * s.cardRatio / 2;
        final centre = Offset(w / 2, h * (top == 0 ? .42 : .48));
        final left = plateW / 2 + 6;
        const upper = 58.0;
        final lower = h - 54;
        Offset at(int seat) {
          final k = (seat - me + n) % n;
          if (k == 0) return Offset(w / 2, lower);
          // Clockwise from this player: up the left, along the top, down.
          if (k > side && k <= side + top) {
            final gap = w - 2 * left;
            return Offset(left + gap * (k - side - (top > 2 ? 1 : .5)) / (top > 2 ? top - 1 : top), upper);
          }
          final onLeft = k <= side;
          final up = onLeft ? k - 1 : n - 1 - k; // 0 is nearest this player
          // With many players the nearest seats sit level with this one.
          final from = lower - (wide ? 130 : side > 2 ? 14 : 92);
          final to = top > 2 ? upper + 108 : upper + (side > 2 ? 70 : 96);
          final y = side == 1
              ? centre.dy - (wide ? 0 : half + 66)
              : from + (to - from) * up / (side - 1);
          return Offset(onLeft ? left : w - left, y);
        }

        // The dealer's corner: the deck above the board on the right, folded
        // cards on the left.
        final deckW = cardW * .5;
        final corner = Offset(
            // Between the side seats on a phone, at the board's end otherwise.
            wide ? cardW * 5.45 / 2 - deckW / 2 - cardW * .05 : cardW * .36,
            half + 9 + deckW * s.cardRatio / 2);
        final deck = centre + Offset(corner.dx, -corner.dy);
        final muck = centre - corner;
        _seatAt = at;
        _muckAt = muck;
        _centre = centre;
        _potAt = Offset(w / 2, centre.dy + half + 24);
        final pot = v == null
            ? 0
            : v.pot - v.seats.fold<int>(0, (t, x) => t + (_betting ? x.bet : 0));
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: plateW * .5 + 6, vertical: 46),
              child: TableFelt(s),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: centre.dy - half,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 5; i++)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: cardW * .045),
                    child: i < _s.boardShown
                        ? Winning(
                            on: _winning.contains(v!.board[i]),
                            order: i,
                            width: cardW,
                            child: DealtCard(v.board[i],
                                key: ValueKey('b${_s.handNumber}-$i'),
                                width: cardW,
                                flipIn: true,
                                from: (deck -
                                        centre -
                                        Offset(cardW * 1.09 * (i - 2), 0)) /
                                    cardW,
                                delay: i < 3 ? i * 90 : 0,
                                dim: _winning.isNotEmpty &&
                                    !_winning.contains(v.board[i])))
                        : Container(
                            width: cardW,
                            height: half * 2,
                            decoration: BoxDecoration(
                                border: Border.all(
                                    color: s.color('feltEdge')
                                        .withValues(alpha: v == null ? 0 : .8)),
                                borderRadius: BorderRadius.circular(
                                    s.cardCorner(cardW)))),
                  )
              ],
            ),
          ),
          if (v != null)
            Positioned(
              left: 0,
              right: 0,
              top: centre.dy + half + 12,
              child: Center(
                child: AnimatedOpacity(
                  duration: l.time(200),
                  opacity: pot > 0 && !_s.settled ? 1 : 0,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (_chips && pot > 0) ...[
                      _heap(_potPile(v, pot), 41),
                      const SizedBox(width: 8),
                    ],
                    Text(amount(pot, _c, v.rules),
                        semanticsLabel: 'Pot ${amount(pot, _c, v.rules)}',
                        style: s.number.copyWith(fontSize: 20)),
                  ]),
                ),
              ),
            ),
          if (v == null) Center(child: _lobby()),
          if (v != null && _c.get<bool>('look.deck')) ..._piles(v, deck, muck, deckW),
          if (v != null && _s.settled && _c.get<bool>('motion.celebrate'))
            for (var i = 0; i < n; i++)
              if (v.payouts[i] > 0 && v.payouts[i] * 2 >= v.payouts.reduce(max))
                Positioned(
                  left: at(i).dx - 135,
                  top: at(i).dy - 26 - 135,
                  child: SunRays(
                      key: ValueKey('rays-${_s.handNumber}-$i'), size: 270),
                ),
          if (v != null && _chips && _c.get<bool>('look.stacks'))
            for (var i = 0; i < n; i++)
              if (_s.seats[i] != null && (i == _s.me || wide))
                _stackBeside(i, at(i), plateW, w),
          for (var i = 0; i < n; i++)
            if (_s.seats[i] != null) ...[
              Positioned(
                left: at(i).dx - plateW / 2,
                top: at(i).dy - 50,
                width: plateW,
                child: _SeatPlate(
                    state: _s,
                    seat: i,
                    config: _c,
                    narrow: plateW < 100,
                    winning: _winning,
                    pile: _chips && !wide && i != _s.me && plateW >= 100 &&
                            _c.get<bool>('look.stacks')
                        ? _heap(_pileOf(i, _s.stackOf(i), 7), i + 60, radius: 4.6)
                        : null,
                    stats: _c.get<String>('look.hud') == 'full' && i != _s.me
                        ? _history.statsOf(i, _s.seats[i]!.name)
                        : null,
                    onTap: () => _meet(i),
                    mine: i == _s.me,
                    towardCentre: (deck - at(i)) / 30),
              ),
            ],
          // Above every seat, so a crowded table never covers a bet.
          if (v != null)
            for (var i = 0; i < n; i++)
              if (_s.seats[i] != null) ...[
                _bet(i, at(i), v),
                _winnings(i, at(i), centre, v),
              ],
          Positioned.fill(child: ChipAir(key: _air, radius: _chip)),
          if (v != null && _past == null && _c.get<bool>('look.feed'))
            if (_feedSpot([
              for (var i = 0; i < n; i++)
                if (_s.seats[i] != null) at(i)
            ], plateW, w, lower) case (final top, final width, final rows))
              Positioned(
                left: (w - width) / 2,
                top: top,
                width: width,
                child: ActionFeed(_now, _c, most: rows),
              ),
          if (!widget.game.past && _c.get<bool>('talk.bubbles'))
            Positioned(
              right: 8,
              bottom: 66,
              child: TalkBubbles(_now.talk, faceOf: _faceOf, onTap: _chat),
            ),
          if (v != null && _s.settled && _c.get<bool>('motion.celebrate'))
            Positioned(
              left: 0,
              right: 0,
              top: centre.dy + half + 14,
              child: WinBanner(_bannerWords(v),
                  key: ValueKey('banner-${_s.handNumber}')),
            ),
        ]);
      });

  /// What a player has left, as chips: at most [most] of them.
  List<ChipSpec> _pileOf(int seat, int amount, int most) =>
      _c.get<String>('look.chips') == 'value'
          ? _ladder.of(amount, most: most)
          : _pile(seat, amount).take(most).toList();

  /// Stacks next to the name, on the side with more room.
  Widget _stackBeside(int i, Offset seat, double plateW, double w) {
    final left = i == _s.me || seat.dx > w / 2 + 1;
    final gap = plateW / 2 + 12;
    return Positioned(
      left: left ? null : seat.dx + gap,
      right: left ? w - seat.dx + gap : null,
      top: seat.dy - 8,
      height: 54,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: _heap(_pileOf(i, _s.stackOf(i), i == _s.me ? 18 : 14), i + 60),
      ),
    );
  }

  String _bannerWords(HandView v) {
    final won = [for (var i = 0; i < v.payouts.length; i++) if (v.payouts[i] > 0) i]
      ..sort((a, b) => v.payouts[b].compareTo(v.payouts[a]));
    if (won.length > 1 && v.payouts[won[1]] * 2 >= v.payouts[won[0]]) {
      return 'Split pot';
    }
    final n = amount(v.payouts[won.first], _c, v.rules);
    return won.first == _s.me
        ? 'You win $n'
        : '${_s.seats[won.first]?.name ?? ''} wins $n';
  }

  /// The cards still to come, and the ones thrown away.
  List<Widget> _piles(HandView v, Offset deck, Offset muck, double w) {
    final h = w * context.skin.cardRatio, back = PlayingCard(null, width: w);
    final hole = v.rules.variant.holeCards;
    final left = v.rules.variant.deckSize -
        v.seats.where((x) => x.dealt).length * hole -
        _s.boardShown;
    final folded = v.seats.where((x) => x.dealt && x.folded).length * hole;
    return [
      Positioned(
        left: deck.dx - w / 2,
        top: deck.dy - h / 2,
        child: DeckPile(left, width: w, child: back),
      ),
      for (var i = 0; i < min(folded, 8); i++)
        Positioned(
          left: muck.dx - w / 2 + (i * 5 % 7 - 3) * w * .07,
          top: muck.dy - h / 2 + (i * 3 % 5 - 2) * w * .06,
          child: ExcludeSemantics(
            child: Transform.rotate(
                angle: (i * 37 % 50 - 25) / 60,
                child: Opacity(opacity: .7, child: back)),
          ),
        ),
    ];
  }

  /// Seats on each side and along the top for [others] opponents.
  static (int, int) _places(int others, bool wide) => wide
      ? const [(0, 0), (0, 1), (1, 0), (1, 1), (1, 2), (1, 3), (1, 4), (2, 3), (2, 4), (2, 5)][others]
      : const [(0, 0), (0, 1), (1, 0), (1, 1), (1, 2), (2, 1), (2, 2), (3, 1), (3, 2), (3, 3)][others];

  bool get _betting => _s.phase == Phase.playing;

  /// A bet in front of its seat. It appears as the flying chips land.
  /// Where the action lines fit without covering a seat or a bet: top, width
  /// and how many lines. It goes by where bets can be, not where they are, so
  /// the lines never jump.
  (double, double, int) _feedSpot(
      List<Offset> seats, double plateW, double w, double lower) {
    final taken = [
      for (final p in seats) ...[
        Rect.fromLTWH(p.dx - plateW / 2, p.dy - 50, plateW, 100),
        // This player's own bet is settled by the time others act.
        if (p.dy < lower)
          Rect.fromCenter(center: _betSpot(p), width: 104, height: 30),
      ]
    ];
    var best = (_potAt.dy + 22, 0.0, 1);
    for (final rows in const [3, 2, 1]) {
      final tall = rows * ActionFeed.row;
      for (var top = _potAt.dy + 18; top + tall < lower - 74; top += 4) {
        final band = Rect.fromLTWH(0, top, w, tall);
        var half = min(w / 2 - 12, 160.0);
        for (final r in taken) {
          if (!r.overlaps(band)) continue;
          half = min(half, r.left < w / 2 && r.right > w / 2
              ? 0
              : r.right <= w / 2 ? w / 2 - r.right - 4 : r.left - w / 2 - 4);
        }
        if (half * 2 > best.$2 + 8) best = (top, half * 2, rows);
      }
      if (best.$2 >= 170) break;
    }
    return best;
  }

  Widget _bet(int i, Offset seat, HandView v) {
    final l = context.look, s = context.skin;
    final bet = _betOf(_s, i), p = _betSpot(seat);
    return Positioned(
      left: p.dx - 70,
      top: p.dy - 20,
      width: 140,
      height: 40,
      child: IgnorePointer(
        child: AnimatedOpacity(
          duration:
              bet > 0 ? l.time(_chips ? ChipAirState.flight : 180) : Duration.zero,
          curve: const Interval(.6, 1),
          opacity: bet > 0 ? 1 : 0,
          child: Center(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (_chips && bet > 0) ...[
                _heap(_pile(i, bet), i),
                const SizedBox(width: 4),
              ],
              _label(amount(bet, _c, v.rules), s.bg.withValues(alpha: .72), s.text),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _winnings(int i, Offset seat, Offset centre, HandView v) {
    final l = context.look, s = context.skin;
    // One winner is named below; only a shared or split pot needs labels here.
    final many = v.payouts.where((x) => x > 0).length > 1;
    final won = _s.settled && many ? v.payouts[i] : 0;
    final p = won > 0
        ? seat + Offset(0, seat.dy < centre.dy ? 62 : -72)
        : centre + const Offset(0, 60);
    return AnimatedPositioned(
      duration: l.time(320),
      curve: Curves.easeOutCubic,
      left: p.dx - 50,
      top: p.dy - 14,
      width: 100,
      height: 28,
      child: IgnorePointer(
        child: AnimatedOpacity(
          duration: l.time(180),
          opacity: won > 0 ? 1 : 0,
          child: Center(
              child: _label('+${amount(won, _c, v.rules)}', s.color('win'),
                  s.onAccent)),
        ),
      ),
    );
  }

  Widget _label(String text, Color back, Color ink) => DecoratedBox(
        decoration: BoxDecoration(
            color: back, borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(text,
              maxLines: 1,
              style: context.skin.number.copyWith(fontSize: 13, color: ink)),
        ),
      );

  Widget _lobby() {
    final g = widget.game, s = context.skin;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(g.table == null ? 'Waiting for the host to deal' : 'Waiting for players',
            textAlign: TextAlign.center, style: s.title.copyWith(fontSize: 24)),
        const SizedBox(height: 12),
        if (g.doors.open) DoorCard(g.doors),
        if (g.doors.problem != null)
          Text(g.doors.problem!, style: TextStyle(color: s.dim)),
      ]),
    );
  }

  Widget _bottom() {
    final s = context.skin;
    final v = _s.view;
    if (v == null) return const SizedBox(height: 24);
    final legal = v.legal;
    final hole = v.hole;
    final screen = MediaQuery.sizeOf(context);
    final size = _c.get<double>('look.cardSize') * 1.4 / s.cardRatio;
    final full = (screen.height < 700 ? 56.0 : 76.0) * size;
    final cw = min(hole.length > 2 ? min(58.0 * size, full) : full,
        screen.width / (hole.length + 2));
    final folded = _s.me >= 0 && v.seats[_s.me].folded;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(children: [
        SizedBox(
          height: full * s.cardRatio + 4,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (i, c) in hole.indexed)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: cw * .04),
                  child: Winning(
                    on: _winning.contains(c),
                    order: i,
                    width: cw,
                    child: DealtCard(c,
                        key: ValueKey('h${_s.handNumber}-$i'),
                        width: cw,
                        from: Offset(0, -260 / cw),
                        delay: 80 + i * 110,
                        // Still easy to read, just clearly out of it.
                        shade: folded ||
                                _s.settled && v.payouts[max(0, _s.me)] == 0 ||
                                _winning.isNotEmpty && !_winning.contains(c)
                            ? _c.get('look.fade')
                            : 0),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (_past case final past?)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ReviewBar(
              words: _s.settled && _winning.isNotEmpty
                  ? '${stepInWords(_s, _c)}, ${_winnerWords()}'
                  : stepInWords(_s, _c),
              step: _step,
              steps: past.length,
              playing: _reel?.isActive ?? false,
              older: _history.hands.first.handNumber != _pastHand,
              newer: _history.hands.last.handNumber != _pastHand,
              onStep: _toStep,
              onPlay: _roll,
              onHand: _otherHand,
              onDone: _live,
            ),
          )
        else ...[
          SizedBox(
            height: _s.settled || _c.get<String>('look.hud') != 'off' ? 52 : 10,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: _s.settled
                    ? WinnerStrip(_s, _c)
                    : _c.get<String>('look.hud') == 'off'
                        ? null
                        : HudStrip(_s, _c,
                            chance: _chanceTurn == _now.turn && _past == null
                                ? _chance
                                : null),
              ),
            ),
          ),
          const SizedBox(height: 6),
          _Grow(
            child: _raising && legal != null && legal.canRaise
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: _sizer(v, legal))
                : const SizedBox(width: double.infinity),
          ),
          SizedBox(
              height: 56,
              child: Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: _buttons(v, legal)))),
        ],
      ]),
    );
  }

  String _winnerWords() {
    final v = _s.view!;
    final i = v.payouts.indexWhere((p) => p > 0);
    return describeHand(strengthOf(v.rules.variant, v.seats[i].hole!, v.board),
            shortDeck: v.rules.variant.isShort)
        .toLowerCase();
  }

  Widget _buttons(HandView v, Legal? legal) {
    if (_s.paused && _table != null) {
      return Row(children: [
        Expanded(child: Pill('Look back', onTap: _lookBack)),
        const SizedBox(width: 8),
        Expanded(child: Pill('Resume', strong: true, onTap: _pause)),
      ]);
    }
    if (_waiting) {
      return Pill('Next hand',
          strong: true,
          detail: 'or tap the table',
          onTap: widget.game.table!.next);
    }
    if (_s.phase == Phase.finished) {
      return Pill('See how you did',
          strong: true, onTap: () => leaveTable(context, widget.app));
    }
    if (legal == null || !_s.myTurn || _s.paused) return const SizedBox();
    String a(num x) => amount(x, _c, v.rules);
    return IgnorePointer(
      ignoring: _sent,
      child: Row(children: [
        if (!legal.canCheck) ...[
          Expanded(child: Pill('Fold', onTap: () => _act(const Act.fold()))),
          const SizedBox(width: 8),
        ],
        Expanded(
            child: legal.canCheck
                ? Pill('Check', onTap: () => _act(const Act.check()))
                : Pill('Call',
                    detail: a(legal.callCost),
                    onTap: () => _act(const Act.call()))),
        if (legal.canRaise) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Pill(v.currentBet == 0 ? 'Bet' : 'Raise to',
                strong: true,
                detail: _raising ? a(_raiseTo) : null, onTap: () {
              if (_raising || legal.minRaiseTo == legal.maxRaiseTo) {
                _act(Act.raiseTo(_raising ? _raiseTo : legal.maxRaiseTo));
              } else {
                setState(() {
                  _raising = true;
                  _raiseTo = legal.minRaiseTo;
                });
              }
            }),
          ),
        ],
      ]),
    );
  }

  Widget _sizer(HandView v, Legal legal) {
    final lo = legal.minRaiseTo, hi = legal.maxRaiseTo;
    int frac(double f) => (v.currentBet + (v.pot + legal.callCost) * f)
        .round()
        .clamp(lo, hi);
    String name(double f) => f == 1
        ? 'Pot'
        : f == .5
            ? '1/2'
            : f == .75
                ? '3/4'
                : f == .33
                    ? '1/3'
                    : f == .25
                        ? '1/4'
                        : '${(f * 100).round()}%';
    // Even steps on a square curve give fine control over small bets.
    final x = hi == lo ? 0.0 : sqrt((_raiseTo - lo) / (hi - lo));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final f in _c.get<List<double>>('play.quickBets'))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tag(name(f),
                    on: _raiseTo == frac(f),
                    onTap: () => setState(() => _raiseTo = frac(f))),
              ),
            Tag(v.rules.betting == Betting.noLimit ? 'All in' : 'Most',
                on: _raiseTo == hi,
                onTap: () => setState(() => _raiseTo = hi)),
          ]),
        ),
        Slider(
          value: x.clamp(0, 1),
          semanticFormatterCallback: (_) => amount(_raiseTo, _c, v.rules),
          onChanged: (t) => setState(() {
            final step = max(1, v.rules.smallBlind);
            final raw = lo + (hi - lo) * t * t;
            _raiseTo = t > .985
                ? hi
                : ((raw / step).round() * step).clamp(lo, hi);
          }),
        ),
      ]),
    );
  }
}

/// Animates height changes; a zero-length AnimatedSize throws during layout.
class _Grow extends StatelessWidget {
  const _Grow({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = context.look.time(180);
    return t == Duration.zero
        ? child
        : AnimatedSize(
            duration: t,
            curve: Curves.easeOut,
            alignment: Alignment.bottomCenter,
            child: child);
  }
}

class _SeatPlate extends StatelessWidget {
  const _SeatPlate(
      {required this.state,
      required this.seat,
      required this.config,
      required this.mine,
      required this.narrow,
      required this.winning,
      required this.pile,
      required this.stats,
      required this.onTap,
      required this.towardCentre});
  final TableState state;
  final int seat;
  final Config config;
  final bool mine, narrow;

  /// Cards of the winning hand, to pick out.
  final Set<Card> winning;

  /// A few chips beside the amount, where there is no room for full stacks.
  final Widget? pile;

  /// Shown under the name once there are enough hands to mean something.
  final SeatStats? stats;
  final VoidCallback onTap;
  final Offset towardCentre;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, l = context.look;
    final v = state.view, info = state.seats[seat]!;
    final sv = v?.seats[seat];
    final turn = state.phase == Phase.playing && v?.toAct == seat;
    final out = sv != null && (!sv.dealt || sv.folded);
    final won = state.settled && (v?.payouts[seat] ?? 0) > 0;
    final tells = config.get<bool>('look.actions');
    final deed = v == null || !tells ? null : Deed.of(state, seat, config, s);
    final short = info.name.length > 7 ? info.name.split(' ').last : info.name;
    final stack = state.stackOf(seat);
    final cards = sv?.hole ??
        List<Card?>.filled(v?.rules.variant.holeCards ?? 0, null);
    final shown = sv?.hole != null;
    final cw = cards.length > 2 ? 18.0 : (shown ? 34.0 : 26.0);
    final plate = AnimatedContainer(
      duration: l.time(200),
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(s.radius * .8),
        border: Border.all(
            color: won
                ? s.color('win')
                : turn
                    ? s.accent
                    : s.line,
            width: turn || won ? 2 : 1),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (v?.button == seat)
            Container(
              margin: const EdgeInsets.only(right: 5),
              width: 15,
              height: 15,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: s.text, shape: BoxShape.circle),
              child: Text('D',
                  textScaler: TextScaler.noScaling,
                  semanticsLabel: 'dealer',
                  style: TextStyle(
                      color: s.bg, fontSize: 9, fontWeight: FontWeight.w800)),
            ),
          Flexible(
            child: Text(
                narrow ? short : info.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    color: turn ? s.text : s.dim,
                    fontWeight: FontWeight.w600)),
          ),
        ]),
        FittedBox(fit: BoxFit.scaleDown, child: Row(children: [
          if (pile != null && stack > 0) ...[
            pile!,
            const SizedBox(width: 5),
          ],
          Text(
              sv != null && sv.allIn && !state.settled
                  ? 'All in'
                  : amount(stack, config, v?.rules ?? config.rules()),
              maxLines: 1,
              style: s.number.copyWith(fontSize: 14.5)),
        ])),
      ]),
    );
    return AnimatedOpacity(
      duration: l.time(250),
      opacity: out && !mine ? .45 : 1,
      child: SizedBox(
        height: 100,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 50,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (config.get<String>('look.faces') != 'none')
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Ripple(
                        id: deed?.id,
                        color: deed?.color ?? s.accent,
                        child: Avatar(
                            AvatarSpec.parse(info.avatar,
                                seed: seedOf(info.name)),
                            name: info.name,
                            size: 40,
                            ring: won
                                ? s.color('win')
                                : turn
                                    ? s.accent
                                    : null),
                      ),
                    ),
                  if (!mine && sv != null && sv.live)
                    for (final (i, c) in cards.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Winning(
                          on: c != null && winning.contains(c),
                          order: i,
                          width: cw,
                          child: DealtCard(c,
                              key: ValueKey('s${state.handNumber}-$seat-$i'),
                              width: cw,
                              from: towardCentre,
                              delay: i * 110 + seat * 45,
                              dim: c != null &&
                                  winning.isNotEmpty &&
                                  !winning.contains(c)),
                        ),
                      ),
                ]),
              ),
            ),
          ),
          Positioned(
              left: 0,
              right: 0,
              bottom: 4,
              child: GestureDetector(onTap: onTap, child: plate)),
          if (tells && !state.settled && (turn || deed != null))
            Positioned(
              left: -12,
              right: -12,
              top: -11,
              child: IgnorePointer(
                child: Center(
                  child: turn
                      ? SeatBadge.turn(mine: mine)
                      : SeatBadge.deed(deed!),
                ),
              ),
            ),
          if (stats case final x? when x.hands >= 5)
            Positioned(
              left: 0,
              right: 0,
              bottom: -9,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                        color: s.raised,
                        borderRadius: BorderRadius.circular(9)),
                    child: Text(
                        '${(x.vpip * 100).round()} / ${(x.pfr * 100).round()}',
                        textScaler: TextScaler.noScaling,
                        semanticsLabel:
                            'plays ${(x.vpip * 100).round()} percent, raises '
                            '${(x.pfr * 100).round()} percent',
                        style: s.number.copyWith(
                            fontSize: 10, color: s.dim)),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _TableMenu extends StatelessWidget {
  const _TableMenu(this.app, this.game, this.state);
  final App app;
  final Game game;
  final TableState state;
  @override
  Widget build(BuildContext context) {
    final t = game.table;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (game.doors.open) DoorCard(game.doors),
          if (game.doors.problem != null) Text(game.doors.problem!),
          const SizedBox(height: 8),
          if (t != null) ...[
            Row(children: [
              Expanded(
                  child: Text('Speed', style: TextStyle(color: context.skin.dim))),
              for (final x in const [1.0, 2.0, 4.0])
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Tag('${x.round()}x',
                      on: app.config.get<double>('motion.speed') == x,
                      onTap: () {
                        app.set('motion.speed', x);
                        Navigator.pop(context);
                      }),
                ),
            ]),
            const SizedBox(height: 12),
          ],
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
          MenuLine(Icons.format_list_bulleted, 'What happened',
              () => Navigator.pop(context, 'events')),
          MenuLine(Icons.history, 'Past hands',
              () => Navigator.pop(context, 'past')),
          MenuLine(Icons.style_outlined, 'Hand chart', () {
            final nav = Navigator.of(context)..pop();
            nav.push(MaterialPageRoute<void>(
                builder: (_) => ChartsPage(app, hands: true, state: state)));
          }),
          MenuLine(Icons.school_outlined, 'Tutorial', () {
            final nav = Navigator.of(context)..pop();
            openTutorial(nav.context, app);
          }),
          MenuLine(Icons.menu_book_outlined, 'Rulebook', () {
            final nav = Navigator.of(context)..pop();
            nav.push(MaterialPageRoute<void>(
                builder: (_) => PokerRulebook(state.view?.rules ?? app.config.rules(), app.config)));
          }),
          MenuLine(Icons.palette_outlined, 'Table, colours and fonts', () {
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
              () => Navigator.pop(context, 'leave'), strong: true),
        ]),
      ),
    );
  }
}
