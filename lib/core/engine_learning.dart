// The learning loop, recall and routines (after Hermes Agent).
//
//  * Every agent run is recorded in the recall store (SQLite FTS5).
//  * Runs queue up for review. When enough have accumulated, or at once on a
//    correction signal (the advocate edited a draft, or said "don't / always /
//    from now on ..."), a background reviewer agent re-reads them and patches
//    memory and skills through the same tools, with every change in the ledger.
//  * Routines run on a schedule as fresh agents and report to the inbox.
part of 'engine.dart';

const _none = Object();

final _correctionRe = RegExp(
    r"\b(don'?t|do not|stop|never|always|from now on|remember|i prefer|i'?d prefer|i like|i hate|instead of|too (long|short|formal|verbose|wordy)|wrong|not like this|next time)\b",
    caseSensitive: false);

extension _Learning on LocalEngine {
  String get soulPath => '$root/SOUL.md';
  String get soul {
    final f = File(soulPath);
    return f.existsSync() ? f.readAsStringSync().trim() : defaultSoul;
  }

  Map<String, dynamic> get _ls => db['learningState'] as Map<String, dynamic>;

  Future<void> _initLearning() async {
    await Directory('$root/learning').create(recursive: true);
    ledger = Ledger('$root/learning/ledger.jsonl');
    memory = MemoryStore('$root/memory', ledger);
    await memory.init();
    skills = SkillStore('$root/skills', ledger);
    await skills.init();
    recall = RecallStore('$root/learning/recall.db');
    mcp = McpServer(_toolDefs());
    await mcp.start();
    if (!File(soulPath).existsSync()) await File(soulPath).writeAsString('$defaultSoul\n');
    // The curator's deterministic pass, once per start.
    final archived = skills.curate();
    if (archived.isNotEmpty) events.add(AgentEvent('learned', 'Archived unused skills: ${archived.join(', ')}'));
    _startScheduler();
  }

  // ---------------------------------------------------------------- recall + queue
  void _afterRun(String agent, String prompt, String reply, {String caseId = ''}) {
    final c = caseId.isEmpty ? null : _find('cases', caseId);
    recall.add(agent: agent, caseId: caseId, caseTitle: '${c?['title'] ?? ''}', prompt: prompt, reply: reply);
    if (settings['learning'] != true) return;
    final pending = _ls['pending'] as List;
    pending.add({
      'agent': agent,
      'caseTitle': c?['title'] ?? '',
      'prompt': _clip(prompt, 1500),
      'reply': _clip(reply, 2500),
      'at': DateTime.now().toIso8601String(),
    });
    while (pending.length > 12) {
      pending.removeAt(0);
    }
    _save();
    final corrected = agent != 'research' && _correctionRe.hasMatch(prompt);
    final every = (settings['reviewEvery'] as num?)?.toInt() ?? 4;
    if (corrected) {
      _scheduleReview('correction in ${_agentName(agent)}');
    } else if (pending.length >= every) {
      _scheduleReview('$every new runs');
    }
  }

  void _onDraftEdited(Map<String, dynamic> d) {
    if (settings['learning'] != true) return;
    final ai = '${d['aiContent'] ?? ''}';
    final now = '${d['content'] ?? ''}';
    if (ai.isEmpty || now == ai || now == d['learnedFrom']) return;
    final diff = lineDiff(ai, now);
    if (diff.changed < 2 && (now.length - ai.length).abs() < 40) return; // trivial typo fixes
    d['learnedFrom'] = now;
    (_ls['pending'] as List).add({
      'agent': 'draft-edit',
      'caseTitle': '',
      'prompt': 'The advocate edited Nerissa\'s ${d['kind']} (${d['language']}). Skills consulted when drafting: ${(d['skillsUsed'] as List? ?? []).join(', ').ifEmpty('none')}.',
      'reply': 'DIFF. "- " = removed from Nerissa\'s draft, "+ " = added by the advocate. Lines starting with two spaces are unchanged context: '
          'they are NOT edits, so learn nothing from them.\n${_clip(diff.text, 6000)}',
      'at': DateTime.now().toIso8601String(),
    });
    _save();
    _scheduleReview('you edited a ${d['kind']}');
  }

  void _scheduleReview(String trigger) {
    if (_ls['running'] == true) {
      _ls['again'] = trigger;
      return;
    }
    unawaited(_review(trigger));
  }

