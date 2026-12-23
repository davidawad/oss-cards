import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:game_config/game_config.dart' show Config;
import 'package:game_room/game_room.dart' show seedOf;
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:pool_core/pool_core.dart';
import 'package:pool_room/pool_room.dart';
import 'package:table_kit/table_kit.dart';

import '../app.dart';
import '../paint/balls.dart';
import '../paint/common.dart';
import '../paint/table.dart' show FloorPainter;
import 'felt.dart';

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
  final _model = AimModel();
  Timer? _second;
  String _primed = '';
  int _noticed = 0;
  DateTime _aimSent = DateTime(0), _settledAt = DateTime(0);

  Config get _c => widget.app.config;
  TableLink get _link => widget.game.link;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    _noticed = _s.shot?.id ?? 0;
    _sub = _link.states.listen(_onState);
    _model.addListener(_sendAim);
    _second = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && (_s.clock > 0 || _s.myTurn)) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _prime());
  }

  @override
  void dispose() {
    _sub.cancel();
    _second?.cancel();
    _model.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  void _onState(TableState s) {
    if (!mounted) return;
    final old = _s;
    widget.game.history.see(s);
    final play = widget.app.sounds.play;
    if (s.myTurn && !old.myTurn && s.shot != null) {
      play('turn');
      if (_c.get<bool>('motion.haptics')) HapticFeedback.lightImpact();
    }
    if (old.settling && !s.settling) _settledAt = DateTime.now();
    final shot = s.shot;
    if (shot != null && shot.id != _noticed) {
      _noticed = shot.id;
      if (shot.foul) play('foul');
    }
    if (old.pool?.winner != s.pool?.winner && (s.pool?.winner ?? -1) >= 0) {
      play(s.pool!.winner == s.me ? 'win' : 'lose');
      if (_c.get<bool>('motion.haptics')) HapticFeedback.mediumImpact();
    }
    setState(() => _s = s);
    _prime();
  }

  /// At the start of a shot, point the cue at the nearest ball that counts.
  void _prime() {
    final p = _s.pool;
    if (p == null || !_s.myTurn || p.inHand) return;
    final key = '${_s.game}/${_s.shot?.id ?? 0}/${p.inHand}';
    if (key == _primed) return;
    _primed = key;
    final targets = p.targets;
    if (targets.isEmpty) return;
    final cue = p.cue;
    final t = targets.map(p.ball).reduce((a, b) =>
        pow(a.x - cue.x, 2) + pow(a.y - cue.y, 2) < pow(b.x - cue.x, 2) + pow(b.y - cue.y, 2) ? a : b);
    _model.reset();
    _model.set(angle: atan2(t.y - cue.y, t.x - cue.x));
  }

  /// Lets an opponent on another device see the cue move.
  void _sendAim() {
    if (!_s.myTurn || widget.game.table != null && widget.game.table!.config.get<int>('table.seats') < 0) return;
    if (widget.game.link is LocalLink) return;
    final now = DateTime.now();
    if (now.difference(_aimSent).inMilliseconds < 140) return;
    _aimSent = now;
    _link.aim(Aim(_model.angle, _model.power, side: _model.side, top: _model.top, call: _model.called)).ignore();
  }

  Future<void> _place(double x, double y) async {
    try {
      await _link.place(x, y);
      widget.app.sounds.play('place');
      _prime();
    } on Exception catch (e) {
      if (mounted) say(context, _sentence('$e'));
    }
  }

  Future<void> _shoot() async {
    final p = _s.pool;
    if (p == null || !_s.myTurn) return;
    if (p.onEight && p.options.callEight && _model.called == null) {
      say(context, 'Tap the pocket you are calling for the eight.');
      return;
    }
    final shot = Shot(_model.angle, _model.power, side: _model.side, top: _model.top);
    final up = _model.powerup;
    final call = _model.called;
    _model.set(power: 0);
    try {
      await _link.shoot(shot, call: call, powerup: up);
      _model.powerup = '';
    } on Exception catch (e) {
      if (mounted) say(context, _sentence('$e'));
    }
  }

  Future<void> _hint() async {
    try {
      final a = await _link.hint();
      _model.hint = a;
      _model.set(angle: a.angle, power: a.power, side: a.side, top: a.top);
      if (a.call != null) {
        _model.called = a.call;
        _model.calledByHand = true;
      }
      _model.touch();
    } on Exception catch (e) {
      if (mounted) say(context, _sentence('$e'));
    }
  }

  static String _sentence(String t) =>
      '${t[0].toUpperCase()}${t.substring(1)}${t.endsWith('.') ? '' : '.'}';

  void _pause() => widget.game.table?.pause(!_s.paused);

  Future<void> _menu() async {
    final leave = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (_) => _TableMenu(widget.app, widget.game, _s),
    );
    if (leave == true) await _leave();
  }

  Future<void> _leave() => leaveTable(context, widget.app);

  CueSpec _cueOf(int seat) {
    if (!_c.get<bool>('look.theirCue') || seat == _s.me) return _c.cue;
    final info = _s.seats.elementAtOrNull(seat);
    final code = info?.cue ?? '';
    return code.isEmpty ? CueSpec.parse(const CueGear().made(widget.app.crew, seat)) : CueSpec.parse(code);
  }

  // ---- the page -----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final body = _s.phase == Phase.waiting || _s.pool == null ? _lobby() : _play();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) _menu();
      },
      child: Scaffold(
        backgroundColor: rgb(_c.tableLook.floor),
        body: SafeArea(child: Stack(children: [
          Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: FloorPainter(_c.tableLook)))),
          Column(children: [_top(s), Expanded(child: body)]),
          if (_s.pool != null && (_s.phase == Phase.over || _s.phase == Phase.finished)) _result(s),
        ])),
      ),
    );
  }

  Widget _lobby() {
    final s = context.skin, t = widget.game.table, d = widget.game.doors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(t == null ? 'Waiting for the host to start' : 'Waiting for a player',
              textAlign: TextAlign.center, style: s.title.copyWith(fontSize: 26)),
          const SizedBox(height: 8),
          Text('${_s.seats.nonNulls.length} of ${_s.seats.length} chairs taken', style: TextStyle(color: s.dim)),
          const SizedBox(height: 20),
          if (d.open) DoorCard(d),
          if (d.problem != null) Text(d.problem!, style: TextStyle(color: s.dim)),
          if (t != null) ...[
            const SizedBox(height: 14),
            Pill('Fill with a CPU', strong: true, onTap: t.fill, expand: false),
          ],
        ]),
      ),
    );
  }

  Widget _play() {
    final p = _s.pool!;
    final mine = _s.myTurn;
    final confirm = _c.get<bool>('play.confirm');
    return Row(children: [
      SizedBox(
        width: 104,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (_c.get<bool>('table.powerups')) _powerups(p),
          const SizedBox(height: 8),
          Opacity(
            opacity: mine && !p.inHand ? 1 : .55,
            child: IgnorePointer(
              ignoring: !(mine && !p.inHand),
              child: SpinPad(_model, _c.ballSet),
            ),
          ),
        ]),
      ),
      Expanded(
        child: Column(children: [
          Expanded(
            child: Felt(
              state: _s,
              model: _model,
              config: _c,
              onPlace: _place,
              onSound: (e, g) => widget.app.sounds.play(e, gain: g),
              onSkip: () => _link.next(),
              cueOf: _cueOf,
            ),
          ),
          SizedBox(
            height: 40,
            child: mine && !p.inHand && _c.get<bool>('play.fine')
                ? FineAim(_model)
                : Center(child: Text(_hintLine(p), style: TextStyle(color: context.skin.dim, fontSize: 13))),
          ),
        ]),
      ),
      SizedBox(
        width: 74,
        child: Opacity(
          opacity: mine && !p.inHand ? 1 : .35,
          child: IgnorePointer(
            ignoring: !(mine && !p.inHand),
            child: PowerBar(_model, onRelease: confirm ? null : () {
              if (_model.power > .04) {
                _shoot();
              }
            }, confirm: confirm ? _shoot : null),
          ),
        ),
      ),
    ]);
  }

  String _hintLine(PoolGame p) {
    if (_s.paused) return 'Paused';
    if (_s.settling) return '';
    if (_s.myTurn) {
      if (p.inHand) return p.behindLine ? 'Place the cue ball behind the line' : 'Place the cue ball anywhere';
      if (p.onEight && p.options.callEight && _model.called == null) return 'Tap the pocket for the eight';
      return 'Drag to aim. Pull the bar down for power.';
    }
    if (p.winner >= 0) return '';
    final who = _s.seats.elementAtOrNull(_s.toAct);
    if (who == null) return '';
    return who.name == 'You' ? 'You are lining up a shot' : '${who.name} is lining up a shot';
  }

  Widget _powerups(PoolGame p) {
    final left = _s.powerLeft.elementAtOrNull(_s.me) ?? const {};
    return Wrap(spacing: 4, runSpacing: 4, alignment: WrapAlignment.center, children: [
      for (final e in powerups.entries)
        _PowerChip(e.value.$1, left[e.key] ?? 0, _model.powerup == e.key, _s.myTurn && !p.inHand,
            () {
          _model.powerup = _model.powerup == e.key ? '' : e.key;
          _model.touch();
          setState(() {});
        }),
    ]);
  }

  Widget _top(Skin s) {
    final p = _s.pool;
    final clock = _s.clockLeft;
    return SizedBox(
      height: 56,
      child: Row(children: [
        IconButton(tooltip: 'Table menu', onPressed: _menu, icon: Icon(Icons.menu, color: s.dim)),
        Expanded(child: _PlayerCard(_s, 0, widget.app, p, _c.ballSet)),
        SizedBox(
          width: 190,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(_headline(), maxLines: 1, overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: _s.myTurn ? s.accent : s.text)),
            Text(clock > 0 ? '${clock.ceil()} s' : _sub2(), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: clock > 0 && clock < 6 ? s.color('low') : s.dim, fontSize: 12)),
          ]),
        ),
        Expanded(child: _PlayerCard(_s, 1, widget.app, p, _c.ballSet, right: true)),
        if (_s.pool != null && _c.get<bool>('play.hints') && _s.hintOk)
          IconButton(
              tooltip: 'Hint',
              onPressed: _s.myTurn && !(p?.inHand ?? true) ? _hint : null,
              icon: Icon(Icons.lightbulb_outline, color: _s.myTurn ? s.accent : s.dim)),
        if (widget.game.table != null && _s.phase != Phase.finished)
          IconButton(
              tooltip: _s.paused ? 'Resume' : 'Pause',
              onPressed: _pause,
              icon: Icon(_s.paused ? Icons.play_arrow : Icons.pause, color: _s.paused ? s.accent : s.dim)),
      ]),
    );
  }

  String _headline() {
    final p = _s.pool;
    if (_widgetLost) return 'Reconnecting';
    if (_s.paused) return 'Paused';
    if (p == null) return 'Waiting';
    if (_s.settling && _s.shot != null) {
      final who = _s.seats.elementAtOrNull(_s.shot!.seat)?.name ?? '';
      return who == 'You' ? 'You shoot' : '$who shoots';
    }
    if (p.winner >= 0) return 'Game over';
    final fresh = _s.shot != null && DateTime.now().difference(_settledAt).inMilliseconds < 3000;
    if (fresh && _s.shot!.text.isNotEmpty) return _s.shot!.text;
    if (_s.myTurn) return p.inHand ? 'Ball in hand' : 'Your shot';
    return '${_s.seats.elementAtOrNull(_s.toAct)?.name ?? ''}\'s shot';
  }

  bool get _widgetLost => _link.lost;

  String _sub2() {
    final p = _s.pool;
    if (p == null) return '';
    final fee = _s.fee;
    return 'Game ${_s.game}${_s.games > 0 ? ' of ${_s.games}' : ''}${fee > 0 ? ' · ${commas(fee * 2)} on it' : ''}';
  }

  Widget _result(Skin s) {
    final p = _s.pool!;
    final w = p.winner;
    final me = _s.me;
    final won = w == me;
    final name = w < 0 ? '' : _s.seats[w]?.name ?? '';
    final fee = _s.fee;
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: .6),
        child: Center(
          child: Container(
            width: 380,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(color: s.surface, borderRadius: BorderRadius.circular(s.radius + 4)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(w < 0 ? 'Game over' : won ? 'You win' : '$name wins', style: s.title.copyWith(fontSize: 30)),
              const SizedBox(height: 6),
              Text(p.ending, style: TextStyle(color: s.dim)),
              if (fee > 0 && w >= 0 && me >= 0) ...[
                const SizedBox(height: 10),
                Text(won ? '+${commas(fee)} chips' : '-${commas(fee)} chips',
                    style: s.number.copyWith(fontSize: 22, color: won ? s.color('high') : s.color('low'))),
              ],
              const SizedBox(height: 18),
              if (_s.phase == Phase.over && widget.game.table != null)
                Pill('Next game', strong: true, onTap: widget.game.table!.next),
              if (_s.phase == Phase.over && widget.game.table == null)
                Text('The host starts the next game', style: TextStyle(color: s.dim)),
              const SizedBox(height: 8),
              Pill(widget.app.banked ? 'Cash out and leave' : 'Leave table', onTap: _leave),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PowerChip extends StatelessWidget {
  const _PowerChip(this.label, this.left, this.on, this.enabled, this.onTap);
  final String label;
  final int left;
  final bool on, enabled;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final usable = enabled && left > 0;
    return Opacity(
      opacity: usable || on ? 1 : .4,
      child: GestureDetector(
        onTap: usable || on ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            color: on ? s.accent : s.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? s.accent : s.line),
          ),
          child: Text('${label.split(' ').first} $left',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: on ? s.onAccent : s.text)),
        ),
      ),
    );
  }
}

