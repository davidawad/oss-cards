import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';
import 'package:pool_ai/pool_ai.dart';
import 'package:pool_core/pool_core.dart';

const _adv = Depth.advanced, _exp = Depth.expert;
const poolPort = 47990;

const poolSounds = [
  SoundEvent('cue', 'Cue strikes'),
  SoundEvent('break', 'The break'),
  SoundEvent('hit', 'Ball hits ball'),
  SoundEvent('hitHard', 'Hard hit'),
  SoundEvent('rail', 'Ball hits a cushion'),
  SoundEvent('pocket', 'Ball drops'),
  SoundEvent('place', 'Cue ball placed'),
  SoundEvent('turn', 'Your turn'),
  SoundEvent('foul', 'Foul'),
  SoundEvent('tick', 'Shot clock'),
  SoundEvent('win', 'You win a game'),
  SoundEvent('lose', 'You lose a game'),
];

/// The powerups a player may use, once each a game unless the table says more.
const powerups = {
  'power': ('Power shot', 'A third harder than the hardest stroke.'),
  'spin': ('Extra spin', 'Twice the English: the tip may go right to the edge.'),
  'wide': ('Wide pockets', 'Every pocket a quarter wider, for this shot.'),
  'sight': ('Long sight', 'See where every ball goes, off the cushions too.'),
};

