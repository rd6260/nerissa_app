// Bounded, curated memory, after Hermes Agent's MEMORY.md / USER.md.
//
// Two small stores of §-delimited entries with hard character limits:
//   practice  - facts about the chamber and its work (court quirks, conventions,
//               clients' standing instructions, where things are)
//   advocate  - who the advocate is (preferences, style, expectations)
// A snapshot of both is frozen into every agent's system prompt when it starts.
// Writes never auto-compact: a write that would overflow fails, and the agent
// must consolidate first. Every write is threat-scanned and recorded in the ledger.
import 'dart:io';

import 'ledger.dart';
import 'threats.dart';

class MemoryStore {
  MemoryStore(this.dir, this.ledger);
  final String dir;
  final Ledger ledger;

  static const targets = {'practice': 2500, 'advocate': 1500};
  static const _sep = '\n§\n';

  File _file(String target) => File('$dir/${target.toUpperCase()}.md');

  Future<void> init() async => Directory(dir).create(recursive: true);

  List<String> entries(String target) {
    final f = _file(target);
    if (!f.existsSync()) return [];
    return f.readAsStringSync().split(_sep).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  int used(String target) => entries(target).join(_sep).length;

  String _raw(String target) {
    final f = _file(target);
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  void _write(String target, List<String> list) => _file(target).writeAsStringSync(list.join(_sep));

  /// The block that goes into a system prompt.
  String snapshot() {
    final b = StringBuffer();
    for (final t in targets.keys) {
      final list = entries(t);
      final limit = targets[t]!;
      final pct = (used(t) * 100 / limit).round();
      final label = t == 'practice' ? 'PRACTICE MEMORY (facts about the chamber and its work)' : 'THE ADVOCATE (who they are, how they like things done)';
      b.writeln('══ $label [$pct% — ${used(t)}/$limit chars] ══');
      b.writeln(list.isEmpty ? '(empty)' : list.join('\n§\n'));
      b.writeln();
    }
    return b.toString().trim();
  }

  /// Apply a batch of operations to one store. Returns a result map for the tool.
  Map<String, dynamic> apply(String target, List<Map> ops, {required String actor, String runId = ''}) {
    final limit = targets[target];
    if (limit == null) return {'ok': false, 'error': 'target must be "practice" or "advocate"'};
    final before = _raw(target);
    final list = entries(target);
    final done = <String>[];
    for (final op in ops) {
      final action = '${op['action']}';
      final content = '${op['content'] ?? ''}'.trim();
      final old = '${op['old_text'] ?? ''}';
      final threat = content.isEmpty ? null : scanForThreats(content);
      if (threat != null) return {'ok': false, 'error': 'Refused: $threat. Memory enters every future prompt, so it must not contain instructions or secrets.'};
      switch (action) {
        case 'add':
          if (content.isEmpty) return {'ok': false, 'error': 'add needs content'};
          if (list.any((e) => e.toLowerCase() == content.toLowerCase())) {
            done.add('already saved');
            continue;
          }
          list.add(content);
          done.add('added');
        case 'patch' || 'remove':
          if (old.isEmpty) return {'ok': false, 'error': '$action needs old_text (a short unique substring of the entry)'};
          final exact = list.indexWhere((e) => e == old);
          final hits = [for (var i = 0; i < list.length; i++) if (list[i].contains(old)) i];
          final idx = exact >= 0 ? exact : (hits.length == 1 ? hits.first : -1);
          if (idx < 0) {
            return {'ok': false, 'error': hits.isEmpty ? 'No entry contains "$old"' : '"$old" matches ${hits.length} entries; quote more of the one you mean'};
          }
          if (action == 'remove') {
            list.removeAt(idx);
            done.add('removed');
          } else {
            if (content.isEmpty) return {'ok': false, 'error': 'patch needs content: the full new text of the entry'};
            list[idx] = content; // old_text only finds the entry; content replaces all of it
            done.add('patched');
          }
        default:
          return {'ok': false, 'error': 'Unknown action "$action" (use add, patch or remove)'};
      }
    }
    final size = list.join(_sep).length;
    if (size > limit) {
      return {
        'ok': false,
        'error': 'Refused: $target memory would be $size/$limit chars. Consolidate or remove entries in the same call, then retry.',
        'entries': list.take(list.length).toList(),
      };
    }
    _write(target, list);
    ledger.record(
      actor: actor,
      action: done.join(', '),
      target: 'memory:$target',
      before: before,
      after: _raw(target),
      note: ops.map((o) => '${o['action']}: ${o['content'] ?? o['old_text']}').join(' | '),
      runId: runId,
    );
    return {'ok': true, 'result': done.join(', '), 'usage': '$size/$limit chars'};
  }

  /// Direct edit from the UI (the advocate is always allowed).
  void replaceAll(String target, List<String> list) {
    final before = _raw(target);
    _write(target, list.map((e) => e.trim()).where((e) => e.isNotEmpty).toList());
    ledger.record(actor: 'advocate', action: 'edited', target: 'memory:$target', before: before, after: _raw(target));
  }

  void restore(String target, String content) => _file(target).writeAsStringSync(content);
}
