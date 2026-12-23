/// Numbers that depend only on a seed, the same on every device and version.
class Dice {
  Dice(int seed) : _x = (seed ^ 0x9E3779B9) & 0xFFFFFFFF {
    if (_x == 0) _x = 1;
    for (var i = 0; i < 4; i++) {
      _next();
    }
  }
  int _x;
  int _next() {
    _x ^= (_x << 13) & 0xFFFFFFFF;
    _x ^= _x >> 17;
    _x ^= (_x << 5) & 0xFFFFFFFF;
    return _x;
  }

  int roll(int n) => _next() % n;
  double get unit => _next() / 0x100000000;
  T pick<T>(List<T> from) => from[roll(from.length)];
}

/// A number that depends only on the letters of [text].
int seedOf(String text) => text.codeUnits
    .fold(17, (h, c) => (h * 31 + c) & 0x7FFFFFFF);

const _first = [
  'Ada', 'Alma', 'Amos', 'Anouk', 'Basil', 'Beau', 'Bruno', 'Cass', 'Cleo', //
  'Clio', 'Cosmo', 'Dante', 'Delia', 'Dov', 'Edda', 'Eloise', 'Enzo', 'Esme',
  'Farid', 'Faro', 'Fern', 'Gus', 'Greta', 'Hana', 'Hugo', 'Ines', 'Iris',
  'Ivo', 'Jules', 'Juno', 'Kofi', 'Lena', 'Leo', 'Lola', 'Luca', 'Mabel',
  'Marlow', 'Mika', 'Milo', 'Nadia', 'Nell', 'Nico', 'Odette', 'Omar', 'Otis',
  'Otto', 'Pearl', 'Percy', 'Priya', 'Quinn', 'Rafa', 'Remy', 'Rosa', 'Roxy',
  'Rufus', 'Sable', 'Selma', 'Silas', 'Sol', 'Suki', 'Tariq', 'Theo', 'Tilda',
  'Uma', 'Vera', 'Vito', 'Wes', 'Wilma', 'Xavi', 'Yara', 'Yusuf', 'Zadie', 'Zeno',
];
const _nick = [
  'Ace', 'Amber', 'Bluff', 'Brass', 'Copper', 'Cosmic', 'Dizzy', 'Dusty', //
  'Earl', 'Electric', 'Fancy', 'Foxy', 'Gentle', 'Golden', 'Icy', 'Jolly',
  'Lucky', 'Midnight', 'Mighty', 'Misty', 'Moon', 'Neon', 'Nimble', 'Patient',
  'Quick', 'Quiet', 'River', 'Rowdy', 'Rusty', 'Sharp', 'Silver', 'Sleepy',
  'Slow', 'Sly', 'Smooth', 'Snappy', 'Steady', 'Sunny', 'Swift', 'Tiny',
  'Velvet', 'Wild', 'Windy', 'Witty', 'Zippy',
];

/// The level one CPU plays at: its table's, or its own pick at a mixed one.
String levelFor(int seed, String level) => level == 'mixed'
    ? Dice(seed ^ 0x51F3).pick(
        const ['easy', 'easy', 'medium', 'medium', 'hard', 'expert'])
    : level;

/// A made-up name. Styles: nick ("Velvet Otis"), first ("Otis"), and plain
/// ("Player 3").
String madeUpName(int seed, String style, int seat) {
  final d = Dice(seed);
  final first = d.pick(_first);
  return switch (style) {
    'nick' => '${d.pick(_nick)} $first',
    'first' => first,
    _ => 'Player ${seat + 1}',
  };
}

/// [n] different names that also avoid [taken].
List<String> madeUpNames(int seed, String style, int n,
    {Set<String> taken = const {}}) {
  final out = <String>[];
  // First names repeat across a table far too easily, even with a nickname.
  final used = {for (final t in taken) t.split(' ').last};
  for (var i = 0, k = 0; out.length < n; k++) {
    final name = madeUpName(seed + k * 7919, style, i);
    if (style != 'plain' && !used.add(name.split(' ').last) && k < 2000) continue;
    out.add(name);
    i++;
  }
  return out;
}
