import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:cardroom_poker/app.dart';
import 'package:cardroom_poker/main.dart';
import 'package:cardroom_poker/pages/home_page.dart';
import 'package:cardroom_poker/pages/hud.dart';
import 'package:cardroom_poker/pages/review.dart';
import 'package:cardroom_poker/pages/moments.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poker_ai/poker_ai.dart';
import 'package:poker_core/poker_core.dart';
import 'package:poker_room/poker_room.dart' hide Table;
import 'package:table_kit/table_kit.dart';

/// Set SHOTS=dir to write each screen as a PNG.
final shots = Platform.environment['SHOTS'];

Future<void> fonts() async {
  for (final (family, file) in [
    ('Manrope', 'Manrope.ttf'),
    ('Fraunces', 'Fraunces.ttf'),
    ('Plex Mono', 'IBMPlexMono-Medium.ttf'),
    ('Nunito', 'Nunito.ttf'), ('Space Grotesk', 'SpaceGrotesk.ttf'), //
    ('Atkinson', 'Atkinson.ttf'), ('Lora', 'Lora.ttf'),
    ('Bitter', 'Bitter.ttf'), ('Playfair', 'PlayfairDisplay.ttf'),
  ]) {
    await (FontLoader('packages/table_kit/$family')..addFont(rootBundle.load('packages/table_kit/assets/fonts/$file')))
        .load();
  }
  await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
      .load();
}

