import 'dart:convert';

import 'package:cards/cards.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'bits.dart';
import 'card.dart';
import 'colour_picker.dart';
import 'felt.dart';
import 'settings_page.dart' show KeyRow;
import 'shell.dart';
import 'skin.dart';

/// Every theme, and the way into making your own.
class ThemesPage extends StatelessWidget {
  const ThemesPage(this.app, {super.key});
  final Shell app;

  void _edit(BuildContext context, String id) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ThemeEditor(app, id)));

  Future<void> _grow(BuildContext context) async {
    final hex = await pickColour(
        context, 'Start from a colour', hexOf(context.skin.accent));
    if (hex == null || !context.mounted) return;
    final id = app.copySkin(app.skin.id,
        label: 'My theme',
        changes: Skin.grow(colourOf(hex), dark: context.skin.dark));
    _edit(context, id);
  }

  Future<void> _paste(BuildContext context) async {
    final text = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!context.mounted) return;
    try {
      app.addSkin(text);
      say(context, 'Theme added');
    } on FormatException catch (e) {
      say(context, 'That is not a theme: ${e.message}');
    }
  }

  Widget _heading(String text, Skin s) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: s.title.copyWith(fontSize: 21)),
      );

  /// Each font written in itself.
  Widget _fonts(String key) => Wrap(spacing: 8, runSpacing: 8, children: [
        Tag('Theme',
            on: app.config[key] == 'theme', onTap: () => app.reset(key)),
        for (final f in Skin.fonts)
          Tag(f,
              font: 'packages/table_kit/$f',
              on: app.config[key] == f,
              onTap: () => app.set(key, f)),
      ]);

  List<String> _shipped(bool dark) => [
        for (final id in builtInThemes)
          if (!app.userSkins.contains(id) && app.skins[id]?.dark == dark) id
      ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final s = context.skin, now = app.config.get<String>('look.theme');
          return Scaffold(
            appBar: AppBar(
              backgroundColor: s.bg,
              title: Text('Themes', style: s.title.copyWith(fontSize: 22)),
              actions: [
                IconButton(
                    tooltip: 'Paste a theme',
                    onPressed: () => _paste(context),
                    icon: Icon(Icons.content_paste, color: s.dim)),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
              children: [
                for (final (name, ids) in [
                  ('Yours', app.userSkins.toList()),
                  ('Dark', _shipped(true)),
                  ('Light', _shipped(false)),
                ])
                  if (ids.isNotEmpty) ...[
                    _heading(name, s),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      for (final id in ids)
                        ThemeTile(app.skins[id]!,
                            on: now == id,
                            onTap: () => app.set('look.theme', id)),
                    ]),
                    const SizedBox(height: 20),
                  ],
                const SizedBox(height: 6),
                _heading('Accent colour', s),
                _Accents(app),
                const SizedBox(height: 22),
                _heading('Text font', s),
                _fonts('look.font'),
                const SizedBox(height: 22),
                _heading('Title font', s),
                _fonts('look.titles'),
                if (app.schema.keys.containsKey('look.table')) ...[
                  const SizedBox(height: 22),
                  _heading('Table style', s),
                  TableStyles(
                      skin: app.skin,
                      own: (app.skins[now] ?? app.skin).table,
                      now: app.config.get('look.table'),
                      onPick: (v) => v == 'theme'
                          ? app.reset('look.table')
                          : app.set('look.table', v)),
                ],
                if (app.lookKeysHere.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  for (final k in app.lookKeysHere)
                    KeyRow(app.schema.keys[k]!, app.config, app.set, app.reset),
                ],
                const SizedBox(height: 28),
                Text('Everything else, from card borders to chart colours, is in the editor.',
                    style: TextStyle(color: s.dim)),
                const SizedBox(height: 12),
                Pill(
                    app.userSkins.contains(now)
                        ? 'Edit ${app.skin.label}'
                        : 'Make a copy of ${app.skin.label} to edit',
                    strong: true,
                    onTap: () => _edit(
                        context,
                        app.userSkins.contains(now)
                            ? now
                            : app.copySkin(now))),
                const SizedBox(height: 10),
                Pill('Start from a colour', onTap: () => _grow(context)),
              ],
            ),
          );
        },
      );
}

