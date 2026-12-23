import 'dart:async';

import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';
import 'package:test/test.dart';

final schema = Schema(talkKeys, sections: const {'talk': 'Talk'});
const seats = [
  SeatPlan('Dee', SeatKind.human), SeatPlan('Lucky Otis', SeatKind.cpu), //
  SeatPlan('Sly Vera', SeatKind.cpu), SeatPlan('Quiet Milo', SeatKind.cpu),
];

TableTalk talk(int seed, {String level = 'cheeky', double scale = 400}) => TableTalk(
    seed: seed,
    config: () => Config(schema, user: {'talk.level': level}),
    seats: () => seats,
    scale: scale,
    onSaid: () {});

void main() {
  test('every line is short, clean and complete', () {
    for (final lists in [remarks, replies]) {
      for (final e in lists.entries) {
        expect(e.value.any((l) => l.$1 == 0), isTrue, reason: '${e.key} has a friendly line');
        for (final (heat, text) in e.value) {
          expect(heat, inInclusiveRange(0, 2));
          expect(text.length, inInclusiveRange(3, 90), reason: text);
          expect(RegExp(r'\{(?!them\})').hasMatch(text), isFalse, reason: text);
          expect(text, isNot(contains('—')));
        }
        expect(e.value.map((l) => l.$2).toSet(), hasLength(e.value.length));
      }
    }
    // Lines that name someone only sit where there is someone to name.
    for (final e in ['idle', 'fold', 'bigBet', 'allIn', 'win', 'bluff', 'lose', 'badBeat', 'newHand']) {
      expect(remarks[e]!.every((l) => !l.$2.contains('{them}')), isTrue, reason: e);
    }
  });

  test('silence is broken every 10 to 25 seconds, by different players', () async {
    final t = talk(4)..start();
    final clock = Stopwatch()..start();
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    t.stop();
    final real = clock.elapsedMilliseconds * 400 / 1000;
    final first = t.said.length;
    expect(first, greaterThan(real / 45));
    expect(first, lessThan(real / 3));
    expect(t.said.map((r) => r.seat).toSet().length, greaterThan(1));
    expect(t.said.every((r) => r.seat != 0), isTrue);
    for (var i = 1; i < t.said.length; i++) {
      expect(t.said[i].text, isNot(t.said[i - 1].text));
      expect(t.said[i].id, t.said[i - 1].id + 1);
    }
    expect(t.said.any((r) => r.text.contains('Otis') || r.text.contains('Vera') || r.text.contains('Milo')),
        isTrue, reason: 'they answer each other by name');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(t.said.length, first, reason: 'nothing after it stops');
  });

  test('off says nothing, and pausing stops it', () async {
    final off = talk(1, level: 'off')..start();
    final paused = talk(1)..start()..pause(true);
    for (var i = 0; i < 20; i++) {
      off.happened('win', by: 1);
      paused.happened('win', by: 1);
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(off.said, isEmpty);
    expect(paused.said, isEmpty);
    off.stop();
    paused.stop();
  });

  test('people can speak, within reason', () async {
    final t = talk(3, scale: 5)..start();
    expect(t.say(0, '  hi \n\t there  '), isNull);
    expect(t.said.single.text, 'hi there');
    expect(t.say(0, 'again'), 'one thing at a time');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(t.say(0, ' \n '), 'say something first');
    expect(t.say(0, 'x' * 141), contains('140'));
    expect(t.say(9, 'hello'), 'nobody sits there');
    t.stop();
  });

  test('someone called You is spoken to, not named', () async {
    TableTalk you(int seed) => TableTalk(
        seed: seed,
        config: () => Config(schema, user: const {'talk.level': 'savage'}),
        seats: () => const [SeatPlan('You', SeatKind.human), SeatPlan('Otis', SeatKind.cpu)],
        scale: 1000,
        onSaid: () {});
    for (var i = 0; i < 40; i++) {
      final x = you(i)..start();
      x.say(0, i.isEven ? 'nice hand' : 'really?');
      await Future<void>.delayed(const Duration(milliseconds: 12));
      x.stop();
      for (final r in x.said.skip(1)) {
        expect(r.text, isNot(matches(RegExp(r'\bYou\b[.?!]|, You\b|^You,|\{them\}'))));
      }
    }
  });

  test('the level sets how rough it gets', () {
    Set<int> heats(String level) {
      final out = <int>{};
      final all = {
        for (final lists in [remarks, replies])
          for (final e in lists.values) for (final (h, text) in e) text: h
      };
      final t = talk(8, level: level, scale: 100000)..start();
      return (() {
        for (var i = 0; i < 400; i++) {
          t.happened('idle');
        }
        t.stop();
        for (final r in t.said) {
          if (all[r.text] case final h?) out.add(h);
        }
        return out;
      })();
    }

    expect(heats('friendly').difference({0}), isEmpty);
    expect(heats('cheeky').contains(2), isFalse);
    expect(heats('savage').contains(0), isFalse);
  });
}
