import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Key;
import 'package:pool_room/pool_room.dart';
import 'package:table_kit/table_kit.dart';

import '../app.dart';
import '../paint/common.dart';
import '../paint/cue.dart';
import 'home_page.dart';
import 'table_page.dart' show MiniBall;

String _hex(int c) => hexOf(rgb(c));
int _int(String hex) => colourOf(hex).toARGB32() & 0xFFFFFF;

/// Everything about how the game looks, none of it about how it plays: a cue,
/// a table and a set of balls, each from a shelf of presets or built from
/// parts.
class LockerPage extends StatelessWidget {
  const LockerPage(this.app, {super.key});
  final App app;
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: context.skin.bg,
            title: Text('Locker', style: context.skin.title.copyWith(fontSize: 22)),
            bottom: const TabBar(tabs: [Tab(text: 'Cue'), Tab(text: 'Table'), Tab(text: 'Balls')]),
          ),
          body: ListenableBuilder(
            listenable: app,
            builder: (context, _) => TabBarView(children: [
              _Tab(CueShop(app.cue, (c) => app.set('look.cue', c.code), app.cue)),
              _Tab(TableShop(app.tableLook, (t) => app.set('look.felt', t.code), app.ballSet, app.cue)),
              _Tab(BallShop(app.ballSet, (b) => app.set('look.balls', b.code))),
            ]),
          ),
        ),
      );
}

class _Tab extends StatelessWidget {
  const _Tab(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => ListView(
          padding: EdgeInsets.fromLTRB(max(16, (box.maxWidth - 640) / 2), 12, max(16, (box.maxWidth - 640) / 2), 40),
          children: [child],
        ),
      );
}

/// The editor on a page of its own, for a chair's cue.
Future<void> openCueEditor(BuildContext context, String code, void Function(String) to) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _CueEditorPage(CueSpec.parse(code), to)));

class _CueEditorPage extends StatefulWidget {
  const _CueEditorPage(this.start, this.to);
  final CueSpec start;
  final void Function(String) to;
  @override
  State<_CueEditorPage> createState() => _CueEditorPageState();
}

class _CueEditorPageState extends State<_CueEditorPage> {
  late CueSpec _c = widget.start;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            backgroundColor: context.skin.bg,
            title: Text('Cue', style: context.skin.title.copyWith(fontSize: 22))),
        body: _Tab(CueShop(_c, (c) {
          setState(() => _c = c);
          widget.to(c.code);
        }, _c)),
      );
}

// ---- pieces ---------------------------------------------------------------------

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Text(text, style: context.skin.title.copyWith(fontSize: 19)),
      );
}

class _Tags extends StatelessWidget {
  const _Tags(this.label, this.options, this.now, this.to);
  final String label;
  final Map<String, String> options;
  final String now;
  final void Function(String) to;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: context.skin.dim, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in options.entries) Tag(e.value, on: e.key == now, onTap: () => to(e.key)),
          ]),
        ]),
      );
}

class _Colour extends StatelessWidget {
  const _Colour(this.label, this.colour, this.to);
  final String label;
  final int colour;
  final void Function(int) to;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final before = colour;
          final h = await pickColour(context, label, _hex(colour), onChanged: (h) => to(_int(h)));
          to(h == null ? before : _int(h));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            ColourDot(rgb(colour)),
            const SizedBox(width: 14),
            Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
            Text(_hex(colour), style: context.skin.number.copyWith(color: context.skin.dim)),
          ]),
        ),
      );
}

class _Tile extends StatelessWidget {
  const _Tile(this.on, this.onTap, this.name, this.child, {this.width = 150});
  final bool on;
  final VoidCallback onTap;
  final String name;
  final Widget child;
  final double width;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
        decoration: BoxDecoration(
          color: s.surface,
          borderRadius: BorderRadius.circular(s.radius),
          border: Border.all(color: on ? s.accent : s.line, width: on ? 2 : 1),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          child,
          const SizedBox(height: 6),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _Code extends StatelessWidget {
  const _Code(this.code, this.paste);
  final String code;
  final void Function(String) paste;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: Pill('Copy code', onTap: () async {
            await Clipboard.setData(ClipboardData(text: code.isEmpty ? 'default' : code));
            if (context.mounted) say(context, 'Copied. Send it to a friend.');
          }),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Pill('Paste code', onTap: () async {
            final d = await Clipboard.getData('text/plain');
            final t = d?.text?.trim() ?? '';
            if (t.isEmpty) return;
            paste(t);
          }),
        ),
      ]);
}

