import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:game_config/game_config.dart';
import 'package:material_ui/material_ui.dart' hide Key;

import 'bits.dart';
import 'shell.dart';
import 'skin.dart';

/// The settings each kind of preset holds, by section.
const presetSections = {
  'rules': ['table', 'cpu'],
  'sound': ['sound'],
};

/// Settings saved under a name: a built-in pack and what was changed from it.
class Preset {
  const Preset(this.kind, this.name, this.pack, this.values);
  final String kind, name, pack;
  final Map<String, Object> values;

  Map<String, Object?> toJson() =>
      {'preset': kind, 'name': name, 'pack': pack, 'values': values};

  /// Reads a saved or shared preset. Settings this version does not know, or
  /// that belong to another kind, are left out.
  static Preset? read(Schema schema, Object? j) {
    if (j is! Map || !presetSections.containsKey(j['preset'])) return null;
    final kind = j['preset'] as String, name = '${j['name'] ?? ''}'.trim();
    if (name.isEmpty || name.length > 40) return null;
    final pack = j['pack'] is String && schema.pack(j['pack'] as String) != null
        ? j['pack'] as String
        : '';
    return Preset(kind, name, pack, {
      if (j['values'] case final Map<Object?, Object?> v)
        for (final e in v.entries)
          if (schema.keys['${e.key}'] case final k?
              when presetSections[kind]!.contains(k.section) &&
                  schema.check({k.path: e.value}).isEmpty)
            k.path: k.kind.parse(e.value)
    });
  }
}

/// Saving, choosing and sharing presets, on top of any [Shell].
extension Presets on Shell {
  bool _in(String kind, String key) =>
      presetSections[kind]!.contains(key.substring(0, key.indexOf('.')));

  /// What has been changed by hand in this kind's settings.
  Map<String, Object> changed(String kind) => {
        for (final e in config.user.entries)
          if (_in(kind, e.key)) e.key: e.value
      };

  static String _flat(Map<String, Object> m) =>
      jsonEncode({for (final k in m.keys.toList()..sort()) k: m[k]});

  bool isOn(Preset p) =>
      (p.kind != 'rules' || config.pack == p.pack) &&
      _flat(changed(p.kind)) == _flat(p.values);

  /// Switches this kind's settings to exactly [values]; the rest stay.
  void _become(String kind, String pack, Map<String, Object> values) => apply(
      Config(schema, pack: kind == 'rules' ? pack : config.pack, user: {
        for (final e in config.user.entries)
          if (!_in(kind, e.key)) e.key: e.value,
        ...values,
      }));

  void usePreset(Preset p) => _become(p.kind, p.pack, p.values);

  /// A built-in one, without anything changed by hand.
  void useReady(String kind, String id) => kind == 'rules'
      ? _become(kind, id, const {})
      : _become(kind, '', {'sound.set': id});

  bool readyIsOn(String kind, String id) => kind == 'rules'
      ? config.pack == id && changed(kind).isEmpty
      : config['sound.set'] == id &&
          changed(kind).keys.every((k) => k == 'sound.set');

  /// Saves the current settings, replacing any preset of the same name.
  void savePreset(String kind, String name) => _replace(
      Preset(kind, name, kind == 'rules' ? config.pack : '', changed(kind)));

  void _replace(Preset p) {
    presets = [
      for (final x in presets)
        if (x.kind != p.kind || x.name != p.name) x,
      p,
    ];
    apply(config);
  }

  void dropPreset(Preset p) {
    presets = [for (final x in presets) if (!identical(x, p)) x];
    apply(config);
  }

  Preset addPreset(String text, String kind) {
    Object? j;
    try {
      j = jsonDecode(text);
    } on FormatException {
      j = null;
    }
    final p = Preset.read(schema, j);
    if (p == null || p.kind != kind) {
      throw const FormatException('That is not a saved preset.');
    }
    _replace(p);
    usePreset(p);
    return p;
  }
}

/// A row of presets: the built-in ones, the player's own, and saving.
class PresetBar extends StatelessWidget {
  const PresetBar(this.app, this.kind, {super.key, required this.ready, this.wrap = false});
  final Shell app;
  final String kind;

  /// Built-in presets: id to label.
  final Map<String, String> ready;
  final bool wrap;

  Future<void> _save(BuildContext context) async {
    final field = TextEditingController(text: _last);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Save as a preset'),
        content: TextField(
          controller: field,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (t) => Navigator.pop(c, t),
          decoration: const InputDecoration(
              labelText: 'Name',
              helperText: 'A name you already use is replaced',
              counterText: ''),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, field.text),
              child: const Text('Save')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    _lasts[kind] = name.trim();
    app.savePreset(kind, name.trim());
  }

  /// The preset last picked, so saving again updates it.
  static final _lasts = <String, String>{};
  String get _last => app.presets.any((p) => p.kind == kind && p.name == _lasts[kind])
      ? _lasts[kind]!
      : '';

  Future<void> _more(BuildContext context, String what, Preset? on) async {
    switch (what) {
      case 'copy':
        await Clipboard.setData(ClipboardData(
            text: const JsonEncoder.withIndent('  ').convert(on!.toJson())));
        if (context.mounted) say(context, '${on.name} copied');
      case 'delete':
        app.dropPreset(on!);
        say(context, '${on.name} deleted');
      case 'paste':
        final text = (await Clipboard.getData('text/plain'))?.text ?? '';
        if (!context.mounted) return;
        try {
          say(context, '${app.addPreset(text, kind).name} added');
        } on FormatException catch (e) {
          say(context, e.message);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final mine = [for (final p in app.presets) if (p.kind == kind) p];
    final on = mine.where(app.isOn).firstOrNull;
    final plain = ready.keys.any((id) => app.readyIsOn(kind, id));
    final row = [
      // Changed and not yet saved: the most useful button comes first.
      if (on == null && !plain)
        SaveTag('Save these', Icons.bookmark_add_outlined,
            () => _save(context)),
      for (final p in mine)
        Tag(p.name, on: identical(p, on), onTap: () {
          _lasts[kind] = p.name;
          app.usePreset(p);
        }),
      for (final e in ready.entries)
        Tag(e.value,
            on: on == null && app.readyIsOn(kind, e.key),
            onTap: () => app.useReady(kind, e.key)),
      PopupMenuButton<String>(
        tooltip: 'Preset options',
        icon: Icon(Icons.more_horiz, color: s.dim),
        onSelected: (w) => _more(context, w, on),
        itemBuilder: (_) => [
          if (on != null) ...[
            PopupMenuItem(value: 'copy', child: Text('Copy ${on.name} to share')),
            PopupMenuItem(value: 'delete', child: Text('Delete ${on.name}')),
          ],
          const PopupMenuItem(value: 'paste', child: Text('Paste a shared preset')),
        ],
      ),
    ];
    return wrap
        ? Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: row)
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final w in row)
                Padding(padding: const EdgeInsets.only(right: 6), child: w),
            ]),
          );
  }
}

/// A tag that does something, instead of choosing something.
class SaveTag extends StatelessWidget {
  const SaveTag(this.label, this.icon, this.onTap, {super.key});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(s.radius),
          side: BorderSide(color: s.accent)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: s.accent),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    color: s.accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5)),
          ]),
        ),
      ),
    );
  }
}
