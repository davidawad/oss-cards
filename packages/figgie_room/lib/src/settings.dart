import 'package:figgie_ai/figgie_ai.dart';
import 'package:figgie_core/figgie_core.dart';
import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';

const _adv = Depth.advanced, _exp = Depth.expert;
const figgiePort = 47980;

const figgieSounds = [
  SoundEvent('start', 'Round starts'),
  SoundEvent('buy', 'You buy'),
  SoundEvent('sell', 'You sell'),
  SoundEvent('trade', 'Others trade'),
  SoundEvent('refused', 'Order refused'),
  SoundEvent('tick', 'Last ten seconds'),
  SoundEvent('bell', 'Round ends'),
  SoundEvent('over', 'You won chips this round'),
];

/// Every setting in the Figgie app. The settings screen, the JSON schema, the
/// API and the MCP tools are all built from this list.
final Schema figgieSchema = Schema(
  sections: const {
    'table': 'Table',
    'cpu': 'CPU traders',
    'study': 'Study',
    'look': 'Look',
    'talk': 'Table talk',
    'sound': 'Sound',
    'motion': 'Motion',
    'play': 'Playing',
    'agents': 'Agents and phones',
  },
  [
    const Key('table.seats', IntKind(4, 5), 4, 'Players', 'Four or five.'),
    const Key('table.seconds', IntKind(20, 1800), 240, 'Round length',
        'Seconds of trading. The official rules say 240; the official FAQ says 120.'),
    const Key('table.play',
        ChoiceKind({'live': 'All at once', 'turns': 'Taking turns'}), 'live',
        'Trading',
        'Taking turns gives each player in order as many quotes as they like and '
            'one trade. There is no clock.'),
    const Key('table.laps', IntKind(2, 50), 8, 'Times round the table',
        'Taking turns only. The round also ends when everyone passes.'),
    const Key('table.turnSeconds', IntKind(0, 300), 0, 'Turn clock',
        'Taking turns only: seconds a person has. 0 waits forever.',
        depth: _adv),
    const Key('table.cash', IntKind(50, 100000), 350, 'Buy-in',
        'Chips each player begins with.'),
    const Key('table.pot', IntKind(40, 50000), 200, 'Pot',
        'Shared out each round. Each player antes an equal part of it.'),
    const Key('table.cardPay', IntKind(1, 5000), 10, 'Pay per goal card',
        'The rest of the pot goes to whoever holds the most.', depth: _adv),
    const Key('table.money',
        ChoiceKind({'carry': 'Carry over', 'reset': 'Start fresh'}), 'carry',
        'Chips between rounds',
        'Carrying over tops up anyone who cannot cover the ante.',
        depth: _adv),
    const Key('table.rounds', IntKind(0, 100), 0, 'Rounds',
        '0 keeps going until you leave.', depth: _adv),
    const Key('table.break', IntKind(2, 120), 12, 'Pause between rounds',
        'Seconds to look at the result.', depth: _adv),
    const Key('table.maxPrice', IntKind(20, 100000), 999, 'Highest price',
        'A guard against slips. The official rules have no limit.',
        depth: _exp),
    const Key('table.seed', IntKind(0, 1 << 31), 0, 'Shuffle seed',
        '0 shuffles unpredictably. Any other number repeats the same deals.',
        depth: _exp),
    levelKey,
    Key('cpu.trader',
        ChoiceKind({for (final t in Trader.values) t.name: t.label}), 'reader',
        'Style', 'How a CPU trades. Each seat can differ.'),
    const Key('cpu.reaction', NumKind(0.2, 30), 2.2, 'Reaction time',
        'Average seconds between a CPU\'s decisions. Higher is easier.'),
    const Key('cpu.boldness', NumKind(0, 1), 0.5, 'Boldness',
        '0.5 trusts its values. More pays up, less holds back.', depth: _adv),
    const Key('cpu.mistakes', NumKind(0, 1), 0.0, 'Mistakes',
        'Chance of a random order instead of the plan.'),
    const Key('cpu.edge', NumKind(0, 20), 1.0, 'Profit wanted',
        'Chips of profit before it takes a price.', depth: _adv),
    const Key('cpu.spread', NumKind(0, 20), 3.0, 'Quote gap',
        'Chips between what it bids and what it asks.', depth: _adv),
    const Key('cpu.quotes', IntKind(1, 4), 1, 'Quotes at once',
        'Most bids, and most offers, a CPU keeps standing. Higher lets one '
            'player make the whole market.',
        depth: _adv),
    const Key('cpu.trust', NumKind(0, 1), 0.6, 'Trust in prices',
        'Table reader: how far other players\' prices move its odds.',
        depth: _exp),
    const Key('cpu.growth', NumKind(1.01, 3), 1.3, 'Majority growth',
        'Fundamentalist: each card towards a majority is worth this much more.',
        depth: _exp),
    const Key('cpu.memory', IntKind(1, 50), 4, 'Quotes remembered',
        'Copycat: how many recent quotes it averages.', depth: _exp),
    const Key('study.auto', BoolKind(), false, 'Show odds while trading',
        'Puts each suit\'s exact chance of being the goal on the market.'),
    ...lookKeys(icon: 'suits'),
    const Key(
        'look.market',
        ChoiceKind({'spread': 'Spread', 'tiles': 'Tiles', 'buttons': 'Buttons'}),
        'spread', 'Market',
        'Spread shows bid, gap and ask on a shared scale. Tiles is two by two. '
            'Buttons is one wide row per suit.'),
    const Key('look.ticker', BoolKind(), true, 'Price ticker',
        'Prices running along under the clock.'),
    const Key('look.nets', BoolKind(), true, 'Cards gained and lost',
        'Under each player: how each suit has changed since the deal.'),
    ...talkKeys,
    ...soundKeys(figgieSounds),
    ...motionKeys,
    ...peopleKeys,
    const Key('play.autoDeal', BoolKind(), true, 'Start next round by itself',
        ''),
    const Key('play.price', IntKind(1, 999), 5, 'First price',
        'What the price dial starts on.', depth: _adv),
    ...agentKeys(port: figgiePort),
    const Key('agents.study', BoolKind(), true, 'Agents may see exact odds',
        'Lets joined players ask this device to count cards.', depth: _adv),
  ],
  packs: const [
    Pack('blitz', 'Blitz', 'One-minute rounds and quick traders.',
        {'table.seconds': 60, 'cpu.reaction': 1.0, 'table.break': 6}),
    Pack('learn', 'Learning', 'Slow, forgiving, with the odds on show.', {
      'table.seconds': 600,
      'cpu.reaction': 6.0,
      'cpu.mistakes': 0.15,
      'study.auto': true,
    }),
    Pack('five', 'Five players', 'Eight cards each and a 40 chip ante.',
        {'table.seats': 5}),
    Pack('sharks', 'Sharks', 'Fast card counters that want every chip.', {
      'cpu.level': 'own',
      'cpu.trader': 'counter',
      'cpu.reaction': 0.9,
      'cpu.spread': 2.0,
    }),
  ],
);

extension FiggieConfig on Config {
  int get seatCount => get('table.seats');
  RoundRules get rules => RoundRules(
        players: seatCount,
        pot: get('table.pot'),
        cardPay: get('table.cardPay'),
        maxPrice: get('table.maxPrice'),
      );

  /// One CPU's dials: the shared `cpu.*` settings with its own on top.
  TraderSettings traderFor(Map<String, Object?> own) {
    final c = _with(own);
    return TraderSettings(
      trader: Trader.values.byName(c.get('cpu.trader')),
      edge: c.get('cpu.edge'),
      spread: c.get('cpu.spread'),
      boldness: c.get('cpu.boldness'),
      trust: c.get('cpu.trust'),
      growth: c.get('cpu.growth'),
      memory: c.get('cpu.memory'),
      mistakes: c.get('cpu.mistakes'),
      quotes: c.get('cpu.quotes'),
    );
  }

  double reactionFor(Map<String, Object?> own) =>
      _with(own).get('cpu.reaction');
  Config _with(Map<String, Object?> own) =>
      Config(schema, pack: pack, user: {...user, ...own});
}
