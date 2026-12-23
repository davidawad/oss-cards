// A table without the app: for agents to play each other, or to try the API.
//   dart run poker_room:cardroom [--seats N] [--cpus N] [--port P] [--lan]
//                                [--hands N] [key=value ...]
import 'dart:io';

import 'package:game_config/game_config.dart';
import 'package:poker_room/poker_room.dart';

Future<void> main(List<String> args) async {
  String? flag(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  if (args.contains('--help')) {
    print('cardroom [--cpus N] [--port P] [--lan] [--hands N] [key=value ...]\n');
    for (final k in pokerSchema.keys.values) {
      print('${k.path} (${k.fallback}): ${k.label}. ${k.doc}');
    }
    return;
  }
  final Config config;
  try {
    config = Config(pokerSchema, user: {
      'motion.speed': 20.0,
      for (final a in args)
        if (a.contains('=') && !a.startsWith('--'))
          a.substring(0, a.indexOf('=')): a.substring(a.indexOf('=') + 1),
    });
  } on ConfigError catch (e) {
    stderr.writeln(e);
    exit(2);
  }
  final table = Table(config);
  final cpus = int.tryParse(flag('cpus') ?? '') ?? 1;
  for (var i = 0; i < cpus && i < config.seatCount; i++) {
    table.sit(SeatPlan(pokerCpuNames[i], SeatKind.cpu));
  }
  final actions = pokerActions(table);
  final lan = args.contains('--lan');
  final server = await RoomServer.start(actions,
      port: int.tryParse(flag('port') ?? '') ?? config.get('agents.port'),
      lan: lan);
  print('room code  ${actions.code}');
  print('host key   ${actions.hostKey}');
  print('http       http://127.0.0.1:${server.port}/api');
  print('mcp        http://127.0.0.1:${server.port}/mcp');
  if (lan) print('devices    ${(await RoomServer.addresses()).join(', ')}');
  while (table.stateFor(-1).seats.nonNulls.length < 2) {
    await table.changes.first;
  }
  await table.run(hands: int.tryParse(flag('hands') ?? ''));
  for (final s in table.stateFor(-1).seats.nonNulls) {
    print('${s.name.padRight(16)} ${s.stack}');
  }
  await server.close();
}
