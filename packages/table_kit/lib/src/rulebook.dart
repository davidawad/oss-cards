import 'package:cards/cards.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'bits.dart';
import 'card.dart';
import 'skin.dart';

/// One part of a rulebook. [body] is built from the pieces below.
class Chapter {
  const Chapter(this.title, this.body, {this.short});
  final String title;

  /// A shorter title for the list of chapters.
  final String? short;
  final List<Widget> body;
}

/// A rulebook: a list of chapters to jump between, and the page itself. On a
/// wide window the list stands beside the page.
class Rulebook extends StatefulWidget {
  const Rulebook(
      {super.key,
      required this.title,
      required this.lead,
      required this.chapters,
      this.note});
  final String title, lead;
  final List<Chapter> chapters;
  final String? note;
  @override
  State<Rulebook> createState() => _RulebookState();
}

class _RulebookState extends State<Rulebook> {
  late final _keys = [for (final _ in widget.chapters) GlobalKey()];
  late final _tabs = [for (final _ in widget.chapters) GlobalKey()];
  final _scroll = ScrollController();
  final _box = GlobalKey();
  int _at = 0;
  bool _going = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_follow);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double? _topOf(int i) {
    final x = _keys[i].currentContext?.findRenderObject() as RenderBox?;
    final page = _box.currentContext?.findRenderObject() as RenderBox?;
    return x == null || page == null
        ? null
        : x.localToGlobal(Offset.zero, ancestor: page).dy;
  }

  /// Marks the chapter being read.
  void _follow() {
    if (_going) return;
    var now = 0;
    for (var i = 0; i < _keys.length; i++) {
      final y = _topOf(i);
      if (y != null && y < 120) now = i;
    }
    if (_scroll.position.extentAfter < 4) now = _keys.length - 1;
    _mark(now);
  }

  void _mark(int i) {
    if (i == _at) return;
    setState(() => _at = i);
    final tab = _tabs[i].currentContext;
    if (tab != null) {
      Scrollable.ensureVisible(tab,
          alignment: .5, duration: context.look.time(200));
    }
  }

  Future<void> _go(int i) async {
    final y = _topOf(i);
    if (y == null) return;
    _going = true;
    _mark(i);
    final to = (_scroll.offset + y - 12)
        .clamp(0.0, _scroll.position.maxScrollExtent);
    final t = context.look.time(320);
    t == Duration.zero
        ? _scroll.jumpTo(to)
        : await _scroll.animateTo(to, duration: t, curve: Curves.easeInOut);
    _going = false;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final wide = MediaQuery.sizeOf(context).width > 820;
    final page = SingleChildScrollView(
      key: _box,
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 72),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title, style: s.title.copyWith(fontSize: 38)),
              const SizedBox(height: 10),
              Text(widget.lead,
                  style: TextStyle(color: s.dim, fontSize: 17, height: 1.5)),
              for (final (i, c) in widget.chapters.indexed) ...[
                SizedBox(key: _keys[i], height: 40),
                Row(crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      SizedBox(
                          width: 34,
                          child: Text('${i + 1}',
                              style: s.title
                                  .copyWith(fontSize: 24, color: s.accent))),
                      Expanded(
                          child: Text(c.title,
                              style: s.title.copyWith(fontSize: 26))),
                    ]),
                const SizedBox(height: 12),
                ...c.body,
              ],
              if (widget.note case final note?) ...[
                const SizedBox(height: 40),
                Divider(color: s.line),
                const SizedBox(height: 14),
                Text(note,
                    style: TextStyle(color: s.dim, fontSize: 13.5, height: 1.5)),
              ],
            ],
          ),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(backgroundColor: s.bg, title: const SizedBox.shrink()),
      body: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 250,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 24),
                  children: [
                    for (final (i, c) in widget.chapters.indexed)
                      InkWell(
                        key: _tabs[i],
                        borderRadius: BorderRadius.circular(s.radius),
                        onTap: () => _go(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 9),
                          child: Text(c.short ?? c.title,
                              style: TextStyle(
                                  color: i == _at ? s.accent : s.dim,
                                  fontWeight: i == _at
                                      ? FontWeight.w700
                                      : FontWeight.w500)),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(child: page),
            ])
          : Column(children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
                child: Row(children: [
                  for (final (i, c) in widget.chapters.indexed)
                    Padding(
                      key: _tabs[i],
                      padding: const EdgeInsets.only(right: 6),
                      child: Tag(c.short ?? c.title,
                          on: i == _at, onTap: () => _go(i)),
                    ),
                ]),
              ),
              Expanded(child: page),
            ]),
    );
  }
}

