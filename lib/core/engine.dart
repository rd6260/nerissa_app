// The Nerissa engine: the practice's records plus the agents that work on them.
//
// The UI only ever talks to an [Engine] through two primitives:
//   call(method, args)    -> JSON result
//   stream(method, args)  -> AgentEvents from a running agent
// [LocalEngine] runs on the desktop (JSON store + Claude Code CLI). The Android
// app uses RemoteEngine (hub.dart), which forwards the same calls over the LAN.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'claude_cli.dart';
import 'ecourts.dart' as ecourts;
import 'ledger.dart';
import 'mcp_server.dart';
import 'memory.dart';
import 'models.dart';
import 'prompts.dart';
import 'recall.dart';
import 'routines.dart';
import 'skills.dart';

part 'engine_learning.dart';
part 'engine_tools.dart';

abstract class Engine {
  bool get isLocal;
  String get label;
  Future<dynamic> call(String method, [Map<String, dynamic> args = const {}]);
  Stream<AgentEvent> stream(String method, [Map<String, dynamic> args = const {}]);
}

typedef Emit = void Function(AgentEvent);

class LocalEngine implements Engine {
  LocalEngine._(this.root);

  final String root;
  late Map<String, dynamic> db;
  String? claudeVersion;
  void Function(Map<String, dynamic> settings)? onSettingsChanged;

  late final Ledger ledger;
  late final MemoryStore memory;
  late final SkillStore skills;
  late final RecallStore recall;
  late final McpServer mcp;

  /// App-level notifications: something was learned, a routine ran, data changed.
  final events = StreamController<AgentEvent>.broadcast();

  @override
  bool get isLocal => true;
  @override
  String get label => 'This computer';

  String get _dbFile => '$root/db.json';
  String get casesDir => '$root/cases';
  String get styleDir => '$root/my-drafts';
  String get researchDir => '$root/research';
  String caseDir(Map c) => '$casesDir/${c['folder']}';
  String docsDir(Map c) => '${caseDir(c)}/documents';

  static Future<LocalEngine> open() async {
    final env = Platform.environment;
    final root = env['NERISSA_DATA'] ?? '${env['HOME'] ?? env['USERPROFILE'] ?? '.'}/Nerissa';
    final e = LocalEngine._(root);
    await e._load();
    await e._initLearning();
    e.claudeVersion = await ClaudeCli.version();
    return e;
  }

  Future<void> _load() async {
    for (final d in [root, casesDir, styleDir, researchDir]) {
      await Directory(d).create(recursive: true);
    }
    final f = File(_dbFile);
    db = f.existsSync() ? jsonDecode(await f.readAsString()) as Map<String, dynamic> : <String, dynamic>{};
    db.putIfAbsent('profile', () => {'name': 'Advocate', 'courts': ['Supreme Court of India']});
    db.putIfAbsent('settings', () => <String, dynamic>{});
    final s = db['settings'] as Map<String, dynamic>;
    s.putIfAbsent('model', () => '');
    s.putIfAbsent('lanAccess', () => false);
    s.putIfAbsent('port', () => 7420);
    s.putIfAbsent('token', () => _code(10));
    s.putIfAbsent('learning', () => true);
    s.putIfAbsent('reviewEvery', () => 4);
    s.putIfAbsent('learnModel', () => '');
    db.putIfAbsent('learningState', () => <String, dynamic>{'pending': <dynamic>[], 'reviews': <dynamic>[]});
    for (final k in ['cases', 'tasks', 'drafts', 'research', 'threads', 'routines', 'inbox']) {
      db.putIfAbsent(k, () => <dynamic>[]);
    }
    await _flush();
  }

