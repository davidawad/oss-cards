import 'dart:convert';
import 'dart:io';

/// Every finished hand or round in full, one file for each session, one JSON
/// line for each hand.
class HandArchive {
  HandArchive(Directory? folder)
      : _dir = folder == null ? null : Directory('${folder.path}/hands');
  final Directory? _dir;

  /// Without a folder, for tests.
  final Map<String, List<Map<String, Object?>>> _memory = {};

  /// Sessions kept; the oldest go first.
  static const keep = 400;

  File _file(String session) =>
      File('${_dir!.path}/${session.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_')}.jsonl');

  void add(String session, Map<String, Object?> hand) {
    if (_dir == null) {
      (_memory[session] ??= []).add(hand);
      return;
    }
    try {
      final f = _file(session);
      if (!f.existsSync()) {
        _dir.createSync(recursive: true);
        _trim();
      }
      f.writeAsStringSync('${jsonEncode(hand)}\n', mode: FileMode.append);
    } on FileSystemException {
      // The ledger already says when saving fails; play goes on.
    }
  }

  void _trim() {
    final all = _dir!.listSync().whereType<File>().toList()
      ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    for (final f in all.take(all.length - keep + 1 > 0 ? all.length - keep + 1 : 0)) {
      f.deleteSync();
    }
  }

  List<Map<String, Object?>> read(String session) {
    if (_dir == null) return _memory[session] ?? const [];
    final f = _file(session);
    if (!f.existsSync()) return const [];
    return [
      for (final line in f.readAsLinesSync()) ?_parse(line)
    ];
  }

  static Map<String, Object?>? _parse(String line) {
    try {
      return (jsonDecode(line) as Map).cast();
    } on Object {
      return null; // A crash cut this line short.
    }
  }

  void clear() {
    _memory.clear();
    final d = _dir;
    if (d != null && d.existsSync()) d.deleteSync(recursive: true);
  }
}