// ---- cues -------------------------------------------------------------------------

class CueShop extends StatelessWidget {
  const CueShop(this.now, this.to, this.preview, {super.key});
  final CueSpec now, preview;
  final void Function(CueSpec) to;

  static int _pastel(Random r, {double v = .9, double s = .7}) =>
      HSVColor.fromAHSV(1, r.nextDouble() * 360, s, v).toColor().toARGB32() & 0xFFFFFF;

  static CueSpec surprise(Random r) {
    final butts = cueButts.keys.toList(), shafts = cueShafts.keys.toList();
    final base = _pastel(r, v: .25 + r.nextDouble() * .5, s: .3 + r.nextDouble() * .6);
    return CueSpec(
      length: 1,
      shaft: shafts[r.nextInt(shafts.length)],
      shaftColour: [0xE8CB96, 0xEEE1C4, 0x3A2A22, 0x2A2D33, 0xCFE9F2, 0xE6C766, 0xC8B26A][r.nextInt(7)],
      tip: _pastel(r),
      butt: butts[r.nextInt(butts.length)],
      buttColour: base,
      accent: _pastel(r),
      accent2: _pastel(r, v: .7),
      wrap: cueWraps.keys.toList()[r.nextInt(cueWraps.length)],
      wrapColour: _pastel(r, v: .3, s: .5),
      bumper: base,
      inlay: cueInlays.keys.toList()[r.nextInt(cueInlays.length)],
      inlayColour: _pastel(r, s: .2),
      trail: r.nextInt(3) == 0 ? cueTrails.keys.toList()[1 + r.nextInt(cueTrails.length - 1)] : 'none',
      trailColour: _pastel(r),
      charm: r.nextInt(4) == 0 ? cueCharms.keys.toList()[1 + r.nextInt(cueCharms.length - 1)] : 'none',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        height: 92,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: s.surface, borderRadius: BorderRadius.circular(s.radius)),
        child: CuePicture(preview, height: 60),
      ),
      const _Head('Shelf'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final e in cuePresets.entries)
          _Tile(now == CueSpec.parse(e.key), () => to(CueSpec.parse(e.key)), e.key,
              SizedBox(height: 26, child: CuePicture(CueSpec.parse(e.key), height: 26, showCharm: false))),
      ]),
      const _Head('Build your own'),
      Pill('Surprise me', onTap: () => to(surprise(Random()))),
      const SizedBox(height: 4),
      _Tags('Shaft', cueShafts, now.shaft, (v) => to(now.copy(shaft: v))),
      _Colour('Shaft colour', now.shaftColour, (c) => to(now.copy(shaftColour: c))),
      _Tags('Butt pattern', cueButts, now.butt, (v) => to(now.copy(butt: v))),
      _Colour('Butt colour', now.buttColour, (c) => to(now.copy(buttColour: c))),
      _Colour('Pattern colour', now.accent, (c) => to(now.copy(accent: c))),
      _Colour('Second pattern colour', now.accent2, (c) => to(now.copy(accent2: c))),
      _Tags('Grip', cueWraps, now.wrap, (v) => to(now.copy(wrap: v))),
      _Colour('Grip colour', now.wrapColour, (c) => to(now.copy(wrapColour: c))),
      _Tags('Inlay', cueInlays, now.inlay, (v) => to(now.copy(inlay: v))),
      _Colour('Inlay colour', now.inlayColour, (c) => to(now.copy(inlayColour: c))),
      _Colour('Tip', now.tip, (c) => to(now.copy(tip: c))),
      _Colour('Ferrule', now.ferrule, (c) => to(now.copy(ferrule: c))),
      _Colour('Joint ring', now.joint, (c) => to(now.copy(joint: c))),
      _Colour('Bumper', now.bumper, (c) => to(now.copy(bumper: c))),
      const SizedBox(height: 8),
      _Tags('Trail when the ball rolls', cueTrails, now.trail, (v) => to(now.copy(trail: v))),
      if (now.trail != 'none' && now.trail != 'rainbow')
        _Colour('Trail colour', now.trailColour, (c) => to(now.copy(trailColour: c))),
      _Tags('Charm', cueCharms, now.charm, (v) => to(now.copy(charm: v))),
      Text('Length', style: TextStyle(color: s.dim, fontSize: 13)),
      Slider(
          value: now.length,
          min: 0.85,
          max: 1.15,
          onChanged: (v) => to(now.copy(length: double.parse(v.toStringAsFixed(2))))),
      _NameField(now.name, (t) => to(now.copy(name: t))),
      const SizedBox(height: 16),
      _Code(now.code, (t) => to(CueSpec.parse(t))),
    ]);
  }
}