  Timer? _saveTimer;
  void _save() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 80), _flush);
  }

  Future<void> _flush() async {
    final tmp = File('$_dbFile.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(db));
    await tmp.rename(_dbFile);
  }

  Map<String, dynamic> get settings => db['settings'] as Map<String, dynamic>;
  List<dynamic> _coll(String k) => db[k] as List<dynamic>;
  Map<String, dynamic>? _find(String coll, String id) =>
      _coll(coll).cast<Map<String, dynamic>>().where((x) => x['id'] == id).firstOrNull;

  Map<String, dynamic> _insert(String coll, Map<String, dynamic> item) {
    final rec = {'id': '${coll[0]}${_code(8).toLowerCase()}', 'createdAt': DateTime.now().toIso8601String(), ...item};
    _coll(coll).insert(0, rec);
    _save();
    return rec;
  }

  Map<String, dynamic> _caseOr404(String id) => _find('cases', id) ?? (throw Exception('Case not found'));

  // ------------------------------------------------------------------ calls
  @override
  Future<dynamic> call(String method, [Map<String, dynamic> a = const {}]) async {
    switch (method) {
      case 'snapshot':
        return _snapshot();
      case 'profile.update':
        (db['profile'] as Map).addAll(Map<String, dynamic>.from(a['patch'] as Map));
        _save();
        return true;
      case 'settings.update':
        final patch = Map<String, dynamic>.from(a['patch'] as Map)..remove('token');
        settings.addAll(patch);
        _save();
        onSettingsChanged?.call(settings);
        return true;
      case 'settings.newToken':
        settings['token'] = _code(10);
        _save();
        onSettingsChanged?.call(settings);
        return settings['token'];

      case 'case.add':
        return _upsertCase(Map<String, dynamic>.from(a['case'] as Map), source: 'manual');
      case 'case.update':
        final c = _caseOr404(a['id'] as String);
        c.addAll(Map<String, dynamic>.from(a['patch'] as Map));
        _syncHearingTask(c);
        _save();
        return c;
      case 'case.delete':
        _coll('cases').removeWhere((x) => x['id'] == a['id']);
        _coll('tasks').removeWhere((x) => x['caseId'] == a['id']);
        _coll('threads').removeWhere((x) => x['caseId'] == a['id']);
        _save();
        return true; // documents stay on disk on purpose

      case 'task.add':
        return _insert('tasks', {
          'title': a['title'],
          'due': a['due'] ?? '',
          'caseId': a['caseId'] ?? '',
          'kind': a['kind'] ?? 'task',
          'done': false,
          'createdBy': 'advocate',
        });
      case 'task.update':
        final t = _find('tasks', a['id'] as String);
        t?.addAll(Map<String, dynamic>.from(a['patch'] as Map));
        _save();
        return t;
      case 'task.delete':
        _coll('tasks').removeWhere((x) => x['id'] == a['id']);
        _save();
        return true;

      case 'docs.list':
        return _listDir(docsDir(_caseOr404(a['caseId'] as String)));
      case 'docs.read':
        final f = File(_safeJoin(docsDir(_caseOr404(a['caseId'] as String)), a['name'] as String));
        return base64Encode(await f.readAsBytes());
      case 'docs.upload':
        final dir = docsDir(_caseOr404(a['caseId'] as String));
        await Directory(dir).create(recursive: true);
        await File(_safeJoin(dir, a['name'] as String)).writeAsBytes(base64Decode(a['b64'] as String));
        return true;
      case 'docs.delete':
        final f = File(_safeJoin(docsDir(_caseOr404(a['caseId'] as String)), a['name'] as String));
        if (f.existsSync()) await f.delete();
        return true;
      case 'docs.path':
        return docsDir(_caseOr404(a['caseId'] as String));
      case 'brief.read':
        final f = File('${caseDir(_caseOr404(a['caseId'] as String))}/brief.md');
        return f.existsSync() ? await f.readAsString() : '';

      case 'draft.update':
        final d = _find('drafts', a['id'] as String);
        d?.addAll(Map<String, dynamic>.from(a['patch'] as Map));
        _save();
        if (d != null && (a['patch'] as Map).containsKey('content')) _onDraftEdited(d);
        return true;
      case 'draft.delete':
        _coll('drafts').removeWhere((x) => x['id'] == a['id']);
        _save();
        return true;
      case 'draft.exportDoc':
        return _exportDoc(_find('drafts', a['id'] as String) ?? (throw Exception('Draft not found')));

      case 'style.list':
        return _listDir(styleDir);
      case 'style.upload':
        await File(_safeJoin(styleDir, a['name'] as String)).writeAsBytes(base64Decode(a['b64'] as String));
        return true;
      case 'style.delete':
        final f = File(_safeJoin(styleDir, a['name'] as String));
        if (f.existsSync()) await f.delete();
        return true;

      case 'research.delete':
        _coll('research').removeWhere((x) => x['id'] == a['id']);
        _save();
        return true;
      case 'thread.clear':
        _coll('threads').removeWhere((x) => x['kind'] == a['kind'] && (x['caseId'] ?? '') == (a['caseId'] ?? ''));
        _save();
        return true;
    }
    final extra = await _callExtra(method, a);
    if (!identical(extra, _none)) return extra;
    throw Exception('Unknown method: $method');
  }

  Map<String, dynamic> _snapshot() => {
        'profile': db['profile'],
        'settings': {
          'model': settings['model'],
          'lanAccess': settings['lanAccess'],
          'port': settings['port'],
          'dataDir': root,
          'claudeVersion': claudeVersion,
          'learning': settings['learning'],
          'reviewEvery': settings['reviewEvery'],
          'learnModel': settings['learnModel'],
        },
        ..._learningSnapshot(),
        'cases': db['cases'],
        'tasks': db['tasks'],
        'drafts': db['drafts'],
        'research': db['research'],
        'threads': db['threads'],
        'connector': ecourts.connectorInfo(),
      };

  Future<List<Map<String, dynamic>>> _listDir(String dir) async {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    final out = <Map<String, dynamic>>[];
    await for (final e in d.list()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      if (name.startsWith('.')) continue;
      final st = await e.stat();
      out.add(DocFile(name, st.size, st.modified.toIso8601String()).toJson());
    }
    out.sort((x, y) => (x['name'] as String).compareTo(y['name'] as String));
    return out;
  }

  // ---------------------------------------------------------------- streams
  @override
  Stream<AgentEvent> stream(String method, [Map<String, dynamic> a = const {}]) {
    final ctrl = StreamController<AgentEvent>();
    final cancel = Completer<void>();
    ctrl.onCancel = () {
      if (!cancel.isCompleted) cancel.complete();
    };
    void emit(AgentEvent e) {
      if (!ctrl.isClosed) ctrl.add(e);
    }

    () async {
      try {
        final done = switch (method) {
          'nerissa.chat' => await _chat(a['message'] as String, emit, cancel.future),
          'nerissa.brief' => await _dailyBrief(emit, cancel.future),
          'clerk.sync' => await _clerkSync(a, emit, cancel.future),
          'clerk.brief' => await _clerkBrief(_caseOr404(a['caseId'] as String), emit, cancel.future),
          'docs.ask' => await _askDocs(a, emit, cancel.future),
          'draft.create' => await _draft(a, emit, cancel.future),
          'research.ask' => await _research(a, emit, cancel.future),
          _ => throw Exception('Unknown agent: $method'),
        };
        emit(AgentEvent('done', '', done));
      } catch (e) {
        emit(AgentEvent('error', e.toString().replaceFirst('Exception: ', '')));
      } finally {
        await _flush();
        await ctrl.close();
      }
    }();
    return ctrl.stream;
  }

  /// One agent run: the shared context (persona, frozen memory, skills index)
  /// is prepended to the agent's own prompt, and [nerissaTools] are served to
  /// it over MCP for the duration of the run.
  Future<ClaudeResult> _run({
    required String agent,
    required String prompt,
    required String system,
    required List<String> tools,
    List<String> nerissaTools = const [],
    required String cwd,
    List<String> addDirs = const [],
    String caseId = '',
    String model = '',
    String runId = '',
    required Emit emit,
    required Future<void> cancel,
  }) async {
    final run = mcp.open((id) => RunScope(
          id: runId.isEmpty ? id : runId,
          agent: agent,
          tools: nerissaTools.toSet(),
          caseId: caseId,
          onEvent: (type, text) => emit(AgentEvent(type, text)),
        ));
    try {
      final context = sharedContext(
        soul: soul,
        memory: memory.snapshot(),
        skillsIndex: skills.index(),
        canRemember: nerissaTools.contains('memory'),
        canRecall: nerissaTools.contains('session_search'),
      );
      return await ClaudeCli.run(
        prompt: prompt,
        system: '$context\n\n# Your task\n$system',
        tools: tools,
        cwd: cwd,
        addDirs: addDirs,
        model: model.isNotEmpty ? model : '${settings['model'] ?? ''}',
        mcpConfig: nerissaTools.isEmpty ? '' : run.config,
        mcpTools: run.allowed,
        onEvent: emit,
        cancel: cancel,
      );
    } finally {
      mcp.close(run.scope);
    }
  }

  // ---- Nerissa (chief of staff) --------------------------------------------
  String get _profileText {
    final p = db['profile'] as Map;
    return [
      'Name: ${p['fullName'] ?? p['name']}',
      if ((p['enrolment'] ?? '').toString().isNotEmpty) 'Enrolment: ${p['enrolment']}',
      'Practises in: ${(p['courts'] as List? ?? []).join(', ')}',
      if ((p['chamber'] ?? '').toString().isNotEmpty) 'Chamber: ${p['chamber']}',
    ].join('\n');
  }

  String get _practiceText {
    final b = StringBuffer('CASES (id | title | court | number | stage | next hearing | folder):\n');
    for (final c in _coll('cases').cast<Map>()) {
      b.writeln('- ${c['id']} | ${c['title']} | ${c['court']} | ${c['caseNumber']} | ${c['stage']} | '
          '${c['nextHearing']} (${c['purpose']}) | cases/${c['folder']}');
    }
    b.writeln('\nOPEN TASKS (id | due | kind | title | caseId):');
    for (final t in _coll('tasks').cast<Map>().where((t) => t['done'] != true)) {
      b.writeln('- ${t['id']} | ${t['due']} | ${t['kind']} | ${t['title']} | ${t['caseId']}');
    }
    final drafts = _coll('drafts').cast<Map>().take(5);
    if (drafts.isNotEmpty) {
      b.writeln('\nRECENT DRAFTS:');
      for (final d in drafts) {
        b.writeln('- ${d['title']} (${'${d['createdAt']}'.split('T').first})');
      }
    }
    return b.toString();
  }

  String get _todayText {
    final n = DateTime.now();
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return '${days[n.weekday - 1]}, ${n.toIso8601String().substring(0, 10)}';
  }

  Map<String, dynamic> _thread(String kind, [String caseId = '']) {
    final existing = _coll('threads').cast<Map<String, dynamic>>().where((t) => t['kind'] == kind && (t['caseId'] ?? '') == caseId);
    return existing.isNotEmpty ? existing.first : _insert('threads', {'kind': kind, 'caseId': caseId, 'messages': <dynamic>[]});
  }

  String _historyPrompt(Map<String, dynamic> thread, String message) {
    final msgs = (thread['messages'] as List).cast<Map>();
    final recent = msgs.length > 10 ? msgs.sublist(msgs.length - 10) : msgs;
    if (recent.isEmpty) return message;
    final h = recent.map((m) => '${m['role'] == 'user' ? 'ADVOCATE' : 'YOU'}: ${m['text']}').join('\n\n');
    return 'Conversation so far:\n$h\n\nADVOCATE: $message';
  }

  Future<Map<String, dynamic>> _chat(String message, Emit emit, Future<void> cancel) async {
    final thread = _thread('nerissa');
    final prompt = _historyPrompt(thread, message);
    (thread['messages'] as List).add(ChatMessage('user', message).toJson());
    _save();
    final applied = <String>[];
    final r = await _run(
      agent: 'nerissa',
      prompt: prompt,
      system: nerissaSystem(today: _todayText, profile: _profileText, practice: _practiceText),
      tools: const ['Read', 'Glob', 'Grep'],
      nerissaTools: chatTools,
      cwd: root,
      emit: (e) {
        if (e.type == 'action') applied.add(e.text);
        emit(e);
      },
      cancel: cancel,
    );
    final text = r.text.trim();
    (thread['messages'] as List).add(ChatMessage('assistant', text,
        tools: r.tools.map((t) => '${_toolLabel(t['name']!)}: ${t['detail']}').toList(), actions: applied).toJson());
    _save();
    _afterRun('nerissa', message, text);
    return {'text': text, 'actions': applied};
  }

  Future<Map<String, dynamic>> _dailyBrief(Emit emit, Future<void> cancel) async {
    final r = await _run(
      agent: 'brief',
      prompt: 'Write my daily brief.',
      system: dailyBriefSystem(today: _todayText, profile: _profileText, practice: _practiceText),
      tools: const [],
      nerissaTools: const ['skill_view', 'session_search'],
      cwd: root,
      emit: emit,
      cancel: cancel,
    );
    db['lastBrief'] = {'date': _todayText, 'text': r.text};
    return {'text': r.text};
  }

  // ---- AI Clerk ------------------------------------------------------------
  Map<String, dynamic> _upsertCase(Map<String, dynamic> data, {required String source}) {
    final cnr = '${data['cnr'] ?? ''}';
    var c = cnr.isEmpty ? null : _coll('cases').cast<Map<String, dynamic>>().where((x) => x['cnr'] == cnr).firstOrNull;
    if (c == null) {
      final folder = _safeName('${data['caseNumber'] ?? ''} ${data['title'] ?? 'Case'}'.trim());
      c = _insert('cases', {'folder': folder, 'notes': '', 'source': source, ...data});
    } else {
      c.addAll(data);
    }
    Directory(docsDir(c)).createSync(recursive: true);
    _syncHearingTask(c);
    _save();
    return c;
  }

  /// Keep exactly one open "hearing" task per case, tracking its next date.
  void _syncHearingTask(Map<String, dynamic> c) {
    final key = 'hearing:${c['id']}';
    final tasks = _coll('tasks').cast<Map<String, dynamic>>();
    final existing = tasks.where((t) => t['key'] == key).firstOrNull;
    final date = '${c['nextHearing'] ?? ''}';
    if (date.isEmpty) return;
    final title = 'Hearing: ${c['title']} — ${c['purpose'] ?? ''}';
    if (existing == null) {
      _insert('tasks', {'key': key, 'title': title, 'due': date, 'caseId': c['id'], 'kind': 'hearing', 'done': false, 'createdBy': 'clerk'});
    } else if (existing['due'] != date || existing['title'] != title) {
      existing.addAll({'due': date, 'title': title, 'done': false, 'notifiedOn': null});
    }
  }

  void _addTaskOnce(String key, Map<String, dynamic> t) {
    if (_coll('tasks').cast<Map>().any((x) => x['key'] == key)) return;
    _insert('tasks', {'key': key, 'done': false, ...t});
  }

  Future<Map<String, dynamic>> _clerkSync(Map a, Emit emit, Future<void> cancel) async {
    final ref = '${a['ref'] ?? ''}', court = '${a['court'] ?? ''}';
    emit(AgentEvent('step', 'Connecting to the ${court.isEmpty ? 'court' : court} portal (demo connector)'));
    final pc = await ecourts.fetchCase(ref, court);
    final data = {...pc.data, 'syncedAt': DateTime.now().toIso8601String()};
    if ('${a['client'] ?? ''}'.isNotEmpty) data['client'] = a['client'];
    if ('${a['side'] ?? ''}'.isNotEmpty) data['side'] = a['side'];
    emit(AgentEvent('step', 'Found ${data['caseNumber']}: ${data['title']}'));

    final c = _upsertCase(data, source: 'demo-ecourts');
    emit(AgentEvent('step', 'Filed it under cases/${c['folder']}/'));
    for (final d in pc.documents) {
      await File(_safeJoin(docsDir(c), d.name)).writeAsString(d.content);
      emit(AgentEvent('step', 'Downloaded ${d.name}'));
    }

    final hearing = parseDay('${c['nextHearing']}');
    if (hearing != null) {
      emit(AgentEvent('step', 'Next hearing ${c['nextHearing']}: reminder set'));
      final prep = hearing.subtract(const Duration(days: 1));
      if (!prep.isBefore(today0)) {
        _addTaskOnce('prep:${c['id']}:${c['nextHearing']}', {
          'title': 'Prepare for hearing tomorrow: ${c['title']}',
          'due': prep.toIso8601String().substring(0, 10),
          'caseId': c['id'],
          'kind': 'reminder',
          'createdBy': 'clerk',
        });
      }
    }
    for (final d in pc.deadlines) {
      _addTaskOnce('portal:${c['id']}:${d.title}', {'title': d.title, 'due': d.date, 'caseId': c['id'], 'kind': 'deadline', 'createdBy': 'clerk'});
      emit(AgentEvent('step', 'Deadline noted: ${d.title}'));
    }
    _save();
    if (a['brief'] == false) return {'caseId': c['id']};

    emit(const AgentEvent('step', 'Reading the file and preparing a case brief'));
    final b = await _clerkBrief(c, emit, cancel);
    return {'caseId': c['id'], ...b};
  }

  Future<Map<String, dynamic>> _clerkBrief(Map<String, dynamic> c, Emit emit, Future<void> cancel) async {
    final r = await _run(
      agent: 'clerk',
      prompt: 'Prepare the case brief now.',
      system: clerkSystem(const JsonEncoder.withIndent(' ').convert(_publicCase(c))),
      tools: const ['Read', 'Glob', 'Grep'],
      nerissaTools: const ['skill_view', 'memory'],
      caseId: c['id'] as String,
      cwd: caseDir(c),
      emit: emit,
      cancel: cancel,
    );
    final ex = extractBlock(r.text, 'clerk-json');
    await File('${caseDir(c)}/brief.md').writeAsString(ex.rest);
    final meta = ex.data is Map ? ex.data as Map : const {};
    if (meta['summary'] != null) c['summary'] = meta['summary'];
    c['briefAt'] = DateTime.now().toIso8601String();
    for (final k in (meta['keyDates'] as List? ?? const []).cast<Map>()) {
      final day = parseDay('${k['date']}');
      if (day == null || day.isBefore(today0)) continue;
      _addTaskOnce('brief:${c['id']}:${k['date']}:${k['title']}',
          {'title': '${k['title']}', 'due': '${k['date']}', 'caseId': c['id'], 'kind': 'deadline', 'createdBy': 'clerk'});
      emit(AgentEvent('action', 'Deadline from documents: ${k['title']} (${k['date']})'));
    }
    _save();
    recall.add(agent: 'clerk', caseId: '${c['id']}', caseTitle: '${c['title']}', prompt: 'Case brief', reply: ex.rest);
    return {'brief': ex.rest};
  }

  Map<String, dynamic> _publicCase(Map c) => Map<String, dynamic>.from(c)..removeWhere((k, _) => ['folder', 'source', 'createdAt', 'updatedAt'].contains(k));

  // ---- Document analysis ---------------------------------------------------
  Future<Map<String, dynamic>> _askDocs(Map a, Emit emit, Future<void> cancel) async {
    final c = _caseOr404('${a['caseId']}');
    final language = '${a['language'] ?? 'English'}';
    final q = '${a['question']}';
    final thread = _thread('docs', c['id'] as String);
    final prompt = _historyPrompt(thread, q);
    (thread['messages'] as List).add(ChatMessage('user', q).toJson());
    final r = await _run(
      agent: 'docs',
      prompt: prompt,
      system: docsSystem(const JsonEncoder.withIndent(' ').convert(_publicCase(c)), language),
      tools: const ['Read', 'Glob', 'Grep'],
      nerissaTools: const ['skill_view', 'memory', 'session_search'],
      caseId: c['id'] as String,
      cwd: caseDir(c),
      emit: emit,
      cancel: cancel,
    );
    (thread['messages'] as List)
        .add(ChatMessage('assistant', r.text.trim(), tools: r.tools.map((t) => '${t['name']}: ${t['detail']}').toList()).toJson());
    _save();
    _afterRun('docs', q, r.text.trim(), caseId: '${c['id']}');
    return {'text': r.text.trim()};
  }

  // ---- Drafting ------------------------------------------------------------
  Future<Map<String, dynamic>> _draft(Map a, Emit emit, Future<void> cancel) async {
    final kind = '${a['kind'] ?? 'Legal notice'}';
    final language = '${a['language'] ?? 'English'}';
    final c = '${a['caseId'] ?? ''}'.isEmpty ? null : _caseOr404('${a['caseId']}');
    final styles = (await _listDir(styleDir)).map((e) => e['name'] as String).toList();
    final prompt = StringBuffer('Draft a $kind.\n\nInstructions from the advocate:\n${a['instructions'] ?? '(none)'}\n');
    if ('${a['recipient'] ?? ''}'.isNotEmpty) prompt.writeln('\nAddressed to: ${a['recipient']}');
    if (c != null) {
      prompt.writeln('\nCase record:\n${const JsonEncoder.withIndent(' ').convert(_publicCase(c))}');
      prompt.writeln('\nCase folder (current directory): documents/ and brief.md');
    }
    if (styles.isNotEmpty) prompt.writeln('\nStyle library ($styleDir):\n${styles.map((s) => '- $s').join('\n')}');

    final r = await _run(
      agent: 'draft',
      prompt: prompt.toString(),
      system: draftSystem(kind: kind, language: language, hasStyle: styles.isNotEmpty, profile: _profileText),
      tools: const ['Read', 'Glob', 'Grep'],
      nerissaTools: const ['skill_view', 'memory', 'session_search'],
      caseId: '${c?['id'] ?? ''}',
      cwd: c != null ? caseDir(c) : styleDir,
      addDirs: [if (c != null) styleDir],
      emit: emit,
      cancel: cancel,
    );
    final content = r.text.trim();
    final subject = RegExp(r'^Subject:\s*(.+)$', multiLine: true).firstMatch(content)?.group(1);
    final d = _insert('drafts', {
      'kind': kind,
      'language': language,
      'caseId': c?['id'] ?? '',
      'instructions': a['instructions'] ?? '',
      'title': subject ?? '$kind${c != null ? ' — ${c['title']}' : ''}',
      'content': content,
      'aiContent': content,
      'styleSamples': styles.length,
      'skillsUsed': r.tools.where((t) => t['name'] == 'mcp__nerissa__skill_view').map((t) => t['detail']).toSet().toList(),
    });
    _afterRun('draft', 'Draft a $kind. ${a['instructions'] ?? ''}', content, caseId: '${c?['id'] ?? ''}');
    return {'draftId': d['id'], 'text': content};
  }

  /// Word opens HTML saved as .doc, which keeps the prototype dependency-free.
  Future<String> _exportDoc(Map d) async {
    final dir = Directory('$root/exports');
    await dir.create(recursive: true);
    final html = markdownToSimpleHtml('${d['content']}');
    final path = '${dir.path}/${_safeName('${d['title']}')}.doc';
    await File(path).writeAsString('<html><head><meta charset="utf-8"><style>body{font-family:"Times New Roman";font-size:14pt;line-height:1.5}'
        'h1,h2,h3{text-align:center}</style></head><body>$html</body></html>');
    return path;
  }

  // ---- Research ------------------------------------------------------------
  Future<Map<String, dynamic>> _research(Map a, Emit emit, Future<void> cancel) async {
    final q = '${a['query']}';
    final c = '${a['caseId'] ?? ''}'.isEmpty ? null : _find('cases', '${a['caseId']}');
    final prompt = c == null ? q : '$q\n\nContext: this is for ${c['title']} (${c['caseNumber']}, ${c['court']}).';
    final r = await _run(
      agent: 'research',
      prompt: prompt,
      system: a['deep'] == true
          ? '$researchSystem\n\nDEEP MODE: split the question into 2–4 independent sub-questions and give each to a sub-researcher with the Task tool, in parallel. Each must open and cite its sources. Then verify and merge their findings.'
          : researchSystem,
      tools: [if (a['deep'] == true) 'Task', 'WebSearch', 'WebFetch'],
      nerissaTools: const ['skill_view', 'memory', 'session_search'],
      caseId: '${c?['id'] ?? ''}',
      cwd: researchDir,
      emit: emit,
      cancel: cancel,
    );
    final opened = r.tools.where((t) => t['name'] == 'WebFetch').map((t) => _normUrl(t['detail']!)).toSet();
    final ex = extractBlock(r.text, 'sources');
    final sources = (ex.data is List ? (ex.data as List).cast<Map>() : const <Map>[]).map((s) {
      final src = Source.fromJson(s);
      return Source(
        n: src.n,
        title: src.title,
        court: src.court,
        year: src.year,
        citation: src.citation,
        url: src.url,
        note: src.note,
        opened: src.url.isNotEmpty && opened.contains(_normUrl(src.url)),
      ).toJson();
    }).toList();
    final entry = _insert('research', {
      'query': q,
      'caseId': c?['id'] ?? '',
      'answer': ex.rest,
      'sources': sources,
      'searches': r.tools.where((t) => t['name'] == 'WebSearch').map((t) => t['detail']).toList(),
      'opened': opened.toList(),
      'deep': a['deep'] == true,
    });
    _afterRun('research', q, ex.rest, caseId: '${c?['id'] ?? ''}');
    return {'researchId': entry['id'], 'text': ex.rest, 'sources': sources};
  }

  static String _normUrl(String u) => u.trim().replaceFirst(RegExp(r'^https?://(www\.)?'), '').replaceFirst(RegExp(r'[/#?]+$'), '');

  // ---- reminders (desktop notifications) -------------------------------------
  Future<void> notifyDueTasks() async {
    final todayIso = today0.toIso8601String().substring(0, 10);
    final due = _coll('tasks').cast<Map<String, dynamic>>().where((t) {
      final d = parseDay('${t['due']}');
      return t['done'] != true && d != null && !d.isAfter(today0) && t['notifiedOn'] != todayIso;
    }).toList();
    if (due.isEmpty) return;
    final hearings = due.where((t) => t['kind'] == 'hearing').length;
    final title = hearings > 0 ? 'Nerissa: $hearings hearing${hearings > 1 ? 's' : ''} today' : 'Nerissa: ${due.length} item(s) due';
    final body = due.take(5).map((t) => '• ${t['title']}').join('\n');
    try {
      if (Platform.isLinux) await Process.run('notify-send', ['-a', 'Nerissa', title, body]);
      if (Platform.isMacOS) await Process.run('osascript', ['-e', 'display notification ${jsonEncode(body)} with title ${jsonEncode(title)}']);
    } catch (_) {/* notifications are best-effort */}
    for (final t in due) {
      t['notifiedOn'] = todayIso;
    }
    _save();
  }

  // ---- helpers -------------------------------------------------------------
  static String _code(int n) {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(n, (_) => alphabet[r.nextInt(alphabet.length)]).join();
  }

  static String _safeName(String s) {
    final cleaned = s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final cut = cleaned.length > 90 ? cleaned.substring(0, 90).trim() : cleaned;
    return cut.isEmpty || cut.startsWith('.') ? 'file' : cut;
  }

  static String _safeJoin(String dir, String name) => '$dir/${_safeName(name.split(RegExp(r'[\\/]')).last)}';
}

/// Small Markdown → HTML converter for .doc export (headings, lists, bold, italics).
String markdownToSimpleHtml(String md) {
  String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  String inline(String s) => esc(s)
      .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<b>${m[1]}</b>')
      .replaceAllMapped(RegExp(r'(?<!\*)\*(?!\s)(.+?)\*'), (m) => '<i>${m[1]}</i>');
  final out = StringBuffer();
  var inList = false;
  for (final raw in md.split('\n')) {
    final line = raw.trimRight();
    final h = RegExp(r'^(#{1,3})\s+(.*)').firstMatch(line);
    final li = RegExp(r'^\s*(?:[-*]|\d+\.)\s+(.*)').firstMatch(line);
    if (li == null && inList) {
      out.write('</ul>');
      inList = false;
    }
    if (h != null) {
      out.write('<h${h[1]!.length}>${inline(h[2]!)}</h${h[1]!.length}>');
    } else if (li != null) {
      if (!inList) out.write('<ul>');
      inList = true;
      out.write('<li>${inline(li[1]!)}</li>');
    } else if (line.isEmpty) {
      out.write('<p></p>');
    } else {
      out.write('<p>${inline(line)}</p>');
    }
  }
  if (inList) out.write('</ul>');
  return out.toString();
}
