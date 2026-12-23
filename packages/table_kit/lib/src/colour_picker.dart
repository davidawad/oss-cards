import 'package:material_ui/material_ui.dart';

import 'bits.dart';
import 'skin.dart';

/// Picks a colour by eye or by hex code. [onChanged] runs while dragging;
/// the result is the final choice, or null when the picker is dismissed.
Future<String?> pickColour(BuildContext context, String title, String hex,
        {List<String> used = const [], void Function(String)? onChanged}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _Picker(title, hex, used, onChanged),
    );

class _Picker extends StatefulWidget {
  const _Picker(this.title, this.hex, this.used, this.onChanged);
  final String title, hex;
  final List<String> used;
  final void Function(String)? onChanged;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late HSVColor _c = HSVColor.fromColor(colourOf(widget.hex));
  late final _field = TextEditingController(text: widget.hex);
  bool _bad = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  String get _hex => hexOf(_c.toColor());

  void _move(HSVColor c) {
    setState(() {
      _c = c;
      _bad = false;
      _field.text = _hex;
    });
    widget.onChanged?.call(_hex);
  }

  void _typed(String t) {
    final hex = readHex(t);
    setState(() {
      _bad = hex == null;
      if (hex != null) _c = HSVColor.fromColor(colourOf(hex));
    });
    if (hex != null) widget.onChanged?.call(hex);
  }

  /// A strip or square that reports where it is touched, from 0 to 1.
  Widget _pad(double height, void Function(double x, double y) to,
          CustomPainter painter, String label) =>
      LayoutBuilder(builder: (context, box) {
        void at(Offset p) => to((p.dx / box.maxWidth).clamp(0, 1).toDouble(),
            (p.dy / height).clamp(0, 1).toDouble());
        return Semantics(
          label: label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: (d) => at(d.localPosition),
            onPanUpdate: (d) => at(d.localPosition),
            child: CustomPaint(
                size: Size(box.maxWidth, height), painter: painter),
          ),
        );
      });

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    return SafeArea(
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Expanded(
                      child: Text(widget.title,
                          style: s.title.copyWith(fontSize: 22))),
                  ColourDot(_c.toColor(), size: 34),
                ]),
                const SizedBox(height: 14),
                _pad(
                    190,
                    (x, y) => _move(_c.withSaturation(x).withValue(1 - y)),
                    _SquarePainter(_c),
                    'Saturation and brightness'),
                const SizedBox(height: 14),
                _pad(26, (x, _) => _move(_c.withHue(x * 359.9)),
                    _HuePainter(_c.hue), 'Hue'),
                const SizedBox(height: 14),
                TextField(
                  controller: _field,
                  onChanged: _typed,
                  onSubmitted: (_) {
                    if (!_bad) Navigator.pop(context, _hex);
                  },
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  style: s.number,
                  decoration: InputDecoration(
                    labelText: 'Hex code',
                    helperText: 'Six digits, or eight to make it see-through',
                    errorText: _bad ? 'Write it like #E2B867' : null,
                  ),
                ),
                if (widget.used.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('In this theme', style: TextStyle(color: s.dim)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final h in widget.used)
                      Semantics(
                        button: true,
                        label: 'Use $h',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () =>
                              _move(HSVColor.fromColor(colourOf(h))),
                          child: ColourDot(colourOf(h), size: 32),
                        ),
                      ),
                  ]),
                ],
                const SizedBox(height: 18),
                Pill('Use this colour',
                    strong: true,
                    onTap: _bad ? null : () => Navigator.pop(context, _hex)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A round sample of one colour, outlined so it shows on any background.
class ColourDot extends StatelessWidget {
  const ColourDot(this.color, {super.key, this.size = 28});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
              color: context.skin.text.withValues(alpha: .25), width: 1),
        ),
      );
}

class _SquarePainter extends CustomPainter {
  _SquarePainter(this.c);
  final HSVColor c;
  @override
  void paint(Canvas canvas, Size z) {
    final r = Offset.zero & z;
    final shape = RRect.fromRectAndRadius(r, const Radius.circular(10));
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawRect(
          r,
          Paint()
            ..shader = LinearGradient(colors: [
              Colors.white,
              HSVColor.fromAHSV(1, c.hue, 1, 1).toColor()
            ]).createShader(r))
      ..drawRect(
          r,
          Paint()
            ..shader = const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xFF000000)])
                .createShader(r))
      ..restore();
    final p = Offset(c.saturation * z.width, (1 - c.value) * z.height);
    _ring(canvas, p);
  }

  @override
  bool shouldRepaint(_SquarePainter o) => o.c != c;
}

class _HuePainter extends CustomPainter {
  _HuePainter(this.hue);
  final double hue;
  @override
  void paint(Canvas canvas, Size z) {
    final r = Offset.zero & z;
    canvas.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(z.height / 2)),
        Paint()
          ..shader = LinearGradient(colors: [
            for (var i = 0; i <= 6; i++)
              HSVColor.fromAHSV(1, i * 60 % 360, 1, 1).toColor()
          ]).createShader(r));
    _ring(canvas, Offset(hue / 360 * z.width, z.height / 2));
  }

  @override
  bool shouldRepaint(_HuePainter o) => o.hue != hue;
}

void _ring(Canvas c, Offset p) => c
  ..drawCircle(
      p,
      10,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = const Color(0x66000000))
  ..drawCircle(
      p,
      10,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFFFFFFFF));
