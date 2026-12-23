import 'dart:math';

import 'package:flutter/services.dart';
import 'package:game_config/game_config.dart' show Config;
import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_sound/table_sound.dart';

import 'bits.dart';
import 'presets.dart';
import 'shell.dart';
import 'skin.dart';

/// Plays what the settings ask for. Loads a sample the first time it could be
/// needed, so nothing waits when it is.
class Sounds {
  Sounds(this._config, {required this.live});
  final Config Function() _config;

  /// False in tests, where [heard] still records what would have played.
  final bool live;
  final List<String> heard = [];
  final _loaded = <String>{};
  final _random = Random();

  Future<void> _load(String sample) async {
    if (!live || !_loaded.add(sample)) return;
    final n = soundSamples[sample]!.$2;
    try {
      for (var i = 1; i <= n; i++) {
        final data = await rootBundle
            .load('packages/table_sound/assets/$sample-$i.wav');
        await loadSound('$sample-$i', data.buffer.asUint8List());
      }
    } on Exception {
      // A device without sound still plays cards.
    }
  }

  /// Gets everything these [events] may play ready.
  void prepare(Iterable<String> events) {
    for (final e in events) {
      if (sampleFor(_config(), e) case final s?) _load(s);
    }
  }

  /// Plays what [event] is set to. [gain] scales it, for sounds that depend on
  /// how hard something happened.
  void play(String event, {double gain = 1}) {
    final c = _config(), s = sampleFor(c, event), level = levelForSound(c, event) * gain;
    if (s != null && level > 0) _play(s, level.clamp(0.0, 1.0));
  }

  /// Plays a sample as it would sound for an event, to choose by ear.
  Future<void> taste(String sample) async {
    await _load(sample);
    _play(sample, max(.3, _config().get<double>('sound.volume')));
  }

  void _play(String sample, double level) {
    heard.add(sample);
    if (heard.length > 200) heard.removeAt(0);
    if (!live) return;
    _load(sample);
    final take = _random.nextInt(soundSamples[sample]!.$2) + 1;
    playSound('$sample-$take', level).ignore();
  }
}

/// Every sound of the game: hear it, change it, set its level.
class SoundsPage extends StatelessWidget {
  const SoundsPage(this.app, {super.key});
  final Shell app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final s = context.skin, c = app.config;
          final on = c.get<bool>('sound.on');
          return Scaffold(
            appBar: AppBar(
              backgroundColor: s.bg,
              title: Text('Sounds', style: s.title.copyWith(fontSize: 22)),
              actions: [
                Switch(
                    value: on,
                    activeTrackColor: s.accent,
                    onChanged: (v) => app.set('sound.on', v)),
                const SizedBox(width: 12),
              ],
            ),
            body: PageColumn([
              PresetBar(app, 'sound', ready: {
                for (final e in soundSets.entries) e.key: e.value.$1
              }),
              Row(children: [
                const Text('Volume',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                Expanded(
                  child: Slider(
                      value: c.get('sound.volume'),
                      onChanged: (v) => app.set('sound.volume',
                          double.parse(v.toStringAsFixed(2))),
                      onChangeEnd: (_) => app.sounds.play(app.soundEvents.first.id)),
                ),
              ]),
              const SizedBox(height: 6),
              for (final e in app.soundEvents) _row(context, e),
              const SizedBox(height: 16),
              Text('Cards and chips recorded by Kenney, www.kenney.nl. '
                  'All sounds are in the public domain (CC0).',
                  style: TextStyle(color: s.dim, fontSize: 13)),
            ]),
          );
        },
      );

  Widget _row(BuildContext context, SoundEvent e) {
    final s = context.skin, c = app.config, sample = sampleFor(c, e.id);
    final own = c['sound.${e.id}'] != 'set';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: s.surface,
        borderRadius: BorderRadius.circular(s.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _choose(context, e),
          child: Row(children: [
            IconButton(
                tooltip: 'Play ${e.label}',
                onPressed:
                    sample == null ? null : () => app.sounds.taste(sample),
                icon: Icon(sample == null ? Icons.volume_off : Icons.play_arrow,
                    color: sample == null ? s.dim : s.accent)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.label,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                          sample == null ? 'Silent' : soundSamples[sample]!.$1,
                          style: TextStyle(
                              color: own ? s.accent : s.dim, fontSize: 13)),
                    ]),
              ),
            ),
            SizedBox(
              width: 128,
              child: Semantics(
                label: '${e.label} loudness',
                child: Slider(
                    max: 2,
                    value: c.get('sound.${e.id}Level'),
                    onChanged: sample == null
                        ? null
                        : (v) => app.set('sound.${e.id}Level',
                            double.parse(v.toStringAsFixed(2))),
                    onChangeEnd: (_) => app.sounds.play(e.id)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  void _choose(BuildContext context, SoundEvent e) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            final s = context.skin, key = 'sound.${e.id}';
            final from = soundSets[app.config['sound.set']]!.$2[e.id];
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: .7,
              maxChildSize: .94,
              builder: (context, scroll) => ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                children: [
                  Text(e.label, style: s.title.copyWith(fontSize: 26)),
                  if (e.doc.isNotEmpty)
                    Text(e.doc, style: TextStyle(color: s.dim)),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    Tag(
                        from == null
                            ? 'From the set: silent'
                            : 'From the set: ${soundSamples[from]!.$1}',
                        on: app.config[key] == 'set', onTap: () {
                      app.reset(key);
                      if (from != null) app.sounds.taste(from);
                    }),
                    Tag('Off',
                        on: app.config[key] == 'off',
                        onTap: () => app.set(key, 'off')),
                    for (final x in soundSamples.entries)
                      Tag(x.value.$1, on: app.config[key] == x.key, onTap: () {
                        app.set(key, x.key);
                        app.sounds.taste(x.key);
                      }),
                  ]),
                ],
              ),
            );
          },
        ),
      );
}