/// Colours to pick at a tap, and any other by hex code.
class _Accents extends StatelessWidget {
  const _Accents(this.app);
  final Shell app;
  static const _ready = [
    '#E2B867', '#E4572E', '#D7263D', '#E86FA3', '#9B6DFF', '#4F8CFF', //
    '#22B8CF', '#2FB67C', '#A3C940', '#F2F2F2',
  ];

  Future<void> _other(BuildContext context) async {
    final before = app.config.get<String>('look.accent');
    void put(String v) => app.set('look.accent', v);
    final hex = await pickColour(
        context, 'Accent colour', hexOf(app.skin.accent),
        used: _ready, onChanged: put);
    put(hex ?? before);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin, now = app.config.get<String>('look.accent');
    Widget dot(String hex) => Semantics(
          button: true,
          selected: now == hex,
          label: 'Accent $hex',
          child: GestureDetector(
            onTap: () => app.set('look.accent', hex),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                      width: 2.5,
                      color: now == hex ? s.text : Colors.transparent)),
              child: ColourDot(colourOf(hex), size: 34),
            ),
          ),
        );
    return Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Tag('Theme', on: now == 'theme', onTap: () => app.reset('look.accent')),
          for (final h in _ready) dot(h),
          if (now != 'theme' && !_ready.contains(now)) dot(now),
          Tag('Hex code', on: false, onTap: () => _other(context)),
        ]);
  }
}

/// A small table in the colours of one theme.
class ThemeTile extends StatelessWidget {
  const ThemeTile(this.k, {super.key, required this.on, required this.onTap});
  final Skin k;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        label: 'Theme ${k.label}',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 116,
            height: 134,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: k.table == 'flat' || k.table == 'none'
                  ? k.bg
                  : k.color('felt'),
              borderRadius: BorderRadius.circular(context.skin.radius),
              border: Border.all(
                  color: on ? context.skin.accent : context.skin.line,
                  width: on ? 2.5 : 1),
            ),
            child: Look(
              skin: k,
              speed: 1,
              reduced: true,
              fourColour: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(children: [
                    PlayingCard(fullDeck().last, width: 40),
                    const SizedBox(width: 4),
                    const PlayingCard(null, width: 40),
                  ]),
                  Text(k.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontFamily: k.display, color: k.text, fontSize: 15)),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Changes one of the user's own themes, with the result always in view.
class ThemeEditor extends StatefulWidget {
  const ThemeEditor(this.app, this.id, {super.key});
  final Shell app;
  final String id;
  @override
  State<ThemeEditor> createState() => _ThemeEditorState();
}

class _ThemeEditorState extends State<ThemeEditor> {
  String _group = 'face';
  final _past = <Map<String, Object?>>[];
  bool _four = true;
  late final _name = TextEditingController(text: _skin.label);

  Shell get _app => widget.app;
  Skin get _skin => _app.skins[widget.id]!;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Remembers how things were, once per change rather than per drag step.
  void _mark() {
    _past.add(_skin.own);
    if (_past.length > 60) _past.removeAt(0);
  }

  void _put(String key, Object? value, {bool keep = true}) {
    _app.putSkin(widget.id, {..._skin.own, key: value}, write: keep);
    setState(() {});
  }

  void _change(String key, Object? value) {
    _mark();
    _put(key, value);
  }

  void _undo() {
    final last = _past.removeLast();
    _app.putSkin(widget.id, last);
    _name.text = _skin.label;
    setState(() {});
  }

  Future<void> _colour(SkinColour e) async {
    _mark();
    final before = _skin.own;
    final used = {
      for (final x in skinEntries)
        if (x is SkinColour) hexOf(_skin.color(x.key))
    }.toList();
    final hex = await pickColour(context, e.label, hexOf(_skin.color(e.key)),
        used: used, onChanged: (h) => _put(e.key, h, keep: false));
    if (hex == null) {
      _past.removeLast();
      _app.putSkin(widget.id, before);
      if (mounted) setState(() {});
    } else {
      _put(e.key, hex);
    }
  }