class _NameField extends StatefulWidget {
  const _NameField(this.name, this.to);
  final String name;
  final void Function(String) to;
  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  late final _t = TextEditingController(text: widget.name);
  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _t,
        maxLength: 16,
        decoration: const InputDecoration(labelText: 'Engraved name', counterText: ''),
        onChanged: widget.to,
      );
}

// ---- tables ---------------------------------------------------------------------------

class TableShop extends StatelessWidget {
  const TableShop(this.now, this.to, this.balls, this.cue, {super.key});
  final TableLook now;
  final void Function(TableLook) to;
  final BallSet balls;
  final CueSpec cue;

  static TableLook surprise(Random r) {
    final h = r.nextDouble() * 360;
    int tone(double s, double v, [double dh = 0]) =>
        HSVColor.fromAHSV(1, (h + dh) % 360, s, v).toColor().toARGB32() & 0xFFFFFF;
    return TableLook(
      cloth: tone(.6, .55),
      cloth2: tone(.7, .3),
      clothStyle: clothStyles.keys.toList()[r.nextInt(clothStyles.length)],
      rail: [0x5E3D26, 0x2A1A10, 0x15171A, 0xE9E4DA, tone(.5, .35, 180)][r.nextInt(5)],
      railStyle: railStyles.keys.toList()[r.nextInt(railStyles.length)],
      cushion: tone(.65, .4),
      sights: sightStyles.keys.toList()[r.nextInt(3)],
      sightColour: [0xE8D8B4, 0xF5F0E6, 0xFFD23F, tone(.5, 1, 40)][r.nextInt(4)],
      pocket: pocketStyles.keys.toList()[r.nextInt(pocketStyles.length)],
      pocketColour: 0x14100C,
      trim: [0xC9A24A, 0x8C969F, 0xF4D77A, tone(.5, .9, 120)][r.nextInt(4)],
      floor: tone(.4, .12, 20),
      floorStyle: floorStyles.keys.toList()[r.nextInt(floorStyles.length)],
      light: .3 + r.nextDouble() * .6,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AspectRatio(
        aspectRatio: 1.9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(s.radius),
          child: CustomPaint(painter: HeroPainter(now, balls, cue)),
        ),
      ),
      const _Head('Tables'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final e in tablePresets.entries)
          _Tile(
              now == TableLook.parse(e.key),
              () => to(TableLook.parse(e.key)),
              e.key,
              AspectRatio(
                aspectRatio: 1.9,
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CustomPaint(painter: HeroPainter(TableLook.parse(e.key), balls, cue, rack: false))),
              ),
              width: 150),
      ]),
      const _Head('Build your own'),
      Pill('Surprise me', onTap: () => to(surprise(Random()))),
      const SizedBox(height: 4),
      _Head('Cloth'),
      _Colour('Cloth', now.cloth, (c) => to(now.copy(cloth: c))),
      _Colour('Cloth at the edges', now.cloth2, (c) => to(now.copy(cloth2: c))),
      _Tags('Pattern', clothStyles, now.clothStyle, (v) => to(now.copy(clothStyle: v))),
      _LogoField(now.logo, (t) => to(now.copy(logo: t))),
      if (now.logo.isNotEmpty) _Colour('Logo colour', now.logoColour, (c) => to(now.copy(logoColour: c))),
      const _Head('Rails'),
      _Colour('Rail', now.rail, (c) => to(now.copy(rail: c))),
      _Tags('Finish', railStyles, now.railStyle, (v) => to(now.copy(railStyle: v))),
      _Colour('Cushion', now.cushion, (c) => to(now.copy(cushion: c))),
      _Tags('Sights', sightStyles, now.sights, (v) => to(now.copy(sights: v))),
      _Colour('Sight colour', now.sightColour, (c) => to(now.copy(sightColour: c))),
      _Colour('Corner plates', now.trim, (c) => to(now.copy(trim: c))),
      const _Head('Pockets'),
      _Tags('Style', pocketStyles, now.pocket, (v) => to(now.copy(pocket: v))),
      _Colour('Pocket colour', now.pocketColour, (c) => to(now.copy(pocketColour: c))),
      const _Head('The room'),
      _Colour('Floor', now.floor, (c) => to(now.copy(floor: c))),
      _Tags('Floor style', floorStyles, now.floorStyle, (v) => to(now.copy(floorStyle: v))),
      Text('Lamp over the table', style: TextStyle(color: s.dim, fontSize: 13)),
      Slider(value: now.light, onChanged: (v) => to(now.copy(light: double.parse(v.toStringAsFixed(2))))),
      const SizedBox(height: 16),
      _Code(now.code, (t) => to(TableLook.parse(t))),
    ]);
  }
}