  Future<Map<String, dynamic>> _review(String trigger) async {
    final pending = List<Map>.from((_ls['pending'] as List).cast<Map>());
    if (pending.isEmpty) return {'text': 'Nothing to review.'};
    _ls['running'] = true;
    _ls['pending'] = <dynamic>[];
    _save();
    final runId = 'r${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final b = StringBuffer('Review what happened since the last review ($trigger):\n');
    for (var i = 0; i < pending.length; i++) {
      final p = pending[i];
      b.writeln('\n### ${i + 1}. ${_agentName('${p['agent']}')}${'${p['caseTitle']}'.isNotEmpty ? ' (a case matter)' : ''}');
      b.writeln('ADVOCATE / TASK: ${p['prompt']}');
      b.writeln('NERISSA / RESULT: ${p['reply']}');
    }
    final record = <String, dynamic>{'id': runId, 'at': DateTime.now().toIso8601String(), 'trigger': trigger, 'items': pending.length};
    try {
      final r = await _run(
        agent: 'review',
        prompt: b.toString(),
        system: reviewSystem,
        tools: const [],
        nerissaTools: const ['memory', 'skills_list', 'skill_view', 'skill_manage'],
        cwd: '$root/learning',
        model: '${settings['learnModel'] ?? ''}',
        runId: runId,
        emit: (_) {},
        cancel: Completer<void>().future,
      );
      final changes = ledger.entries(limit: 50).where((e) => e['runId'] == runId).map((e) => e['id']).toList();
      record['summary'] = r.text.trim();
      record['changes'] = changes;
      if (changes.isNotEmpty) events.add(AgentEvent('learned', r.text.trim(), {'reviewId': runId}));
    } catch (e) {
      record['summary'] = 'Review failed: $e';
      record['changes'] = <dynamic>[];
    } finally {
      _ls['running'] = false;
      final reviews = _ls['reviews'] as List..insert(0, record);
      while (reviews.length > 40) {
        reviews.removeLast();
      }
      _save();
      events.add(const AgentEvent('changed'));
      final again = _ls.remove('again');
      if (again != null && (_ls['pending'] as List).isNotEmpty) unawaited(_review('$again'));
    }
    return record;
  }

  Map<String, dynamic> _learningSnapshot() => {
        'memory': {
          for (final t in MemoryStore.targets.keys)
            t: {'entries': memory.entries(t), 'used': memory.used(t), 'limit': MemoryStore.targets[t]},
        },
        'skills': skills.list().map((s) => s.toJson()).toList(),
        'routines': db['routines'],
        'inbox': db['inbox'],
        'learning': {
          'pending': (_ls['pending'] as List).length,
          'running': _ls['running'] == true,
          'reviews': _ls['reviews'],
          'recallCount': recall.count,
        },
      };

  // ---------------------------------------------------------------- extra calls
  Future<Object?> _callExtra(String method, Map<String, dynamic> a) async {
    switch (method) {
      case 'memory.save':
        memory.replaceAll('${a['target']}', (a['entries'] as List).map((e) => '$e').toList());
        return true;
      case 'skills.read':
        return skills.read('${a['name']}') ?? File('$root/skills/.archive/${a['name']}/SKILL.md').readAsStringSync();
      case 'skills.save':
        final name = '${a['name']}';
        if (!SkillStore.nameRe.hasMatch(name)) throw Exception('Use a lowercase name with dashes, e.g. written-statements');
        skills.saveByAdvocate(name, '${a['content']}');
        return true;
      case 'skills.archive':
        skills.archive('${a['name']}');
        return true;
      case 'skills.restore':
        skills.restoreArchived('${a['name']}');
        return true;
      case 'skills.archived':
        return skills.list(archived: true).map((s) => s.toJson()).toList();
      case 'ledger.list':
        return ledger.entries(limit: (a['limit'] as num?)?.toInt() ?? 100).map((e) => {...e, 'before': _clip('${e['before']}', 4000), 'after': _clip('${e['after']}', 4000)}).toList();
      case 'ledger.undo':
        return _undo('${a['id']}');
      case 'recall.search':
        return recall.search('${a['query'] ?? ''}', limit: 20);
      case 'recall.read':
        return recall.read((a['id'] as num).toInt());
      case 'soul.read':
        return soul;
      case 'soul.save':
        await File(soulPath).writeAsString('${a['text']}'.trim().isEmpty ? defaultSoul : '${a['text']}');
        return true;
      case 'learning.reviewNow':
        if ((_ls['pending'] as List).isEmpty) return {'summary': 'Nothing new to review.'};
        return _review('you asked');
      case 'routines.templates':
        return routineTemplates;
      case 'routines.save':
        return _saveRoutine(Map<String, dynamic>.from(a['routine'] as Map), by: 'advocate');
      case 'routines.delete':
        _coll('routines').removeWhere((r) => r['id'] == a['id']);
        _save();
        return true;
      case 'routines.run':
        final r = _find('routines', '${a['id']}') ?? (throw Exception('Routine not found'));
        unawaited(_runRoutine(r));
        return true;
      case 'inbox.read':
        _find('inbox', '${a['id']}')?['read'] = true;
        _save();
        return true;
      case 'inbox.delete':
        _coll('inbox').removeWhere((x) => x['id'] == a['id']);
        _save();
        return true;
    }
    return _none;
  }