/// A player's name, how they stand, and the balls they still have to pot.
class _PlayerCard extends StatelessWidget {
  const _PlayerCard(this.state, this.seat, this.app, this.pool, this.set, {this.right = false});
  final TableState state;
  final int seat;
  final App app;
  final PoolGame? pool;
  final BallSet set;
  final bool right;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, info = state.seats.elementAtOrNull(seat);
    if (info == null) return const SizedBox.shrink();
    final turn = state.pool != null && state.toAct == seat && state.pool!.winner < 0;
    final me = seat == state.me;
    final face = Avatar(
        AvatarSpec.parse(info.avatar.isEmpty ? '${app.avatarOf(seat)}' : info.avatar, seed: seedOf(info.name)),
        name: info.name, size: 32);
    final text = Column(
      crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(me ? 'You' : info.name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: turn ? s.accent : s.text)),
        _balls(s),
      ],
    );
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: s.surface.withValues(alpha: .85),
        borderRadius: BorderRadius.circular(s.radius),
        border: Border.all(color: turn ? s.accent : Colors.transparent, width: 1.5),
      ),
      child: Row(textDirection: right ? TextDirection.rtl : TextDirection.ltr, children: [
        face,
        const SizedBox(width: 8),
        Expanded(child: text),
      ]),
    );
  }

  Widget _balls(Skin s) {
    final p = pool;
    if (p == null) return Text(info(), style: TextStyle(color: s.dim, fontSize: 11));
    switch (p.variant) {
      case Variant.eight:
        final g = p.groups[seat];
        if (g == null) return Text('Open table', style: TextStyle(color: s.dim, fontSize: 11.5));
        final ids = [for (var i = 1; i <= 7; i++) g == Group.solids ? i : i + 8, 8];
        return Row(mainAxisSize: MainAxisSize.min, children: [
          for (final id in ids) MiniBall(id, set, down: !p.ball(id).live, size: 15),
        ]);
      case Variant.nine:
        final t = p.targets;
        return Text(p.turn == seat && t.isNotEmpty ? 'On the ${t.first}' : '${p.potted[seat]} potted',
            style: TextStyle(color: s.dim, fontSize: 11.5));
      case Variant.free:
        return Text('${p.potted[seat]} potted', style: TextStyle(color: s.dim, fontSize: 11.5));
    }
  }

  String info() => '';
}