/// Every setting in the pool app. The settings screen, the JSON schema, the
/// API and the MCP tools are all built from this list.
final Schema poolSchema = Schema(
  sections: const {
    'table': 'Table and rules',
    'cpu': 'CPU players',
    'play': 'Playing',
    'look': 'Look',
    'talk': 'Table talk',
    'sound': 'Sound',
    'motion': 'Motion',
    'agents': 'Agents and phones',
  },
  [
    const Key('table.variant',
        ChoiceKind({'eight': 'Eight ball', 'nine': 'Nine ball', 'free': 'Free play'}),
        'eight', 'Game', 'Eight ball: solids against stripes. Nine ball: lowest first. '
            'Free play has no rules.'),
    const Key('table.seats', IntKind(2, 2), 2, 'Players', 'Two.',
        depth: _exp),
    const Key('table.size', ChoiceKind({'7': '7 foot', '8': '8 foot', '9': '9 foot'}),
        '9', 'Table size', 'The length of the table. Nine foot is the pro size.'),
    const Key('table.pockets', NumKind(0.8, 1.5), 1.0, 'Pocket size',
        '1 is a regulation table. Larger forgives more.'),
    const Key('table.callEight', BoolKind(), true, 'Call the eight',
        'The eight has to be sunk in a pocket named beforehand.'),
    const Key('table.hand',
        ChoiceKind({'anywhere': 'Anywhere', 'kitchen': 'Behind the head string'}),
        'anywhere', 'Ball in hand after a foul',
        'Where the cue ball may be put.'),
    const Key('table.eightBreak',
        ChoiceKind({'spot': 'Put it back', 'win': 'Wins'}), 'spot',
        'The eight on the break', 'What happens when the eight drops on the break.',
        depth: _adv),
    const Key('table.breaker',
        ChoiceKind({'alternate': 'Take turns', 'winner': 'Winner', 'loser': 'Loser'}),
        'alternate', 'Who breaks the next game', '', depth: _adv),
    const Key('table.games', IntKind(0, 99), 0, 'Games',
        '0 keeps playing until you leave.'),
    const Key('table.cash', IntKind(0, 1000000), 1000, 'Buy-in',
        'Chips each player begins with. Play money only.'),
    const Key('table.fee', IntKind(0, 100000), 50, 'Stake',
        'What each player puts in for a game. The winner takes both. 0 plays for nothing.'),
    const Key('table.clock', IntKind(0, 300), 0, 'Shot clock',
        'Seconds to take a shot. Running out is a foul. 0 gives you all the time you like.',
        depth: _adv),
    const Key('table.powerups', BoolKind(), false, 'Powerups',
        'Power shot, extra spin, wide pockets and a long sight, a few uses each. '
            'Off keeps the game to pure pool.'),
    const Key('table.powerUses', IntKind(1, 9), 1, 'Uses of each powerup',
        'Per player, per game.', depth: _adv),
    const Key('table.seed', IntKind(0, 1 << 31), 0, 'Rack seed',
        '0 racks unpredictably. Any other number repeats the same racks.',
        depth: _exp),
    levelKey,
    const Key('cpu.aim', NumKind(0, 6), 0.5, 'Aim error',
        'Degrees off, one time in three. 0 never misses a straight shot.'),
    const Key('cpu.power', NumKind(0, 0.5), 0.05, 'Power error',
        'How far off the speed it plays, as a share of the stroke.'),
    const Key('cpu.care', IntKind(1, 60), 40, 'Shots weighed',
        'How many shots it tries out before choosing.', depth: _adv),
    const Key('cpu.position', NumKind(0, 1), 0.7, 'Position play',
        'How much it plays for the shot after.', depth: _adv),
    const Key('cpu.english', NumKind(0, 1), 0.5, 'Use of spin',
        'How freely it uses top, back and side spin.', depth: _adv),
    const Key('cpu.safety', NumKind(0, 1), 0.5, 'Safety play',
        'How readily it plays safe over a hard shot.', depth: _adv),
    const Key('cpu.mistakes', NumKind(0, 1), 0.02, 'Mistakes',
        'Chance of throwing a shot away.'),
    const Key('cpu.seconds', NumKind(0.2, 20), 1.6, 'Thinking time',
        'Seconds a CPU lines up before it shoots.', depth: _adv),
    const Key('play.guide',
        ChoiceKind({'off': 'Off', 'short': 'Short', 'long': 'Long'}), 'short', 'Aiming line',
        'Where the cue ball goes, and the ball it hits. Long shows both after the hit.'),
    const Key('play.hints', BoolKind(), true, 'Hints',
        'A button that shows what a strong player would do.'),
    const Key('play.sensitivity', NumKind(0.2, 3), 1.0, 'Aiming speed',
        'How far the cue turns for each finger movement.'),
    const Key('play.fine', BoolKind(), true, 'Fine aim slider',
        'A slider for turning the cue a hair at a time.'),
    const Key('play.confirm', BoolKind(), false, 'Confirm each shot',
        'A button to press once the aim and power are set.', depth: _adv),
    const Key('play.autoNext', BoolKind(), true, 'Rack the next game by itself', ''),
    ...lookKeys(icon: 'eight'),
    const Key('look.cue', TextKind(maxLength: 400), 'Maple', 'Your cue',
        'A preset name or a code. Easiest to change from the cue shop.'),
    const Key('look.felt', TextKind(maxLength: 400), 'Club green', 'Table',
        'A preset name or a code. Easiest to change from the table shop.'),
    const Key('look.balls', TextKind(maxLength: 400), 'Classic', 'Balls',
        'A preset name or a code.'),
    const Key('look.theirCue', BoolKind(), true, 'Show opponents\' cues',
        'Draws each player\'s cue as they chose it. Off uses yours for everyone.',
        depth: _adv),
    const Key('look.numbers', BoolKind(), true, 'Ball numbers', 'Draws the numbers.', depth: _adv),
    const Key('look.shadows', BoolKind(), true, 'Shadows and shine',
        'Off draws flat balls, which is lighter on a slow phone.', depth: _adv),
    const Key('look.guideColour', TextKind(maxLength: 9), 'theme', 'Aiming line colour',
        'A hex code such as #FFFFFF.', depth: _adv),
    ...talkKeys,
    ...soundKeys(poolSounds),
    ...motionKeys,
    ...peopleKeys,
    ...agentKeys(port: poolPort),
    const Key('agents.hint', BoolKind(), true, 'Agents may ask for hints',
        'Lets joined players ask this device for a strong shot.', depth: _adv),
  ],
  packs: const [
    Pack('casual', 'Casual', 'Roomy pockets, a long aiming line and hints.',
        {'table.pockets': 1.25, 'play.guide': 'long', 'table.callEight': false, 'cpu.level': 'easy'}),
    Pack('bar', 'Bar table', 'Seven foot, wide pockets, ball in hand anywhere.',
        {'table.size': '7', 'table.pockets': 1.12, 'table.callEight': false}),
    Pack('pro', 'Tournament', 'Nine foot, tight pockets, call the eight, no hints.',
        {'table.pockets': 0.92, 'table.callEight': true, 'play.hints': false, 'play.guide': 'off', 'cpu.level': 'hard'}),
    Pack('nine', 'Nine ball', 'Rack the diamond. Lowest ball first.', {'table.variant': 'nine'}),
    Pack('practice', 'Practice', 'No rules, no opponent worth the name, all the time.',
        {'table.variant': 'free', 'table.fee': 0, 'play.guide': 'long'}),
    Pack('powerups', 'Powerups', 'Three uses of every powerup.',
        {'table.powerups': true, 'table.powerUses': 3}),
  ],
);

extension PoolConfig on Config {
  Variant get variant => Variant.values.byName(get('table.variant'));

  TableSpec get spec => TableSpec.feet(int.parse(get<String>('table.size')),
      mouths: get('table.pockets'));

  RuleOptions get rules => RuleOptions(
      callEight: get('table.callEight'),
      handAnywhere: get<String>('table.hand') == 'anywhere',
      eightOnBreak: get('table.eightBreak'));

  /// One CPU's skill: the shared `cpu.*` settings with its own on top.
  Skill skillFor(Map<String, Object?> own) {
    final c = Config(schema, pack: pack, user: {...user, ...own});
    return Skill(
      aim: c.get('cpu.aim'),
      power: c.get('cpu.power'),
      care: c.get('cpu.care'),
      position: c.get('cpu.position'),
      english: c.get('cpu.english'),
      safety: c.get('cpu.safety'),
      mistakes: c.get('cpu.mistakes'),
    );
  }

  double thinkFor(Map<String, Object?> own) =>
      Config(schema, pack: pack, user: {...user, ...own}).get('cpu.seconds');
}
