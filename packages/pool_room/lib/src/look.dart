/// What a cue, a table and a set of balls look like. Pure data: every piece
/// is a short text code, so a look can be shared in a message and an opponent's
/// cue can arrive with their seat. Nothing here changes how the game plays.
library;

String _hex(int c) => c.toRadixString(16).toUpperCase().padLeft(6, '0');
int? _col(String? s) {
  if (s == null) return null;
  final t = s.startsWith('#') ? s.substring(1) : s;
  if (t.length != 6) return null;
  return int.tryParse(t, radix: 16);
}

Map<String, String> _pairs(String code) {
  final out = <String, String>{};
  for (final part in code.split(';')) {
    final i = part.indexOf('=');
    if (i <= 0) continue;
    out[part.substring(0, i).trim()] = part.substring(i + 1).trim();
  }
  return out;
}

String _name(String? raw) {
  final t = (raw ?? '').replaceAll(RegExp(r'[;=]'), '').trim();
  return t.length > 16 ? t.substring(0, 16) : t;
}

String _pick(Map<String, String> m, String k, List<String> options, String fallback) =>
    options.contains(m[k]) ? m[k]! : fallback;

int _colour(Map<String, String> m, String k, int fallback) =>
    _col(m[k]) ?? fallback;

double _num(Map<String, String> m, String k, double lo, double hi, double fallback) {
  final v = double.tryParse(m[k] ?? '');
  return v == null ? fallback : v.clamp(lo, hi);
}

// ---- cues -------------------------------------------------------------------

const cueShafts = {
  'maple': 'Maple', 'ash': 'Ash', 'ebony': 'Ebony', 'carbon': 'Carbon fibre',
  'glass': 'Glass', 'gold': 'Gold leaf', 'bamboo': 'Bamboo',
};
const cueButts = {
  'plain': 'Plain', 'stripes': 'Stripes', 'rings': 'Rings', 'diamonds': 'Diamonds',
  'flames': 'Flames', 'camo': 'Camo', 'stars': 'Stars', 'spiral': 'Spiral',
  'carbon': 'Carbon weave', 'fade': 'Fade', 'checks': 'Checks', 'waves': 'Waves',
  'dragon': 'Scales', 'galaxy': 'Galaxy',
};
const cueWraps = {
  'none': 'None', 'linen': 'Irish linen', 'leather': 'Leather', 'stitch': 'Stitched',
  'rubber': 'Rubber',
};
const cueInlays = {
  'none': 'None', 'diamonds': 'Diamonds', 'dots': 'Dots', 'stars': 'Stars',
  'lines': 'Lines', 'hearts': 'Hearts',
};
const cueTrails = {
  'none': 'None', 'sparkle': 'Sparkle', 'comet': 'Comet', 'rainbow': 'Rainbow',
  'smoke': 'Smoke', 'embers': 'Embers', 'bubbles': 'Bubbles',
};
const cueCharms = {
  'none': 'None', 'dice': 'Dice', 'star': 'Star', 'heart': 'Heart', 'ball': 'Eight ball',
  'key': 'Key', 'clover': 'Clover', 'moon': 'Moon',
};

class CueSpec {
  const CueSpec({
    this.length = 1,
    this.shaft = 'maple',
    this.shaftColour = 0xE8CB96,
    this.tip = 0x2F6FDE,
    this.ferrule = 0xF5F0E6,
    this.joint = 0xC9A24A,
    this.butt = 'stripes',
    this.buttColour = 0x1B1E22,
    this.accent = 0xE2B867,
    this.accent2 = 0x8C969F,
    this.wrap = 'linen',
    this.wrapColour = 0x2A2D33,
    this.bumper = 0x1B1E22,
    this.inlay = 'diamonds',
    this.inlayColour = 0xF5F0E6,
    this.trail = 'none',
    this.trailColour = 0x6EA8FF,
    this.charm = 'none',
    this.name = '',
  });

  /// 0.85 to 1.15 times the usual length on screen.
  final double length;
  final String shaft, butt, wrap, inlay, trail, charm, name;
  final int shaftColour, tip, ferrule, joint, buttColour, accent, accent2,
      wrapColour, bumper, inlayColour, trailColour;

