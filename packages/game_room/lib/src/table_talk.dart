import 'dart:async';

import 'package:game_config/game_config.dart';

import 'banter.dart';
import 'names.dart';
import 'seats.dart';

/// Something said at the table.
class Remark {
  const Remark(this.id, this.seat, this.name, this.text);

  /// Grows by one with every remark.
  final int id;
  final int seat;
  final String name, text;

  Map<String, Object?> toJson() =>
      {'id': id, 'seat': seat, 'name': name, 'text': text};
  factory Remark.fromJson(Map<String, Object?> j) => Remark(j['id'] as int,
      j['seat'] as int, j['name'] as String, j['text'] as String);
  static List<Remark> listOf(Object? j) => [
        for (final r in j as List? ?? const [])
          Remark.fromJson((r as Map).cast())
      ];
}

/// Settings for table talk, shared by every game.
const List<Key> talkKeys = [
  Key(
      'talk.level',
      ChoiceKind({
        'off': 'Off', 'friendly': 'Friendly', 'cheeky': 'Cheeky', //
        'savage': 'Savage',
      }),
      'cheeky', 'CPU table talk',
      'How the CPUs talk to you and each other. Everything they say is written '
          'in advance.'),
  Key('talk.least', IntKind(3, 600), 10, 'Shortest silence',
      'Seconds before a CPU says something for no reason.',
      depth: Depth.advanced),
  Key('talk.most', IntKind(3, 600), 25, 'Longest silence', '',
      depth: Depth.advanced),
  Key('talk.bubbles', BoolKind(), true, 'Speech bubbles',
      'Shows what is said on the table. The chat keeps all of it.'),
];

/// The conversation at one table: what CPUs say when things happen, what
/// others say back, and what people type.
class TableTalk {
  TableTalk(
      {required int seed,
      required this.config,
      required this.seats,
      required this.onSaid,
      this.scale = 1})
      : _dice = Dice(seed);
  final Dice _dice;
  final Config Function() config;
  final List<SeatPlan?> Function() seats;
  final void Function() onSaid;

  /// Speeds up time, for tests.
  final double scale;

  final List<Remark> said = [];
  static const keep = 200;
  int _id = 0;
  bool _on = false, _paused = false;
  Timer? _idle;
  final _waiting = <Timer>{};

  /// Lines used lately, so nothing is heard twice in a row.
  final List<String> _used = [];
  DateTime _last = DateTime(0);
  final Map<int, DateTime> _typed = {};

  int get _heat => switch (config()['talk.level']) {
        'friendly' => 0,
        'cheeky' => 1,
        'savage' => 2,
        _ => -1,
      };

  void start() {
    _on = true;
    _rest();
  }

  void stop() {
    _on = false;
    _idle?.cancel();
    for (final t in _waiting) {
      t.cancel();
    }
    _waiting.clear();
  }

  void pause(bool on) {
    _paused = on;
    on ? _idle?.cancel() : _rest();
  }

  Duration _ms(num x) => Duration(microseconds: (x * 1000 / scale).round());

  /// Starts the silence over again.
  void _rest() {
    _idle?.cancel();
    if (!_on || _paused) return;
    final a = config().get<int>('talk.least'), b = config().get<int>('talk.most');
    final low = a < b ? a : b, high = a < b ? b : a;
    _idle = Timer(_ms((low + _dice.unit * (high - low)) * 1000), () {
      happened('idle');
      _rest();
    });
  }

  void _later(num ms, void Function() f) {
    late final Timer t;
    t = Timer(_ms(ms), () {
      _waiting.remove(t);
      if (_on && !_paused) f();
    });
    _waiting.add(t);
  }

  List<int> _cpus({Set<int?> but = const {}}) => [
        for (final (i, p) in seats().indexed)
          if (p != null && p.kind == SeatKind.cpu && !but.contains(i)) i
      ];

  /// Something happened. [by] is the CPU it happened to, who speaks for
  /// themselves; without it any CPU may comment on [about].
  void happened(String event, {int? by, int? about, double chance = 1}) {
    if (!_on || _paused || _heat < 0) return;
    if (_dice.unit > chance) return;
    // A burst of events is one comment, not five.
    if (DateTime.now().difference(_last) < _ms(3200)) return;
    final who = by ?? _pickSeat(_cpus(but: {about}));
    if (who == null || seats()[who]?.kind != SeatKind.cpu) return;
    final line = _line(remarks[event], _name(about));
    if (line == null) return;
    _last = DateTime.now();
    _later(350 + _dice.unit * 900, () {
      _post(who, line);
      _answer(event, who, about);
    });
  }

