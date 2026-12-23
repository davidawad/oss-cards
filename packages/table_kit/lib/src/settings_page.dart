import 'package:flutter/services.dart';
import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Key;

import 'bits.dart';
import 'shell.dart';
import 'skin.dart';
import 'sounds.dart';
import 'themes_page.dart';

/// Built entirely from the key table: a new setting shows up here by itself.
class SettingsPage extends StatefulWidget {
  const SettingsPage(this.app, {super.key});
  final Shell app;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Depth _depth = Depth.basic;
  String _find = '';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.app,
        builder: (context, _) {
          final s = context.skin, app = widget.app;
          final q = _find.toLowerCase();
          final keys = [
            for (final k in widget.app.schema.keys.values)
              if (q.isEmpty
                  ? k.depth.index <= _depth.index
                  : '${k.path} ${k.label} ${k.doc}'.toLowerCase().contains(q))
                k
          ];
          return Scaffold(
            appBar: AppBar(
              backgroundColor: s.bg,
              title: Text('Settings', style: s.title.copyWith(fontSize: 22)),
              actions: [
                PopupMenuButton<String>(
                  tooltip: 'Import and export',
                  onSelected: _file,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'copy', child: Text('Copy all settings')),
                    PopupMenuItem(value: 'paste', child: Text('Paste settings')),
                    PopupMenuItem(value: 'theme', child: Text('Paste a theme')),
                  ],
                ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
              children: [
                TextField(
                  onChanged: (t) => setState(() => _find = t),
                  decoration: InputDecoration(
                    hintText: 'Find a setting',
                    prefixIcon: Icon(Icons.search, color: s.dim),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(s.radius),
                        borderSide: BorderSide(color: s.line)),
                  ),
                ),
                if (_find.isEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final d in Depth.values)
                      Tag(
                          switch (d) {
                            Depth.basic => 'Essentials',
                            Depth.advanced => 'More',
                            Depth.expert => 'Everything',
                          },
                          on: d == _depth,
                          onTap: () => setState(() => _depth = d)),
                  ]),
                ],
                for (final MapEntry(key: id, value: label)
                    in widget.app.schema.sections.entries)
                  if (keys.any((k) => k.section == id)) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 30, bottom: 6),
                      child: Text(label, style: s.title.copyWith(fontSize: 21)),
                    ),
                    if (id == 'look' && _find.isEmpty) _themes(app),
                    if (id == 'sound' && _find.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Pill('Hear and change each sound',
                            height: 46,
                            onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                    builder: (_) => SoundsPage(app)))),
                      ),
                    for (final k in keys)
                      if (k.section == id &&
                          !(k.path == 'look.theme' && _find.isEmpty))
                        KeyRow(k, app.config, app.set, app.reset,
                            choices: _choices(k)),
                  ],
                for (final p in app.problems)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(p, style: TextStyle(color: s.dim)),
                  ),
              ],
            ),
          );
        },
      );

  /// Options that depend on what is installed rather than on the schema.
  Map<String, String>? _choices(Key k) => switch (k.path) {
        'look.theme' => {
            for (final e in widget.app.skins.entries) e.key: e.value.label
          },
        'look.cards' => _themed('deck'),
        'look.back' => _themed('back'),
        'look.table' => {'theme': 'Theme', ...tableStyles},
        'look.font' || 'look.titles' => {
            'theme': 'Theme',
            for (final f in Skin.fonts) f: f
          },
        'look.icon' => widget.app.icons,
        _ => null,
      };

  static Map<String, String> _themed(String entry) => {
        'theme': 'Theme',
        ...(skinEntries.firstWhere((e) => e.key == entry) as SkinChoice).options,
      };

  Widget _themes(Shell app) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 148,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final MapEntry(key: id, value: k) in app.skins.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 10, top: 8, bottom: 8),
                    child: ThemeTile(k,
                        on: app.config['look.theme'] == id,
                        onTap: () => app.set('look.theme', id)),
                  ),
              ],
            ),
          ),
          Pill('Themes, accent, fonts and more',
              height: 46,
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => ThemesPage(app)))),
          const SizedBox(height: 6),
        ],
      );

  Future<void> _file(String what) async {
    if (what == 'copy') {
      await Clipboard.setData(ClipboardData(text: widget.app.export()));
      if (mounted) say(context, 'Settings copied');
      return;
    }
    final text = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!mounted) return;
    try {
      if (what == 'theme') {
        widget.app.addSkin(text);
        say(context, 'Theme added');
      } else {
        final skipped = widget.app.import(text);
        say(context,
            skipped.isEmpty ? 'Settings applied' : 'Skipped: ${skipped.join('; ')}');
      }
    } on FormatException catch (e) {
      say(context, e.message);
    }
  }
}