  CueSpec copy({
    double? length,
    String? shaft,
    int? shaftColour,
    int? tip,
    int? ferrule,
    int? joint,
    String? butt,
    int? buttColour,
    int? accent,
    int? accent2,
    String? wrap,
    int? wrapColour,
    int? bumper,
    String? inlay,
    int? inlayColour,
    String? trail,
    int? trailColour,
    String? charm,
    String? name,
  }) =>
      CueSpec(
        length: length ?? this.length,
        shaft: shaft ?? this.shaft,
        shaftColour: shaftColour ?? this.shaftColour,
        tip: tip ?? this.tip,
        ferrule: ferrule ?? this.ferrule,
        joint: joint ?? this.joint,
        butt: butt ?? this.butt,
        buttColour: buttColour ?? this.buttColour,
        accent: accent ?? this.accent,
        accent2: accent2 ?? this.accent2,
        wrap: wrap ?? this.wrap,
        wrapColour: wrapColour ?? this.wrapColour,
        bumper: bumper ?? this.bumper,
        inlay: inlay ?? this.inlay,
        inlayColour: inlayColour ?? this.inlayColour,
        trail: trail ?? this.trail,
        trailColour: trailColour ?? this.trailColour,
        charm: charm ?? this.charm,
        name: name ?? this.name,
      );

  /// A code such as `butt=flames;buttc=1B1E22;acc=FF7A1F`. Parts left out are
  /// the defaults, and a preset's name stands for its whole code.
  String get code {
    const d = CueSpec();
    final m = <String, String>{
      if (length != d.length) 'len': length.toStringAsFixed(2),
      if (shaft != d.shaft) 'shaft': shaft,
      if (shaftColour != d.shaftColour) 'shaftc': _hex(shaftColour),
      if (tip != d.tip) 'tip': _hex(tip),
      if (ferrule != d.ferrule) 'ferrule': _hex(ferrule),
      if (joint != d.joint) 'joint': _hex(joint),
      if (butt != d.butt) 'butt': butt,
      if (buttColour != d.buttColour) 'buttc': _hex(buttColour),
      if (accent != d.accent) 'acc': _hex(accent),
      if (accent2 != d.accent2) 'acc2': _hex(accent2),
      if (wrap != d.wrap) 'wrap': wrap,
      if (wrapColour != d.wrapColour) 'wrapc': _hex(wrapColour),
      if (bumper != d.bumper) 'bump': _hex(bumper),
      if (inlay != d.inlay) 'inlay': inlay,
      if (inlayColour != d.inlayColour) 'inlayc': _hex(inlayColour),
      if (trail != d.trail) 'trail': trail,
      if (trailColour != d.trailColour) 'trailc': _hex(trailColour),
      if (charm != d.charm) 'charm': charm,
      if (name != d.name) 'name': name,
    };
    return m.entries.map((e) => '${e.key}=${e.value}').join(';');
  }

  /// Reads a code or a preset's name. Anything it cannot read is ignored.
  factory CueSpec.parse(String code) {
    final preset = cuePresets[code.trim()];
    final m = _pairs(preset ?? code);
    const d = CueSpec();
    return CueSpec(
      length: _num(m, 'len', 0.85, 1.15, d.length),
      shaft: _pick(m, 'shaft', cueShafts.keys.toList(), d.shaft),
      shaftColour: _colour(m, 'shaftc', d.shaftColour),
      tip: _colour(m, 'tip', d.tip),
      ferrule: _colour(m, 'ferrule', d.ferrule),
      joint: _colour(m, 'joint', d.joint),
      butt: _pick(m, 'butt', cueButts.keys.toList(), d.butt),
      buttColour: _colour(m, 'buttc', d.buttColour),
      accent: _colour(m, 'acc', d.accent),
      accent2: _colour(m, 'acc2', d.accent2),
      wrap: _pick(m, 'wrap', cueWraps.keys.toList(), d.wrap),
      wrapColour: _colour(m, 'wrapc', d.wrapColour),
      bumper: _colour(m, 'bump', d.bumper),
      inlay: _pick(m, 'inlay', cueInlays.keys.toList(), d.inlay),
      inlayColour: _colour(m, 'inlayc', d.inlayColour),
      trail: _pick(m, 'trail', cueTrails.keys.toList(), d.trail),
      trailColour: _colour(m, 'trailc', d.trailColour),
      charm: _pick(m, 'charm', cueCharms.keys.toList(), d.charm),
      name: _name(m['name']),
    );
  }