  Map<String, dynamic> _undo(String id) {
    final e = ledger.find(id) ?? (throw Exception('Change not found'));
    final target = '${e['target']}';
    if (target.startsWith('memory:')) {
      final t = target.substring(7);
      final current = memory.entries(t).join('\n§\n');
      memory.restore(t, '${e['before']}');
      ledger.record(actor: 'advocate', action: 'undid: ${e['action']}', target: target, before: current, after: '${e['before']}');
    } else if (target.startsWith('skill:')) {
      final name = target.substring(6);
      final current = skills.read(name) ?? '';
      skills.restoreContent(name, '${e['before']}');
      ledger.record(actor: 'advocate', action: 'undid: ${e['action']}', target: target, before: current, after: '${e['before']}');
    }
    events.add(const AgentEvent('changed'));
    return {'ok': true};
  }

  // ---------------------------------------------------------------- routines
  Map<String, dynamic> _saveRoutine(Map<String, dynamic> r, {required String by}) {
    final schedule = Map<String, dynamic>.from(r['schedule'] as Map? ?? {'kind': 'daily', 'time': '08:00'});
    final next = nextRun(schedule, DateTime.now());
    final existing = '${r['id'] ?? ''}'.isEmpty ? null : _find('routines', '${r['id']}');
    final data = {
      'title': '${r['title'] ?? 'Routine'}',
      'action': r['action'] ?? 'agent',
      'prompt': '${r['prompt'] ?? ''}',
      'schedule': schedule,
      'enabled': r['enabled'] ?? true,
      'nextRunAt': next?.toIso8601String() ?? '',
    };
    if (existing != null) {
      existing.addAll(data);
      _save();
      return existing;
    }
    return _insert('routines', {...data, 'createdBy': by, 'lastRunAt': '', 'lastStatus': ''});
  }

  void _startScheduler() {
    // Catch up once on a run missed while the app was closed (within 12 h), then keep time.
    final now = DateTime.now();
    for (final r in _coll('routines').cast<Map<String, dynamic>>()) {
      final due = DateTime.tryParse('${r['nextRunAt']}');
      if (due != null && due.isBefore(now) && now.difference(due).inHours >= 12) {
        r['nextRunAt'] = nextRun(r['schedule'] as Map, now)?.toIso8601String() ?? '';
      }
    }
    Timer.periodic(const Duration(seconds: 30), (_) => _tickRoutines());
    Timer(const Duration(seconds: 5), _tickRoutines);
  }

  void _tickRoutines() {
    final now = DateTime.now();
    for (final r in _coll('routines').cast<Map<String, dynamic>>().toList()) {
      if (r['enabled'] == false || r['running'] == true) continue;
      final due = DateTime.tryParse('${r['nextRunAt']}');
      if (due == null || due.isAfter(now)) continue;
      unawaited(_runRoutine(r));
    }
  }

