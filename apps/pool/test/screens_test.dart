import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Table;
import 'package:oss_pool/app.dart';
import 'package:oss_pool/main.dart';
import 'package:oss_pool/pages/felt.dart';
import 'package:oss_pool/pages/locker.dart';
import 'package:pool_core/pool_core.dart' show Shot;
import 'package:oss_pool/pages/table_page.dart';
import 'dart:math' show cos, sin;

import 'package:oss_pool/paint/balls.dart';
import 'package:oss_pool/paint/cue.dart';
import 'package:pool_room/pool_room.dart';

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
  await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

void main() {
  Future<void> shoot(WidgetTester t, String name) async {
    expect(t.takeException(), isNull, reason: name);
    if (shots == null) return;
    final box = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await t.runAsync(() async {
      final image = await box.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<App> boot(WidgetTester t, Map<String, Object?> settings,
      {Size size = const Size(892, 412)}) async {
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
      'motion.speed': 6.0,
      'cpu.seconds': 0.3,
      'table.seed': 5,
      'cpu.level': 'own',
      'cpu.aim': 0.0,
      ...settings
    }.entries) {
      app.set(e.key, e.value);
    }
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: PoolApp(app)));
    await t.pump(const Duration(seconds: 1));
    return app;
  }

  Future<void> until(WidgetTester t, bool Function() ready, {int ms = 20000}) async {
    for (var i = 0; i < ms / 25 && !ready(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 25));
    }
    if (!ready()) fail('never ready');
  }

  Future<void> sit(WidgetTester t, App app) async {
    await t.tap(find.text('Play'));
    await until(t, () => find.text('Deal').evaluate().isNotEmpty);
    await t.tap(find.text('Deal'));
    await until(t, () => find.byType(Felt).evaluate().isNotEmpty);
  }

  testWidgets('home, the table before the break', (t) async {
    final app = await boot(t, {});
    await shoot(t, 'home');
    await sit(t, app);
    await t.pump(const Duration(milliseconds: 400));
    await shoot(t, 'break-ready');
    expect(find.byType(PowerBar), findsOneWidget);
    await t.runAsync(app.end);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('place the cue ball, break, watch the balls, and the CPU answers', (t) async {
    final app = await boot(t, {'table.callEight': false});
    await sit(t, app);
    final link = app.game!.link;
    expect(link.state.myTurn, isTrue);
    // Tap behind the head string to put the cue ball down.
    final felt = t.getRect(find.byType(Felt));
    await t.tapAt(felt.center - Offset(felt.width * .28, 0));
    await t.pump(const Duration(milliseconds: 300));
    expect(link.state.pool!.inHand, isFalse);
    await shoot(t, 'aiming');
    // Pull the power bar all the way down... up: the top is hardest.
    final bar = t.getRect(find.byType(PowerBar));
    await t.dragFrom(Offset(bar.center.dx, bar.bottom - 80), const Offset(0, -240));
    await t.pump(const Duration(milliseconds: 120));
    await shoot(t, 'break-strike');
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await t.pump(const Duration(milliseconds: 120));
      if (i == 3) await shoot(t, 'break-rolling');
    }
    expect(link.state.shot, isNotNull);
    await until(t, () => !link.state.settling);
    await shoot(t, 'after-break');
    // Something happens next: the CPU shoots, or it is the player's turn again.
    await until(t, () => link.state.myTurn || link.state.shot!.seat == 1, ms: 30000);
    await t.runAsync(app.end);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a whole game through the screen: turns, results, and the ledger', (t) async {
    final app = await boot(t, {
      'table.games': 1, 'table.fee': 40, 'motion.speed': 20.0, 'motion.reduced': true,
      'cpu.level': 'hard', 'cpu.aim': 0.3, 'play.autoNext': true, 'table.variant': 'nine',
    });
    await sit(t, app);
    final link = app.game!.link;
    var shots = 0;
    for (var i = 0; i < 400 && link.state.phase != Phase.over && link.state.phase != Phase.finished; i++) {
      final st = link.state;
      if (st.myTurn) {
        await t.runAsync(() async {
          if (st.pool!.inHand) {
            final h = await link.hint();
            final g = st.pool!;
            final (x, y) = g.behindLine ? (g.spec.headString - .1, g.spec.width / 2) : g.nearestPlace(g.spec.length / 2, g.spec.width / 2);
            await link.place(x, y);
            if (h.power < 0) return;
          }
          final a = await link.hint();
          await link.shoot(Shot(a.angle, a.power, side: a.side, top: a.top), call: a.call);
          shots++;
        });
      }
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(link.state.pool!.winner, anyOf(0, 1), reason: 'after $shots of mine');
    expect(find.textContaining('wins').evaluate().length + find.textContaining('You win').evaluate().length, greaterThan(0));
    await shoot(t, 'game-over');
    final x = await t.runAsync(app.cashOut);
    expect(x, isNotNull);
    final plays = app.store.ledger.playsOf(x!.id);
    expect(plays.length, 1);
    expect(plays.single.net.abs(), 40);
    expect(plays.single.fact('shots'), greaterThan(0));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a good moment on the table, with a hint on show', (t) async {
    final app = await boot(t, {
      'motion.speed': 20.0, 'motion.reduced': true, 'cpu.level': 'hard', 'cpu.aim': 0.3,
      'play.guide': 'long', 'table.callEight': false, 'look.felt': 'Tournament blue', 'look.cue': 'Flame',
    });
    await sit(t, app);
    final link = app.game!.link;
    var mine = 0;
    for (var i = 0; i < 300 && !(mine >= 4 && link.state.myTurn && !link.state.pool!.inHand && link.state.pool!.groups[0] != null); i++) {
      final st = link.state;
      if (st.myTurn) {
        await t.runAsync(() async {
          if (st.pool!.inHand) {
            final g = st.pool!;
            final (x, y) = g.behindLine ? (g.spec.headString - .1, g.spec.width / 2) : g.nearestPlace(g.spec.length / 2, g.spec.width / 2);
            await link.place(x, y);
          }
          final a = await link.hint();
          await link.shoot(Shot(a.angle, a.power, side: a.side, top: a.top), call: a.call);
          mine++;
        });
      }
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(link.state.myTurn, isTrue);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byTooltip('Hint'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await t.pump(const Duration(milliseconds: 300));
    await shoot(t, 'mid-aim');
    await t.runAsync(app.end);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('balls and cues close up', (t) async {
    t.view.physicalSize = const Size(1400, 760);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(fonts);
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark),
            home: Scaffold(
                backgroundColor: const Color(0xFF0E5A3A),
                body: CustomPaint(painter: _CloseUp(), size: Size.infinite)))));
    await t.pump();
    await shoot(t, 'close-up');
  });

  testWidgets('the locker: every preset draws', (t) async {
    final app = await boot(t, {}, size: const Size(412, 892));
    unawaited(Navigator.of(t.element(find.text('Play'))).push(MaterialPageRoute<void>(builder: (_) => LockerPage(app))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await shoot(t, 'locker-cue');
    await t.tap(find.text('Table'));
    await t.pump(const Duration(milliseconds: 600));
    await shoot(t, 'locker-table');
    await t.tap(find.text('Balls'));
    await t.pump(const Duration(milliseconds: 600));
    await shoot(t, 'locker-balls');
    for (final name in cuePresets.keys) {
      app.set('look.cue', name);
      await t.pump();
    }
    for (final name in tablePresets.keys) {
      app.set('look.felt', name);
      await t.pump();
    }
    expect(t.takeException(), isNull);
  });
}

class _CloseUp extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const set = BallSet();
    for (var i = 0; i <= 15; i++) {
      BallArt.paint(canvas, Offset(46 + (i % 8) * 84.0, 50 + (i ~/ 8) * 84.0), 38, i, set, BallArt.rest(i));
    }
    // The same ball turned several ways.
    for (var k = 0; k < 8; k++) {
      final a = k * 0.6;
      final q = [cos(a / 2), sin(a / 2) * .6, sin(a / 2) * .8, 0.0];
      BallArt.paint(canvas, Offset(46 + k * 84.0, 230), 38, k < 4 ? 9 : 5, set, q);
    }
    for (final (i, name) in ['Flame', 'Galaxy', 'Royal', 'Sakura'].indexed) {
      canvas.save();
      canvas.translate(660, 330 + i * 60.0);
      paintCue(canvas, CueSpec.parse(name).copy(name: name), 580, thickness: 3.2);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_) => false;
}