  @override
  bool operator ==(Object other) => other is CueSpec && other.code == code;
  @override
  int get hashCode => code.hashCode;
}

const cuePresets = <String, String>{
  'Maple': '',
  'Ebony': 'shaft=ebony;shaftc=3A2A22;butt=plain;buttc=15110F;acc=C9A24A;wrap=leather;wrapc=15110F;inlay=dots;inlayc=C9A24A;tip=1B6BC8',
  'Carbon': 'shaft=carbon;shaftc=2A2D33;butt=carbon;buttc=15171A;acc=6EA8FF;wrap=rubber;wrapc=15171A;inlay=lines;inlayc=6EA8FF;tip=6EA8FF;bump=6EA8FF',
  'Ghost': 'shaft=glass;shaftc=CFE9F2;butt=fade;buttc=9FD3E6;acc=FFFFFF;wrap=none;inlay=none;tip=FFFFFF;trail=sparkle;trailc=CFF4FF;joint=FFFFFF',
  'Flame': 'butt=flames;buttc=1B1210;acc=FF7A1F;acc2=FFD23F;wrap=leather;wrapc=2A1810;inlay=none;trail=embers;trailc=FF7A1F;bump=FF7A1F',
  'Camo': 'shaft=ash;shaftc=D9C7A0;butt=camo;buttc=3F5A2C;acc=7A8F4A;acc2=2A3A1E;wrap=linen;wrapc=2A3A1E;inlay=none;bump=2A3A1E',
  'Galaxy': 'shaft=ebony;shaftc=2A2142;butt=galaxy;buttc=1A1033;acc=B07CFF;acc2=4FC3F7;wrap=none;inlay=stars;inlayc=FFFFFF;tip=B07CFF;trail=sparkle;trailc=B07CFF',
  'Royal': 'shaft=maple;butt=diamonds;buttc=2A1458;acc=E8C65A;acc2=6A3FB0;wrap=leather;wrapc=2A1458;inlay=diamonds;inlayc=E8C65A;joint=E8C65A;bump=E8C65A',
  'Sakura': 'shaft=bamboo;shaftc=F3D9C0;butt=stars;buttc=F7B6CB;acc=FFFFFF;acc2=C93B6E;wrap=linen;wrapc=C93B6E;inlay=hearts;inlayc=FFFFFF;tip=C93B6E;trail=sparkle;trailc=F7B6CB',
  'Neon': 'shaft=carbon;shaftc=1A0F38;butt=stripes;buttc=150D28;acc=FF3DA5;acc2=00D9E8;wrap=rubber;wrapc=150D28;inlay=lines;inlayc=00D9E8;tip=00D9E8;bump=FF3DA5;trail=comet;trailc=FF3DA5',
  'Gold': 'shaft=gold;shaftc=E6C766;butt=rings;buttc=3A2A10;acc=F4D77A;acc2=B08D3E;wrap=leather;wrapc=3A2A10;inlay=diamonds;inlayc=F4D77A;joint=F4D77A;bump=B08D3E',
  'Lacquer': 'shaft=maple;butt=plain;buttc=B3212E;acc=F0B429;wrap=leather;wrapc=1B1010;inlay=dots;inlayc=F0B429;joint=F0B429;bump=1B1010',
  'Arctic': 'shaft=ash;shaftc=EEF3F5;butt=waves;buttc=2B87AE;acc=BFE6F4;acc2=FFFFFF;wrap=linen;wrapc=12303F;inlay=none;tip=2B87AE;trail=bubbles;trailc=8CC7E0',
  'Jungle': 'shaft=bamboo;shaftc=C8B26A;butt=dragon;buttc=1F6B3A;acc=58C26E;acc2=0E3A1E;wrap=leather;wrapc=0E3A1E;inlay=none;bump=0E3A1E',
  'Pirate': 'shaft=ebony;shaftc=4A3626;butt=checks;buttc=15110F;acc=E8D8B4;acc2=8C1F1F;wrap=stitch;wrapc=8C1F1F;inlay=none;joint=C9A24A;charm=key',
  'Sunset': 'shaft=maple;butt=fade;buttc=FF8A4C;acc=C63F6E;wrap=linen;wrapc=432443;inlay=none;tip=C63F6E;trail=smoke;trailc=FFB36B',
  'Clover': 'shaft=ash;shaftc=E9E2C7;butt=spiral;buttc=1F6B3A;acc=F5F0E6;acc2=C9A24A;wrap=leather;wrapc=0E3A1E;inlay=dots;inlayc=F5F0E6;charm=clover',
};

