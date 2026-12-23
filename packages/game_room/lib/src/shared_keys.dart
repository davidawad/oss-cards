import 'package:game_config/game_config.dart';

const _adv = Depth.advanced;

/// Settings every game has. A game adds its own beside them.
List<Key> lookKeys({required String icon}) => [
    const Key('look.theme', TextKind(maxLength: 60), 'night', 'Theme',
        'Colours, table, cards and fonts together.'),
    const Key('look.cards', TextKind(maxLength: 60), 'theme', 'Card faces',
        'Theme uses the deck that belongs to the theme.', depth: _adv),
    const Key('look.back', TextKind(maxLength: 60), 'theme', 'Card back', '',
        depth: _adv),
    const Key('look.accent', TextKind(maxLength: 9), 'theme', 'Accent colour',
        'A hex code such as #E2B867, over any theme.'),
    const Key('look.font', TextKind(maxLength: 60), 'theme', 'Font',
        'For text and numbers.'),
    const Key('look.titles', TextKind(maxLength: 60), 'theme', 'Title font', ''),
    const Key(
        'look.faces',
        ChoiceKind({
          'face': 'People', 'animal': 'Animals', 'robot': 'Robots', //
          'letter': 'Letters', 'mix': 'A mix', 'none': 'None',
        }),
        'face', 'Avatars', 'For players who have not picked their own.'),
    Key('look.icon', const TextKind(maxLength: 60), icon, 'App icon',
        'Icons are built into the app.'),
    const Key('look.fourColour', BoolKind(), false, 'Four-colour deck',
        'Clubs green, diamonds blue.'),
    const Key('look.textSize', NumKind(0.8, 1.5), 1.0, 'Text size',
        '1 is normal. Your device setting still counts.'),
  ];

const List<Key> motionKeys = [
    Key('motion.speed', NumKind(0.25, 20), 1.0, 'Speed',
        'Table animation speed. 2 is twice as fast.'),
    Key('motion.reduced', BoolKind(), false, 'Reduce motion',
        'Cards and chips appear in place.'),
    Key('motion.haptics', BoolKind(), true, 'Vibration', ''),
  ];

/// How good made-up CPUs are. [own] turns generating off.
const cpuLevels = {
  'mixed': 'Mixed', 'easy': 'Easy', 'medium': 'Medium', //
  'hard': 'Hard', 'expert': 'Expert', 'own': 'Custom',
};
const Key levelKey = Key('cpu.level', ChoiceKind(cpuLevels), 'mixed', 'Difficulty',
    'Each CPU gets its own style and habits at this level. Custom uses the '
        'settings below as they are. Anything you set yourself always wins.');

const List<Key> peopleKeys = [
  Key('play.name', TextKind(maxLength: 24), 'You', 'Your name', ''),
  Key('play.bank', BoolKind(), true, 'Keep a balance',
      'Buy-ins come out of your chips and winnings go back in. Play money only.'),
  Key('play.avatar', TextKind(maxLength: 60), '', 'Your avatar',
      'A short code. Easier to change from your chair before a game.',
      depth: Depth.expert),
  Key('play.chip', TextKind(maxLength: 60), '', 'Your chips',
      'A short code. Easier to change from your chair before a game.',
      depth: Depth.expert),
  Key('play.names',
      ChoiceKind({'nick': 'Nicknames', 'first': 'First names', 'plain': 'Player 2'}),
      'nick', 'Made-up names', 'For everyone who has not been named.'),
];

List<Key> agentKeys({required int port}) => [
    const Key('agents.enabled', BoolKind(), false, 'Open the table',
        'Lets phones and agents join over HTTP and MCP.'),
    const Key('agents.lan', BoolKind(), false, 'Allow other devices',
        'Off accepts only this device. On also accepts your Wi-Fi or hotspot.'),
    Key('agents.port', const IntKind(1024, 65535), port, 'Port', '',
        depth: _adv),
    const Key('agents.admin', BoolKind(), false, 'Agents may run the table',
        'Lets the host key change settings and seats over the API.',
        depth: _adv),
  ];