/// A paragraph.
class Para extends StatelessWidget {
  const Para(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(text, style: const TextStyle(fontSize: 16, height: 1.55)),
      );
}

/// A row of cards with a caption. A null card is face down.
class CardsFigure extends StatelessWidget {
  const CardsFigure(this.cards, this.caption, {super.key, this.width = 46, this.lit = const {}});
  final List<Card?> cards;
  final String caption;
  final double width;

  /// Cards to pick out; the rest fade when any are.
  final Set<Card> lit;
  @override
  Widget build(BuildContext context) => _Figure(
        caption,
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final c in cards)
            PlayingCard(c, width: width, dim: lit.isNotEmpty && !lit.contains(c)),
        ]),
      );
}

class _Figure extends StatelessWidget {
  const _Figure(this.caption, this.child);
  final String caption;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: s.surface, borderRadius: BorderRadius.circular(s.radius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        child,
        if (caption.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(caption, style: TextStyle(color: s.dim, height: 1.45)),
        ],
      ]),
    );
  }
}

/// Anything else drawn for the book, in the same frame as the cards.
class BookFigure extends StatelessWidget {
  const BookFigure(this.child, this.caption, {super.key});
  final Widget child;
  final String caption;
  @override
  Widget build(BuildContext context) => _Figure(caption, child);
}

/// Names and values: the rules in play, or words and what they mean.
class FactRows extends StatelessWidget {
  const FactRows(this.rows, {super.key, this.words = false});
  final List<(String, String)> rows;

  /// True for a list of meanings, where the right side is a sentence.
  final bool words;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(children: [
        for (final (i, (k, v)) in rows.indexed) ...[
          if (i > 0) Divider(color: s.line),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: words
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(k,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 15.5)),
                      const SizedBox(height: 2),
                      Text(v, style: TextStyle(color: s.dim, height: 1.45)),
                    ])
                : Row(children: [
                    Expanded(child: Text(k, style: TextStyle(color: s.dim))),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(v,
                            textAlign: TextAlign.right,
                            style: s.number.copyWith(fontSize: 15.5))),
                  ]),
          ),
        ],
      ]),
    );
  }
}

/// Things that happen in order.
class Steps extends StatelessWidget {
  const Steps(this.items, {super.key});
  final List<(String, String)> items;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(children: [
        for (final (i, (title, text)) in items.indexed)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Column(children: [
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(top: 5),
                  decoration:
                      BoxDecoration(color: s.accent, shape: BoxShape.circle),
                ),
                if (i < items.length - 1)
                  Expanded(child: Container(width: 2, color: s.line)),
              ]),
              const SizedBox(width: 16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 16)),
                        const SizedBox(height: 3),
                        Text(text,
                            style: const TextStyle(fontSize: 15.5, height: 1.5)),
                      ]),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// A short aside worth remembering.
class Aside extends StatelessWidget {
  const Aside(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Container(
      margin: const EdgeInsets.only(top: 2, bottom: 16),
      padding: const EdgeInsets.fromLTRB(16, 2, 0, 2),
      decoration: BoxDecoration(
          border: Border(left: BorderSide(color: s.accent, width: 3))),
      child: Text(text,
          style: TextStyle(fontSize: 15.5, height: 1.5, color: s.text)),
    );
  }
}