// ---- tables -----------------------------------------------------------------

const clothStyles = {
  'plain': 'Plain', 'weave': 'Woven', 'stripes': 'Stripes', 'checks': 'Checks',
  'hex': 'Honeycomb', 'dots': 'Dots', 'camo': 'Camo', 'waves': 'Waves', 'stars': 'Stars',
};
const railStyles = {
  'oak': 'Oak', 'gloss': 'Gloss lacquer', 'matte': 'Matte', 'chrome': 'Chrome',
  'neon': 'Neon edge', 'carbon': 'Carbon', 'marble': 'Marble', 'padded': 'Padded leather',
};
const sightStyles = {
  'diamonds': 'Diamonds', 'dots': 'Dots', 'lines': 'Lines', 'none': 'None',
};
const pocketStyles = {'leather': 'Leather', 'net': 'Net', 'steel': 'Steel', 'hole': 'Plain'};
const floorStyles = {
  'dark': 'Dark room', 'wood': 'Wood floor', 'carpet': 'Carpet', 'grid': 'Grid',
  'stars': 'Night sky', 'fade': 'Gradient', 'tiles': 'Tiles',
};

class TableLook {
  const TableLook({
    this.cloth = 0x1E6B4A,
    this.cloth2 = 0x0F3F2C,
    this.clothStyle = 'plain',
    this.rail = 0x5E3D26,
    this.railStyle = 'oak',
    this.cushion = 0x17583C,
    this.sights = 'diamonds',
    this.sightColour = 0xE8D8B4,
    this.pocket = 'leather',
    this.pocketColour = 0x14100C,
    this.trim = 0xC9A24A,
    this.floor = 0x15110F,
    this.floorStyle = 'dark',
    this.logo = '',
    this.logoColour = 0x2D8A62,
    this.light = 0.6,
  });

  final int cloth, cloth2, rail, cushion, sightColour, pocketColour, trim, floor, logoColour;
  final String clothStyle, railStyle, sights, pocket, floorStyle, logo;

  /// How strongly the lamp shows: 0 flat, 1 dark corners.
  final double light;

  TableLook copy({
    int? cloth,
    int? cloth2,
    String? clothStyle,
    int? rail,
    String? railStyle,
    int? cushion,
    String? sights,
    int? sightColour,
    String? pocket,
    int? pocketColour,
    int? trim,
    int? floor,
    String? floorStyle,
    String? logo,
    int? logoColour,
    double? light,
  }) =>
      TableLook(
        cloth: cloth ?? this.cloth,
        cloth2: cloth2 ?? this.cloth2,
        clothStyle: clothStyle ?? this.clothStyle,
        rail: rail ?? this.rail,
        railStyle: railStyle ?? this.railStyle,
        cushion: cushion ?? this.cushion,
        sights: sights ?? this.sights,
        sightColour: sightColour ?? this.sightColour,
        pocket: pocket ?? this.pocket,
        pocketColour: pocketColour ?? this.pocketColour,
        trim: trim ?? this.trim,
        floor: floor ?? this.floor,
        floorStyle: floorStyle ?? this.floorStyle,
        logo: logo ?? this.logo,
        logoColour: logoColour ?? this.logoColour,
        light: light ?? this.light,
      );

