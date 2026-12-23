import 'package:game_config/game_config.dart' show Config;
import 'package:material_ui/material_ui.dart';
import 'package:pool_room/pool_room.dart';
import 'package:table_kit/table_kit.dart';

/// The rules of the games on this table, in plain words.
class PoolRulebook extends StatelessWidget {
  const PoolRulebook(this.config, {super.key});
  final Config config;
  @override
  Widget build(BuildContext context) => Rulebook(
        title: 'Rulebook',
        lead: 'Pot your balls, leave your opponent nothing, and sink the last one to win.',
        chapters: [
          const Chapter('Aiming and shooting', [
            Para('Drag anywhere on the table to turn the cue. The line shows where the cue ball goes, the ball '
                'it hits and which way that ball runs. A small ring marks where the cue ball is when it touches.'),
            Para('Pull the bar on the right down to set the power, and let go to shoot. The slider below the table turns '
                'the cue a hair at a time.'),
            Para('The ball at the left is where the tip meets the cue ball. Above the middle is follow: the cue ball runs on '
                'after hitting. Below is draw: it comes back. Left and right is side spin, which bends the way it comes off a cushion.'),
          ]),
          Chapter('Eight ball', [
            const Para('Fifteen balls. One player takes solids, the other stripes, and each has to pot all seven of theirs and then the eight.'),
            Steps([
              ('The break', 'The first player breaks from behind the line. The break is fair if a ball drops or at least four reach a cushion. Balls potted on the break do not give out groups.'),
              ('Choosing', 'On an open table, the first ball legally potted gives that player its group.'),
              ('Each turn', 'Hit one of your own balls first, then either pot a ball or send some ball to a cushion. Pot one of yours without a foul and you shoot again.'),
              ('The eight', 'Once your seven are down, shoot at the eight. ${config.get<bool>('table.callEight') ? 'Name its pocket first: tap the pocket, or the game picks the one it is heading for.' : 'It may go in any pocket.'}'),
              ('Losing', 'Pot the eight early, in the wrong pocket, or while scratching, and you lose.'),
            ]),
          ]),
          const Chapter('Nine ball', [
            Para('Nine balls in a diamond. Always hit the lowest numbered ball on the table first. Any ball you pot counts, and pot the nine on a fair shot, '
                'even as a combination or on the break, to win. A nine potted on a foul goes back on the table.'),
          ]),
          Chapter('Fouls', [
            Para('A foul is the cue ball going in a pocket (a scratch) or off the table, hitting the wrong ball first, hitting nothing, '
                'or no ball reaching a cushion after the first touch when nothing was potted. Running out of time is a foul too, when there is a shot clock.'),
            Para('After a foul the other player has the cue ball in hand: they put it down wherever they like'
                '${config.get<String>('table.hand') == 'kitchen' ? ', behind the head string' : ' on the table'} and shoot from there.'),
          ]),
          const Chapter('Free play', [
            Para('No rules and no winner: rack the balls and knock them about. A scratch puts the cue ball back in your hand.'),
          ]),
          Chapter('Powerups', [
            const Para('When powerups are on, each player may use each of these a few times a game. Pick one before shooting.'),
            for (final e in powerups.entries) Para('${e.value.$1}: ${e.value.$2}'),
          ]),
          const Chapter('Playing for chips', [
            Para('Each game costs both players the stake, and the winner takes it. It is play money and nothing else: it keeps the score and the statistics honest.'),
          ]),
        ],
        note: 'OSS Pool is free software. It is an independent pool game and has nothing to do with any other pool app.',
      );
}
