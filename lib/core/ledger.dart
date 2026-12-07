// Append-only audit ledger of everything Nerissa changes about itself: memory
// writes, skill creates/patches, archives. Each entry keeps the before/after
// text so any single change can be undone (Hermes's curator ledger).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

class Ledger {
  Ledger(this.path);
  final String path;

  /// Called after every record, so the app can surface what was learned.
  void Function(Map<String, dynamic> entry)? onRecord;

  Map<String, dynamic> record({
    required String actor, // review | agent | advocate | curator | routine
    required String action,
    required String target, // memory:practice | memory:advocate | skill:<name>
    required String before,
    required String after,
    String note = '',
    String runId = '',
  }) {
    final e = {
      'id': 'l${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(999)}',
      'at': DateTime.now().toIso8601String(),
      'actor': actor,
      'action': action,
      'target': target,
      'note': note,
      'runId': runId,
      'before': before,
      'after': after,
    };
    File(path).writeAsStringSync('${jsonEncode(e)}\n', mode: FileMode.append, flush: true);
    onRecord?.call(e);
    return e;
  }

  List<Map<String, dynamic>> entries({int limit = 200}) {
    final f = File(path);
    if (!f.existsSync()) return [];
    final lines = f.readAsLinesSync().where((l) => l.trim().isNotEmpty).toList();
    return lines.reversed.take(limit).map((l) => Map<String, dynamic>.from(jsonDecode(l) as Map)).toList();
  }

  Map<String, dynamic>? find(String id) {
    for (final e in entries(limit: 100000)) {
      if (e['id'] == id) return e;
    }
    return null;
  }
}
