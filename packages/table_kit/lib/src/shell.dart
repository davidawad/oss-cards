import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart' show SoundEvent;
import 'package:material_ui/material_ui.dart' hide Key;
import 'package:path_provider/path_provider.dart';

import 'presets.dart';
import 'skin.dart';
import 'sounds.dart';

/// Themes that ship with the app, in the order they are offered. Each is a file
/// in assets/themes.
const builtInThemes = [
  'night', 'paper', 'felt', 'dusk', 'mono', 'neon', 'speakeasy', 'saloon', //
  'riverboat', 'monaco', 'lacquer', 'sakura', 'terminal', 'arcade', 'glacier',
  'sunset', 'desert', 'ink', 'jungle', 'midnight', 'royal',
];

/// What every app keeps: settings, themes, and extra data of its own.
abstract class Shell extends ChangeNotifier {
  Shell(this.schema, this._dir) : config = Config(schema);

  final Schema schema;

  /// Where settings live; null keeps everything in memory, for tests.
  final Directory? _dir;
  Config config;
  final Map<String, Skin> skins = {};
  final Set<String> userSkins = {};

  /// Settings the player has saved under a name.
  List<Preset> presets = const [];

  /// Settings of this game worth having beside the themes.
  List<String> get lookKeysHere => const [];

  /// What can be heard in this game.
  List<SoundEvent> get soundEvents;
  late final Sounds sounds = Sounds(() => config, live: _dir != null);
  final List<String> problems = [];

  /// Launcher icons built into the app: id to label.
  Map<String, String> get icons;

  /// Extra data saved beside the settings.
  Map<String, Object?> saveExtra() => const {};
  void loadExtra(Map<String, Object?> json) {}

  /// Called with each new configuration, before listeners.
  void applied(Config c) {}

  /// Called once, when there is nothing saved yet.
  void firstRun() {}

  static Future<Directory?> folder() async {
    try {
      return await getApplicationSupportDirectory();
    } on Exception {
      return null;
    }
  }

  static const _builtIn = 'packages/table_kit/assets/themes';

  Future<void> load() async {
    await _load();
    sounds.prepare([for (final e in soundEvents) e.id]);
  }

  Future<void> _load() async {
    final night = Skin.parse(
        'night', await rootBundle.loadString('$_builtIn/night.json'));
    skins['night'] = night;
    for (final id in builtInThemes.skip(1)) {
      skins[id] = Skin.parse(id, await rootBundle.loadString('$_builtIn/$id.json'),
          base: night);
    }
    final dir = _dir;
    if (dir == null) return;
    final themes = Directory('${dir.path}/themes');
    if (themes.existsSync()) {
      for (final f in themes.listSync().whereType<File>()) {
        if (!f.path.endsWith('.json')) continue;
        final id = f.uri.pathSegments.last.replaceAll('.json', '');
        try {
          skins[id] = Skin.parse(id, f.readAsStringSync(), base: night);
          userSkins.add(id);
        } on FormatException catch (e) {
          problems.add('theme $id: ${e.message}');
        }
      }
    }
    final file = File('${dir.path}/settings.json');
    if (!file.existsSync()) return firstRun();
    try {
      final j = jsonDecode(file.readAsStringSync());
      final (c, bad) = Config.load(schema, j);
      config = c;
      problems.addAll(bad);
      if ((j as Map)['presets'] case final List<Object?> saved) {
        presets = [for (final p in saved) ?Preset.read(schema, p)];
      }
      loadExtra(j.cast());
    } on Object {
      problems.add('The settings file could not be read, so defaults are used.');
    }
  }

  String export() => const JsonEncoder.withIndent('  ')
      .convert({
        ...config.toJson(),
        'presets': [for (final p in presets) p.toJson()],
        ...saveExtra(),
      });

  /// Replaces all settings from exported text. Returns what was skipped.
  List<String> import(String text) {
    final Object? j;
    try {
      j = jsonDecode(text);
    } on FormatException {
      throw const FormatException('That is not a settings file.');
    }
    final (c, bad) = Config.load(schema, j);
    apply(c);
    return bad;
  }

  void apply(Config c) {
    config = c;
    sounds.prepare([for (final e in soundEvents) e.id]);
    applied(c);
    save();
    notifyListeners();
  }

  void save() {
    final dir = _dir;
    if (dir == null) return;
    // Write beside, then swap, so a crash never leaves half a file.
    final tmp = File('${dir.path}/settings.json.tmp')
      ..writeAsStringSync(export());
    tmp.renameSync('${dir.path}/settings.json');
  }

