import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:cards/cards.dart' show suitOf;
import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:four_suits/app.dart';
import 'package:four_suits/main.dart';
import 'package:four_suits/pages/report_page.dart';
import 'package:four_suits/pages/reveal.dart';
import 'package:four_suits/pages/table_page.dart';
import 'package:material_ui/material_ui.dart' hide Table;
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
    await (FontLoader('packages/table_kit/$family')
          ..addFont(rootBundle.load('packages/table_kit/assets/fonts/$file')))
        .load();
  }
  await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
      .load();
}

/// A table frozen at a chosen moment, recording what the screen sends.
class FakeLink extends TableLink {
  FakeLink(this._state);
  TableState _state;
  final sent = <Order>[];
  final _out = StreamController<TableState>.broadcast();
  String? refuse;
  @override
  TableState get state => _state;
  @override
  Stream<TableState> get states => _out.stream;
  void show(TableState s) => _out.add(_state = s);
  @override
  Future<void> act(Order o) async {
    if (refuse != null) throw RoomError(refuse!);
    sent.add(o);
  }

  final spoken = <String>[];
  @override
  Future<void> say(String text) async => spoken.add(text);
  int passes = 0;
  @override
  Future<void> endTurn() async => passes++;
  @override
  Future<void> leave() async {}
}

const names = ['You', 'Ada', 'Blaise', 'Clio', 'Dante'];

TableState stateOf(Round r,
        {int version = 1,
        Phase phase = Phase.trading,
        int left = 167,
        int me = 0}) =>
    TableState(
      version: version,
      phase: phase,
      round: 3,
      rounds: 0,
      me: me,
      seats: [
        for (var i = 0; i < r.rules.players; i++)
          SeatInfo(names[i], i == 0 ? SeatKind.human : SeatKind.cpu, const [-46, 81, 12, -47, 0][i], '')
      ],
      view: RoundView.of(r, me),
      length: Duration(seconds: phase == Phase.trading ? 240 : 12),
      left: Duration(seconds: phase == Phase.trading ? left : 9),
      paused: false,
    );

