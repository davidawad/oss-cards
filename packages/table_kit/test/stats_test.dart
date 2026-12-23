import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_kit/table_kit.dart';

/// Set SHOTS=dir to write each screen as a PNG.
final shots = Platform.environment['SHOTS'];
final now = DateTime(2026, 12, 22, 21, 30);

/// Three sessions, a week and more apart.
LedgerStore sample({bool playing = false, int hands = 160}) {
  final store = LedgerStore.open(null), r = Random(3);
  for (final (days, name, n) in [
    (20, 'No-limit hold\'em, 5 / 10', hands),
    (3, 'Pot-limit Omaha, 5 / 10', 45),
    (0, 'No-limit hold\'em, 5 / 10', 12),
  ]) {
    final start = now.subtract(Duration(days: days, hours: 1));
    final s = store.ledger.buyIn(1000,
        game: name, unit: 10, people: days == 3 ? 2 : 1, cpus: 5, now: start);
    var stack = 1000;
    for (var i = 1; i <= n; i++) {
      if (stack == 0) stack = 1000;
      final big = r.nextInt(12) == 0;
      final net = max(-stack, big ? r.nextInt(520) - 220 : r.nextInt(40) - 18);
      stack += net;
      store.ledger.record(
          s.id,
          Played(
              at: start.add(Duration(seconds: 25 * i)),
              number: i,
              net: net,
              risked: net.abs() + 10,
              pot: net.abs() * 2 + 25,
              unit: 10,
              stack: stack,
              won: net > 0,
              seconds: 25));
    }
    if (days > 0 || !playing) {
      store.ledger.cashOut(s.id, now: start.add(Duration(seconds: 25 * n)));
    }
  }
  return store;
}

