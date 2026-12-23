import 'package:game_config/game_config.dart';

/// Something that happens at a table and can be heard.
class SoundEvent {
  const SoundEvent(this.id, this.label, [this.doc = '']);
  final String id, label, doc;
}

/// A sound in `packages/table_sound/assets`: its name, and how many takes
/// there are to pick from, so a repeated sound is never quite the same.
const Map<String, (String, int)> soundSamples = {
  'cardSlide': ('Card dealt', 4),
  'cardPlace': ('Card turned', 3),
  'cardShove': ('Cards pushed away', 3),
  'cardFan': ('Cards fanned', 1),
  'shuffle': ('Shuffle', 1),
  'chipLay': ('One chip', 3),
  'chipsStack': ('Chips stacked', 4),
  'chipsToss': ('Chips tossed in', 4),
  'chipsScoop': ('Chips scooped up', 3),
  'dice': ('Dice', 2),
  'chime': ('Chime', 1),
  'ding': ('Ding', 1),
  'glass': ('Glass', 1),
  'question': ('Two notes', 1),
  'bong': ('Bong', 1),
  'click': ('Click', 1),
  'buzz': ('Buzz', 1),
  'fanfare': ('Fanfare', 1),
  'woodKnock': ('Knock on wood', 1),
  'woodTurn': ('Wooden bars', 1),
  'woodWin': ('Wooden bars, rising', 1),
  'woodBell': ('Bell', 1),
  'woodStart': ('Small bell', 1),
  'woodTick': ('Wooden tick', 1),
  'woodError': ('Low knock', 1),
  'softCard': ('Soft card', 1),
  'softFlip': ('Soft flip', 1),
  'softFold': ('Soft fold', 1),
  'softChip': ('Soft chip', 1),
  'softChips': ('Soft chips', 1),
  'softKnock': ('Soft knock', 1),
  'softTurn': ('Soft two notes', 1),
  'softWin': ('Soft rise', 1),
  'softBell': ('Soft bell', 1),
  'softStart': ('Soft high note', 1),
  'softTick': ('Soft tick', 1),
  'softBuy': ('Soft mid note', 1),
  'softSell': ('Soft low note', 1),
  'softTrade': ('Soft tap', 1),
  'softError': ('Soft hum', 1),
  'retroCard': ('Retro card', 1),
  'retroFlip': ('Retro flip', 1),
  'retroFold': ('Retro fold', 1),
  'retroChip': ('Retro chip', 1),
  'retroChips': ('Retro chips', 1),
  'retroKnock': ('Retro knock', 1),
  'retroTurn': ('Retro two notes', 1),
  'retroWin': ('Retro fanfare', 1),
  'retroBell': ('Retro bell', 1),
  'retroStart': ('Retro start', 1),
  'retroTick': ('Retro tick', 1),
  'retroBuy': ('Retro up', 1),
  'retroSell': ('Retro down', 1),
  'retroTrade': ('Retro blip', 1),
  'retroError': ('Retro buzz', 1),
  'poolClick': ('Ball click', 3),
  'poolClack': ('Hard clack', 2),
  'poolCrack': ('The break', 1),
  'poolRail': ('Cushion', 2),
  'poolPocket': ('Pocket drop', 2),
  'poolCue': ('Cue tap', 2),
  'poolSet': ('Ball set down', 1),
  'softClick': ('Soft click', 1),
  'softThud': ('Soft thud', 1),
  'softDrop': ('Soft drop', 1),
  'retroClick': ('Retro click', 1),
  'retroThud': ('Retro thud', 1),
  'retroDrop': ('Retro drop', 1),
  'retroCue': ('Retro tap', 1),
};

