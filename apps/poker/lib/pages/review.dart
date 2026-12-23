import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Card, Key, Table;
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import '../amount.dart';

/// What the last thing to happen in [s] was, in a sentence.
String stepInWords(TableState s, Config c) {
  final v = s.view!, e = s.log.last;
  final who = e.seat == null
      ? ''
      : e.seat == s.me
          ? 'You'
          : s.seats[e.seat!]?.name ?? '';
  final you = e.seat == s.me;
  String does(String one, String many) => '$who ${you ? one : many}';
  final n = amount(e.amount, c, v.rules);
  return switch (e.type) {
    'fold' => does('fold', 'folds'),
    'check' => does('check', 'checks'),
    'call' => '${does('call', 'calls')} $n',
    'bet' => '${does('bet', 'bets')} $n',
    'raise' => '${does('raise', 'raises')} to $n',
    'board' => switch (v.board.length) { 3 => 'The flop', 4 => 'The turn', _ => 'The river' },
    'show' => 'Cards on the table',
    'win' => '${does('win', 'wins')} $n',
    _ => 'Cards dealt, blinds in',
  };
}

/// One thing that happened, in a sentence. Empty for what is not worth a line.
String eventInWords(TableState s, HandEvent e, Config c) {
  final v = s.view!, you = e.seat == s.me;
  final who = e.seat == null ? '' : you ? 'You' : s.seats[e.seat!]?.name ?? '';
  final n = amount(e.amount, c, v.rules);
  String does(String one, String many) => '$who ${you ? one : many}';
  return switch (e.type) {
    'ante' => '${does('ante', 'antes')} $n',
    'smallBlind' => '${does('post', 'posts')} the small blind, $n',
    'bigBlind' => '${does('post', 'posts')} the big blind, $n',
    'straddle' => '${does('straddle', 'straddles')}, $n',
    'fold' => does('fold', 'folds'),
    'check' => does('check', 'checks'),
    'call' => '${does('call', 'calls')} $n',
    'bet' => '${does('bet', 'bets')} $n',
    'raise' => '${does('raise', 'raises')} to $n',
    'refund' => '${does('get', 'gets')} back $n nobody matched',
    'show' => '${does('show', 'shows')} ${e.label.toLowerCase()}',
    'win' => '${does('win', 'wins')} $n',
    _ => '',
  };
}

/// The icon and colour that go with something done.
(IconData, Color) eventLook(HandEvent e, Skin s) => switch (e.type) {
      'bet' => (Icons.arrow_upward, s.scale(1)),
      'raise' => (Icons.keyboard_double_arrow_up, s.scale(1)),
      'call' => (Icons.done_all, s.scale(.5)),
      'check' => (Icons.check, s.scale(.5)),
      'fold' => (Icons.close, s.scale(0)),
      'win' => (Icons.emoji_events_outlined, s.color('win')),
      'show' => (Icons.visibility_outlined, s.dim),
      _ => (Icons.circle, s.line),
    };

/// Everything that has happened, newest first by hand: who bet, who raised and
/// to how much, and what was said along the way.
class EventList extends StatelessWidget {
  const EventList(this.history, this.config, this.changes,
      {super.key, required this.faceOf});
  final HandHistory history;
  final Config config;
  final FaceOf faceOf;

  /// Fires when there is more to list.
  final Stream<Object?> changes;

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: changes,
        builder: (context, _) {
          final s = context.skin;
          final hands = history.hands.reversed.take(30).toList();
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: .66,
            maxChildSize: .94,
            builder: (context, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              children: [
                Text('What happened', style: s.title.copyWith(fontSize: 26)),
                if (hands.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('Nothing dealt yet.',
                        style: TextStyle(color: s.dim)),
                  ),
                for (final (i, h) in hands.indexed) ..._hand(h, i == 0, s),
              ],
            ),
          );
        },
      );

  List<Widget> _hand(TableState h, bool now, Skin s) {
    final out = <Widget>[
      Padding(
        padding: EdgeInsets.only(top: now ? 14 : 30, bottom: 4),
        child: Text(
            now && !h.settled ? 'This hand' : 'Hand ${h.handNumber}',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      _street('Before the flop', const [], s),
    ];
    for (final m in history.moments) {
      if (m.hand != h.handNumber) continue;
      if (m.said case final r?) {
        out.add(_said(r, s));
        continue;
      }
      final e = m.event!;
      if (e.type == 'board') {
        final n = e.cards.length == 3 ? 'Flop' : e.label == 'turn' ? 'Turn' : 'River';
        out.add(_street(n, e.cards, s));
        continue;
      }
      final words = eventInWords(h, e, config);
      if (words.isEmpty) continue;
      final (icon, color) = eventLook(e, s);
      final loud = const {'bet', 'raise', 'win'}.contains(e.type);
      out.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.5),
        child: Row(children: [
          SizedBox(
              width: 24,
              child: Icon(icon, size: icon == Icons.circle ? 7 : 17, color: color)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(words,
                style: TextStyle(
                    color: loud ? s.text : s.dim,
                    fontSize: 15,
                    fontWeight: loud ? FontWeight.w700 : FontWeight.w500)),
          ),
          if (e.type == 'show' && !history.shared)
            for (final c in e.cards)
              Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: CardTag(c, size: 13)),
        ]),
      ));
    }
    return out;
  }

  Widget _said(Remark r, Skin s) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(faceOf(r.seat, r.name), name: r.name, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: '${r.name.split(' ').last}  ',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(
                  text: r.text,
                  style: TextStyle(
                      color: s.text, fontStyle: FontStyle.italic)),
            ], style: const TextStyle(fontSize: 14.5, height: 1.35))),
          ),
        ]),
      );

  Widget _street(String name, List<Card> cards, Skin s) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 3),
        child: Row(children: [
          Text(name,
              style: TextStyle(
                  color: s.accent, fontWeight: FontWeight.w700, fontSize: 13.5)),
          const SizedBox(width: 10),
          for (final c in cards)
            Padding(
                padding: const EdgeInsets.only(right: 4),
                child: CardTag(c, size: 13)),
          Expanded(child: Divider(color: s.line)),
        ]),
      );
}

