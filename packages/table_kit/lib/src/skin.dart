import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// One thing a theme can set. The file format, its checks and the theme
/// editor are all built from [skinEntries]. Defaults live in night.json.
sealed class SkinEntry {
  const SkinEntry(this.key, this.label, this.group, {this.like});
  final String key, label, group;

  /// Another entry to follow when a theme leaves this one out.
  final String? like;
  bool accepts(Object? v);
}

class SkinColour extends SkinEntry {
  const SkinColour(super.key, super.label, super.group, {super.like});
  static final _hex = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');
  @override
  bool accepts(Object? v) => v is String && _hex.hasMatch(v);
}

class SkinNumber extends SkinEntry {
  const SkinNumber(super.key, super.label, super.group, this.min, this.max,
      {this.percent = true});
  final double min, max;

  /// Shown as a percentage of the card or of full strength, not in pixels.
  final bool percent;
  @override
  bool accepts(Object? v) => v is num && v >= min && v <= max;
}

class SkinChoice extends SkinEntry {
  const SkinChoice(super.key, super.label, super.group, this.options);
  final Map<String, String> options;
  @override
  bool accepts(Object? v) => options.containsKey(v);
}

class SkinFont extends SkinEntry {
  const SkinFont(super.key, super.label, super.group, {super.like});
  @override
  bool accepts(Object? v) => v is String && v.isNotEmpty && v.length <= 40;
}

const skinGroups = {
  'screen': 'Screen',
  'table': 'Table',
  'face': 'Card face',
  'back': 'Card back',
  'chips': 'Chips',
  'type': 'Fonts',
  'charts': 'Charts',
};

/// Table styles: id to label.
const tableStyles = {
  'oval': 'Oval', 'rail': 'Padded rim', 'wood': 'Wooden rim', //
  'rounded': 'Rounded', 'flat': 'Outline', 'none': 'None',
};

const List<SkinEntry> skinEntries = [
  SkinColour('bg', 'Background', 'screen'),
  SkinColour('surface', 'Panels', 'screen'),
  SkinColour('raised', 'Buttons', 'screen'),
  SkinColour('line', 'Lines', 'screen'),
  SkinColour('text', 'Text', 'screen'),
  SkinColour('dim', 'Quiet text', 'screen'),
  SkinColour('accent', 'Accent', 'screen'),
  SkinColour('onAccent', 'Text on accent', 'screen'),
  SkinNumber('radius', 'Corner roundness', 'screen', 0, 40, percent: false),
  SkinColour('felt', 'Felt', 'table'),
  SkinColour('feltEdge', 'Felt edge', 'table'),
  SkinColour('win', 'Winner', 'table'),
  SkinChoice('table', 'Table style', 'table', tableStyles),
  SkinColour('rail', 'Padded rim', 'table'),
  SkinColour('wood', 'Wooden rim', 'table'),
  SkinChoice('feltMark', 'On the felt', 'table',
      {'none': 'Nothing', 'line': 'Betting line', 'suit': 'Spade'}),
  SkinNumber('feltBorder', 'Edge width', 'table', 0, 20, percent: false),
  SkinNumber('feltFade', 'Fade to background', 'table', 0, 1),
  SkinChoice('deck', 'Layout', 'face', {
    'classic': 'Classic', 'bold': 'Bold', 'quiet': 'Quiet', //
    'corners': 'Two corners', 'pips': 'Pips', 'letter': 'Big letter',
  }),
  SkinColour('card', 'Card', 'face'),
  SkinColour('red', 'Hearts and red suits', 'face'),
  SkinColour('black', 'Spades and black suits', 'face'),
  SkinColour('green', 'Clubs in a four-colour deck', 'face'),
  SkinColour('blue', 'Diamonds in a four-colour deck', 'face'),
  SkinColour('faceInk', 'Marks on bold cards', 'face', like: 'card'),
  SkinColour('cardLine', 'Border', 'face'),
  SkinNumber('cardBorder', 'Border width', 'face', 0, .1),
  SkinNumber('cardRadius', 'Corner roundness', 'face', 0, .5),
  SkinNumber('cardRatio', 'Height', 'face', 1.15, 1.7),
  SkinNumber('cardShadow', 'Shadow', 'face', 0, 1),
  SkinNumber('rankSize', 'Letter size', 'face', .6, 1.5),
  SkinNumber('suitSize', 'Suit size', 'face', .4, 1.5),
  SkinChoice('suits', 'Suit style', 'face',
      {'solid': 'Solid', 'outline': 'Outline'}),
  SkinChoice('ten', 'Ten is written', 'face', {'10': '10', 'T': 'T'}),
  SkinChoice('back', 'Pattern', 'back', {
    'weave': 'Weave', 'dots': 'Dots', 'lines': 'Lines', 'rays': 'Rays', //
    'checks': 'Checks', 'rings': 'Rings', 'suits': 'Suits', 'plain': 'Plain',
  }),
  SkinColour('backFill', 'Back', 'back'),
  SkinColour('backInk', 'Pattern', 'back'),
  SkinColour('backEdge', 'Margin', 'back', like: 'card'),
  SkinNumber('backMargin', 'Margin width', 'back', 0, .2),
  SkinColour('chip1', 'Smallest chips', 'chips'),
  SkinColour('chip2', 'Second size', 'chips'),
  SkinColour('chip3', 'Third size', 'chips'),
  SkinColour('chip4', 'Fourth size', 'chips'),
  SkinColour('chip5', 'Fifth size', 'chips'),
  SkinColour('chip6', 'Largest chips', 'chips'),
  SkinColour('chipInk', 'Marks on chips', 'chips'),
  SkinFont('font', 'Text', 'type'),
  SkinFont('display', 'Titles', 'type'),
  SkinFont('numbers', 'Numbers', 'type'),
  SkinFont('cardFont', 'Card letters', 'type', like: 'display'),
  SkinColour('low', 'Scale from: fold, loss', 'charts'),
  SkinColour('high', 'Scale to: biggest raise, gain', 'charts'),
];