List<StatGroup> more(List<Played> p) => const [
      StatGroup('How you play', [
        StatRow('Played by choice', '31%', 'Hands you called or raised before the flop.'),
        StatRow('Aggression', '2.4 to 1', 'Your bets and raises for each call.'),
      ]),
      StatGroup('By position', [
        StatRow('Button', '+41.0', 'Big blinds per 100 hands, over 36 hands.'),
        StatRow('Small blind', '-22.5', 'Big blinds per 100 hands, over 35 hands.'),
      ]),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skins = <String, Skin>{};
  setUpAll(() async {
    for (final (family, file) in [
      ('Manrope', 'Manrope.ttf'),
      ('Fraunces', 'Fraunces.ttf'),
      ('Plex Mono', 'IBMPlexMono-Medium.ttf'),
    ]) {
      await (FontLoader('packages/table_kit/$family')
            ..addFont(rootBundle.load('assets/fonts/$file')))
          .load();
    }
    for (final id in ['night', 'paper', 'felt', 'dusk', 'mono']) {
      skins[id] = Skin.parse(id, await rootBundle.loadString('assets/themes/$id.json'),
          base: skins['night']);
    }
  });

  Future<void> show(WidgetTester t, Widget page,
      {String theme = 'night', Size size = const Size(412, 892)}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final k = skins[theme]!;
    await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: k.material,
        builder: (_, child) => Look(
            skin: k, speed: 1, fourColour: false, reduced: true, child: child!),
        home: page,
      ),
    ));
    await t.pump(const Duration(milliseconds: 400));
  }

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

  StatsPage page(LedgerStore s, {String? current}) => StatsPage(
      ledger: s.ledger,
      changes: s,
      current: current,
      more: more,
      now: () => now,
      onTopUp: s.ledger.topUp,
      onReset: s.reset);

  for (final theme in ['night', 'paper', 'felt', 'dusk', 'mono']) {
    testWidgets('results and summary in $theme', (t) async {
      final s = sample();
      await show(t, page(s), theme: theme);
      await shoot(t, 'stats-$theme');
      final x = s.ledger.sessions.first;
      await show(
          t,
          SessionSummary(
              session: x, plays: s.ledger.playsOf(x.id), more: more, onDone: () {}),
          theme: theme);
      expect(find.text('You left the table'), findsOneWidget);
      await shoot(t, 'summary-$theme');
    });
  }

  testWidgets('small phone and wide window', (t) async {
    final s = sample(playing: true);
    final id = s.ledger.sessions.first.id;
    await show(t, page(s, current: id), size: const Size(320, 640));
    expect(find.text('This session'), findsOneWidget);
    expect(find.textContaining('at the table'), findsOneWidget);
    await shoot(t, 'stats-small');
    await show(t, page(s), size: const Size(1280, 860));
    expect(find.byType(RunGraph), findsOneWidget,
        reason: 'with no session running every session shows');
    await shoot(t, 'stats-wide');
    final x = s.ledger.sessions.last;
    await show(t, SessionSummary(session: x, plays: s.ledger.playsOf(x.id), more: more),
        size: const Size(320, 640));
    await shoot(t, 'summary-small');
  });

  testWidgets('filters, top up, a session, spreadsheet, start over', (t) async {
    final s = sample();
    await show(t, page(s));
    expect(find.text('over 217 hands'), findsOneWidget);
    await t.tap(find.text('Last 7 days'));
    await t.pump();
    expect(find.text('over 57 hands'), findsOneWidget);

    final had = s.ledger.balance;
    await t.tap(find.text('Add chips'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '2500');
    await t.tap(find.text('Add'));
    await t.pumpAndSettle();
    expect(s.ledger.balance, had + 2500);
    expect(find.text(commas(had + 2500)), findsOneWidget);

    // Touching the graph reads off one hand.
    await t.tapAt(t.getCenter(find.byType(RunGraph)));
    await t.pump();
    expect(find.textContaining('After hand'), findsOneWidget);

    await t.scrollUntilVisible(find.textContaining('19 December'), 300);
    await t.tap(find.textContaining('19 December'));
    await t.pumpAndSettle();
    expect(find.textContaining('against 1 other and 5 CPUs'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();

    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
      return null;
    });
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Copy as a spreadsheet'));
    await t.pumpAndSettle();
    expect(copied!.split('\n'), hasLength(218));

    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Start over'));
    await t.pumpAndSettle();
    await t.tap(find.text('Start over').last);
    await t.pumpAndSettle();
    expect((s.ledger.balance, s.ledger.plays.length), (10000, 0));
    expect(find.textContaining('once a hand is finished'), findsOneWidget);
    await shoot(t, 'stats-empty');
  });

  testWidgets('thousands of hands still draw', (t) async {
    final s = sample(hands: 20000);
    await show(t, page(s));
    await shoot(t, 'stats-many');
  });

  group('the file', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('ledger'));
    tearDown(() => dir.deleteSync(recursive: true));
    File file() => File('${dir.path}/ledger.jsonl');
    Played one(int n, int net, int stack) => Played(
        at: now, number: n, net: net, risked: 20, pot: 40, unit: 10, stack: stack, won: net > 0);

    test('a crash loses nothing and is closed on opening', () {
      final a = LedgerStore.open(dir);
      final s = a.ledger.buyIn(1000, game: 'G', unit: 10, now: now);
      a.ledger.record(s.id, one(1, 100, 1100));
      final size = file().lengthSync();
      a.ledger.record(s.id, one(2, -30, 1070));
      expect(file().lengthSync() - size, lessThan(300), reason: 'only one line is added');
      // The app dies halfway through writing a line.
      file().writeAsStringSync('{"t":"play","at":17', mode: FileMode.append);
      final b = LedgerStore.open(dir);
      expect((b.unread, b.ledger.plays.length), (1, 2));
      expect((b.ledger.balance, b.ledger.atTable), (10070, 0));
      b.ledger.topUp(500);
      final c = LedgerStore.open(dir);
      expect((c.unread, c.ledger.balance), (1, 10570));
    });

    test('starting over keeps the old file beside the new one', () {
      final a = LedgerStore.open(dir, start: 2000)..ledger.topUp(100);
      a.reset();
      expect(a.ledger.balance, 2000);
      expect(File('${dir.path}/ledger-before-reset.jsonl').readAsStringSync(),
          contains('"top"'));
      a.ledger.topUp(5);
      expect(LedgerStore.open(dir).ledger.balance, 2005);
    });
  });
}