void main() {
  Future<void> shoot(WidgetTester t, String name) async {
    expect(t.takeException(), isNull, reason: name);
    if (shots == null) return;
    final box = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('shot')));
    await t.runAsync(() async {
      final image = await box.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<App> boot(WidgetTester t, Map<String, Object?> settings,
      {Size size = const Size(412, 892)}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final app = App(null);
    await t.runAsync(() async {
      await fonts();
      await app.load();
    });
    app.toured = true;
    for (final e in {
      'motion.speed': 20.0,
      'motion.reduced': true,
      'table.seed': 11,
      'study.seconds': 1.0,
      'study.workers': 1,
      'cpu.samples': 100,
      'cpu.level': 'own',
      'play.tap': false,
      'study.auto': false,
      'talk.level': 'off',
      'play.confirmAllIn': false,
      ...settings,
    }.entries) {
      app.set(e.key, e.value);
    }
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'), child: CardroomApp(app)));
    await t.pump(const Duration(seconds: 2));
    return app;
  }

  Future<void> until(WidgetTester t, bool Function() ready) async {
    for (var i = 0; i < 400 && !ready(); i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 25));
    }
    if (!ready()) {
      final shown = [
        for (final e in find.byType(Text).evaluate()) (e.widget as Text).data
      ];
      fail('never ready; on screen: $shown');
    }
    await t.pump(const Duration(milliseconds: 600));
  }

  /// Starts a game and calls down until [street] on this player's turn.
  Future<void> deal(WidgetTester t, App app, Street street) async {
    await t.tap(find.text('Play'));
    await until(t, () => find.text('Deal').evaluate().isNotEmpty);
    await t.tap(find.text('Deal'));
    await until(t, () => find.byTooltip('Pause').evaluate().isNotEmpty);
    final link = app.game!.link;
    for (var k = 0; k < 60; k++) {
      await until(t, () => link.state!.myTurn);
      if (link.state!.view!.street == street) return;
      final l = link.state!.view!.legal!;
      await t.runAsync(() => link.act(l.coerce(const Act.call())));
      await t.pump(const Duration(milliseconds: 50));
    }
    fail('never reached $street');
  }

  for (final theme in ['night', 'paper', 'felt', 'dusk', 'mono']) {
    testWidgets('home and table in $theme', (t) async {
      final app = await boot(t, {'look.theme': theme});
      await shoot(t, 'home-$theme');
      await deal(t, app, Street.flop);
      await shoot(t, 'table-$theme');
      await t.runAsync(app.end);
    });
  }

  testWidgets('raise controls and the solver answer', (t) async {
    final app = await boot(
        t, {'table.seats': 2, 'cpu.brain': 'station', 'look.units': 'bb'});
    await deal(t, app, Street.river);
    await t.tap(find.widgetWithText(
        Pill, app.game!.link.state!.view!.currentBet == 0 ? 'Bet' : 'Raise to'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(Slider), findsOneWidget);
    await shoot(t, 'raise');
    await t.tap(find.byTooltip('Study this decision'));
    await t.pump(const Duration(milliseconds: 500));
    await until(
        t, () => find.text('Other methods').evaluate().isNotEmpty);
    await shoot(t, 'study');
    await t.tap(find.text('Other methods'));
    await t.pump(const Duration(milliseconds: 300));
    await t.drag(find.byType(ListView).last, const Offset(0, -500));
    await t.pump(const Duration(milliseconds: 500));
    await shoot(t, 'ranges');
    await t.runAsync(app.end);
  });

  testWidgets('ten seats fit a small phone', (t) async {
    final app = await boot(t, {'table.seats': 10},
        size: const Size(360, 640));
    await deal(t, app, Street.preflop);
    await shoot(t, 'ten-small');
    await t.runAsync(app.end);
  });

  testWidgets('every method answers a three-way flop', (t) async {
    final app = await boot(t, {'table.seats': 3, 'cpu.brain': 'station'});
    await deal(t, app, Street.flop);
    await t.tap(find.byTooltip('Study this decision'));
    await t.pump(const Duration(milliseconds: 500));
    Finder more() => find.text('Other methods');
    await until(t, () => more().evaluate().isNotEmpty);
    await t.tap(more());
    await t.pump(const Duration(milliseconds: 300));
    for (final how in Engine.values) {
      final tag = find.widgetWithText(Tag, how.label);
      // The exact solver is only offered once two players are left.
      if (tag.evaluate().isEmpty) continue;
      await t.ensureVisible(tag);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(tag);
      await t.pump();
      t.widget<ListView>(find.byType(ListView).last).controller!.jumpTo(0);
      await t.pump();
      if (find.text('Solving').evaluate().isNotEmpty) {
        expect(tag, findsOneWidget,
            reason: 'methods stay on screen while working');
      }
      await until(t, () => find.text('Your win odds').evaluate().isNotEmpty);
      await shoot(t, 'method-${how.name}');
    }
    await t.runAsync(app.end);
  });

  for (final n in [2, 3, 4, 5, 6, 7, 8, 9]) {
    testWidgets('$n seats', (t) async {
      final app = await boot(t, {'table.seats': n});
      await deal(t, app, Street.flop);
      await shoot(t, 'seats-$n');
      // The action lines keep clear of every avatar and stay readable.
      final feed = t.getRect(find.byType(ActionFeed));
      expect(feed.width, greaterThan(110));
      for (final e in find.byType(Avatar).evaluate()) {
        final r = t.getRect(find.byElementPredicate((x) => x == e));
        expect(feed.overlaps(r), isFalse, reason: '$feed over $r');
      }
      await t.runAsync(app.end);
    });
  }

  testWidgets('omaha on a tablet', (t) async {
    final app = await boot(t, {'table.variant': 'omaha', 'table.betting': 'potLimit'},
        size: const Size(1100, 800));
    await deal(t, app, Street.flop);
    await shoot(t, 'omaha-tablet');
    await t.runAsync(app.end);
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
  }

  testWidgets('lobby: rules, chairs, players and settings', (t) async {
    final app = await boot(t, {'agents.port': 47991, 'cpu.level': 'mixed'});
    await t.tap(find.text('Play'));
    await until(t, () => find.text('Who is playing').evaluate().isNotEmpty);
    await shoot(t, 'lobby');
    expect(app.game!.table!.started, isFalse);

    await t.tap(find.text('Change'));
    await settle(t);
    await shoot(t, 'setup');
    await t.tapAt(const Offset(200, 20));
    await settle(t);

    Future<void> show(Finder f) async {
      await t.scrollUntilVisible(f, 120, scrollable: find.byType(Scrollable).first);
      await settle(t);
    }

    await show(find.text(app.nameOf(1)));
    await t.tap(find.text(app.nameOf(1)));
    await settle(t);
    await shoot(t, 'chair');
    await t.tap(find.text('Chips'));
    await settle(t);
    await shoot(t, 'chip-editor');
    await t.tap(find.text('Wedges'));
    await settle(t);
    expect(app.chairs[1]!.chip, startsWith('wedges.'));
    await t.tapAt(const Offset(200, 20));
    await settle(t);
    await t.tap(find.text('Avatar'));
    await settle(t);
    await t.tap(find.text('Animal'));
    await settle(t);
    await shoot(t, 'avatar-editor');
    expect(app.chairs[1]!.avatar, startsWith('animal.'));
    await t.tapAt(const Offset(200, 20));
    await settle(t);
    await t.enterText(find.byType(TextField), 'Grandpa');
    await show(find.text('Solver').first);
    await t.tap(find.text('Solver').first);
    await settle(t);
    expect(app.chairs[1]!.settings['cpu.brain'], 'solver');
    expect(app.config['cpu.brain'], 'odds');
    await t.tap(find.byTooltip('Back'));
    await settle(t);
    expect(find.text('Grandpa'), findsOneWidget);
    expect(find.text('Custom CPU. Solver'), findsOneWidget);
    final sat = app.game!.table!.planOf(1)!;
    expect(sat.name, 'Grandpa');
    expect(sat.chip, app.chairs[1]!.chip);
    expect(sat.settings['cpu.brain'], 'solver');

    // Difficulty and shuffling change the made-up players, not the named one.
    final before = [for (var i = 2; i < 6; i++) app.nameOf(i)];
    app.shuffleCrew();
    await settle(t);
    expect([for (var i = 2; i < 6; i++) app.nameOf(i)], isNot(before));
    expect(app.nameOf(1), 'Grandpa');
    app.set('cpu.level', 'expert');
    for (var i = 2; i < 6; i++) {
      expect(const ['selfPlay', 'solver', 'hunter'],
          contains(app.game!.table!.planOf(i)!.settings['cpu.brain']));
    }
    app.set('cpu.brain', 'station');
    expect(app.config.brainFor(app.cpuSettings(3)).brain, Brain.station,
        reason: 'a setting made by hand beats the made-up one');
    app.reset('cpu.brain');
    await settle(t);
    await show(find.byTooltip('Remove ${app.nameOf(2)}'));
    await t.tap(find.byTooltip('Remove ${app.nameOf(2)}'));
    await settle(t);
    expect(app.seatCount, 5);
    expect(app.game!.table!.chairs, 5);
    await t.runAsync(app.end);

    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'), child: CardroomApp(app)));
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    await shoot(t, 'settings');
    await t.enterText(find.byType(TextField), 'gamma');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('DCFR gamma'), findsOneWidget);
  });

  testWidgets('a friend joins from the lobby and keeps the chair', (t) async {
    HttpOverrides.global = null; // This test really uses the network.
    final app = await boot(t, {'table.seats': 3, 'agents.port': 47992});
    await t.tap(find.text('Play'));
    await until(t, () => find.text('Who is playing').evaluate().isNotEmpty);
    await t.runAsync(() async {
      app.setChair(1, const Chair(kind: ChairKind.open));
      app.set('agents.lan', false);
    });
    await until(t, () => app.game!.doors.open);
    await settle(t);
    expect(find.text('Open chair'), findsOneWidget);
    final code = app.game!.doors.actions!.code;
    late RemoteLink guest;
    await t.runAsync(() async =>
        guest = await RemoteLink.join('127.0.0.1:47992', code, 'Sam'));
    await until(t, () => find.text('Sam').evaluate().isNotEmpty);
    await shoot(t, 'lobby-guest');
    expect(guest.state!.phase, Phase.waiting);
    // Changing the rules leaves the guest where they sat.
    await t.runAsync(() async => app.set('table.stack', 500));
    expect(app.game!.table!.planOf(1)!.name, 'Sam');
    await t.tap(find.text('Deal'));
    await until(t, () => guest.state!.view != null);
    expect(guest.state!.me, 1);
    await t.runAsync(() async {
      await guest.leave();
      await app.end();
    });
  });

  testWidgets('pause stops the table at once and resumes it', (t) async {
    final app = await boot(t, {'table.seats': 3});
    await deal(t, app, Street.preflop);
    final link = app.game!.link, table = app.game!.table!;
    await t.tap(find.byTooltip('Pause'));
    await settle(t);
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Fold'), findsNothing);
    await shoot(t, 'paused');
    expect(() => table.act(0, const Act.fold()),
        throwsA(predicate((e) => '$e'.contains('paused'))));
    await t.tap(find.text('Resume'));
    await settle(t);
    // Resuming mid-hand, then pausing while the CPUs have the move.
    await t.runAsync(() => link.act(const Act.fold()));
    table.pause(true);
    final hand = link.state!.handNumber;
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
    expect(link.state!.handNumber, hand);
    final still = link.state!.version;
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
    expect(link.state!.version, still);
    table.pause(false);
    await until(t, () => link.state!.handNumber > hand);
    await t.runAsync(app.end);
  });

  testWidgets('buy in, play, cash out and see the result', (t) async {
    final app = await boot(t, {
      'table.seats': 2, 'table.hands': 3, 'cpu.brain': 'station', //
      'table.stack': 500,
    });
    final book = app.store.ledger;
    expect(book.balance, 10000);
    await deal(t, app, Street.preflop);
    expect(book.balance, 9500);
    final link = app.game!.link;
    while (link.state!.phase != Phase.finished) {
      await until(
          t, () => link.state!.myTurn || link.state!.phase == Phase.finished);
      if (!link.state!.myTurn) break;
      await t.runAsync(
          () => link.act(link.state!.view!.legal!.coerce(const Act.call())));
    }
    final chips = link.state!.seats[0]!.stack;
    await settle(t);
    await t.tap(find.text('See how you did'));
    await settle(t);
    await shoot(t, 'summary');
    expect(find.text('You left the table'), findsOneWidget);
    final plays = book.playsOf(book.sessions.last.id);
    expect(plays, hasLength(3));
    expect(plays.fold<int>(0, (a, p) => a + p.net), chips - 500);
    expect(book.balance, 9500 + chips);
    await t.tap(find.byType(Pill).last);
    await settle(t);
    await t.tap(find.text(commas(book.balance)));
    await settle(t);
    await shoot(t, 'results');
    await t.tap(find.byTooltip('Back'));
    await settle(t);

    // Too poor to sit down: the lobby says so and helps.
    app.set('table.stack', 50000);
    await t.tap(find.text('Play'));
    await until(t,
        () => find.textContaining('short of the buy-in').evaluate().isNotEmpty);
    for (var i = 0; i < 5; i++) {
      await t.tap(find.text('Add 10,000'));
      await settle(t);
    }
    expect(find.textContaining('short of the buy-in'), findsNothing);
    await t.runAsync(app.end);
  });

  testWidgets('rule presets: save, switch, share and delete', (t) async {
    final app = await boot(t, {
      'table.stack': 700, 'table.ante': 2, 'cpu.level': 'hard', 'play.name': 'Dee' //
    });
    app.reset('table.seed');
    app.reset('cpu.samples');
    await t.tap(find.text('Play'));
    await until(t, () => find.text('Who is playing').evaluate().isNotEmpty);
    await t.tap(find.text('Save these'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'Friday night');
    await t.tap(find.text('Save'));
    await settle(t);
    expect(find.text('Save these'), findsNothing);
    expect(app.isOn(app.presets.single), isTrue);
    await shoot(t, 'preset-saved');

    // A built-in one starts clean, and leaves everything but the rules alone.
    await t.ensureVisible(find.text('Turbo'));
    await t.tap(find.text('Turbo'));
    await settle(t);
    expect(app.config['table.stack'], 200);
    expect(app.config['table.ante'], 0);
    expect(app.config['cpu.level'], 'mixed');
    expect(app.config['play.name'], 'Dee');
    await t.ensureVisible(find.text('Friday night'));
    await t.tap(find.text('Friday night'));
    await settle(t);
    expect(app.config['table.stack'], 700);
    expect(app.config['table.ante'], 2);
    expect(app.config['cpu.level'], 'hard');
    expect(app.game!.table!.config['table.stack'], 700);

    // It survives a restart, and travels as text.
    final saved = jsonDecode(app.export()) as Map;
    final again = [for (final p in saved['presets'] as List) Preset.read(app.schema, p)!];
    expect(again.single.values, app.presets.single.values);
    final text = jsonEncode(app.presets.single.toJson());
    app.dropPreset(app.presets.single);
    expect(app.presets, isEmpty);
    app.useReady('rules', '');
    expect(app.addPreset(text, 'rules').name, 'Friday night');
    expect(app.config['table.stack'], 700);
    // A shared preset cannot reach outside the rules.
    final sly = app.addPreset(
        '{"preset":"rules","name":"x","values":{"agents.admin":true,'
        '"table.stack":-5,"table.ante":7}}', 'rules');
    expect(sly.values, {'table.ante': 7});
    expect(() => app.addPreset('{"a":1}', 'rules'), throwsFormatException);
    await t.runAsync(app.end);
  });

  testWidgets('sounds: play, change one, change them all', (t) async {
    final app = await boot(t, {'table.seats': 2, 'cpu.brain': 'station'});
    app.sounds.heard.clear();
    await deal(t, app, Street.flop);
    expect(app.sounds.heard,
        containsAll(['cardSlide', 'woodTurn', 'chipsToss', 'cardPlace']));
    await t.runAsync(app.end);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: ShellApp(app, title: 't', home: SoundsPage(app))));
    await settle(t);
    await shoot(t, 'sounds');
    await t.tap(find.text('Retro'));
    await settle(t);
    await t.tap(find.text('Fold'));
    await settle(t);
    await shoot(t, 'sound-choice');
    await t.tap(find.text('Glass'));
    await settle(t);
    expect(app.sounds.heard.last, 'glass');
    expect(sampleFor(app.config, 'fold'), 'glass');
    expect(sampleFor(app.config, 'turn'), 'retroTurn');
    app.set('sound.fold', 'off');
    app.set('sound.checkLevel', 0.5);
    app.sounds.heard.clear();
    app.sounds.play('fold');
    expect(app.sounds.heard, isEmpty);
    expect(levelForSound(app.config, 'check'),
        closeTo(app.config.get<double>('sound.volume') / 2, 1e-9));
    app.set('sound.on', false);
    app.sounds.play('turn');
    expect(app.sounds.heard, isEmpty);
    // Every sound that can be chosen is really there.
    for (final e in soundSamples.entries) {
      for (var i = 1; i <= e.value.$2; i++) {
        final f = File('../../packages/table_sound/assets/${e.key}-$i.wav');
        expect(f.existsSync(), isTrue, reason: f.path);
      }
    }
    for (final set in soundSets.values) {
      expect(soundSamples.keys, containsAll(set.$2.values.toSet()));
    }
  });

  testWidgets('look back: pause, choose a hand, step through it', (t) async {
    final app = await boot(t, {
      'table.seats': 3, 'cpu.brain': 'station', 'play.handPause': 0.0 //
    });
    await deal(t, app, Street.preflop);
    final link = app.game!.link, table = app.game!.table!;
    while (link.state!.handNumber < 8) {
      await until(t, () => link.state!.myTurn);
      await t.runAsync(() =>
          link.act(link.state!.view!.legal!.coerce(const Act.call())));
      await t.pump(const Duration(milliseconds: 30));
    }
    await until(t, () => link.state!.myTurn);
    await shoot(t, 'hud');
    expect(find.text('in the pot'), findsOneWidget);
    // Enough hands seen for the numbers under each name.
    expect(find.textContaining(' / ').evaluate().length, greaterThan(2));
    await t.tap(find.textContaining(app.nameOf(1).split(' ').last).first);
    await settle(t);
    expect(find.text('Goes to showdown'), findsOneWidget);
    await shoot(t, 'player');
    await t.tapAt(const Offset(200, 10));
    await settle(t);

    await t.tap(find.byTooltip('Pause'));
    await settle(t);
    await t.tap(find.text('Look back'));
    await settle(t);
    await shoot(t, 'past-hands');
    await t.tap(find.text('Still being played'));
    await settle(t);
    expect(find.textContaining('Looking back at hand'), findsOneWidget);
    await t.tap(find.byTooltip('Earlier hand'));
    await settle(t);
    final n = link.state!.handNumber - 1;
    expect(find.text('Looking back at hand $n'), findsOneWidget);
    expect(find.text('Cards dealt, blinds in'), findsOneWidget);
    expect(t.widget<IconButton>(find.ancestor(
            of: find.byTooltip('Back one step'), matching: find.byType(IconButton)).first)
        .onPressed, isNull);
    // Play it to the end by itself.
    await t.tap(find.byTooltip('Play the hand'));
    for (var k = 0; k < 60; k++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    await settle(t);
    expect(find.textContaining('wins').evaluate().isNotEmpty ||
        find.textContaining('win ').evaluate().isNotEmpty, isTrue);
    await shoot(t, 'review-end');
    await t.tap(find.byTooltip('Back one step'));
    await settle(t);
    await shoot(t, 'review');
    expect(table.paused, isTrue);
    expect(link.state!.handNumber, n + 1, reason: 'the live hand has not moved');
    await t.tap(find.text('Done'));
    await settle(t);
    await t.tap(find.text('Resume'));
    await until(t, () => link.state!.myTurn && find.text('Fold').evaluate().isNotEmpty
        || find.text('Check').evaluate().isNotEmpty);
    await t.runAsync(app.end);
  });

  testWidgets('a showdown names the winner and shows the five cards', (t) async {
    final app = await boot(t, {
      'table.seats': 3, 'cpu.brain': 'station', 'play.autoDeal': false, //
      'table.seed': 21,
    });
    await deal(t, app, Street.river);
    final link = app.game!.link;
    while (!link.state!.settled) {
      await t.runAsync(() async {
        if (link.state!.myTurn) {
          await link.act(link.state!.view!.legal!.coerce(const Act.call()));
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await t.pump(const Duration(milliseconds: 20));
    }
    await settle(t);
    final v = link.state!.view!;
    final w = v.payouts.indexWhere((p) => p > 0);
    final five = bestFive(v.rules.variant, v.seats[w].hole!, v.board);
    final strip = find.byType(WinnerStrip);
    expect(strip, findsOneWidget);
    expect({
      for (final e in find.descendant(of: strip, matching: find.byType(PlayingCard)).evaluate())
        (e.widget as PlayingCard).card
    }, five.toSet());
    expect(find.text(describeHand(strengthOf(v.rules.variant, v.seats[w].hole!, v.board))),
        findsWidgets);
    // Exactly the five are lifted: on the table and in the winner's hand.
    final lifted = [
      for (final e in find.byType(Winning).evaluate()) if ((e.widget as Winning).on) e
    ];
    expect(lifted.length, greaterThanOrEqualTo(5));
    await shoot(t, 'winner');
    await t.runAsync(app.end);
  });

  testWidgets('rulebook follows the table', (t) async {
    final app = await boot(t, {'table.smallBlind': 25, 'table.bigBlind': 50});
    await deal(t, app, Street.preflop);
    await t.tap(find.byTooltip('Table menu'));
    await settle(t);
    await shoot(t, 'menu');
    await t.tap(find.text('Rulebook'));
    await settle(t);
    expect(find.text('25 and 50'), findsOneWidget);
    await shoot(t, 'rulebook');
    await t.ensureVisible(find.widgetWithText(Tag, 'Hands'));
    await settle(t);
    await t.tap(find.widgetWithText(Tag, 'Hands'));
    await settle(t);
    await shoot(t, 'rulebook-hands');
    expect(t.widget<Tag>(find.widgetWithText(Tag, 'Hands')).on, isTrue);
    await t.runAsync(app.end);
  });

  for (final v in Variant.values) {
    testWidgets('rulebook for ${v.name} on a wide window', (t) async {
      await boot(t, {'table.variant': v.name, 'table.betting':
          v.exactlyTwo ? 'potLimit' : 'fixedLimit', 'table.seats': 4},
          size: const Size(1200, 860));
      await t.tap(find.text('Rulebook'));
      await settle(t);
      await shoot(t, 'rulebook-${v.name}');
    });
  }

  testWidgets('accent, fonts and table styles over any theme', (t) async {
    final app = await boot(t, {}, size: const Size(412, 1500));
    await t.tap(find.byTooltip('Themes'));
    await settle(t);
    await t.tap(find.bySemanticsLabel('Accent #4F8CFF'));
    await t.tap(find.text('Space Grotesk').first);
    await t.tap(find.text('Playfair').last);
    await t.tap(find.text('Wooden rim'));
    await settle(t);
    expect(hexOf(app.skin.accent), '#4F8CFF');
    expect(hexOf(app.skin.color('win')), '#4F8CFF', reason: 'Night wins in its accent');
    expect(app.skin.font, endsWith('Space Grotesk'));
    expect(app.skin.display, endsWith('Playfair'));
    expect(app.skin.table, 'wood');
    await shoot(t, 'looks');
    app.set('look.theme', 'dusk');
    expect(hexOf(app.skin.accent), '#4F8CFF', reason: 'it stays when the theme changes');
    for (final hex in ['#FFFF00', '#000080', '#777777', '#FF3B30']) {
      app.set('look.accent', hex);
      expect(contrast(app.skin.onAccent, app.skin.accent), greaterThan(4.4), reason: hex);
    }
    app.set('look.accent', 'nonsense');
    expect(app.skin.accent, app.skins['dusk']!.accent);
    // Copying the theme in use keeps the changes made on top of it.
    app.set('look.accent', '#22B8CF');
    app.copySkin('dusk');
    expect(app.config['look.accent'], 'theme');
    expect(hexOf(app.skin.accent), '#22B8CF');
    expect(app.skin.table, 'wood');
  });

  for (final style in ['rail', 'wood', 'rounded']) {
    testWidgets('table with a $style', (t) async {
      final app = await boot(t, {
        'look.table': style, 'table.seats': style == 'wood' ? 9 : 6, //
        if (style == 'rail') 'look.theme': 'felt',
      }, size: style == 'wood' ? const Size(1180, 820) : const Size(412, 892));
      await deal(t, app, Street.turn);
      await shoot(t, 'style-$style');
      expect(find.byType(DeckPile), findsOneWidget);
      await t.runAsync(app.end);
    });
  }

  testWidgets('tutorial: every step, doing what it asks', (t) async {
    final app = await boot(t, {});
    app.toured = false;
    app.set('look.textSize', 1.0);
    await t.pump();
    await shoot(t, 'home-first');
    await t.tap(find.text('Show me how'));
    await settle(t);
    Future<void> card(String name) async {
      final f = find.byWidgetPredicate(
          (w) => w is PlayingCard && w.card == parseCard(name));
      await t.ensureVisible(f.first);
      await t.tap(f.first);
      await t.pump();
    }

    for (var step = 0; step < app.lessons.length; step++) {
      final task = app.lessons[step].task;
      if (task != null) {
        expect(t.widget<Pill>(find.widgetWithText(Pill, 'Next')).onTap, isNull);
        if (step == 2) {
          // Five wrong cards first: that must not be enough.
          for (final c in ['Ah', 'Kh', 'Qh', '7h', '9c']) {
            await card(c);
          }
          expect(find.text(task), findsOneWidget);
          await card('9c');
          await card('4h');
        } else if (step == 3) {
          await t.tap(find.text('Straight to the jack'));
          await t.pump();
          expect(find.text(task), findsOneWidget);
          await t.tap(find.text('Full house'));
        } else {
          await t.tap(find.text('Fold'));
          await t.pump();
          expect(find.text(task), findsOneWidget);
          await t.tap(find.text('Call'));
        }
        await settle(t);
        expect(find.text(task), findsNothing, reason: 'step $step');
      }
      await shoot(t, 'lesson-$step');
      await t.tap(find.widgetWithText(
          Pill, step == app.lessons.length - 1 ? 'Done' : 'Next'));
      await settle(t);
    }
    expect(find.text('First time here?'), findsNothing);
  });

  testWidgets('hand chart from the menu follows the game', (t) async {
    final app = await boot(t, {'table.variant': 'shortDeck', 'table.hands': 25,
        'table.blindUpHands': 10});
    await deal(t, app, Street.flop);
    expect(find.text('Flop, your turn'), findsOneWidget);
    expect(find.textContaining('Hand 1 of 25'), findsOneWidget);
    expect(find.textContaining('up in 10'), findsOneWidget);
    await t.tap(find.byTooltip('Table menu'));
    await settle(t);
    await t.tap(find.text('Hand chart'));
    await settle(t);
    expect(find.textContaining('Short deck, best first'), findsOneWidget);
    expect(find.text('You have this now'), findsOneWidget);
    await shoot(t, 'hand-chart');
    await t.runAsync(app.end);
  });

  test('chips by size: values climb from the blind, and add up', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final app = App(null);
    await app.load();
    for (final (small, buy) in [(5, 1000), (1, 100), (25, 5000), (5, 1000000)]) {
      final l = ChipLadder(app.skin, small, buy);
      expect(l.specs.map((x) => x.fill).toSet(), hasLength(6));
      for (final n in [small, small * 3, buy ~/ 7, buy, buy * 3]) {
        final chips = l.of(n, most: 40);
        final sum = chips.fold(0, (a, c) => a + l.values[l.specs.indexOf(c)]);
        expect(sum, lessThanOrEqualTo(max(n, l.values.first)));
        expect(n - sum, lessThan(l.values.first), reason: '$n at $small');
        // Largest first, so each size stands together.
        final sizes = [for (final c in chips) l.specs.indexOf(c)];
        expect(sizes, [...sizes]..sort((a, b) => b - a));
        expect(l.of(n, most: 14).length, lessThanOrEqualTo(14));
      }
    }
    expect(ChipLadder(app.skin, 5, 1000).of(1000).toSet().length, greaterThan(3),
        reason: 'a full stack has several sizes');
  });

  testWidgets('winning, folding and losing look different', (t) async {
    final app = await boot(t, {
      'table.seats': 3, 'cpu.brain': 'station', 'play.autoDeal': false, //
      'table.seed': 21, 'motion.reduced': false, 'motion.speed': 8.0,
    });
    await deal(t, app, Street.preflop);
    final link = app.game!.link;
    expect(find.text('Your turn'), findsOneWidget);
    await shoot(t, 'badges');
    double shade() => t
        .widgetList<DealtCard>(find.byWidgetPredicate((w) => w is DealtCard && w.width > 60))
        .map((c) => c.shade)
        .reduce(max);
    expect(shade(), 0);
    await t.runAsync(() => link.act(const Act.fold()));
    await t.pump(const Duration(milliseconds: 60));
    await t.pump(const Duration(milliseconds: 60));
    expect(shade(), .2);
    while (!link.state!.settled) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 20));
    }
    await t.pump(const Duration(milliseconds: 60));
    await t.pump(const Duration(milliseconds: 90));
    expect(find.byType(SunRays), findsWidgets);
    expect(find.byType(WinBanner), findsOneWidget);
    await shoot(t, 'celebrate');
    await t.runAsync(app.end);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('every hand of a session opens its analysis and replay', (t) async {
    final app = await boot(t, {
      'table.seats': 3, 'table.hands': 4, 'cpu.brain': 'station', //
      'table.seed': 21, 'study.samples': 300,
    });
    await deal(t, app, Street.preflop);
    final link = app.game!.link;
    while (link.state!.phase != Phase.finished) {
      await until(
          t, () => link.state!.myTurn || link.state!.phase == Phase.finished);
      if (!link.state!.myTurn) break;
      await t.runAsync(
          () => link.act(link.state!.view!.legal!.coerce(const Act.call())));
    }
    await settle(t);
    await t.tap(find.text('See how you did'));
    await settle(t);
    final id = app.store.ledger.sessions.first.id;
    expect(app.handsOf(id).map((h) => h.handNumber), [1, 2, 3, 4]);
    await t.tap(find.byType(Pill).last);
    await settle(t);
    // From the results page: the session, then a hand.
    await t.tap(find.text(commas(app.store.ledger.balance)));
    await settle(t);
    await t.scrollUntilVisible(find.text("Texas hold'em"), 300,
        scrollable: find.byType(Scrollable).last);
    await settle(t);
    await t.tap(find.text("Texas hold'em"));
    await settle(t);
    for (var i = 0; i < 12 && find.byType(HandRow).evaluate().isEmpty; i++) {
      await t.drag(find.byType(Scrollable).last, const Offset(0, -300));
      await settle(t);
    }
    await t.ensureVisible(find.byType(HandRow).first);
    await settle(t);
    await shoot(t, 'session-hands');
    await t.tap(find.byType(HandRow).first);
    await until(t, () => find.text('Your decisions').evaluate().isNotEmpty ||
        find.text('Your chances').evaluate().isNotEmpty);
    expect(find.text('Hand 4'), findsOneWidget);
    await shoot(t, 'hand-report');
    await t.drag(find.byType(ListView).last, const Offset(0, -620));
    await settle(t);
    await shoot(t, 'hand-report-2');
    await t.ensureVisible(find.text('Solve this spot').first);
    await settle(t);
    await t.tap(find.text('Solve this spot').first);
    await until(t, () => find.text('Solving').evaluate().isEmpty);
    await shoot(t, 'hand-report-solved');
    await t.tap(find.byTooltip('Earlier hand'));
    await until(t, () => find.text('Hand 3').evaluate().isNotEmpty);
    await t.drag(find.byType(ListView).last, const Offset(0, 3000));
    await settle(t);
    await t.tap(find.text('Play it again on the table'));
    await settle(t);
    expect(find.text('Looking back at hand 3'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsNothing);
    await t.tap(find.byTooltip('Later hand'));
    await settle(t);
    expect(find.text('Looking back at hand 4'), findsOneWidget);
    await t.tap(find.text('Done'));
    await settle(t);
    expect(find.text('Hand 3'), findsOneWidget);
  });

  testWidgets('a finished hand waits for a tap on the table', (t) async {
    final app = await boot(t, {'table.seats': 3, 'play.tap': true, 'cpu.brain': 'station'});
    await deal(t, app, Street.preflop);
    final link = app.game!.link;
    await t.runAsync(() => link.act(const Act.fold()));
    await until(t, () => find.text('Next hand').evaluate().isNotEmpty);
    final n = link.state!.handNumber;
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    expect(link.state!.handNumber, n, reason: 'it waits');
    expect(find.text('Even so far'), findsOneWidget);
    await shoot(t, 'waiting');
    await t.tapAt(const Offset(206, 420));
    await until(t, () => link.state!.handNumber == n + 1);
    await t.runAsync(app.end);
  });

  testWidgets('table talk: bubbles, the chat, and answering back', (t) async {
    final app = await boot(t, {
      'table.seats': 4, 'talk.level': 'cheeky', 'talk.least': 3, //
      'talk.most': 3, 'motion.reduced': false, 'motion.speed': 8.0,
    });
    await deal(t, app, Street.preflop);
    final link = app.game!.link;
    await t.runAsync(() => link.say('  hello   there '));
    await until(t, () => link.state!.talk.length > 1);
    expect(link.state!.talk.first.text, 'hello there');
    expect(link.state!.talk[1].text, isNot(contains(', You')));
    expect(find.byType(TalkBubbles), findsOneWidget);
    await shoot(t, 'bubbles');
    await t.tap(find.byTooltip('Chat'));
    await settle(t);
    expect(find.text('hello there'), findsWidgets);
    await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await t.enterText(find.byType(TextField), 'Is that so?');
    await t.tap(find.byTooltip('Send'));
    await settle(t);
    expect(link.state!.talk.map((r) => r.text), contains('Is that so?'));
    await shoot(t, 'chat');
    await t.runAsync(app.end);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
  });

  testWidgets('the solver has the answer ready before it is asked', (t) async {
    final app = await boot(t, {
      'table.seats': 2, 'cpu.brain': 'station', 'study.auto': true, 'study.seconds': 0.5 //
    });
    await deal(t, app, Street.preflop);
    await until(t, () => find
        .descendant(of: find.byTooltip('Study this decision'), matching: find.byType(Badge))
        .evaluate()
        .any((e) => (e.widget as Badge).isLabelVisible));
    await t.tap(find.byTooltip('Study this decision'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Solving'), findsNothing);
    expect(find.text('Your win odds'), findsOneWidget);
    await t.runAsync(app.end);
  });

  testWidgets('what happened: every action of this hand and earlier ones', (t) async {
    final app = await boot(t, {'table.seats': 4, 'cpu.brain': 'station', 'play.handPause': 0.0});
    await deal(t, app, Street.flop);
    final link = app.game!.link;
    await t.runAsync(() => link.say('Good luck all'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(ActionFeed), findsOneWidget);
    await shoot(t, 'feed');
    await t.tap(find.byTooltip('Table menu'));
    await settle(t);
    await t.tap(find.text('What happened'));
    await settle(t);
    expect(find.text('This hand'), findsOneWidget);
    expect(find.textContaining('the big blind, 10'), findsOneWidget);
    expect(find.textContaining('Good luck all'), findsWidgets);
    for (final e in link.state!.log) {
      if (!const {'bet', 'raise', 'call'}.contains(e.type)) continue;
      final verb = switch (e.type) { 'raise' => 'raise', 'bet' => 'bet', _ => 'call' };
      expect(find.textContaining(verb), findsWidgets);
    }
    await shoot(t, 'events');
    await t.tapAt(const Offset(200, 10));
    await settle(t);
    // The header opens it too.
    await t.tap(find.textContaining('Blinds'));
    await settle(t);
    expect(find.text('What happened'), findsOneWidget);
    await t.runAsync(app.end);
  });

  testWidgets('the price of a call is explained', (t) async {
    final app = await boot(t, {'table.seats': 3, 'cpu.brain': 'station'});
    await deal(t, app, Street.preflop);
    await until(t, () => find.text('you win').evaluate().isNotEmpty);
    expect(find.text('is enough'), findsOneWidget);
    await shoot(t, 'chance');
    await t.tap(find.text('is enough'));
    await settle(t);
    expect(find.textContaining('makes money over time'), findsOneWidget);
    expect(find.textContaining('You win about'), findsOneWidget);
    await shoot(t, 'chance-why');
    await t.runAsync(app.end);
  });

  testWidgets('two people share one device without seeing each other\'s cards',
      (t) async {
    final app = await boot(t, {'table.seats': 2});
    app.setChair(1, const Chair(kind: ChairKind.shared, name: 'Mia'));
    await t.tap(find.text('Play'));
    await until(t, () => find.text('Deal').evaluate().isNotEmpty);
    await shoot(t, 'lobby-shared');
    await t.tap(find.text('Deal'));
    final link = app.game!.link as LocalLink;
    var passes = 0;
    for (var turn = 0; turn < 8; turn++) {
      await until(t, () => link.handover != null || link.state.myTurn);
      await settle(t);
      if (link.handover == null) {
        // Last to act on one street and first on the next: no need to pass.
        await t.runAsync(() => link.act(
            link.state.view!.legal!.coerce(const Act.call())));
        continue;
      }
      passes++;
      expect(link.state.me == link.handover, isFalse);
      expect(find.byType(DealtCard), findsNothing,
          reason: 'nothing shows while the device changes hands');
      final who = link.handover!;
      final name = who == 0 ? app.nameOf(0) : 'Mia';
      expect(find.text('Pass to $name'), findsOneWidget,
          reason: '$turn: ${[for (final e in find.byType(Text).evaluate()) (e.widget as Text).data]}');
      if (passes == 1) await shoot(t, 'pass');
      await t.tap(find.text('I am $name'));
      await settle(t);
      expect(link.state.me, who);
      expect(link.state.view!.seats[1 - who].hole, isNull);
      final l = link.state.view!.legal!;
      await t.runAsync(() => link.act(l.coerce(const Act.call())));
    }
    expect(passes, greaterThan(3));
    await t.runAsync(app.end);
  });

  testWidgets('chips and faces: every design, and a flight', (t) async {
    final app = await boot(t, {});
    t.view.physicalSize = const Size(1500, 1700);
    final air = GlobalKey<ChipAirState>();
    Widget grid(List<Widget> x) => Padding(
        padding: const EdgeInsets.all(6),
        child: Wrap(spacing: 8, runSpacing: 8, children: x));
    await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Look(
          skin: app.skins['night']!,
          speed: 1,
          reduced: false,
          fourColour: false,
          child: ColoredBox(
            color: const Color(0xFF204030),
            child: Stack(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final style in AvatarSpec.styles.keys)
                  grid([
                    for (var i = 0; i < (style == 'letter' ? 11 : 22); i++)
                      Avatar(AvatarSpec(style, i * 7919 + 3),
                          name: String.fromCharCode(65 + i), size: 58)
                  ]),
                grid([
                  for (final (i, p) in ChipSpec.patterns.keys.indexed)
                    ChipFace(
                        ChipSpec(p, ChipSpec.colours[i].$1, ChipSpec.colours[i].$2,
                            ChipSpec.marks.keys.toList()[i]),
                        size: 90),
                ]),
                grid([
                  for (final n in [1, 3, 5, 8, 14])
                    ChipPile([
                      for (var i = 0; i < n; i++) ChipSpec.made(i ~/ 3)
                    ], radius: 20),
                  ChipPile(ChipLadder(app.skins['night']!, 5, 1000).of(7688), radius: 20),
                  for (final m in [0.0, .5, 1.0])
                    ChipPile(ChipLadder(app.skins['night']!, 5, 1000).of(1000), radius: 20, mess: m, seed: 5),
                ]),
              ]),
              Positioned.fill(child: ChipAir(key: air, radius: 20)),
            ]),
          ),
        ),
      ),
    ));
    air.currentState!.launch(tripsOf(List.filled(6, ChipSpec.made(4)),
        const Offset(100, 780), const Offset(620, 700)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 260));
    await shoot(t, 'chips-faces');
    await t.pump(const Duration(seconds: 2));
    expect(t.binding.transientCallbackCount, 0,
        reason: 'the animation stops when nothing is flying');
    // Codes from other devices are never trusted.
    for (final bad in ['', 'x', 'face.x', 'blocks.zz.zz.spade', 'face.1.2.3.4']) {
      expect(AvatarSpec.parse(bad, seed: 3).style, 'face');
      expect(ChipSpec.patterns, contains(ChipSpec.parse(bad, seed: 3).pattern));
    }
    final c = ChipSpec.made(9), a = const AvatarSpec('robot', 42, '#2A7A47');
    expect(ChipSpec.parse('$c'), c);
    expect('${AvatarSpec.parse('$a')}', '$a');
  });

  testWidgets('themes: copy, hex colour, undo and delete', (t) async {
    final app = await boot(t, {});
    await t.tap(find.byTooltip('Themes'));
    await settle(t);
    await shoot(t, 'themes');
    await t.scrollUntilVisible(find.text('Make a copy of Night to edit'), 200,
        scrollable: find.byType(Scrollable).first);
    await settle(t);
    await t.tap(find.text('Make a copy of Night to edit'));
    await settle(t);
    await shoot(t, 'theme-editor');
    expect(app.skin.label, 'Night copy');
    await t.tap(find.text('Card').last);
    await settle(t);
    await shoot(t, 'colour-picker');
    await t.enterText(find.byType(TextField), 'nope');
    await t.pump();
    expect(find.text('Write it like #E2B867'), findsOneWidget);
    await t.enterText(find.byType(TextField), '123');
    await t.pump();
    await t.ensureVisible(find.text('Use this colour'));
    await t.tap(find.text('Use this colour'));
    await settle(t);
    expect(hexOf(app.skin.color('card')), '#112233');
    expect(find.text('Hard to read on card'), findsWidgets);
    await t.tap(find.byTooltip('Undo'));
    await settle(t);
    expect(hexOf(app.skin.color('card')), '#F7F3EA');
    await t.tap(find.byTooltip('More'));
    await settle(t);
    await t.tap(find.text('Delete'));
    await settle(t);
    await t.tap(find.text('Delete').last);
    await settle(t);
    expect(app.skins.containsKey('night-copy'), isFalse);
    expect(app.skin.label, 'Night');
  });

  testWidgets('theme editor on a wide window', (t) async {
    final app = await boot(t, {}, size: const Size(1280, 800));
    await t.tap(find.byTooltip('Themes'));
    await settle(t);
    await t.scrollUntilVisible(find.text('Make a copy of Night to edit'), 200,
        scrollable: find.byType(Scrollable).first);
    await settle(t);
    await t.tap(find.text('Make a copy of Night to edit'));
    await settle(t);
    await t.tap(find.text('Card back'));
    await settle(t);
    await shoot(t, 'theme-editor-wide');
    expect(app.skin.size('backMargin'), 0);
  });

  testWidgets('every card style at every size', (t) async {
    final app = await boot(t, {});
    final cards = [...parseCards('Ah2c7d8sTcQhKs9d'), null];
    Widget sheet(Skin k) => Look(
          skin: k,
          speed: 1,
          reduced: true,
          fourColour: true,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Row(children: [
              for (final c in cards) ...[
                PlayingCard(c, width: 58),
                const SizedBox(width: 5),
              ],
              PlayingCard(cards[2], width: 26),
            ]),
          ),
        );
    final night = app.skins['night']!;
    Skin with_(Map<String, Object?> j) =>
        Skin.of('x', {...night.toJson(), ...j}, base: night);
    final backs = Skin.optionsOf('back');
    t.view.physicalSize = const Size(1400, 2100);
    await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: const Color(0xFF204030),
          child: Column(children: [
            for (final (i, d) in Skin.optionsOf('deck').indexed)
              sheet(with_({'deck': d, 'back': backs[i]})),
            sheet(with_({'suits': 'outline', 'back': 'checks', 'cardRatio': 1.6})),
            sheet(with_({
              'deck': 'corners', 'suits': 'outline', 'back': 'suits', //
              'card': '#101418', 'black': '#E8E8E8', 'red': '#FF6B6B',
              'green': '#7BD88F', 'blue': '#6CB6FF', 'cardRadius': .3,
              'cardBorder': .03, 'cardLine': '#E2B867', 'backMargin': .1,
            })),
          ]),
        ),
      ),
    ));
    await t.pump();
    await shoot(t, 'cards');
  });

  test('a broken theme is refused with the reason', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final app = App(null);
    await app.load();
    expect(() => app.addSkin('{"label":"X","felt":"green"}'),
        throwsA(predicate((e) => '$e'.contains('felt'))));
    app.addSkin('{"label":"My Table","felt":"#204060","deck":"bold"}');
    expect(app.skin.label, 'My Table');
    expect(app.skin.deck, 'bold');
    expect(app.skin.text, app.skins['night']!.text);
    // What a theme leaves out follows its own card, not Night's.
    app.addSkin('{"label":"Dark cards","card":"#101418"}');
    expect(hexOf(app.skin.color('backEdge')), '#101418');
    for (final e in skinEntries) {
      expect(app.skins['night']!.own.containsKey(e.key), e.like == null,
          reason: 'night.json holds the default for ${e.key}');
    }
    // A theme grown from any colour stays readable.
    for (final seed in ['#FF0000', '#00FF66', '#101010', '#F5F5F5', '#7A3CFF']) {
      for (final dark in [true, false]) {
        final k = Skin.of('g', {
          ...app.skins['night']!.toJson(),
          ...Skin.grow(colourOf(seed), dark: dark)
        });
        expect(contrast(k.text, k.bg), greaterThan(4.5), reason: seed);
        expect(contrast(k.dim, k.bg), greaterThan(3), reason: seed);
        expect(contrast(k.onAccent, k.accent), greaterThan(4.5), reason: seed);
      }
    }
  });

  test('home page type exists', () => expect(HomePage, isNotNull));
}