/// Entries older themes may still hold. They are dropped, not refused.
const _retired = {'fold', 'call', 'raise'};

final Map<String, SkinEntry> _byKey = {for (final e in skinEntries) e.key: e};

/// Reads a typed colour: abc, #aabbcc or aabbccdd. Null when it is not one.
String? readHex(String text) {
  var t = text.trim().replaceFirst('#', '').toUpperCase();
  if (t.length == 3) t = [for (final c in t.split('')) '$c$c'].join();
  final hex = '#$t';
  return SkinColour._hex.hasMatch(hex) ? hex : null;
}

String hexOf(Color c) {
  final v = c.toARGB32();
  String two(int x) => (x & 255).toRadixString(16).padLeft(2, '0').toUpperCase();
  final a = v >> 24 & 255;
  return '#${two(v >> 16)}${two(v >> 8)}${two(v)}${a == 255 ? '' : two(a)}';
}

/// #RRGGBB or #RRGGBBAA.
Color colourOf(String hex) {
  final v = int.parse(hex.substring(1), radix: 16);
  return hex.length == 7
      ? Color(0xFF000000 | v)
      : Color((v & 255) << 24 | v >> 8);
}

/// A step from [a] to [b] that stays clear on the way: lightness, strength and
/// hue each move evenly (OKLCH), so red to green passes yellow and not mud.
Color between(Color a, Color b, double t) {
  if (t <= 0) return a;
  if (t >= 1) return b;
  final (l1, c1, h1) = _lch(a);
  final (l2, c2, h2) = _lch(b);
  // A grey has no hue of its own, so it takes the other's.
  final from = c1 < .02 ? h2 : h1, to = c2 < .02 ? h1 : h2;
  var turn = (to - from) % (2 * pi);
  if (turn > pi) turn -= 2 * pi;
  final l = l1 + (l2 - l1) * t, c = c1 + (c2 - c1) * t, h = from + turn * t;
  final x = c * cos(h), y = c * sin(h);
  double cube(double v) => v * v * v;
  final p = cube(l + .3963377774 * x + .2158037573 * y);
  final q = cube(l - .1055613458 * x - .0638541728 * y);
  final r = cube(l - .0894841775 * x - 1.2914855480 * y);
  double out(double v) {
    final u = v.clamp(0.0, 1.0);
    return u <= .0031308 ? 12.92 * u : 1.055 * pow(u, 1 / 2.4) - .055;
  }

  return Color.from(
      alpha: a.a + (b.a - a.a) * t,
      red: out(4.0767416621 * p - 3.3077115913 * q + .2309699292 * r),
      green: out(-1.2684380046 * p + 2.6097574011 * q - .3413193965 * r),
      blue: out(-.0041960863 * p - .7034186147 * q + 1.7076147010 * r));
}