  Future<void> _runRoutine(Map<String, dynamic> r) async {
    if (r['running'] == true) return;
    r['running'] = true;
    r['nextRunAt'] = nextRun(r['schedule'] as Map, DateTime.now().add(const Duration(minutes: 1)))?.toIso8601String() ?? '';
    if (r['nextRunAt'] == '' && (r['schedule'] as Map)['kind'] == 'once') r['enabled'] = false;
    _save();
    events.add(const AgentEvent('changed'));
    String text;
    var ok = true;
    try {
      if (r['action'] == 'portal-sync') {
        text = await _portalSync();
      } else {
        final res = await _run(
          agent: 'routine',
          prompt: '${r['prompt']}',
          system: routineSystem(title: '${r['title']}', today: _todayText, profile: _profileText, practice: _practiceText),
          tools: const ['Read', 'Glob', 'Grep'],
          // No schedule_routine here: routines cannot create routines.
          nerissaTools: const ['skill_view', 'memory', 'session_search', 'add_task', 'complete_task', 'update_case'],
          cwd: root,
          emit: (_) {},
          cancel: Completer<void>().future,
        );
        text = res.text.trim();
        recall.add(agent: 'routine', prompt: '${r['title']}: ${r['prompt']}', reply: text);
      }
    } catch (e) {
      ok = false;
      text = 'The routine failed: ${'$e'.replaceFirst('Exception: ', '')}';
    }
    r['running'] = false;
    r['lastRunAt'] = DateTime.now().toIso8601String();
    r['lastStatus'] = ok ? 'ok' : 'failed';
    _insert('inbox', {'routineId': r['id'], 'title': r['title'], 'text': text, 'read': false, 'ok': ok});
    while (_coll('inbox').length > 60) {
      _coll('inbox').removeLast();
    }
    _save();
    await _notify('Nerissa · ${r['title']}', _clip(text.replaceAll(RegExp(r'[#*_`>]'), ''), 240));
    events.add(AgentEvent('routine', '${r['title']}'));
  }

  Future<String> _portalSync() async {
    final changes = <String>[];
    var n = 0;
    for (final c in _coll('cases').cast<Map<String, dynamic>>().toList()) {
      if ('${c['cnr']}'.isEmpty || c['source'] != 'demo-ecourts') continue;
      final before = '${c['nextHearing']}';
      await for (final _ in stream('clerk.sync', {'ref': c['cnr'], 'court': c['court'], 'brief': false})) {}
      n++;
      if ('${c['nextHearing']}' != before) changes.add('- ${c['title']}: next hearing now ${c['nextHearing']}');
    }
    return n == 0
        ? 'No portal-linked cases to sync.'
        : 'Synced $n case${n == 1 ? '' : 's'} with the court portal.\n\n${changes.isEmpty ? 'No changes in hearing dates.' : changes.join('\n')}';
  }

  Future<void> _notify(String title, String body) async {
    try {
      if (Platform.isLinux) await Process.run('notify-send', ['-a', 'Nerissa', title, body]);
    } catch (_) {/* best-effort */}
  }

  // ---------------------------------------------------------------- helpers
  static String _clip(String s, int n) => s.length <= n ? s : '${s.substring(0, n)}…';

  static String _agentName(String a) => const {
        'nerissa': 'Conversation with Nerissa',
        'docs': 'Document Q&A',
        'draft': 'Drafting',
        'draft-edit': 'Draft edited by the advocate',
        'research': 'Research',
        'clerk': 'AI Clerk',
        'brief': 'Daily brief',
        'routine': 'Routine',
      }[a] ??
      a;
}

String _toolLabel(String name) => name.startsWith('mcp__nerissa__') ? name.substring(14) : name;

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Line diff (LCS) between two texts, as "- old" / "+ new" lines with a little context.
({String text, int changed}) lineDiff(String a, String b) {
  final x = a.split('\n'), y = b.split('\n');
  if (x.length * y.length > 400000) {
    return (text: '- (draft too long to diff; final version follows)\n${y.map((l) => '+ $l').join('\n')}', changed: y.length);
  }
  final dp = List.generate(x.length + 1, (_) => List.filled(y.length + 1, 0));
  for (var i = x.length - 1; i >= 0; i--) {
    for (var j = y.length - 1; j >= 0; j--) {
      dp[i][j] = x[i] == y[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1]);
    }
  }
  final out = <String>[];
  var changed = 0, i = 0, j = 0, sinceChange = 99;
  final keep = <String>[];
  while (i < x.length || j < y.length) {
    if (i < x.length && j < y.length && x[i] == y[j]) {
      if (sinceChange < 2) {
        out.add('  ${x[i]}');
      } else if (x[i].trim().isNotEmpty) {
        keep.add('  ${x[i]}');
      }
      sinceChange++;
      i++;
      j++;
    } else if (j < y.length && (i >= x.length || dp[i][j + 1] >= dp[i + 1][j])) {
      if (keep.isNotEmpty) out.add(keep.removeLast());
      keep.clear();
      out.add('+ ${y[j++]}');
      changed++;
      sinceChange = 0;
    } else {
      if (keep.isNotEmpty) out.add(keep.removeLast());
      keep.clear();
      out.add('- ${x[i++]}');
      changed++;
      sinceChange = 0;
    }
  }
  return (text: out.join('\n'), changed: changed);
}