  String get code {
    const d = TableLook();
    final m = <String, String>{
      if (cloth != d.cloth) 'cloth': _hex(cloth),
      if (cloth2 != d.cloth2) 'cloth2': _hex(cloth2),
      if (clothStyle != d.clothStyle) 'pattern': clothStyle,
      if (rail != d.rail) 'rail': _hex(rail),
      if (railStyle != d.railStyle) 'railstyle': railStyle,
      if (cushion != d.cushion) 'cushion': _hex(cushion),
      if (sights != d.sights) 'sights': sights,
      if (sightColour != d.sightColour) 'sightc': _hex(sightColour),
      if (pocket != d.pocket) 'pocket': pocket,
      if (pocketColour != d.pocketColour) 'pocketc': _hex(pocketColour),
      if (trim != d.trim) 'trim': _hex(trim),
      if (floor != d.floor) 'floor': _hex(floor),
      if (floorStyle != d.floorStyle) 'floorstyle': floorStyle,
      if (logo != d.logo) 'logo': logo,
      if (logoColour != d.logoColour) 'logoc': _hex(logoColour),
      if (light != d.light) 'light': light.toStringAsFixed(2),
    };
    return m.entries.map((e) => '${e.key}=${e.value}').join(';');
  }

  factory TableLook.parse(String code) {
    final m = _pairs(tablePresets[code.trim()] ?? code);
    const d = TableLook();
    final logo = (m['logo'] ?? '').replaceAll(RegExp(r'[;=]'), '').trim();
    return TableLook(
      cloth: _colour(m, 'cloth', d.cloth),
      cloth2: _colour(m, 'cloth2', d.cloth2),
      clothStyle: _pick(m, 'pattern', clothStyles.keys.toList(), d.clothStyle),
      rail: _colour(m, 'rail', d.rail),
      railStyle: _pick(m, 'railstyle', railStyles.keys.toList(), d.railStyle),
      cushion: _colour(m, 'cushion', d.cushion),
      sights: _pick(m, 'sights', sightStyles.keys.toList(), d.sights),
      sightColour: _colour(m, 'sightc', d.sightColour),
      pocket: _pick(m, 'pocket', pocketStyles.keys.toList(), d.pocket),
      pocketColour: _colour(m, 'pocketc', d.pocketColour),
      trim: _colour(m, 'trim', d.trim),
      floor: _colour(m, 'floor', d.floor),
      floorStyle: _pick(m, 'floorstyle', floorStyles.keys.toList(), d.floorStyle),
      logo: logo.length > 14 ? logo.substring(0, 14) : logo,
      logoColour: _colour(m, 'logoc', d.logoColour),
      light: _num(m, 'light', 0, 1, d.light),
    );
  }

  @override
  bool operator ==(Object other) => other is TableLook && other.code == code;
  @override
  int get hashCode => code.hashCode;
}