/// A small ball for lists: greyed out once pocketed.
class MiniBall extends StatelessWidget {
  const MiniBall(this.id, this.set, {super.key, this.down = false, this.size = 18});
  final int id;
  final BallSet set;
  final bool down;
  final double size;
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: down ? .22 : 1,
        child: Padding(
          padding: const EdgeInsets.only(right: 2),
          child: CustomPaint(size: Size(size, size), painter: _MiniBallPainter(id, set)),
        ),
      );
}

class _MiniBallPainter extends CustomPainter {
  _MiniBallPainter(this.id, this.set);
  final int id;
  final BallSet set;
  @override
  void paint(Canvas canvas, Size size) => BallArt.paint(
      canvas, size.center(Offset.zero), size.width / 2 - .5, id, set, BallArt.rest(id),
      numbers: false, shine: false, shadow: false);
  @override
  bool shouldRepaint(_MiniBallPainter o) => o.id != id || o.set != set;
}

/// Where on the cue ball the tip strikes: a tap or a drag on a ball.
class SpinPad extends StatelessWidget {
  const SpinPad(this.model, this.set, {super.key});
  final AimModel model;
  final BallSet set;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          void at(Offset p, double size) {
            var x = (p.dx / size - .5) * 2, y = -(p.dy / size - .5) * 2;
            final d = sqrt(x * x + y * y);
            if (d > 1) {
              x /= d;
              y /= d;
            }
            model.set(side: x, top: y);
          }

