import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:game_room/game_room.dart';

/// Keeps the [Ledger] on this device: one JSON line for each event, only ever
/// added to, so a crash loses nothing and no hand rewrites the file.
class LedgerStore extends ChangeNotifier {
  LedgerStore._(this._file, this.ledger);

  /// The same object for the life of the app, also after a reset.
  final Ledger ledger;
  final File? _file;

  /// Lines that could not be read, for the settings page.
  int unread = 0;

  /// Set while the file cannot be written. Play goes on in memory.
  String? problem;

  /// [folder] null keeps everything in memory, for tests.
  static LedgerStore open(Directory? folder, {int start = 10000}) {
    final file = folder == null ? null : File('${folder.path}/ledger.jsonl');
    final store = LedgerStore._(file, Ledger(start: start));
    var torn = false;
    if (file != null && file.existsSync()) {
      final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
      torn = text.isNotEmpty && !text.endsWith('\n');
      for (final line in const LineSplitter().convert(text)) {
        if (line.trim().isEmpty) continue;
        try {
          store.ledger.replay((jsonDecode(line) as Map).cast());
        } on Object {
          store.unread++;
        }
      }
    }
    if (torn) store._write('\n'); // A crash cut the last line short.
    store.ledger.sink = store._add;
    if (file == null || !file.existsSync()) store._begin();
    store.ledger.closeLoose();
    return store;
  }

  void _begin() => _write('${jsonEncode({'t': 'start', 'chips': ledger.start})}\n');

  void _add(Map<String, Object?> e) {
    _write('${jsonEncode(e)}\n');
    notifyListeners();
  }

  void _write(String text) {
    try {
      _file?.writeAsStringSync(text, mode: FileMode.append, flush: true);
      problem = null;
    } on FileSystemException catch (e) {
      problem = 'Results are not being saved: ${e.osError?.message ?? e.message}';
    }
  }

  /// Starts over. The old results stay beside the new ones as
  /// ledger-before-reset.jsonl until the next reset.
  void reset({int? start}) {
    final f = _file;
    if (f != null && f.existsSync()) {
      f.renameSync('${f.parent.path}/ledger-before-reset.jsonl');
    }
    ledger.clear();
    if (start != null) ledger.start = start;
    _begin();
    notifyListeners();
  }
}
