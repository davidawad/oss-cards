import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';

const _adv = Depth.advanced, _exp = Depth.expert;

Map<String, String> _names<T extends Enum>(List<T> v, String Function(T) f) =>
    {for (final x in v) x.name: f(x)};

const pokerSounds = [
  SoundEvent('turn', 'Your turn'),
  SoundEvent('deal', 'Cards dealt'),
  SoundEvent('board', 'Table cards turned'),
  SoundEvent('check', 'Check'),
  SoundEvent('bet', 'Bet, call or raise'),
  SoundEvent('allIn', 'All in'),
  SoundEvent('fold', 'Fold'),
  SoundEvent('win', 'Someone wins the pot'),
  SoundEvent('over', 'You win, or the game ends'),
];

/// Every setting in the poker app. The settings screen, the JSON schema, the
/// API and the MCP tools are all built from this list.
final Schema pokerSchema = Schema(
  sections: const {
    'table': 'Table',
    'cpu': 'CPU players',
    'study': 'Study',
    'look': 'Look',
    'talk': 'Table talk',
    'sound': 'Sound',
    'motion': 'Motion',
    'play': 'Playing',
    'agents': 'Agents and phones',
  },
  [
    Key('table.variant', ChoiceKind(_names(Variant.values, (v) => v.label)),
        'holdem', 'Game', 'Which poker game is dealt.'),
    Key('table.betting', ChoiceKind(_names(Betting.values, (v) => v.label)),
        'noLimit', 'Betting', 'How much can be bet at once.'),
    const Key('table.seats', IntKind(2, 10), 6, 'Seats',
        'Players at the table. The game may allow fewer.'),
    const Key('table.stack', IntKind(20, 1000000), 1000, 'Buy-in',
        'Chips each player begins with.'),
    const Key('table.smallBlind', IntKind(1, 100000), 5, 'Small blind', ''),
    const Key('table.bigBlind', IntKind(2, 200000), 10, 'Big blind', ''),
    const Key('table.ante', IntKind(0, 100000), 0, 'Ante',
        'Chips everyone posts each hand.', depth: _adv),
    const Key('table.straddle', BoolKind(), false, 'Straddle',
        'The seat after the big blind posts double, with three or more players.',
        depth: _adv),
    const Key('table.raiseCap', IntKind(2, 12), 4, 'Raise cap',
        'Fixed limit only: bets and raises allowed per street.', depth: _exp),
    const Key('table.blindUpHands', IntKind(0, 500), 0, 'Raise blinds every',
        'Hands between blind increases. 0 keeps them level.', depth: _adv),
    const Key('table.blindUpFactor', NumKind(1.1, 4), 1.5, 'Blind increase',
        'How much the blinds grow each time.', depth: _adv),
    const Key('table.rebuy', ChoiceKind({'auto': 'Automatic', 'off': 'Off'}),
        'auto', 'Rebuys',
        'Automatic refills a broke player. Off plays until one is left.'),
    const Key('table.topUp', BoolKind(), false, 'Reset stacks each hand',
        'Every hand starts with full stacks, for clean study.', depth: _adv),
    const Key('table.hands', IntKind(0, 10000), 0, 'Hands to play',
        'The game ends after this many. 0 goes on until you leave.'),
    const Key('table.turnSeconds', IntKind(0, 600), 0, 'Turn clock',
        'Seconds a person or agent has to act. 0 waits forever.', depth: _adv),
    const Key('table.seed', IntKind(0, 1 << 31), 0, 'Shuffle seed',
        '0 shuffles unpredictably. Any other number replays the same deals.',
        depth: _exp),
    levelKey,
    Key('cpu.brain', ChoiceKind(_names(Brain.values, (b) => b.label)), 'odds',
        'Brain', 'How a CPU decides. Each seat can override this.'),
    Key('cpu.algorithm',
        ChoiceKind(_names(Algorithm.values, (a) => a.label)), 'dcfr',
        'Solver algorithm', 'Used by the Solver and Hunter brains.',
        depth: _adv),
    const Key('cpu.looseness', NumKind(0, 1), 0.5, 'Looseness',
        'Character brain: how many hands it plays. 0.5 is neutral.',
        depth: _adv),
    const Key('cpu.aggression', NumKind(0, 1), 0.5, 'Aggression',
        'Character brain: how often it bets and raises.', depth: _adv),
    const Key('cpu.bluffing', NumKind(0, 1), 0.3, 'Bluffing',
        'Character brain: how often weak hands bet.', depth: _adv),
    const Key('cpu.mistakes', NumKind(0, 1), 0.0, 'Mistakes',
        'Chance of a random move instead of the plan.'),
    const Key('cpu.seconds', NumKind(0.1, 60), 2.0, 'Thinking time',
        'Longest a CPU may think about one decision, in seconds.', depth: _adv),
    const Key('cpu.target', NumKind(0.0005, 0.1), 0.01, 'Accuracy',
        'A solving CPU stops at this error, as a share of the pot.',
        depth: _exp),
    const Key('cpu.samples', IntKind(50, 100000), 1500, 'Odds samples',
        'Random deals behind each win-odds estimate.', depth: _exp),
    Key('study.engine', ChoiceKind(_names(Engine.values, (e) => e.label)),
        'auto', 'Method',
        'Automatic solves two-player spots exactly and uses self-play for the rest.'),
    Key('study.algorithm',
        ChoiceKind(_names(Algorithm.values, (a) => a.label)), 'dcfr',
        'Algorithm',
        'For the exact solver. All approach the same answer; speeds differ.'),
    const Key('study.seconds', NumKind(0.2, 600), 8.0, 'Time limit',
        'Longest one study solve may take, in seconds.'),
    const Key('study.target', NumKind(0.0002, 0.1), 0.005, 'Accuracy',
        'Stop at this error, as a share of the pot.', depth: _adv),
    const Key('study.workers', IntKind(1, 32), 4, 'Cores',
        'Processor cores used for studying. On a phone the exact solver always '
            'uses one, which is faster there.', depth: _adv),
    const Key('study.sampleCards', NumKind(0.05, 1), 1.0, 'Cards per round',
        'Share of the next cards each solver round looks at. Lower is quicker '
            'per round and noisier.',
        depth: _exp),
    const Key('study.buckets', IntKind(4, 40), 16, 'Hand detail',
        'How finely self-play and tree search tell hands apart.', depth: _exp),
    const Key('study.exploit', BoolKind(), false, 'Exploit an opponent',
        'Best answer to the habits below instead of balanced play.',
        depth: _adv),
    const Key('study.foldsBy', NumKind(0.1, 5), 1.5, 'They fold',
        'Times as often as a balanced player. 1 is balanced.', depth: _adv),
    const Key('study.callsBy', NumKind(0.1, 5), 1.0, 'They call',
        'Times as often as a balanced player.', depth: _adv),
    const Key('study.raisesBy', NumKind(0.1, 5), 1.0, 'They bet and raise',
        'Times as often as a balanced player.', depth: _adv),
    const Key('study.preflopRaises', NumsKind(0.1, 10), [0.6, 1.0],
        'Raises before the flop', 'As fractions of the pot after calling.',
        depth: _adv),
    const Key('study.bets', NumsKind(0.05, 10), [0.33, 0.75], 'Bet sizes',
        'Flop and river bets to consider, as fractions of the pot.',
        depth: _adv),
    const Key('study.raises', NumsKind(0.05, 10), [0.75], 'Raise sizes',
        'Flop and river raises, as fractions of the pot.', depth: _adv),
    const Key('study.turnBets', NumsKind(0.05, 10), [0.66], 'Turn bet sizes',
        'Each extra size makes turn solves slower.', depth: _adv),
    const Key('study.turnRaises', NumsKind(0.05, 10), <double>[],
        'Turn raise sizes', 'Empty means all-in is the only raise.',
        depth: _adv),
    const Key('study.allIn', BoolKind(), true, 'Consider all-in',
        'The sampling methods skip it when it is over ten times the pot.',
        depth: _adv),
    const Key('study.maxRaises', IntKind(1, 6), 3, 'Bets per street',
        'How many bets and raises the solver explores.', depth: _exp),
    const Key('study.runouts', IntKind(10, 1000), 80, 'Flop runouts',
        'Sampled turn and river pairs behind a flop estimate.', depth: _exp),
    const Key('study.samples', IntKind(100, 200000), 5000, 'Odds samples',
        'Random deals behind each win-odds figure.', depth: _exp),
    const Key('study.alpha', NumKind(0, 5), 1.5, 'DCFR alpha',
        'How fast old positive regrets fade.', depth: _exp),
    const Key('study.beta', NumKind(-5, 5), 0.0, 'DCFR beta',
        'How fast old negative regrets fade.', depth: _exp),
    const Key('study.gamma', NumKind(0, 10), 2.0, 'DCFR gamma',
        'How strongly later iterations dominate the average.', depth: _exp),
    const Key('study.auto', BoolKind(), true, 'Solve in the background',
        'Starts on every turn of yours, so the answer is ready when you ask. '
            'Uses more battery.'),
    const Key(
        'study.opensOn',
        ChoiceKind({
          'auto': 'What fits', 'spot': 'This spot', 'charts': 'Charts', //
          'ranges': 'Ranges', 'hands': 'Hands',
        }),
        'auto', 'Study opens on',
        'What fits shows the answer on your turn and a chart or the hand '
            'rankings otherwise.',
        depth: _adv),
    const Key('study.gridValues', BoolKind(), true, 'Values in the grid',
        'Writes what each choice is worth inside the squares, when the screen '
            'has room.',
        depth: _adv),
    ...lookKeys(icon: 'spade'),
    const Key('look.charts',
        ChoiceKind({'bars': 'Bars', 'ring': 'Ring', 'numbers': 'Numbers'}),
        'bars', 'Strategy chart', 'How action frequencies are drawn.',
        depth: _adv),
    const Key(
        'look.hud',
        ChoiceKind({
          'full': 'Everything', 'simple': 'Just your hand', 'off': 'Off' //
        }),
        'full', 'Table information',
        'Your hand, price and odds above the buttons, and how often each '
            'player plays and raises under their name. Tap a player for more.'),
    const Key('look.chance', BoolKind(), true, 'Your chance to win',
        'Shown on your turn, next to how much is enough to make calling pay. '
            'It goes by how the others have bet.'),
    const Key('look.units', ChoiceKind({'chips': 'Chips', 'bb': 'Big blinds'}),
        'chips', 'Amounts', 'Show amounts as chips or big blinds.'),
    const Key('look.table', TextKind(maxLength: 60), 'theme', 'Table style',
        'Theme uses the table that belongs to the theme.'),
    const Key('look.deck', BoolKind(), true, 'Deck on the table',
        'Shows the cards still to come and the folded ones.'),
    const Key(
        'look.chips',
        ChoiceKind({
          'value': 'Colours by size', 'own': 'Everyone\'s own', //
          'none': 'Numbers only',
        }),
        'value', 'Chips',
        'By size, every chip of one value looks the same, from the small blind '
            'up. Otherwise each player\'s chips are their own design.'),
    const Key('look.mess', NumKind(0, 1), 0.5, 'Untidy chips',
        '0 is neat stacks. Higher leaves them uneven, with chips out of place.'),
    const Key('look.stacks', BoolKind(), true, 'Chips beside players',
        'Shows what everyone has left as stacks of chips.'),
    const Key('look.fade', NumKind(0, 0.8), 0.2, 'Grey out lost cards',
        'How much your own cards darken when you fold or lose.', depth: _adv),
    const Key('look.actions', BoolKind(), true, 'Show each action',
        'A label and a ripple on each player as they act.'),
    const Key('look.feed', BoolKind(), true, 'Say what happens',
        'Each thing the others do slides onto the table, and stays there while '
            'it is your turn.'),
    const Key('motion.celebrate', BoolKind(), true, 'Celebrate the winner',
        'A banner across the table and rays behind whoever won.'),
    const Key('look.chipSize', NumKind(0.6, 1.8), 1.0, 'Chip size', '',
        depth: _adv),
    const Key('look.cardSize', NumKind(0.7, 1.4), 1.0, 'Your cards',
        'Size of the cards in your hand. 1 is normal.', depth: _adv),
    ...talkKeys,
    ...soundKeys(pokerSounds),
    ...motionKeys,
    ...peopleKeys,
    const Key('play.confirmAllIn', BoolKind(), true, 'Confirm all-in', ''),
    const Key('play.autoDeal', BoolKind(), true, 'Deal next hand by itself',
        ''),
    const Key('play.tap', BoolKind(), true, 'Wait for a tap after each hand',
        'The next hand comes when you say so.'),
    const Key('play.handPause', NumKind(0, 30), 4.5, 'Time between hands',
        'Seconds to look at the result before the next deal.', depth: _adv),
    const Key('play.cpuPause', NumKind(0, 10), 0.65, 'CPU pace',
        'Shortest time a CPU takes over a move, in seconds.', depth: _adv),
    const Key('play.quickBets', NumsKind(0.05, 10, maxItems: 5),
        [0.33, 0.5, 0.75, 1.0], 'Quick bets',
        'Bet buttons, as fractions of the pot.', depth: _adv),
    const Key('play.showCpuCards', BoolKind(), false, 'Show every hand',
        'After a hand ends, turn over folded cards too.', depth: _adv),
    ...agentKeys(port: 47970),
    const Key('agents.study', BoolKind(), true, 'Agents may use the solver',
        'Lets joined players ask this device for analysis.', depth: _adv),
  ],
  packs: const [
    Pack('duel', 'Heads-up duel', 'You against one solver.', {
      'table.seats': 2,
      'cpu.level': 'own',
      'cpu.brain': 'solver',
    }),
    Pack('kitchen', 'Kitchen table', 'Loose, friendly and forgiving.', {
      'cpu.brain': 'character',
      'cpu.looseness': 0.75,
      'cpu.mistakes': 0.08,
    }),
    Pack('tournament', 'Tournament', 'Nine seats, rising blinds, no rebuys.', {
      'table.seats': 9,
      'table.rebuy': 'off',
      'table.blindUpHands': 12,
      'table.stack': 1500,
    }),
    Pack('lab', 'Study lab', 'Two players, full stacks, answers on screen.', {
      'table.seats': 2,
      'table.topUp': true,
      'cpu.level': 'own',
      'cpu.brain': 'solver',
      'study.auto': true,
      'study.seconds': 20.0,
    }),
    Pack('gauntlet', 'Gauntlet', 'Six seats, every opponent solving or hunting.', {
      'cpu.level': 'own',
      'cpu.brain': 'hunter',
      'cpu.seconds': 3.0,
    }),
    Pack('turbo', 'Turbo', 'Fast hands, short stacks.', {
      'table.stack': 200,
      'motion.speed': 3.0,
    }),
  ],
);