/// Ready-made choices for every event. An event a set leaves out is silent.
const Map<String, (String, Map<String, String>)> soundSets = {
  'casino': (
    'Casino',
    {
      'deal': 'cardSlide', 'board': 'cardPlace', 'check': 'woodKnock', //
      'bet': 'chipsToss', 'allIn': 'chipsScoop', 'fold': 'cardShove',
      'turn': 'woodTurn', 'win': 'chipsStack', 'over': 'woodWin',
      'start': 'shuffle', 'bell': 'woodBell', 'tick': 'woodTick',
      'buy': 'chime', 'sell': 'chipsStack', 'trade': 'chipLay',
      'refused': 'woodError',
      'cue': 'poolCue', 'break': 'poolCrack', 'hit': 'poolClick', 'hitHard': 'poolClack',
      'rail': 'poolRail', 'pocket': 'poolPocket', 'place': 'poolSet', 'foul': 'woodError',
      'lose': 'softError',
    }
  ),
  'soft': (
    'Soft',
    {
      'deal': 'softCard', 'board': 'softFlip', 'check': 'softKnock', //
      'bet': 'softChip', 'allIn': 'softChips', 'fold': 'softFold',
      'turn': 'softTurn', 'win': 'softWin', 'over': 'softBell',
      'start': 'softStart', 'bell': 'softBell', 'tick': 'softTick',
      'buy': 'softBuy', 'sell': 'softSell', 'trade': 'softTrade',
      'refused': 'softError',
      'cue': 'softClick', 'break': 'softThud', 'hit': 'softClick', 'hitHard': 'softThud',
      'rail': 'softThud', 'pocket': 'softDrop', 'place': 'softKnock', 'foul': 'softError',
      'lose': 'softError',
    }
  ),
  'retro': (
    'Retro',
    {
      'deal': 'retroCard', 'board': 'retroFlip', 'check': 'retroKnock', //
      'bet': 'retroChip', 'allIn': 'retroChips', 'fold': 'retroFold',
      'turn': 'retroTurn', 'win': 'retroWin', 'over': 'retroBell',
      'start': 'retroStart', 'bell': 'retroBell', 'tick': 'retroTick',
      'buy': 'retroBuy', 'sell': 'retroSell', 'trade': 'retroTrade',
      'refused': 'retroError',
      'cue': 'retroCue', 'break': 'retroThud', 'hit': 'retroClick', 'hitHard': 'retroClick',
      'rail': 'retroThud', 'pocket': 'retroDrop', 'place': 'retroKnock', 'foul': 'retroError',
      'lose': 'retroError',
    }
  ),
  'few': (
    'Only what matters',
    {
      'turn': 'woodTurn', 'win': 'chipsStack', 'bell': 'woodBell', //
      'buy': 'chime', 'sell': 'chipsStack', 'refused': 'woodError',
      'pocket': 'poolPocket', 'foul': 'woodError', 'lose': 'softError',
    }
  ),
};

/// Settings for the sounds of one game: a set, and a choice and a level for
/// every event on top of it.
List<Key> soundKeys(List<SoundEvent> events) => [
      const Key('sound.on', BoolKind(), true, 'Sound', ''),
      const Key('sound.volume', NumKind(0, 1), 0.6, 'Volume', ''),
      Key('sound.set',
          ChoiceKind({for (final e in soundSets.entries) e.key: e.value.$1}),
          'casino', 'Sound set', 'Each sound can still be changed on its own.'),
      for (final e in events) ...[
        Key(
            'sound.${e.id}',
            ChoiceKind({
              'set': 'From the set', 'off': 'Off', //
              for (final s in soundSamples.entries) s.key: s.value.$1,
            }),
            'set', e.label, e.doc, depth: Depth.expert),
        Key('sound.${e.id}Level', const NumKind(0, 2), 1.0,
            '${e.label}, loudness', '1 is normal.', depth: Depth.expert),
      ],
    ];

/// The sample an event plays, or null for silence.
String? sampleFor(Config c, String event) => switch (c['sound.$event']) {
      'off' => null,
      'set' => soundSets[c['sound.set']]!.$2[event],
      final s => s as String,
    };

/// How loud an event plays, from 0 to 1.
double levelForSound(Config c, String event) => c.get<bool>('sound.on')
    ? (c.get<double>('sound.volume') * c.get<double>('sound.${event}Level'))
        .clamp(0, 1)
    : 0;