const tablePresets = <String, String>{
  'Club green': '',
  'Tournament blue': 'cloth=1D5FA8;cloth2=0F355F;rail=3A2A1E;cushion=164A86;sightc=F5F0E6;floor=0E1620',
  'Burgundy bar': 'cloth=7A1F2B;cloth2=45101A;rail=2A1A10;railstyle=gloss;cushion=5E1621;trim=C9A24A;floor=1A0F0C;floorstyle=wood;logo=THE CLUB;logoc=9A3340',
  'Midnight': 'cloth=1A2338;cloth2=0A0F1C;rail=14181F;railstyle=carbon;cushion=121A2C;sightc=6EA8FF;trim=6EA8FF;pocketc=05070B;floor=05070B;floorstyle=stars;light=0.8',
  'Sunset': 'cloth=C45A3A;cloth2=7A2D3A;rail=3B1F2B;railstyle=gloss;cushion=A8472F;sightc=FFE3C2;trim=FFB36B;floor=2A1426;floorstyle=fade',
  'Neon lounge': 'cloth=150D28;cloth2=0B0716;pattern=hex;rail=0B0716;railstyle=neon;cushion=211638;sightc=FF3DA5;trim=00D9E8;pocketc=000000;floor=05030C;floorstyle=grid;logoc=3A2760;light=0.9',
  'Marble hall': 'cloth=2E6F58;cloth2=1B4636;rail=E9E4DA;railstyle=marble;cushion=24594A;sightc=3A3A3A;trim=C9A24A;floor=D8D2C4;floorstyle=tiles;light=0.3',
  'Arcade': 'cloth=20124D;cloth2=120A2A;pattern=checks;rail=EE3B5B;railstyle=gloss;cushion=2F1E73;sightc=FFD23F;trim=FFD23F;floor=0A0520;floorstyle=grid;light=0.5',
  'Saloon': 'cloth=5A1F1A;cloth2=33100E;pattern=weave;rail=7A4B26;cushion=4A1814;sightc=F0D9A5;trim=C98B4A;pocket=net;pocketc=2A1A10;floor=2A1A10;floorstyle=wood;logo=SALOON;logoc=7A2E24',
  'Riverboat': 'cloth=123A5E;cloth2=0A2038;rail=5A3420;railstyle=oak;cushion=0F2F4E;sightc=E3C16F;trim=E3C16F;floor=1B1209;floorstyle=wood',
  'Carbon': 'cloth=2A2D33;cloth2=15171A;pattern=weave;rail=15171A;railstyle=carbon;cushion=202328;sightc=8C969F;trim=8C969F;pocket=steel;pocketc=0B0C0E;floor=0B0C0E',
  'Sakura': 'cloth=F2B7C6;cloth2=D98BA3;rail=FBF1EA;railstyle=gloss;cushion=E8A0B5;sightc=C93B6E;trim=C93B6E;pocketc=5A2A3A;floor=F6E3E8;floorstyle=fade;light=0.2;logo=SAKURA;logoc=E58BA5',
  'Desert': 'cloth=B8793A;cloth2=7A4A22;pattern=waves;rail=5C3A21;railstyle=matte;cushion=9A6230;sightc=F3E3C3;trim=F3E3C3;floor=D9C7A0;floorstyle=fade;light=0.4',
  'Glacier': 'cloth=7FC0D8;cloth2=3F8CAD;rail=F4FAFC;railstyle=gloss;cushion=5FA8C4;sightc=12303F;trim=12303F;pocketc=12303F;floor=DCEAF0;floorstyle=fade;light=0.25',
  'Casino red': 'cloth=B3212E;cloth2=6E1019;rail=1B1010;railstyle=gloss;cushion=8E1622;sightc=F0B429;trim=F0B429;floor=0E0606;floorstyle=carpet;logo=CASINO;logoc=D14452',
  'Mono': 'cloth=3A3A3A;cloth2=1C1C1C;rail=0A0A0A;railstyle=matte;cushion=2A2A2A;sightc=F2F2F2;trim=F2F2F2;pocketc=000000;floor=000000;light=0.7',
  'Camo': 'cloth=4A5A2F;cloth2=2B361B;pattern=camo;rail=3A2A1E;railstyle=matte;cushion=3A4A25;sightc=D9C7A0;trim=7A8F4A;pocket=net;floor=1A1F12;floorstyle=carpet',
};

// ---- balls ------------------------------------------------------------------

const ballNumbers = {
  'classic': 'Classic', 'bold': 'Bold', 'retro': 'Retro', 'plain': 'None',
};
const ballFinishes = {'gloss': 'Gloss', 'satin': 'Satin', 'matte': 'Matte', 'pearl': 'Pearl'};

class BallSet {
  const BallSet({
    this.colours = const [
      0xF2C230, 0x2252B8, 0xD0342C, 0x5B2D8A, 0xF07A1E, 0x1F8F4E, 0x8A1F2E, 0x101114,
    ],
    this.cue = 0xF7F4EA,
    this.numbers = 'classic',
    this.finish = 'gloss',
    this.spots = false,
    this.stripeWide = false,
  });