extension PokerConfig on Config {
  T _enum<T extends Enum>(String key, List<T> values) =>
      values.byName(get<String>(key));

  Variant get variant => _enum('table.variant', Variant.values);
  int get seatCount {
    final n = get<int>('table.seats');
    return n > variant.maxSeats ? variant.maxSeats : n;
  }

  Rules rules({int level = 0}) {
    var factor = 1.0;
    for (var i = 0; i < level; i++) {
      factor *= get<double>('table.blindUpFactor');
    }
    int up(String key) => (get<int>(key) * factor).round();
    final small = up('table.smallBlind'), big = up('table.bigBlind');
    return Rules(
      variant: variant,
      betting: _enum('table.betting', Betting.values),
      smallBlind: small,
      bigBlind: big < small ? small : big,
      ante: up('table.ante'),
      straddle: this['table.straddle'] as bool,
      raiseCap: get('table.raiseCap'),
    );
  }

  StudySettings get study => StudySettings(
        engine: _enum('study.engine', Engine.values),
        algorithm: _enum('study.algorithm', Algorithm.values),
        sampleCards: get('study.sampleCards'),
        buckets: get('study.buckets'),
        exploit: get('study.exploit'),
        tendency: Tendency(
            fold: get('study.foldsBy'),
            call: get('study.callsBy'),
            raise: get('study.raisesBy')),
        preflopRaises: get('study.preflopRaises'),
        discount: Discount(
            alpha: get('study.alpha'),
            beta: get('study.beta'),
            gamma: get('study.gamma')),
        bets: get('study.bets'),
        raises: get('study.raises'),
        turnBets: get('study.turnBets'),
        turnRaises: get('study.turnRaises'),
        allIn: get('study.allIn'),
        maxRaises: get('study.maxRaises'),
        target: get('study.target'),
        seconds: get('study.seconds'),
        workers: get('study.workers'),
        runouts: get('study.runouts'),
        samples: get('study.samples'),
      );

  /// One CPU's dials: the shared `cpu.*` settings with its own on top.
  BrainSettings brainFor(Map<String, Object?> own) {
    final c = Config(schema, pack: pack, user: {...user, ...own});
    final s = c.study;
    return BrainSettings(
      brain: c._enum('cpu.brain', Brain.values),
      looseness: c.get('cpu.looseness'),
      aggression: c.get('cpu.aggression'),
      bluffing: c.get('cpu.bluffing'),
      mistakes: c.get('cpu.mistakes'),
      study: StudySettings(
        algorithm: c._enum('cpu.algorithm', Algorithm.values),
        sampleCards: s.sampleCards,
        buckets: s.buckets,
        preflopRaises: s.preflopRaises,
        discount: s.discount,
        bets: s.bets,
        raises: s.raises,
        turnBets: s.turnBets,
        turnRaises: s.turnRaises,
        allIn: s.allIn,
        maxRaises: s.maxRaises,
        target: c.get('cpu.target'),
        seconds: c.get('cpu.seconds'),
        workers: s.workers,
        runouts: s.runouts,
        samples: c.get('cpu.samples'),
      ),
    );
  }
}