/// Lightness, strength and hue of a colour, in OKLCH.
(double, double, double) _lch(Color c) {
  double lin(double v) =>
      v <= .04045 ? v / 12.92 : pow((v + .055) / 1.055, 2.4).toDouble();
  final r = lin(c.r), g = lin(c.g), b = lin(c.b);
  double root(double v) => pow(v, 1 / 3).toDouble();
  final p = root(.4122214708 * r + .5363325363 * g + .0514459929 * b);
  final q = root(.2119034982 * r + .6806995451 * g + .1073969566 * b);
  final s = root(.0883024619 * r + .2817188376 * g + .6299787005 * b);
  final x = 1.9779984951 * p - 2.4285922050 * q + .4505937099 * s;
  final y = .0259040371 * p + .7827717662 * q - .8086757660 * s;
  return (
    .2104542553 * p + .7936177850 * q - .0040720468 * s,
    sqrt(x * x + y * y),
    atan2(y, x)
  );
}

/// How readable one colour is on another, from 1 to 21. Text wants 4.5.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + .05) / (min(x, y) + .05);
}

/// A theme file. Every colour, font and card style in the app comes from here;
/// a missing entry falls back to the built-in Night theme.
class Skin {
  Skin._(this.id, this._j, this._base);
  final String id;
  final Map<String, Object?> _j;
  final Skin? _base;

  /// Fonts that ship with the app. Any other name is a font on the device.
  static const fonts = [
    'Manrope', 'Nunito', 'Space Grotesk', 'Atkinson', 'Fraunces', 'Lora', //
    'Bitter', 'Playfair', 'Plex Mono',
  ];

  static List<String> optionsOf(String key) =>
      (_byKey[key]! as SkinChoice).options.keys.toList();

  /// Reads a theme and rejects anything it does not understand.
  factory Skin.parse(String id, String source, {Skin? base}) {
    final Object? j;
    try {
      j = jsonDecode(source);
    } on FormatException {
      throw const FormatException('not a JSON theme file');
    }
    if (j is! Map<String, Object?>) {
      throw const FormatException('a theme is a JSON object');
    }
    return Skin.of(id, j, base: base);
  }

  factory Skin.of(String id, Map<String, Object?> j, {Skin? base}) {
    j = {
      for (final e in j.entries)
        if (!_retired.contains(e.key)) e.key: e.value
    };
    for (final MapEntry(:key, value: v) in j.entries) {
      final ok = switch (key) {
        'label' => v is String && v.trim().isNotEmpty && v.length <= 40,
        'dark' => v is bool,
        _ => _byKey[key]?.accepts(v) ?? false,
      };
      if (!ok) throw FormatException('theme entry "$key" is not valid');
    }
    return Skin._(id, Map.unmodifiable(j), base);
  }

  /// A whole scheme grown from one colour.
  static Map<String, Object?> grow(Color seed, {required bool dark}) {
    final c = ColorScheme.fromSeed(
        seedColor: seed,
        brightness: dark ? Brightness.dark : Brightness.light,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity);
    final h = HSLColor.fromColor(seed);
    Color tone(double s, double l) =>
        h.withSaturation(min(h.saturation, s)).withLightness(l).toColor();
    return {
      'dark': dark,
      for (final (k, v) in [
        ('bg', dark ? tone(.22, .06) : tone(.3, .95)),
        ('surface', dark ? tone(.2, .1) : tone(.35, .98)),
        ('raised', dark ? tone(.18, .15) : const Color(0xFFFFFFFF)),
        ('line', dark ? tone(.18, .22) : tone(.2, .85)),
        ('text', c.onSurface),
        ('dim', dark ? tone(.12, .62) : tone(.12, .4)),
        ('accent', c.primary),
        ('onAccent', c.onPrimary),
        ('felt', dark ? tone(.4, .15) : tone(.35, .88)),
        ('feltEdge', dark ? tone(.35, .24) : tone(.3, .78)),
        ('win', c.primary),
        ('backFill', tone(.6, dark ? .32 : .38)),
        ('backInk', tone(.5, dark ? .47 : .55)),
      ])
        k: hexOf(v),
    };
  }

  Object? _get(String k) {
    if (_j[k] case final v?) return v;
    final like = _byKey[k]?.like;
    return like != null ? _get(like) : _base?._get(k);
  }