          return Semantics(
            label: 'Spin: ${model.side.toStringAsFixed(1)} across, ${model.top.toStringAsFixed(1)} up',
            child: GestureDetector(
              onPanDown: (d) => at(d.localPosition, 76),
              onPanUpdate: (d) => at(d.localPosition, 76),
              onDoubleTap: () => model.set(side: 0, top: 0),
              child: SizedBox(
                width: 76,
                height: 76,
                child: CustomPaint(painter: _SpinPainter(model.side, model.top, set)),
              ),
            ),
          );
        },
      );
}

class _SpinPainter extends CustomPainter {
  _SpinPainter(this.side, this.top, this.set);
  final double side, top;
  final BallSet set;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2 - 2;
    BallArt.paint(canvas, c, r, 0, set, BallArt.rest(0), numbers: false, shadow: false);
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white.withValues(alpha: .6));
    canvas.drawLine(c - Offset(r, 0), c + Offset(r, 0), Paint()..color = Colors.black.withValues(alpha: .15));
    canvas.drawLine(c - Offset(0, r), c + Offset(0, r), Paint()..color = Colors.black.withValues(alpha: .15));
    final dot = c + Offset(side * r * .9, -top * r * .9);
    canvas.drawCircle(dot, 6, Paint()..color = const Color(0xFFE23B2E));
    canvas.drawCircle(dot, 6, Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_SpinPainter o) => o.side != side || o.top != top || o.set != set;
}