  void set(String key, Object? value) {
    apply(config.set(key, value));
    if (key == 'look.icon' && _dir != null && Platform.isAndroid) {
      const MethodChannel('cardroom/icon')
          .invokeMethod<void>('set', value)
          .ignore();
    }
  }

  void reset(String key) => apply(config.reset(key));
  void usePack(String id) => apply(config.withPack(id));

  /// Adds a theme from its text and switches to it.
  void addSkin(String source) {
    final s = Skin.parse('user', source, base: skins['night']);
    if (s.own['label'] == null) {
      throw const FormatException('give the theme its own "label"');
    }
    final id = _slug(s.label);
    if (id.isEmpty || (skins.containsKey(id) && !userSkins.contains(id))) {
      throw const FormatException('give the theme its own "label"');
    }
    putSkin(id, s.own);
    set('look.theme', id);
  }

  static String _slug(String label) => label
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');

  /// Makes an editable copy of a theme, switches to it, and returns its id.
  String copySkin(String from,
      {String? label, Map<String, Object?> changes = const {}}) {
    // A copy of the theme in use takes the changes made on top of it along.
    final k = config['look.theme'] == from ? skin : skins[from] ?? skins['night']!;
    final name = label ?? '${k.label} copy';
    final stem = _slug(name).isEmpty ? 'theme' : _slug(name);
    var id = stem, shown = name;
    for (var n = 2; skins.containsKey(id); n++) {
      id = '$stem-$n';
      shown = '$name $n';
    }
    putSkin(id, {...k.toJson(), ...changes, 'label': shown});
    // Single-item overrides would hide what the new theme sets.
    for (final key in [
      'look.cards', 'look.back', 'look.font', 'look.titles', 'look.accent', //
      'look.table',
    ]) {
      if (schema.keys.containsKey(key)) config = config.reset(key);
    }
    set('look.theme', id);
    return id;
  }

  /// Replaces one of the user's themes. [write] false keeps it off the disk
  /// until [keepSkin], for changes that arrive many times a second.
  void putSkin(String id, Map<String, Object?> json, {bool write = true}) {
    skins[id] = Skin.of(id, json, base: skins['night']);
    userSkins.add(id);
    if (write) keepSkin(id);
    notifyListeners();
  }

  void keepSkin(String id) {
    final dir = _dir;
    if (dir == null) return;
    Directory('${dir.path}/themes').createSync(recursive: true);
    final tmp = File('${dir.path}/themes/$id.json.tmp')
      ..writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(skins[id]!.own));
    tmp.renameSync('${dir.path}/themes/$id.json');
  }

  void deleteSkin(String id) {
    if (!userSkins.remove(id)) return;
    skins.remove(id);
    final dir = _dir;
    if (dir != null) {
      final f = File('${dir.path}/themes/$id.json');
      if (f.existsSync()) f.deleteSync();
    }
    config['look.theme'] == id ? reset('look.theme') : notifyListeners();
  }

  Skin get skin {
    String? own(String key, List<String> valid) {
      final v = config.get<String>(key);
      return valid.contains(v) ? v : null;
    }

    return (skins[config.get<String>('look.theme')] ?? skins['night']!).tuned(
      deck: own('look.cards', Skin.optionsOf('deck')),
      back: own('look.back', Skin.optionsOf('back')),
      font: own('look.font', Skin.fonts),
      title: own('look.titles', Skin.fonts),
      accent: readHex(config.get<String>('look.accent')),
      table: schema.keys.containsKey('look.table')
          ? own('look.table', tableStyles.keys.toList())
          : null,
    );
  }
}

/// The MaterialApp of every game, following the shell's theme and motion.
class ShellApp extends StatelessWidget {
  const ShellApp(this.shell, {super.key, required this.title, required this.home});
  final Shell shell;
  final String title;
  final Widget home;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: shell,
        builder: (context, _) {
          final s = shell.skin, c = shell.config;
          return MaterialApp(
            title: title,
            debugShowCheckedModeBanner: false,
            theme: s.material,
            builder: (context, child) {
              final screen = MediaQuery.of(context);
              final size = c.get<double>('look.textSize');
              return MediaQuery(
                data: size == 1
                    ? screen
                    : screen.copyWith(
                        textScaler: TextScaler.linear(
                            screen.textScaler.scale(size * 10) / 10)),
                child: Look(
                  skin: s,
                  speed: c.get('motion.speed'),
                  fourColour: c.get('look.fourColour'),
                  reduced: c.get<bool>('motion.reduced') ||
                      screen.disableAnimations,
                  child: child!,
                ),
              );
            },
            home: home,
          );
        },
      );
}