  Color color(String k) => colourOf(_get(k) as String);

  /// The colour scale: 0 is folding or losing, 1 the biggest raise or a gain.
  Color scale(double t) => between(color('low'), color('high'), t);

  double size(String k) => (_get(k) as num).toDouble();
  String choice(String k) => _get(k) as String;

  /// Every entry as it stands, for a copy that no longer needs its base.
  Map<String, Object?> toJson() => {
        'label': label,
        'dark': dark,
        for (final e in skinEntries)
          if (e.like == null || _j[e.key] != null) e.key: _get(e.key),
      };

  /// What this theme itself sets.
  Map<String, Object?> get own => _j;

  String get label => _j['label'] as String? ?? id;
  bool get dark => _get('dark') as bool;
  double get radius => size('radius');
  String get font => _family('font');
  String get display => _family('display');
  String get numbers => _family('numbers');
  String get cardFont => _family('cardFont');

  /// Bundled fonts live in this package; any other name is a system font.
  String _family(String k) {
    final f = _get(k) as String;
    return fonts.contains(f) ? 'packages/table_kit/$f' : f;
  }

  String get deck => choice('deck');
  String get back => choice('back');
  String get table => choice('table');

  /// Card height for each unit of width.
  double get cardRatio => size('cardRatio');
  double cardCorner(double width) => size('cardRadius') * width;

  late final Color bg = color('bg'), surface = color('surface');
  late final Color raised = color('raised'), line = color('line');
  late final Color text = color('text'), dim = color('dim');
  late final Color accent = color('accent'), onAccent = color('onAccent');

  /// A copy with the user's single-item overrides applied.
  Skin tuned(
      {String? deck,
      String? back,
      String? font,
      String? title,
      String? table,
      String? accent}) {
    final ink = accent == null
        ? null
        : contrast(colourOf(accent), const Color(0xFF111111)) >
                contrast(colourOf(accent), const Color(0xFFFFFFFF))
            ? '#111111'
            : '#FFFFFF';
    return Skin._(
      id,
      {
        ..._j,
        'accent': ?accent,
        'onAccent': ?ink,
        // A theme whose winners glow in its accent keeps doing so.
        if (accent != null && _get('win') == _get('accent')) 'win': accent,
        'table': ?table,
        'display': ?title,
        if (title != null) 'cardFont': _get('cardFont'),
        'deck': ?deck,
        'back': ?back,
        'font': ?font,
        'numbers': ?font,
      },
      _base);
  }

  ThemeData get material {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: dark ? Brightness.dark : Brightness.light,
    ).copyWith(
      primary: accent,
      onPrimary: onAccent,
      surface: bg,
      onSurface: text,
      onSurfaceVariant: dim,
      outline: line,
      outlineVariant: line,
      surfaceContainerHighest: raised,
      surfaceContainerHigh: raised,
      surfaceContainer: surface,
      surfaceContainerLow: surface,
    );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      fontFamily: font,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
          backgroundColor: bg,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0),
      dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(radius * 1.6))),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: raised,
        contentTextStyle: TextStyle(color: text, fontFamily: font),
        behavior: SnackBarBehavior.floating,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        thumbColor: accent,
        inactiveTrackColor: line,
        overlayColor: accent.withValues(alpha: .12),
        trackHeight: 3,
      ),
    );
  }

  TextStyle get title => TextStyle(
      fontFamily: display, color: text, fontWeight: FontWeight.w500, height: 1.1);
  TextStyle get number => TextStyle(
      fontFamily: numbers,
      color: text,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()]);
}

/// The skin and animation pace for everything below.
class Look extends InheritedWidget {
  const Look(
      {super.key,
      required this.skin,
      required this.speed,
      required this.fourColour,
      required this.reduced,
      required super.child});
  final Skin skin;
  final double speed;
  final bool fourColour, reduced;

  static Look of(BuildContext c) => c.dependOnInheritedWidgetOfExactType()!;

  Duration time(int ms) => reduced || speed >= 20
      ? Duration.zero
      : Duration(microseconds: (ms * 1000 / speed).round());

  @override
  bool updateShouldNotify(Look o) =>
      o.skin != skin ||
      o.speed != speed ||
      o.fourColour != fourColour ||
      o.reduced != reduced;
}

extension LookContext on BuildContext {
  Look get look => Look.of(this);
  Skin get skin => Look.of(this).skin;
}