  Future<void> _more(String what) async {
    switch (what) {
      case 'copy':
        await Clipboard.setData(ClipboardData(
            text: const JsonEncoder.withIndent('  ').convert(_skin.toJson())));
        if (mounted) say(context, 'Theme copied');
      case 'delete':
        // The dialog is still closing when the theme is already gone.
        final name = _skin.label;
        final yes = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Delete $name?'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Keep')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Delete')),
            ],
          ),
        );
        if (yes == true && mounted) {
          Navigator.of(context).pop();
          _app.deleteSkin(widget.id);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    // This page is torn down just after its theme is deleted.
    if (!_app.skins.containsKey(widget.id)) return const SizedBox();
    final s = context.skin;
    final wide = MediaQuery.sizeOf(context).width > 860;
    final preview = _Preview(_skin, four: _four);
    final controls = Column(children: [
      SizedBox(
        height: 60,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          children: [
            for (final g in skinGroups.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Tag(g.value,
                    on: g.key == _group,
                    onTap: () => setState(() => _group = g.key)),
              ),
          ],
        ),
      ),
      Expanded(
        child: ListView(
          key: PageStorageKey(_group),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
          children: [
            if (_group == 'screen')
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: _name,
                  maxLength: 40,
                  decoration: const InputDecoration(
                      labelText: 'Name', counterText: ''),
                  onChanged: (t) {
                    if (t.trim().isNotEmpty) _put('label', t);
                  },
                ),
              ),
            if (_group == 'face')
              _switch('Show four colours in the preview', _four,
                  (v) => setState(() => _four = v)),
            for (final e in skinEntries)
              if (e.group == _group) _row(e, s),
            if (_group == 'charts') ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 34,
                child: Row(children: [
                  for (var i = 0; i < 9; i++)
                    Expanded(child: ColoredBox(color: _skin.scale(i / 8))),
                ]),
              ),
              const SizedBox(height: 6),
              Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final t in const ['Fold', 'Check, call', 'Biggest raise'])
                      Text(t, style: TextStyle(color: s.dim, fontSize: 12.5)),
                  ]),
            ],
            if (_group == 'screen')
              _switch('Dark theme', _skin.dark, (v) => _change('dark', v)),
          ],
        ),
      ),
    ]);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: s.bg,
        title: Text(_skin.label, style: s.title.copyWith(fontSize: 22)),
        actions: [
          IconButton(
              tooltip: 'Undo',
              onPressed: _past.isEmpty ? null : _undo,
              icon: Icon(Icons.undo, color: _past.isEmpty ? s.line : s.dim)),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: _more,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'copy', child: Text('Copy as text')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: wide
          ? Row(children: [
              Expanded(child: preview),
              SizedBox(width: 420, child: controls),
            ])
          : Column(children: [
              SizedBox(height: 236, child: preview),
              Expanded(child: controls),
            ]),
    );
  }

  Widget _switch(String label, bool v, void Function(bool) to) => Row(
        children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          Switch(
              value: v, activeTrackColor: context.skin.accent, onChanged: to),
        ],
      );

  static const _on = {
    'text': ('bg', 4.5), 'dim': ('bg', 3.0), 'onAccent': ('accent', 4.5), //
    'red': ('card', 3.0), 'black': ('card', 3.0), 'green': ('card', 3.0),
    'blue': ('card', 3.0),
  };

  Widget _row(SkinEntry e, Skin s) {
    const bold = TextStyle(fontWeight: FontWeight.w600);
    switch (e) {
      case SkinColour():
        final c = _skin.color(e.key);
        String? note;
        if (_on[e.key] case (final under, final want)?) {
          final r = contrast(c, _skin.color(under));
          if (r < want) {
            final name = skinEntries.firstWhere((x) => x.key == under).label;
            note = 'Hard to read on ${name.toLowerCase()}';
          }
        }
        return InkWell(
          onTap: () => _colour(e),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(children: [
              ColourDot(c),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.label, style: bold),
                      if (note != null)
                        Text(note, style: TextStyle(color: s.dim, fontSize: 13)),
                    ]),
              ),
              Text(hexOf(c), style: s.number.copyWith(color: s.dim)),
            ]),
          ),
        );
      case SkinNumber(:final min, :final max, :final percent):
        final v = _skin.size(e.key);
        return Padding(
          padding: const EdgeInsets.only(top: 11),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(e.label, style: bold)),
              Text(
                  percent
                      ? '${(v * 100).toStringAsFixed(max <= .2 ? 1 : 0)}%'
                      : v.toStringAsFixed(0),
                  style: s.number.copyWith(color: s.dim)),
            ]),
            Slider(
              value: v.clamp(min, max),
              min: min,
              max: max,
              divisions: 50,
              onChangeStart: (_) => _mark(),
              onChanged: (x) => _put(
                  e.key, double.parse(x.toStringAsFixed(4)), keep: false),
              onChangeEnd: (_) => _app.keepSkin(widget.id),
            ),
          ]),
        );
      case SkinChoice(:final options):
        return _tags(e.label, options, _skin.choice(e.key),
            (v) => _change(e.key, v));
      case SkinFont():
        final now = _skin.choice(e.key);
        return _tags(
            e.label,
            {
              for (final f in Skin.fonts) f: f,
              if (!Skin.fonts.contains(now)) now: now,
              '': 'Other',
            },
            now,
            (v) => v.isEmpty ? _otherFont(e) : _change(e.key, v));
    }
  }

  Widget _tags(String label, Map<String, String> options, String now,
          void Function(String) to) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in options.entries)
              Tag(o.value, on: o.key == now, onTap: () => to(o.key)),
          ]),
        ]),
      );

  Future<void> _otherFont(SkinFont e) async {
    final field = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(e.label),
        content: TextField(
            controller: field,
            autofocus: true,
            maxLength: 40,
            onSubmitted: (t) => Navigator.pop(c, t),
            decoration: const InputDecoration(
                helperText: 'The name of a font already on this device',
                counterText: '')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, field.text),
              child: const Text('Use')),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) _change(e.key, name.trim());
  }
}

