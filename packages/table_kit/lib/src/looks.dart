import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'avatar.dart';
import 'bits.dart';
import 'chips.dart';
import 'colour_picker.dart';
import 'skin.dart';

/// What a player brings to the table besides a face: poker chips, a pool cue.
/// It travels with the seat as a short text code.
abstract class Gear {
  const Gear();

  /// Its name on the button, and the setting that holds this player's own.
  String get label;
  String get key;

  /// A made-up one for chair [i] at a table whose crew number is [crew].
  String made(int crew, int i);

  /// A small picture of it.
  Widget face(String code, double size);

  /// Opens its editor; [to] hears every change.
  Future<void> edit(BuildContext context, String code, void Function(String) to);
}

/// Poker chips, as in every game before pool.
class ChipGear extends Gear {
  const ChipGear();
  @override
  String get label => 'Chips';
  @override
  String get key => 'play.chip';
  @override
  String made(int crew, int i) => '${ChipSpec.made(crew + i * 977)}';
  @override
  Widget face(String code, double size) =>
      ChipFace(ChipSpec.parse(code, seed: 0), size: size);
  @override
  Future<void> edit(BuildContext context, String code, void Function(String) to) =>
      showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => _ChipSheet(ChipSpec.parse(code, seed: 0), (c) => to('$c')));
}

/// A player's portrait and gear, each a button that opens its editor.
class LookRow extends StatelessWidget {
  const LookRow(
      {super.key,
      required this.name,
      required this.avatar,
      required this.gear,
      required this.gearCode,
      required this.onAvatar,
      required this.onGear});
  final String name;
  final AvatarSpec avatar;
  final Gear gear;
  final String gearCode;
  final void Function(AvatarSpec) onAvatar;
  final void Function(String) onGear;

  @override
  Widget build(BuildContext context) {
    void sheet(Widget page) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => page);
    Widget side(String label, Widget picture, VoidCallback onTap) => Expanded(
          child: Material(
            color: context.skin.surface,
            borderRadius: BorderRadius.circular(context.skin.radius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(children: [
                  picture,
                  const SizedBox(height: 10),
                  Text(label,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        );
    return Row(children: [
      side('Avatar', Avatar(avatar, name: name, size: 72),
          () => sheet(_AvatarSheet(name, avatar, onAvatar))),
      const SizedBox(width: 10),
      side(gear.label, gear.face(gearCode, 72),
          () => gear.edit(context, gearCode, onGear)),
    ]);
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: 480, maxHeight: MediaQuery.sizeOf(context).height * .8),
            child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                children: children),
          ),
        ),
      );
}

Widget _tags(Map<String, String> options, String now, void Function(String) to) =>
    Wrap(spacing: 8, runSpacing: 8, children: [
      for (final o in options.entries)
        Tag(o.value, on: o.key == now, onTap: () => to(o.key)),
    ]);

/// A colour with its code, opening the picker.
class _ColourRow extends StatelessWidget {
  const _ColourRow(this.label, this.hex, this.to, {required this.undo});
  final String label, hex;
  final void Function(String) to;

  /// Puts back what was there when the picker is dismissed.
  final VoidCallback undo;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final h = await pickColour(context, label, hex, onChanged: to);
          h == null ? undo() : to(h);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(children: [
            ColourDot(colourOf(hex)),
            const SizedBox(width: 14),
            Expanded(
                child: Text(label,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
            Text(hex,
                style: context.skin.number.copyWith(color: context.skin.dim)),
          ]),
        ),
      );
}

class _AvatarSheet extends StatefulWidget {
  const _AvatarSheet(this.name, this.now, this.to);
  final String name;
  final AvatarSpec now;
  final void Function(AvatarSpec) to;
  @override
  State<_AvatarSheet> createState() => _AvatarSheetState();
}

class _AvatarSheetState extends State<_AvatarSheet> {
  late AvatarSpec _a = widget.now;
  final _random = Random();
  late List<int> _seeds = [_a.seed, ..._some(11)];

  List<int> _some(int n) => [for (var i = 0; i < n; i++) _random.nextInt(1 << 30)];
  VoidCallback _back(AvatarSpec a) => () => _set(a);
  void _set(AvatarSpec a) {
    setState(() => _a = a);
    widget.to(a);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return _Sheet([
      _tags(AvatarSpec.styles, _a.style, (v) => _set(_a.copy(style: v))),
      const SizedBox(height: 16),
      if (_a.style != 'letter') ...[
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (i, seed) in _seeds.indexed)
            Semantics(
              button: true,
              selected: seed == _a.seed,
              label: 'Avatar ${i + 1}',
              child: GestureDetector(
                onTap: () => _set(_a.copy(seed: seed)),
                child: Avatar(_a.copy(seed: seed),
                    name: widget.name,
                    size: 62,
                    ring: seed == _a.seed ? s.accent : null),
              ),
            ),
        ]),
        const SizedBox(height: 16),
        Pill('Show me others',
            onTap: () => setState(() => _seeds = [_a.seed, ..._some(11)])),
      ] else
        Center(child: Avatar(_a, name: widget.name, size: 96)),
      const SizedBox(height: 6),
      _ColourRow(
          'Background',
          _a.colour.isEmpty ? '#8AA0B8' : _a.colour,
          (h) => _set(_a.copy(colour: h)),
          undo: _back(_a)),
    ]);
  }
}

class _ChipSheet extends StatefulWidget {
  const _ChipSheet(this.now, this.to);
  final ChipSpec now;
  final void Function(ChipSpec) to;
  @override
  State<_ChipSheet> createState() => _ChipSheetState();
}

class _ChipSheetState extends State<_ChipSheet> {
  late ChipSpec _c = widget.now;
  VoidCallback _back(ChipSpec c) => () => _set(c);
  void _set(ChipSpec c) {
    setState(() => _c = c);
    widget.to(c);
  }

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontWeight: FontWeight.w600);
    return _Sheet([
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        ChipFace(_c, size: 104),
        const SizedBox(width: 30),
        ChipPile(List.filled(8, _c), radius: 26),
      ]),
      const SizedBox(height: 20),
      const Text('Pattern', style: bold),
      const SizedBox(height: 10),
      _tags(ChipSpec.patterns, _c.pattern, (v) => _set(_c.copy(pattern: v))),
      const SizedBox(height: 18),
      const Text('Centre', style: bold),
      const SizedBox(height: 10),
      _tags(ChipSpec.marks, _c.mark, (v) => _set(_c.copy(mark: v))),
      const SizedBox(height: 10),
      _ColourRow('Main colour', _c.fill, (h) => _set(_c.copy(fill: h)),
          undo: _back(_c)),
      _ColourRow('Second colour', _c.ink, (h) => _set(_c.copy(ink: h)),
          undo: _back(_c)),
      const SizedBox(height: 10),
      Pill('Surprise me',
          onTap: () => _set(ChipSpec.made(Random().nextInt(1 << 30)))),
    ]);
  }
}