  /// Now and then someone has to say something back.
  void _answer(String event, int speaker, int? about) {
    if (_dice.unit > .5) return;
    final other = _pickSeat(_cpus(but: {speaker, about}));
    if (other == null) return;
    final line = _line(replies[event] ?? replies['any'], _name(speaker)) ??
        _line(replies['any'], _name(speaker));
    if (line == null) return;
    _later(1500 + _dice.unit * 1900, () {
      _post(other, line);
      if (_dice.unit < .3) {
        final last = _line(replies['retort'], _name(other));
        if (last != null) {
          _later(1500 + _dice.unit * 1700, () => _post(speaker, last));
        }
      }
    });
  }

  /// A person speaks. Returns why not, or null when it was said.
  String? say(int seat, String text) {
    final p = seats().elementAtOrNull(seat);
    if (p == null) return 'nobody sits there';
    final clean = text.replaceAll(RegExp(r'[\x00-\x1F\x7F\s]+'), ' ').trim();
    if (clean.isEmpty) return 'say something first';
    if (clean.length > 140) return 'keep it under 140 characters';
    final now = DateTime.now(), before = _typed[seat];
    if (before != null && now.difference(before) < _ms(900)) {
      return 'one thing at a time';
    }
    _typed[seat] = now;
    _post(seat, clean);
    if (_on && !_paused && _heat >= 0 && _dice.unit < .85) {
      final t = clean.toLowerCase();
      final kind = t.contains('?')
          ? 'question'
          : RegExp(r'\b(nice|good|well|thanks|thank|gg|wow|love|great)\b').hasMatch(t)
              ? 'nice'
              : RegExp(r'\b(hate|stupid|idiot|dumb|bad|lucky|shut|suck|sucks|loser|fish|donkey)\b')
                      .hasMatch(t)
                  ? 'rude'
                  : 'said';
      final who = _pickSeat(_cpus());
      final line = _line(replies[kind], p.name);
      if (who != null && line != null) {
        _later(1100 + _dice.unit * 1900, () => _post(who, line));
      }
    }
    return null;
  }

  void _post(int seat, String text) {
    final p = seats().elementAtOrNull(seat);
    if (p == null) return;
    said.add(Remark(++_id, seat, p.name, text));
    if (said.length > keep) said.removeAt(0);
    _rest();
    onSaid();
  }

  int? _pickSeat(List<int> from) => from.isEmpty ? null : _dice.pick(from);

  /// First names are how people talk.
  String _name(int? seat) =>
      seat == null ? '' : seats().elementAtOrNull(seat)?.name.split(' ').last ?? '';

  /// A line without the name it calls out to: "Nice, {them}." says "Nice."
  static String _unnamed(String text) {
    final t = text
        .replaceAll(', {them}', '')
        .replaceFirst(RegExp(r'^\{them\}, '), '');
    return t[0].toUpperCase() + t.substring(1);
  }

  String? _line(List<Line>? from, String them) {
    if (from == null) return null;
    final heat = _heat;
    // Someone still called "You" is not addressed by name.
    final lines = them.toLowerCase() != 'you'
        ? from
        : [
            for (final (h, text) in from)
              if (_unnamed(text) case final t when !t.contains('{them}')) (h, t)
          ];
    List<String> fit(bool fresh) => [
          for (final (h, text) in lines)
            if (h <= heat &&
                // Savage tables are not polite.
                (heat < 2 || h > 0) &&
                (them.isNotEmpty || !text.contains('{them}')) &&
                (!fresh || !_used.contains(text)))
              text
        ];
    var some = fit(true);
    if (some.isEmpty) {
      // All heard lately: go back to the ones longest ago.
      some = fit(false)
        ..sort((a, b) => _used.lastIndexOf(a) - _used.lastIndexOf(b));
      some = some.take((some.length / 2).ceil()).toList();
    }
    if (some.isEmpty) return null;
    final text = _dice.pick(some);
    _used.add(text);
    if (_used.length > 45) _used.removeAt(0);
    return text.replaceAll('{them}', them);
  }
}