/// A slice of a real table drawn in the theme being edited.
class _Preview extends StatelessWidget {
  const _Preview(this.k, {required this.four});
  final Skin k;
  final bool four;

  @override
  Widget build(BuildContext context) => Look(
        skin: k,
        speed: 1,
        reduced: true,
        fourColour: four,
        child: Theme(
          data: k.material,
          child: LayoutBuilder(builder: (context, box) {
            final tall = box.maxHeight > 400;
            final w = (box.maxWidth / 7.2).clamp(44.0, tall ? 96.0 : 64.0);
            return Container(
              color: k.bg,
              padding: const EdgeInsets.all(12),
              child: DefaultTextStyle(
                style: TextStyle(fontFamily: k.font, color: k.text, fontSize: 14),
                child: TableFelt(
                  k,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          for (final c in [...parseCards('AsKhTd7c'), null])
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: w * .05),
                              child: PlayingCard(c, width: w),
                            ),
                        ]),
                        const SizedBox(height: 10),
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: k.surface,
                              borderRadius: BorderRadius.circular(k.radius * .8),
                              border: Border.all(color: k.color('win'), width: 2),
                            ),
                            child: Column(children: [
                              Text('Ada',
                                  style: TextStyle(color: k.dim, fontSize: 12)),
                              Text('1,240', style: k.number),
                            ]),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                              width: 84,
                              child: Pill('Call', height: 46, onTap: () {})),
                          const SizedBox(width: 6),
                          SizedBox(
                              width: 84,
                              child: Pill('Raise',
                                  strong: true, height: 46, onTap: () {})),
                        ]),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      );
}