/// Every hand so far, newest first.
class PastHands extends StatelessWidget {
  const PastHands(this.history, this.config, {super.key});
  final HandHistory history;
  final Config config;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final hands = history.hands.reversed.toList();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
              child:
                  Text('Past hands', style: s.title.copyWith(fontSize: 26)),
            ),
            if (hands.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text('Nothing dealt yet.',
                    style: TextStyle(color: s.dim)),
              ),
            for (final h in hands)
              HandRow(h, config,
                  shared: history.shared,
                  onTap: () => Navigator.pop(context, h.handNumber)),
          ],
        ),
      ),
    );
  }

}

/// One finished hand in a list: your cards, the board, who won and what you
/// made.
class HandRow extends StatelessWidget {
  const HandRow(this.h, this.config,
      {super.key, required this.onTap, this.shared = false});
  final TableState h;
  final Config config;
  final VoidCallback onTap;

  /// Several people used this device, so nobody's cards are listed.
  final bool shared;

  @override
  Widget build(BuildContext context) {
    final s = context.skin, v = h.view!, me = h.me;
    final mine = shared ? const <Card>[] : v.hole;
    final top = [for (var i = 0; i < v.payouts.length; i++) i]
      ..sort((a, b) => v.payouts[b].compareTo(v.payouts[a]));
    final won = top.first;
    final win = h.log.where((e) => e.type == 'win').firstOrNull;
    final String about;
    if (!h.settled) {
      about = 'Still being played';
    } else {
      about = '${won == me ? 'You' : h.seats[won]?.name ?? ''} won '
          '${amount(v.payouts[won], config, v.rules)}'
          '${win == null || win.label.isEmpty ? '' : ' with ${win.label.toLowerCase()}'}';
    }
    final net = me < 0 || shared || !h.settled
        ? null
        : v.payouts[me] - v.seats[me].committed;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(s.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(children: [
            SizedBox(
                width: 34,
                child: Text('${h.handNumber}',
                    style: s.number.copyWith(color: s.dim))),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(spacing: 4, children: [
                      for (final c in mine) CardTag(c, size: 14),
                      if (mine.isNotEmpty && v.board.isNotEmpty)
                        const SizedBox(width: 6),
                      for (final c in v.board)
                        Opacity(opacity: .72, child: CardTag(c, size: 14)),
                    ])),
                    const SizedBox(height: 5),
                    Text(about, style: TextStyle(color: s.dim, fontSize: 13)),
                  ]),
            ),
            if (net != null)
              Text('${net > 0 ? '+' : ''}${amount(net, config, v.rules)}',
                  style: s.number.copyWith(
                      fontSize: 16,
                      color: net > 0 ? s.color('win') : s.dim)),
            Icon(Icons.chevron_right, color: s.dim),
          ]),
        ),
      ),
    );
  }
}

/// Moves through a past hand: a line on what happened, a slider, and buttons.
class ReviewBar extends StatelessWidget {
  const ReviewBar(
      {super.key,
      required this.words,
      required this.step,
      required this.steps,
      required this.playing,
      required this.onStep,
      required this.onPlay,
      required this.onHand,
      required this.onDone,
      required this.older,
      required this.newer});
  final String words;
  final int step, steps;
  final bool playing, older, newer;
  final void Function(int) onStep, onHand;
  final VoidCallback onPlay, onDone;

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    Widget button(IconData icon, String tip, VoidCallback? tap,
            {bool strong = false}) =>
        IconButton(
            tooltip: tip,
            onPressed: tap,
            iconSize: strong ? 34 : 26,
            icon: Icon(icon,
                color: tap == null
                    ? s.line
                    : strong
                        ? s.accent
                        : s.text));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(words,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
      SizedBox(
        height: 30,
        child: Slider(
          value: step.toDouble(),
          max: (steps - 1).clamp(1, 1000).toDouble(),
          divisions: steps > 1 ? steps - 1 : 1,
          semanticFormatterCallback: (v) => 'Step ${v.round() + 1} of $steps',
          onChanged: steps > 1 ? (v) => onStep(v.round()) : null,
        ),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        button(Icons.skip_previous, 'Earlier hand',
            older ? () => onHand(-1) : null),
        button(Icons.chevron_left, 'Back one step',
            step > 0 ? () => onStep(step - 1) : null),
        button(playing ? Icons.pause_circle : Icons.play_circle,
            playing ? 'Stop' : 'Play the hand', onPlay,
            strong: true),
        button(Icons.chevron_right, 'Forward one step',
            step < steps - 1 ? () => onStep(step + 1) : null),
        button(Icons.skip_next, 'Later hand', newer ? () => onHand(1) : null),
        const SizedBox(width: 10),
        Pill('Done', height: 40, expand: false, onTap: onDone),
      ]),
    ]);
  }
}