/// Turns the cue a hair at a time.
class FineAim extends StatefulWidget {
  const FineAim(this.model, {super.key});
  final AimModel model;
  @override
  State<FineAim> createState() => _FineAimState();
}

class _FineAimState extends State<FineAim> {
  double _v = 0, _base = 0;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 320,
        child: Row(children: [
          Icon(Icons.rotate_left, size: 18, color: context.skin.dim),
          Expanded(
            child: Slider(
              value: _v,
              min: -1,
              max: 1,
              onChangeStart: (_) => _base = widget.model.angle,
              onChanged: (v) {
                setState(() => _v = v);
                widget.model.set(angle: _base + v * 0.06);
              },
              onChangeEnd: (_) => setState(() => _v = 0),
            ),
          ),
          Icon(Icons.rotate_right, size: 18, color: context.skin.dim),
        ]),
      );
}

/// Pull down for power; let go to shoot.
class PowerBar extends StatelessWidget {
  const PowerBar(this.model, {super.key, this.onRelease, this.confirm});
  final AimModel model;
  final VoidCallback? onRelease, confirm;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final s = context.skin;
          return Column(children: [
            Expanded(
              child: LayoutBuilder(builder: (context, box) {
                void at(double y) => model.set(power: (1 - (y - 22) / (box.maxHeight - 44)).clamp(0.0, 1.0));
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragDown: (d) => at(d.localPosition.dy),
                  onVerticalDragUpdate: (d) => at(d.localPosition.dy),
                  onVerticalDragEnd: (_) => onRelease?.call(),
                  child: Semantics(
                    label: 'Power ${(model.power * 100).round()} percent',
                    child: CustomPaint(size: box.biggest, painter: _PowerPainter(model.power, s)),
                  ),
                );
              }),
            ),
            if (confirm != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Pill('Shoot', strong: true, height: 40, onTap: model.power > .04 ? confirm : null),
              ),
          ]);
        },
      );
}