  /// Balls 1 to 8; 9 to 15 are stripes in the colours of 1 to 7.
  final List<int> colours;
  final int cue;
  final String numbers, finish;

  /// Little dots on the cue ball, so its spin can be read.
  final bool spots;

  /// A wider band on the striped balls.
  final bool stripeWide;

  int colourOf(int id) => colours[(id == 0 ? 7 : (id - 1) % 8).clamp(0, 7)];

  BallSet copy(
          {List<int>? colours,
          int? cue,
          String? numbers,
          String? finish,
          bool? spots,
          bool? stripeWide}) =>
      BallSet(
          colours: colours ?? this.colours,
          cue: cue ?? this.cue,
          numbers: numbers ?? this.numbers,
          finish: finish ?? this.finish,
          spots: spots ?? this.spots,
          stripeWide: stripeWide ?? this.stripeWide);

  String get code {
    const d = BallSet();
    final same = [for (var i = 0; i < 8; i++) colours[i] == d.colours[i]].every((x) => x);
    final m = <String, String>{
      if (!same) 'balls': colours.map(_hex).join(','),
      if (cue != d.cue) 'cue': _hex(cue),
      if (numbers != d.numbers) 'numbers': numbers,
      if (finish != d.finish) 'finish': finish,
      if (spots) 'spots': '1',
      if (stripeWide) 'wide': '1',
    };
    return m.entries.map((e) => '${e.key}=${e.value}').join(';');
  }

  factory BallSet.parse(String code) {
    final m = _pairs(ballPresets[code.trim()] ?? code);
    const d = BallSet();
    var colours = d.colours;
    final list = (m['balls'] ?? '').split(',').map(_col).toList();
    if (list.length == 8 && !list.contains(null)) colours = list.cast<int>();
    return BallSet(
      colours: colours,
      cue: _colour(m, 'cue', d.cue),
      numbers: _pick(m, 'numbers', ballNumbers.keys.toList(), d.numbers),
      finish: _pick(m, 'finish', ballFinishes.keys.toList(), d.finish),
      spots: m['spots'] == '1',
      stripeWide: m['wide'] == '1',
    );
  }

  @override
  bool operator ==(Object other) => other is BallSet && other.code == code;
  @override
  int get hashCode => code.hashCode;
}

const ballPresets = <String, String>{
  'Classic': '',
  'Pastel': 'balls=F7D774,8FB4F0,F09A94,B9A0DE,F7B880,8CCFA2,C98A94,3A3A44;finish=satin',
  'Neon': 'balls=FFF000,00B8FF,FF2D55,B040FF,FF8A00,00FF88,FF5C8A,111111;finish=gloss;cue=E8FFFF',
  'Retro': 'balls=E8B730,2F6DA8,C0392B,6A3A7A,D9772B,3A8A5A,7A2A33,1E1E1E;numbers=retro;finish=satin;cue=F2E8CF;spots=1',
  'Mono': 'balls=F2F2F2,CFCFCF,B0B0B0,8C8C8C,6E6E6E,505050,333333,0A0A0A;numbers=bold;cue=FFFFFF',
  'Marble': 'balls=D9C9A0,9FB8D4,D49A94,B7A4C9,D9B28A,98C2A0,B08A8F,3F3F46;finish=pearl;numbers=plain',
  'Bold': 'balls=FFD400,0050FF,FF1E1E,8B00FF,FF7A00,00B050,A0001E,000000;numbers=bold;wide=1',
  'Colour blind': 'balls=F0E442,0072B2,D55E00,CC79A7,E69F00,009E73,882255,000000;numbers=bold;wide=1;spots=1',
  'Sunset': 'balls=FFD166,4D7CC4,EF476F,7B4B94,FF8A4C,3DBE8C,A8324E,1E1B2E;finish=gloss',
  'Glass': 'balls=E8D27A,6FA3E0,E07A74,A98BD6,E8A168,74C4A0,B86A78,4A4A56;finish=pearl;numbers=plain;spots=1',
};