/// One setting, with the control its kind calls for.
class KeyRow extends StatelessWidget {
  const KeyRow(this.k, this.config, this.set, this.reset,
      {super.key, this.choices});
  final Key k;
  final Config config;
  final void Function(String, Object?) set;
  final void Function(String) reset;
  final Map<String, String>? choices;

  static String _show(Object v) => switch (v) {
        final List<double> l => l.isEmpty ? 'None' : l.map(_num).join(', '),
        final double d => _num(d),
        final int i => commas(i),
        _ => '$v',
      };
  static String _num(double d) {
    final s = d.toStringAsFixed(4).replaceAll(RegExp(r'0+$'), '');
    return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final (v, origin) = config.explain(k.path);
    final options = choices ??
        (k.kind is ChoiceKind ? (k.kind as ChoiceKind).options : null);
    final Widget control;
    var below = false;
    if (options != null) {
      below = true;
      control = Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in options.entries)
          Tag(e.value, on: v == e.key, onTap: () => set(k.path, e.key)),
      ]);
    } else if (k.kind is BoolKind) {
      control = Switch(
          value: v as bool,
          activeTrackColor: s.accent,
          onChanged: (x) => set(k.path, x));
    } else if (k.kind case NumKind(:final min, :final max)
        when min == 0 && max == 1) {
      below = true;
      control = Slider(
          value: v as double,
          divisions: 20,
          label: _num(v),
          onChanged: (x) => set(k.path, double.parse(x.toStringAsFixed(2))));
    } else {
      control = Pill(_show(v), height: 40, expand: false, onTap: () => _edit(context, v));
    }
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(k.label, style: const TextStyle(fontWeight: FontWeight.w600)),
      if (k.doc.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(k.doc,
              style: TextStyle(color: s.dim, fontSize: 13, height: 1.35)),
        ),
    ]);
    return InkWell(
      onTap: k.kind is BoolKind ? () => set(k.path, !(v as bool)) : null,
      child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: text),
          if (origin == Origin.user)
            IconButton(
                tooltip: 'Reset ${k.label}',
                visualDensity: VisualDensity.compact,
                onPressed: () => reset(k.path),
                icon: Icon(Icons.undo, size: 18, color: s.dim)),
          if (!below) ...[const SizedBox(width: 8), control],
        ]),
        if (below) ...[const SizedBox(height: 10), control],
      ]),
      ),
    );
  }

  Future<void> _edit(BuildContext context, Object v) async {
    final field = TextEditingController(
        text: v is List ? v.join(', ') : v is double ? _num(v) : '$v');
    String? problem;
    final hint = switch (k.kind) {
      IntKind(:final min, :final max) => '${commas(min)} to ${commas(max)}',
      NumKind(:final min, :final max) => '${_num(min)} to ${_num(max)}',
      NumsKind(:final min, :final max) =>
        'Numbers from ${_num(min)} to ${_num(max)}, with commas between',
      _ => '',
    };
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, redraw) {
          void done() {
            try {
              set(k.path, k.kind.parse(field.text));
              Navigator.pop(c);
            } on FormatException catch (e) {
              redraw(() => problem = e.message);
            }
          }

          return AlertDialog(
            title: Text(k.label),
            content: TextField(
              controller: field,
              autofocus: true,
              keyboardType: k.kind is TextKind
                  ? TextInputType.text
                  : const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => done(),
              decoration:
                  InputDecoration(helperText: hint, helperMaxLines: 2, errorText: problem, errorMaxLines: 3),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Cancel')),
              FilledButton(onPressed: done, child: const Text('Save')),
            ],
          );
        },
      ),
    );
  }
}