class _PowerPainter extends CustomPainter {
  _PowerPainter(this.power, this.s);
  final double power;
  final Skin s;
  @override
  void paint(Canvas canvas, Size size) {
    final track = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(size.width / 2, size.height / 2), width: 26, height: size.height - 44), const Radius.circular(13));
    canvas.drawRRect(track, Paint()..color = s.surface);
    final fill = Rect.fromLTRB(track.left, track.bottom - track.height * power, track.right, track.bottom);
    canvas.save();
    canvas.clipRRect(track);
    canvas.drawRect(fill, Paint()
      ..shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter,
          colors: [s.color('high'), s.accent, s.color('low')]).createShader(track.outerRect));
    canvas.restore();
    canvas.drawRRect(track, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = s.line);
    final y = track.bottom - track.height * power;
    canvas.drawCircle(Offset(size.width / 2, y), 15, Paint()..color = s.text);
    canvas.drawCircle(Offset(size.width / 2, y), 15, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = s.bg);
    final tp = TextPainter(
        text: TextSpan(text: '${(power * 100).round()}', style: TextStyle(color: s.bg, fontSize: 11, fontWeight: FontWeight.w800)),
        textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(canvas, Offset(size.width / 2 - tp.width / 2, y - tp.height / 2));
  }

  @override
  bool shouldRepaint(_PowerPainter o) => o.power != power || o.s != s;
}

class _TableMenu extends StatelessWidget {
  const _TableMenu(this.app, this.game, this.state);
  final App app;
  final Game game;
  final TableState state;
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (game.doors.open) DoorCard(game.doors),
          if (game.doors.problem != null) Text(game.doors.problem!),
          Row(children: [
            Expanded(child: Text('Sound', style: TextStyle(color: context.skin.dim))),
            for (final (label, on) in const [('On', true), ('Off', false)])
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Tag(label, on: app.config.get<bool>('sound.on') == on, onTap: () {
                  app.set('sound.on', on);
                  Navigator.pop(context);
                }),
              ),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('Aiming line', style: TextStyle(color: context.skin.dim))),
            for (final e in const {'off': 'Off', 'short': 'Short', 'long': 'Long'}.entries)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Tag(e.value, on: app.config['play.guide'] == e.key, onTap: () {
                  app.set('play.guide', e.key);
                  Navigator.pop(context);
                }),
              ),
          ]),
          const SizedBox(height: 6),
          if (state.pool?.variant == Variant.free && game.table != null)
            MenuLine(Icons.refresh, 'Rack the balls again', () {
              game.table!.rerack();
              Navigator.pop(context);
            }),
          MenuLine(Icons.checkroom_outlined, 'Locker: cue, table and balls', () {
            final nav = Navigator.of(context)..pop();
            nav.push(MaterialPageRoute<void>(builder: (_) => app.extras.first.$2()));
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
            nav.push(MaterialPageRoute<void>(builder: (_) => SettingsPage(app)));
          }),
          MenuLine(Icons.logout, app.banked ? 'Cash out and leave' : 'Leave table',
              () => Navigator.pop(context, true), strong: true),
        ]),
      ),
    );
  }
}
