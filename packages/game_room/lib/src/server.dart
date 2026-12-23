import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'actions.dart';

/// Serves [RoomActions] as plain HTTP (`POST /api/<action>`) and as an MCP server
/// (`POST /mcp`). Reaches this device only unless [lan] is set.
class RoomServer {
  RoomServer._(this._http, this.actions, this.lan) {
    _http.listen(_handle, onError: (_) {});
  }

  static Future<RoomServer> start(RoomActions actions,
          {required int port, bool lan = false}) async =>
      RoomServer._(
          await HttpServer.bind(
              lan ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4,
              port),
          actions,
          lan);

  final HttpServer _http;
  final RoomActions actions;
  final bool lan;
  int get port => _http.port;

  /// Addresses another device can use to join.
  static Future<List<String>> addresses() async => [
        for (final n
            in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final a in n.addresses) if (!a.isLoopback) a.address
      ];

  Future<void> close() => _http.close(force: true);

  static const _maxBody = 64 * 1024;

  Future<void> _handle(HttpRequest r) async {
    try {
      // Browsers always send Origin; no web page may drive the table.
      if (r.headers.value('origin') != null) {
        return await _send(r, 403, {'error': 'web pages may not use this'});
      }
      final path = r.uri.pathSegments;
      if (r.method == 'GET' && path.length == 1 && path[0] == 'api') {
        return await _send(r, 200, {'actions': _tools(actions)});
      }
      if (r.method != 'POST') {
        return await _send(r, 405, {'error': 'use POST /api/<action> or POST /mcp'});
      }
      final bytes = <int>[];
      await for (final part in r) {
        bytes.addAll(part);
        if (bytes.length > _maxBody) {
          return await _send(r, 413, {'error': 'request too large'});
        }
      }
      final Object? body;
      try {
        body = bytes.isEmpty ? const {} : jsonDecode(utf8.decode(bytes));
      } on FormatException {
        return await _send(r, 400, {'error': 'the body is not JSON'});
      }
      if (body is! Map) {
        return await _send(r, 400, {'error': 'the body must be a JSON object'});
      }
      final auth = r.headers.value('authorization') ?? '';
      final token = auth.startsWith('Bearer ') ? auth.substring(7) : null;
      if (path.length == 2 && path[0] == 'api') {
        try {
          return await _send(r, 200,
              await actions.call(path[1], body.cast<String, Object?>(), token));
        } on Exception catch (e) {
          return await _send(r, 400, {'error': '$e'});
        }
      }
      if (path.length == 1 && path[0] == 'mcp') {
        final reply = await _mcp(body.cast<String, Object?>(), token);
        return reply == null ? await _send(r, 202, null) : await _send(r, 200, reply);
      }
      return await _send(r, 404, {'error': 'not found'});
    } on Object catch (e) {
      try {
        await _send(r, 500, {'error': 'internal error: ${e.runtimeType}'});
      } on Object {
        // The caller has gone away.
      }
    }
  }

  Future<void> _send(HttpRequest r, int status, Object? body) async {
    r.response
      ..statusCode = status
      ..headers.contentType = ContentType.json;
    if (body != null) r.response.write(jsonEncode(body));
    await r.response.close();
  }

  Future<Map<String, Object?>?> _mcp(
      Map<String, Object?> m, String? header) async {
    final id = m['id'];
    if (id == null) return null; // A notification.
    Map<String, Object?> ok(Object? result) =>
        {'jsonrpc': '2.0', 'id': id, 'result': result};
    Map<String, Object?> bad(int code, String message) => {
          'jsonrpc': '2.0',
          'id': id,
          'error': {'code': code, 'message': message}
        };
    final params = m['params'] is Map
        ? (m['params'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    switch (m['method']) {
      case 'initialize':
        return ok({
          'protocolVersion': '2025-06-18',
          'capabilities': {'tools': <String, Object?>{}},
          'serverInfo': {'name': actions.title, 'version': '0.1.0'},
          'instructions': 'Start with info. join returns a token; pass it as '
              '"token" on later calls.',
        });
      case 'ping':
        return ok(const {});
      case 'tools/list':
        return ok({'tools': _tools(actions)});
      case 'tools/call':
        final name = params['name'];
        if (name is! String || !actions.specs.containsKey(name)) {
          return bad(-32602, 'unknown tool');
        }
        final args = {...?(params['arguments'] as Map?)?.cast<String, Object?>()};
        final token = args.remove('token') as String? ?? header;
        try {
          final out = await actions.call(name, args, token);
          return ok({
            'content': [
              {'type': 'text', 'text': jsonEncode(out)}
            ],
            'isError': false,
          });
        } on Exception catch (e) {
          return ok({
            'content': [
              {'type': 'text', 'text': '$e'}
            ],
            'isError': true,
          });
        }
      default:
        return bad(-32601, 'unknown method');
    }
  }

  static List<Map<String, Object?>> _tools(RoomActions a) => [
        for (final s in a.specs.values)
          {
            'name': s.name,
            'description': s.doc,
            'inputSchema': {
              'type': 'object',
              'additionalProperties': false,
              'properties': {
                for (final MapEntry(:key, value: p) in s.params.entries)
                  key: {
                    if (p.type != 'any') 'type': p.type,
                    'description': p.doc,
                    if (p.options != null) 'enum': p.options,
                  },
                'token': {
                  'type': 'string',
                  'description': s.access == Access.host
                      ? 'the host key'
                      : 'your token from join'
                },
              },
              'required': [
                for (final MapEntry(:key, value: p) in s.params.entries)
                  if (p.required) key,
              ],
            },
            'annotations': {
              'readOnlyHint': s.reads,
              'destructiveHint': s.name == 'remove',
            },
          }
      ];
}

/// Calls a room over HTTP.
class RoomClient {
  RoomClient(this.base);

  /// Accepts "192.168.1.5", "192.168.1.5:47970" or a full http URL.
  factory RoomClient.parse(String text, {required int defaultPort}) {
    var t = text.trim();
    if (!t.contains('://')) t = 'http://$t';
    final u = Uri.tryParse(t);
    if (u == null || u.host.isEmpty || u.scheme != 'http') {
      throw const RoomError('that address does not look right');
    }
    return RoomClient(u.hasPort ? u : u.replace(port: defaultPort));
  }

  final Uri base;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5);
  String? token;

  Future<Object?> call(String action,
      [Map<String, Object?> args = const {}]) async {
    final r = await _http.postUrl(base.replace(path: '/api/$action'));
    r.headers.contentType = ContentType.json;
    if (token != null) r.headers.set('authorization', 'Bearer $token');
    r.write(jsonEncode(args));
    final reply = await r.close().timeout(const Duration(seconds: 45));
    final body = jsonDecode(await utf8.decodeStream(reply));
    if (reply.statusCode != 200) {
      throw RoomError('${(body as Map)['error']}');
    }
    return body;
  }

  void close() => _http.close(force: true);
}
