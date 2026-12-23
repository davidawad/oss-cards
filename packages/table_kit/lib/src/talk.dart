import 'dart:async';

import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart';

import 'avatar.dart';
import 'bits.dart';
import 'skin.dart';

/// Who said it, for the picture beside a remark.
typedef FaceOf = AvatarSpec Function(int seat, String name);

/// The last few remarks as speech bubbles, each fading after a while.
class TalkBubbles extends StatefulWidget {
  const TalkBubbles(this.said,
      {super.key, required this.faceOf, required this.onTap, this.most = 2});
  final List<Remark> said;
  final FaceOf faceOf;
  final VoidCallback onTap;
  final int most;
  @override
  State<TalkBubbles> createState() => _TalkBubblesState();
}

class _TalkBubblesState extends State<TalkBubbles> {
  /// Anything said before this was shown is old news.
  late int _seen = widget.said.lastOrNull?.id ?? 0;
  final _up = <Remark>[];
  final _timers = <Timer>{};

  @override
  void didUpdateWidget(TalkBubbles old) {
    super.didUpdateWidget(old);
    for (final r in widget.said) {
      if (r.id <= _seen) continue;
      _seen = r.id;
      _up.add(r);
      while (_up.length > widget.most) {
        _up.removeAt(0);
      }
      // Long enough to read, however long it is.
      late final Timer t;
      t = Timer(Duration(milliseconds: 3200 + r.text.length * 45), () {
        _timers.remove(t);
        if (mounted) setState(() => _up.remove(r));
      });
      _timers.add(t);
    }
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final r in _up)
            Padding(
              key: ValueKey(r.id),
              padding: const EdgeInsets.only(top: 6),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: context.look.time(240),
                curve: Curves.easeOutBack,
                builder: (_, t, child) => Opacity(
                  opacity: t.clamp(0, 1),
                  child: Transform.scale(
                      scale: .7 + .3 * t,
                      alignment: Alignment.bottomRight,
                      child: child),
                ),
                child: GestureDetector(
                    onTap: widget.onTap,
                    child: _Bubble(r, widget.faceOf(r.seat, r.name))),
              ),
            ),
        ],
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.r, this.face);
  final Remark r;
  final AvatarSpec face;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Semantics(
      liveRegion: true,
      label: '${r.name} says: ${r.text}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 210),
              padding: const EdgeInsets.fromLTRB(12, 7, 12, 9),
              decoration: BoxDecoration(
                color: s.text,
                borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(15),
                    topRight: Radius.circular(15),
                    bottomLeft: Radius.circular(15),
                    bottomRight: Radius.circular(3)),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x59000000),
                      blurRadius: 10,
                      offset: Offset(0, 3))
                ],
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(r.name.split(' ').last,
                        style: TextStyle(
                            color: s.bg.withValues(alpha: .6),
                            fontSize: 11,
                            fontWeight: FontWeight.w700)),
                    Text(r.text,
                        style: TextStyle(
                            color: s.bg, fontSize: 13.5, height: 1.25)),
                  ]),
            ),
          ),
          const SizedBox(width: 5),
          Avatar(face, name: r.name, size: 28),
        ],
      ),
    );
  }
}

/// Opens the chat, with a dot when something new was said.
class TalkButton extends StatelessWidget {
  const TalkButton({super.key, required this.fresh, required this.onTap});
  final bool fresh;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return IconButton(
      tooltip: 'Chat',
      onPressed: onTap,
      icon: Badge(
        isLabelVisible: fresh,
        smallSize: 8,
        backgroundColor: s.accent,
        child: Icon(Icons.chat_bubble_outline, color: s.dim, size: 22),
      ),
    );
  }
}

/// Everything said so far, and a way to join in.
class ChatSheet extends StatefulWidget {
  const ChatSheet(
      {super.key,
      required this.said,
      required this.changes,
      required this.me,
      required this.faceOf,
      required this.onSay});
  final List<Remark> Function() said;
  final Stream<Object?> changes;
  final int me;
  final FaceOf faceOf;

  /// Sends a message; throws with the reason when it cannot be said.
  final Future<void> Function(String)? onSay;
  @override
  State<ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<ChatSheet> {
  final _text = TextEditingController();
  late final StreamSubscription<Object?> _sub =
      widget.changes.listen((_) => setState(() {}));

  static const _quick = [
    'Nice hand', 'Lucky', 'You wish', 'Really?', 'Ha', 'I knew it', 'Good game', //
  ];

  @override
  void initState() {
    super.initState();
    _sub; // Starts listening.
  }

  @override
  void dispose() {
    _sub.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String t) async {
    if (t.trim().isEmpty) return;
    try {
      await widget.onSay!(t);
      _text.clear();
      if (mounted) setState(() {});
    } on Exception catch (e) {
      if (mounted) say(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin, all = widget.said().reversed.toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .62,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Table talk', style: s.title.copyWith(fontSize: 26))),
            ),
            Expanded(
              child: all.isEmpty
                  ? Center(
                      child: Text('Nobody has said anything yet.',
                          style: TextStyle(color: s.dim)))
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: all.length,
                      itemBuilder: (_, i) => _row(all[i], s),
                    ),
            ),
            if (widget.onSay != null) ...[
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  children: [
                    for (final q in _quick)
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: Tag(q, on: false, onTap: () => _send(q)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 10),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      maxLength: 140,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _send,
                      decoration: const InputDecoration(
                          hintText: 'Say something', counterText: ''),
                    ),
                  ),
                  IconButton(
                      tooltip: 'Send',
                      onPressed: () => _send(_text.text),
                      icon: Icon(Icons.send, color: s.accent)),
                ]),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _row(Remark r, Skin s) {
    final mine = r.seat == widget.me;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment:
            mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine) ...[
            Avatar(widget.faceOf(r.seat, r.name), name: r.name, size: 30),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 320),
              padding: const EdgeInsets.fromLTRB(12, 7, 12, 9),
              decoration: BoxDecoration(
                  color: mine ? s.accent : s.raised,
                  borderRadius: BorderRadius.circular(15)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!mine)
                      Text(r.name,
                          style: TextStyle(
                              color: s.dim,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700)),
                    Text(r.text,
                        style: TextStyle(
                            height: 1.3, color: mine ? s.onAccent : s.text)),
                  ]),
            ),
          ),
        ],
      ),
    );
  }
}
