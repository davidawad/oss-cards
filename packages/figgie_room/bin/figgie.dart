// A Figgie table without the app: for agents to play each other, or to try
// the API.
//   dart run figgie_room:figgie [--cpus N] [--port P] [--lan] [--rounds N]
//                               [key=value ...]
import 'dart:io';

import 'package:figgie_room/figgie_room.dart';
import 'package:game_config/game_config.dart';

Future<void> main(List<String> args) async {
  String? flag(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  if (args.contains('--help')) {
    print('figgie [--cpus N] [--port P] [--lan] [--rounds N] [key=value ...]\n');
    for (final k in figgieSchema.keys.values) {
      print('${k.path} (${k.fallback}): ${k.label}. ${k.doc}');
    }
    return;
  }
  final Config config;
  try {
    config = Config(figgieSchema, user: {
      for (final a in args)
        if (a.contains('=') && !a.startsWith('--'))
          a.substring(0, a.indexOf('=')): a.substring(a.indexOf('=') + 1),
    });
  } on ConfigError catch (e) {
    stderr.writeln(e);
    exit(2);
  }
  final table = Table(config);
  final cpus = int.tryParse(flag('cpus') ?? '') ?? config.seatCount - 1;
  for (var i = 0; i < cpus && i < config.seatCount; i++) {
    table.sit(SeatPlan(figgieCpuNames[i], SeatKind.cpu));
  }
  final actions = figgieActions(table);
  final lan = args.contains('--lan');
  final server = await RoomServer.start(actions,
      port: int.tryParse(flag('port') ?? '') ?? config.get('agents.port'),
      lan: lan);
  print('room code  ${actions.code}');
  print('host key   ${actions.hostKey}');
  print('http       http://127.0.0.1:${server.port}/api');
  print('mcp        http://127.0.0.1:${server.port}/mcp');
  if (lan) print('devices    ${(await RoomServer.addresses()).join(', ')}');
  await table.run(rounds: int.tryParse(flag('rounds') ?? ''));
  for (final s in table.stateFor(-1).seats.nonNulls) {
    print('${s.name.padRight(16)} ${s.score >= 0 ? '+' : ''}${s.score}');
  }
  table.close();
  await server.close();
}