class _LogoField extends StatefulWidget {
  const _LogoField(this.text, this.to);
  final String text;
  final void Function(String) to;
  @override
  State<_LogoField> createState() => _LogoFieldState();
}

class _LogoFieldState extends State<_LogoField> {
  late final _t = TextEditingController(text: widget.text);
  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _t,
        maxLength: 14,
        decoration: const InputDecoration(labelText: 'Words on the cloth', counterText: ''),
        onChanged: widget.to,
      );
}

// ---- balls ------------------------------------------------------------------------------

class BallShop extends StatelessWidget {
  const BallShop(this.now, this.to, {super.key});
  final BallSet now;
  final void Function(BallSet) to;

  Widget _row(BallSet set, {double size = 20}) => Wrap(children: [
        for (var i = 1; i <= 15; i++) MiniBall(i, set, size: size),
        MiniBall(0, set, size: size),
      ]);

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: s.surface, borderRadius: BorderRadius.circular(s.radius)),
        child: Center(child: _row(now, size: 30)),
      ),
      const _Head('Sets'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final e in ballPresets.entries)
          _Tile(now == BallSet.parse(e.key), () => to(BallSet.parse(e.key)), e.key,
              SizedBox(height: 22, child: FittedBox(child: _row(BallSet.parse(e.key), size: 18))), width: 170),
      ]),
      const _Head('Build your own'),
      for (var i = 0; i < 8; i++)
        _Colour(i == 7 ? 'The eight' : 'Ball ${i + 1} and ${i + 9}', now.colours[i],
            (c) => to(now.copy(colours: [...now.colours]..[i] = c))),
      _Colour('Cue ball', now.cue, (c) => to(now.copy(cue: c))),
      _Tags('Numbers', ballNumbers, now.numbers, (v) => to(now.copy(numbers: v))),
      _Tags('Finish', ballFinishes, now.finish, (v) => to(now.copy(finish: v))),
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Dots on the cue ball'),
          subtitle: const Text('So you can see which way it is spinning.'),
          value: now.spots,
          onChanged: (v) => to(now.copy(spots: v))),
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Wide stripes'),
          value: now.stripeWide,
          onChanged: (v) => to(now.copy(stripeWide: v))),
      const SizedBox(height: 16),
      _Code(now.code, (t) => to(BallSet.parse(t))),
    ]);
  }
}