/// A busy market: several trades done and quotes standing.
Round busy({int players = 4, int seed = 4}) {
  final rnd = Random(seed);
  var r = Round.deal(
      RoundRules(players: players), List.filled(players, 350), rnd);
  var ms = 0;
  void go(int seat, Order o) {
    try {
      r = r.apply(seat, o, ms: ms += 3100);
    } on IllegalOrder {
      // Not every seat holds every suit.
    }
  }

  for (var k = 0; k < 14; k++) {
    final a = rnd.nextInt(players), suit = rnd.nextInt(4);
    go(a, Order.offer(suit, 4 + rnd.nextInt(9)));
    go((a + 1 + rnd.nextInt(players - 1)) % players, Order.buy(suit, 0));
  }
  go(1, const Order.bid(3, 6));
  go(2, const Order.offer(3, 9));
  go(0, const Order.bid(2, 7));
  go(3, const Order.offer(2, 12));
  go(2, const Order.bid(0, 11));
  go(1, const Order.offer(1, 3));
  return r;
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
    for (final e in {'motion.reduced': true, ...settings}.entries) {
      app.set(e.key, e.value);
    }
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'), child: FourSuitsApp(app)));
    await t.pump(const Duration(seconds: 1));
    return app;
  }

  /// Opens the table screen on a frozen state.
  Future<FakeLink> open(WidgetTester t, App app, TableState s) async {
    final link = FakeLink(s);
    final game = app.game = Game(link);
    unawaited(Navigator.of(t.element(find.text('Play'))).push(
        MaterialPageRoute<void>(builder: (_) => TablePage(app, game))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    return link;
  }

  Future<void> shut(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  for (final theme in builtInThemes) {
    testWidgets('home, market and reveal in $theme', (t) async {
      final app = await boot(t, {'look.theme': theme});
      await shoot(t, 'home-$theme');
      final r = busy();
      final link = await open(t, app, stateOf(r));
      await shoot(t, 'market-$theme');
      link.show(stateOf(r.settle(), version: 2, phase: Phase.reveal));
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      expect(find.byType(RevealView), findsOneWidget);
      await shoot(t, 'reveal-$theme');
      await shut(t);
    });
  }

  for (final (name, size, players) in [
    ('small-4', const Size(360, 640), 4),
    ('small-5', const Size(360, 640), 5),
    ('tablet', const Size(1100, 800), 5),
    ('empty', const Size(412, 892), 5),
  ]) {
    testWidgets('market on $name', (t) async {
      final app = await boot(t, {'study.auto': true}, size: size);
      final r = name == 'empty'
          ? Round.deal(RoundRules(players: players),
              List.filled(players, 350), Random(3))
          : busy(players: players);
      await open(t, app, stateOf(r, left: 11));
      await shoot(t, 'market-$name');
      await shut(t);
    });
  }

  for (final style in ['tiles', 'buttons']) {
    for (final (name, size) in [
      ('phone', const Size(412, 892)), ('small', const Size(360, 640)) //
    ]) {
      testWidgets('$style on a $name', (t) async {
        final app = await boot(t, {'look.market': style}, size: size);
        await open(t, app, stateOf(busy(players: 5)));
        await shoot(t, 'layout-$style-$name');
        await shut(t);
      });
    }
  }

  testWidgets('tutorial: every step, doing what it asks', (t) async {
    final app = await boot(t, {});
    app.toured = false;
    app.set('look.textSize', 1.0);
    await t.pump();
    await shoot(t, 'home-first');
    await t.tap(find.text('Show me how'));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
    expect(app.toured, isTrue);
    for (var step = 0; step < app.lessons.length; step++) {
      final task = app.lessons[step].task;
      if (task != null) {
        expect(t.widget<Pill>(find.widgetWithText(Pill, 'Next')).onTap, isNull);
        final what = switch (step) {
          1 => find.bySemanticsLabel('clubs'),
          2 => find.bySemanticsLabel(RegExp('^Buy clubs at 9')),
          3 => find.bySemanticsLabel(RegExp('^Sell spades at 5')),
          _ => find.bySemanticsLabel(RegExp('^Bid 7 for clubs')),
        };
        await t.ensureVisible(what);
        await t.tap(what);
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text(task), findsNothing, reason: 'step $step');
      }
      await shoot(t, 'lesson-$step');
      await t.tap(find.widgetWithText(
          Pill, step == app.lessons.length - 1 ? 'Done' : 'Next'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('First time here?'), findsNothing);
    await shut(t);
  });

  testWidgets('taking turns: whose turn, and ending it', (t) async {
    final app = await boot(t, {});
    final r = busy();
    TableState turn(int seat, int version) => TableState(
          version: version, phase: Phase.trading, round: 3, rounds: 0, me: 0, //
          seats: stateOf(r).seats, view: RoundView.of(r, 0),
          length: Duration.zero, left: Duration.zero, paused: false,
          toAct: seat, lap: 2, laps: 8,
        );
    final link = await open(t, app, turn(0, 1));
    expect(find.text('Your turn'), findsOneWidget);
    await shoot(t, 'turns-mine');
    await t.tap(find.text('End turn'));
    await t.pump();
    expect(link.passes, 1);
    link.show(turn(2, 2));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Blaise, round 2 of 8'), findsOneWidget);
    final n = link.sent.length;
    await t.tap(find.bySemanticsLabel(RegExp('^Buy spades')), warnIfMissed: false);
    expect(link.sent, hasLength(n));
    await shut(t);
  });

  testWidgets('after a round: prices, order book, players, your trades', (t) async {
    final app = await boot(t, {});
    late Table table;
    final history = RoundHistory();
    await t.runAsync(() async {
      table = Table(
          app.config.set('table.seconds', 60).set('table.seed', 12).set('cpu.reaction', .8),
          scale: 60)
        ..fill();
      table.changes.listen((_) => history.see(table.stateFor(0)));
      await table.run(rounds: 2);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    expect(history.rounds, hasLength(2));
    unawaited(Navigator.of(t.element(find.text('Play'))).push(
        MaterialPageRoute<void>(builder: (_) => ReportPage(history.rounds))));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
    for (final tab in ['Prices', 'Order book', 'Players', 'Your trades']) {
      await t.tap(find.widgetWithText(Tag, tab));
      await t.pump(const Duration(milliseconds: 400));
      if (tab == 'Order book') {
        expect(find.text('Cards dealt, no quotes yet'), findsOneWidget);
        await t.tap(find.byTooltip('Next trade'));
        await t.pump();
        await t.tap(find.byTooltip('Back one'));
        await t.pump();
      }
      await shoot(t, 'report-${tab.toLowerCase().replaceAll(' ', '-')}');
    }
    await t.tap(find.byTooltip('Earlier round'));
    await t.pump();
    expect(find.text('Round 1'), findsOneWidget);
    await shut(t);
  });

  testWidgets('every round of a session opens its analysis', (t) async {
    final app = await boot(t, {'table.seconds': 40, 'table.rounds': 2});
    late Table table;
    await t.runAsync(() async {
      table = Table(app.config, scale: 50)..fill();
      final history = RoundHistory();
      table.changes.listen((_) => history.see(table.stateFor(0)));
      await table.run();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      for (final r in history.rounds) {
        app.archive.add('s1', r.toJson());
      }
    });
    final kept = app.roundsOf('s1');
    expect(kept.map((r) => r.number), [1, 2]);
    expect(kept.every((r) => r.complete), isTrue);
    unawaited(Navigator.of(t.element(find.text('Play'))).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(body: SessionRounds(kept)))));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
    await t.tap(find.textContaining('trades').first);
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('Round 2'), findsOneWidget);
    await shut(t);
  });

  testWidgets('every button sends exactly the price it shows', (t) async {
    final app = await boot(t, {});
    // Spades 12, hearts 8. In spades someone bids 6 and someone offers 9.
    final r = Round.fixed(
            const RoundRules(),
            List.filled(4, 350),
            allDecks.firstWhere((d) => d.twelve == 3 && d.eight == 2),
            const [
          [4, 2, 1, 3], [3, 2, 2, 3], [3, 3, 2, 2], [0, 3, 3, 4] //
        ])
        .apply(1, const Order.bid(3, 6))
        .apply(2, const Order.offer(3, 9))
        .apply(0, const Order.bid(2, 7))
        .apply(1, const Order.bid(0, 4));
    final link = await open(t, app, stateOf(r));
    await t.tap(find.bySemanticsLabel(RegExp('^Buy spades at 9')));
    await t.tap(find.bySemanticsLabel('Bid 7 for spades'));
    // Hearts: the 7 is this player's own bid, so the button withdraws it.
    await t.tap(find.bySemanticsLabel('cancel your bid of 7 for hearts'));
    await t.pump();
    expect(link.sent.map((o) => '$o'),
        ['buy spades 9', 'bid spades 7', 'cancelBid hearts 0']);
    // The dial, on another suit.
    await t.tap(find.bySemanticsLabel(RegExp('^clubs, you hold')));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Higher price').first);
    await t.pump();
    await t.tap(find.text('Bid 6'));
    await t.pump();
    expect('${link.sent.last}', 'bid clubs 6');
    // On spades the dial says what 6 would really do: sell into the bid. And
    // a bid of 6 would not beat it, so that button is off.
    await t.tap(find.bySemanticsLabel(RegExp('^spades, you hold')));
    await t.pump();
    expect(find.widgetWithText(Pill, 'Sell 6'), findsOneWidget);
    final n = link.sent.length;
    await t.tap(find.text('Bid 6'));
    await t.pump();
    expect(link.sent, hasLength(n));
    for (var i = 0; i < 4; i++) {
      await t.tap(find.bySemanticsLabel('Higher price').first);
      await t.pump();
    }
    await t.tap(find.widgetWithText(Pill, 'Buy 9'));
    await t.pump();
    expect('${link.sent.last}', 'buy spades 9');
    // A refusal explains itself.
    link.refuse = 'the price moved to 12';
    await t.tap(find.bySemanticsLabel('Bid 7 for spades'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('The price moved to 12.'), findsOneWidget);
    await shut(t);
  });

  testWidgets('the hand shows real cards, and trades name the card', (t) async {
    final app = await boot(t, {});
    app.sounds.heard.clear();
    var r = Round.deal(const RoundRules(), List.filled(4, 350), Random(8));
    final link = await open(t, app, stateOf(r));
    final fan = find.byType(HandFan);
    Set<int?> shown() => {
          for (final e
              in find.descendant(of: fan, matching: find.byType(PlayingCard)).evaluate())
            (e.widget as PlayingCard).card
        };
    expect(shown(), r.holding[0].toSet());
    expect(shown(), hasLength(10));
    // Tapping a card picks its suit for the bid and offer buttons.
    final mine = suitOf(r.holding[0].first);
    await t.tapAt(t.getTopLeft(find.descendant(
            of: fan,
            matching: find.byWidgetPredicate(
                (w) => w is PlayingCard && w.card == r.holding[0].first))) +
        const Offset(6, 30));
    await t.pump();
    expect(t.widget<HandFan>(fan).picked, mine);

    final suit = [0, 1, 2, 3].firstWhere((s) => r.hands[1][s] > 0);
    r = r.apply(1, Order.offer(suit, 9)).apply(0, Order.buy(suit, 9));
    final bought = r.tape.last.card!;
    link.show(stateOf(r, version: 2));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(shown(), {...r.holding[0]});
    expect(shown(), contains(bought));
    final tag = find.byType(CardTag);
    expect(tag, findsOneWidget);
    expect(
        find.byWidgetPredicate((w) =>
            w is Semantics &&
            w.properties.label ==
                'You bought the ${spokenCard(bought)} from Ada, 9'),
        findsOneWidget);
    expect(app.sounds.heard, contains('chime'));
    await shoot(t, 'hand');
    await shut(t);
  });

  testWidgets('study: odds, values and the full count', (t) async {
    final app = await boot(t, {});
    await open(t, app, stateOf(busy()));
    await t.tap(find.byTooltip('Study the odds'));
    await t.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 200 && find.text('The full count').evaluate().isEmpty; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 25));
    }
    await t.pump(const Duration(milliseconds: 500));
    await shoot(t, 'study');
    await t.drag(find.byType(ListView).last, const Offset(0, -600));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('The full count'));
    await t.pump(const Duration(milliseconds: 300));
    await t.drag(find.byType(ListView).last, const Offset(0, -700));
    await t.pump(const Duration(milliseconds: 500));
    await shoot(t, 'count');
    await shut(t);
  });

  testWidgets('tape, help, setup, chair and settings', (t) async {
    final app = await boot(t, {});
    await t.tap(find.text('Rulebook'));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    await shoot(t, 'help');
    expect(find.textContaining('Jane Street'), findsOneWidget);
    Navigator.of(t.element(find.byType(Rulebook))).pop();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(() async {
      await t.tap(find.text('Play'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    await shoot(t, 'lobby');
    await t.tap(find.text('Change'));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    await shoot(t, 'setup');
    await t.tapAt(const Offset(200, 20));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text(app.nameOf(1)));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    await shoot(t, 'chair');
    expect(find.text('On this device'), findsNothing,
        reason: 'a live market cannot be passed around');
    await t.scrollUntilVisible(find.text('Sniper'), 120,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Sniper'));
    await t.pump();
    expect(app.chairs[1]!.settings['cpu.trader'], 'sniper');
    app.set('agents.port', 47993);
    await t.scrollUntilVisible(find.text('Another device'), -120,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Another device'));
    await t.pump();
    expect(app.config['agents.enabled'], isTrue);
    expect(app.notReady, contains('Every chair'));
    expect(app.levelOf(1), 'Custom');
    app.fillChairs();
    expect(app.notReady, isNull);
    expect(app.chairs[1]!.settings['cpu.trader'], 'sniper');
    await t.runAsync(app.end);
    await shut(t);
    final app2 = await boot(t, {});
    await open(t, app2, stateOf(busy()));
    await t.tap(find.bySemanticsLabel(RegExp('Open the full list')).last);
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    await shoot(t, 'tape');
    await shut(t);
  });

  testWidgets('a real round: deal, trade, bell, reveal', (t) async {
    final app = await boot(t, {});
    // Twenty real seconds would be slow, so run the same table faster.
    late Table table;
    late Game game;
    await t.runAsync(() async {
      table = Table(app.config.set('table.seconds', 30), scale: 20);
      final me = table.sit(const SeatPlan('You', SeatKind.human));
      table.fill();
      game = app.game = Game(LocalLink(table, me), table: table);
      unawaited(table.run());
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    unawaited(Navigator.of(t.element(find.text('Play'))).push(
        MaterialPageRoute<void>(builder: (_) => TablePage(app, game))));
    for (var i = 0; i < 400 && find.byType(RevealView).evaluate().isEmpty; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 10));
      if (i == 60) await shoot(t, 'live');
    }
    expect(find.byType(RevealView), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.runAsync(app.end);
    await shut(t);
  });
}
