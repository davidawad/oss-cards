import 'dart:io';

import 'package:game_config/game_config.dart';
import 'package:game_room/game_room.dart';
import 'package:material_ui/material_ui.dart';

import 'skin.dart';

/// The way in for other phones and agents, while a table is open.
class Doors {
  RoomActions? actions;
  RoomServer? server;
  List<String> addresses = const [];
  String? problem;
  bool get open => server != null;
  (bool, bool, int) _set = (false, false, 0);
  Future<void> _job = Future.value();

  /// Opens, closes or moves the door to match the settings. The room code and
  /// everyone's seats survive.
  Future<void> follow(Config c, RoomActions Function() make) {
    final want = (
      c.get<bool>('agents.enabled'),
      c.get<bool>('agents.lan'),
      c.get<int>('agents.port')
    );
    if (want == _set) return _job;
    _set = want;
    // One change at a time, so quick taps cannot leave two doors open.
    return _job = _job.then((_) async {
      if (_set != want) return;
      await server?.close();
      server = null;
      problem = null;
      addresses = const [];
      final (on, lan, port) = want;
      if (!on) return;
      try {
        server = await RoomServer.start(actions ??= make(), port: port, lan: lan);
        if (lan) addresses = await RoomServer.addresses();
      } on SocketException catch (e) {
        problem = 'Port $port is not available '
            '(${e.osError?.message ?? e.message}).';
      }
    });
  }

  Future<void> close() async {
    _set = (false, false, 0);
    await _job;
    await server?.close();
    server = null;
  }
}

/// Asks for an address and room code. Null when cancelled.
Future<(String, String)?> askWhere(BuildContext context) async {
  final address = TextEditingController(), code = TextEditingController();
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Join a table'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text(
            'Use the same Wi-Fi as the host, or join the host\'s hotspot. '
            'No internet is needed.'),
        TextField(
            controller: address,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Address')),
        TextField(
            controller: code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Room code')),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Join')),
      ],
    ),
  );
  return go == true ? (address.text, code.text) : null;
}

/// How others get in: the address and room code, or the MCP endpoint.
class DoorCard extends StatelessWidget {
  const DoorCard(this.doors, {super.key});
  final Doors doors;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final port = doors.server!.port;
    final where = doors.addresses.isEmpty
        ? ['127.0.0.1:$port (this device)']
        : [for (final a in doors.addresses) '$a:$port'];
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 96, child: Text(k, style: TextStyle(color: s.dim))),
            Expanded(child: SelectableText(v, style: s.number)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: s.raised, borderRadius: BorderRadius.circular(s.radius)),
      child: Column(children: [
        row('Room code', doors.actions!.code),
        row('Address', where.join('\n')),
        row('Agents', 'http://${where.first.split(' ').first}/mcp'),
      ]),
    );
  }
}
