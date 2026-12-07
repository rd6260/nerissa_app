// Nerissa's own tools, served to agents over MCP (see mcp_server.dart).
// Each run sees only the tools its agent is given in LocalEngine._run.
part of 'engine.dart';

const chatTools = [
  'memory',
  'skill_view',
  'skill_manage',
  'session_search',
  'add_task',
  'complete_task',
  'update_case',
  'schedule_routine',
  'list_routines',
];

Map<String, dynamic> _obj(Map<String, dynamic> props, [List<String> required = const []]) =>
    {'type': 'object', 'properties': props, 'required': required};
Map<String, dynamic> _str(String d, [List<String>? choices]) => {'type': 'string', 'description': d, 'enum': ?choices};

extension _Tools on LocalEngine {
  Map<String, ToolDef> _toolDefs() => {
        'memory': ToolDef(
          'memory',
          'Save, correct or remove durable facts that every future session should know. target "advocate" = who the advocate is and how they like things done; '
              'target "practice" = facts about the chamber, courts, clients\' standing instructions and conventions. Entries are short, one fact each. '
              'patch/remove find an entry by a short unique substring (old_text); patch replaces that whole entry with content. Limits are strict: if a write overflows, consolidate in the same call.',
          _obj({
            'target': _str('Which store', ['advocate', 'practice']),
            'operations': {
              'type': 'array',
              'items': _obj({
                'action': _str('add | patch | remove', ['add', 'patch', 'remove']),
                'content': _str('The new entry (add), or the full rewritten entry (patch)'),
                'old_text': _str('Unique substring of the entry to patch or remove'),
              }, ['action']),
            },
          }, ['target', 'operations']),
          (a, s) async {
            final r = memory.apply('${a['target']}', (a['operations'] as List? ?? []).cast<Map>(), actor: s.agent == 'review' ? 'review' : 'agent', runId: s.id);
            if (r['ok'] == true) s.onEvent?.call('action', 'Remembered (${a['target']}): ${(a['operations'] as List).map((o) => o['content'] ?? o['old_text']).join('; ')}');
            events.add(const AgentEvent('changed'));
            return r;
          },
        ),
        'skill_view': ToolDef(
          'skill_view',
          'Load a skill (the advocate\'s procedure for a class of work) by name from the <available_skills> list, and follow it. '
              'file_path loads a supporting file such as references/<topic>.md.',
          _obj({'name': _str('Skill name'), 'file_path': _str('Optional supporting file')}, ['name']),
          (a, s) async {
            final name = '${a['name']}';
            final fp = '${a['file_path'] ?? ''}';
            String? text;
            try {
              text = skills.read(name, filePath: fp);
            } catch (e) {
              return {'ok': false, 'error': '$e'};
            }
            if (text == null) return {'ok': false, 'error': 'No skill "$name"${fp.isEmpty ? '' : ' / $fp'}. Available:\n${skills.index()}'};
            s.viewedSkills.add(fp.isEmpty ? name : '$name/$fp');
            if (fp.isEmpty && s.agent != 'review') skills.markUsed(name);
            return text;
          },
        ),
        'skills_list': ToolDef(
          'skills_list',
          'List every skill with its description, origin and how often it has been used.',
          _obj({}),
          (a, s) async => skills.list().map((k) => '${k.name} [${k.origin}, used ${k.uses}x]: ${k.description}').join('\n'),
        ),
        'skill_manage': ToolDef(
          'skill_manage',
          'Create or improve a skill (procedural memory). Actions: create (name, content = full SKILL.md with frontmatter name/description/origin), '
              'patch (name, old_string, new_string: a targeted edit, preferred), rewrite (name, content), write_file (name, file_path "references/<topic>.md", file_content). '
              'You must skill_view a skill in this run before patching it. Skills are class-level ("written-statements"), never about one case.',
          _obj({
            'action': _str('create | patch | rewrite | write_file', ['create', 'patch', 'rewrite', 'write_file']),
            'name': _str('lowercase-with-dashes'),
            'content': _str('Full SKILL.md (create / rewrite)'),
            'description': _str('One line: when to use this skill (create)'),
            'old_string': _str('Exact text to replace (patch)'),
            'new_string': _str('Replacement text (patch)'),
            'file_path': _str('references/<file>.md (write_file)'),
            'file_content': _str('Content (write_file)'),
            'reason': _str('Why: the lesson in one line'),
          }, ['action', 'name']),
          (a, s) async {
            final r = skills.manage(a, actor: s.agent == 'review' ? 'review' : 'agent', viewed: s.viewedSkills, runId: s.id);
            if (r['ok'] == true) s.onEvent?.call('action', '${r['result']}');
            events.add(const AgentEvent('changed'));
            return r;
          },
        ),
        'session_search': ToolDef(
          'session_search',
          'Full-text search over every earlier conversation, draft, research answer and case brief (most relevant first). '
              'Use when the advocate refers to earlier work. Returns excerpts; call again with id to read one in full.',
          _obj({'query': _str('Words to search for'), 'id': {'type': 'integer', 'description': 'Read one result in full'}}),
          (a, s) async {
            if (a['id'] != null) return recall.read((a['id'] as num).toInt()) ?? {'ok': false, 'error': 'Not found'};
            final hits = recall.search('${a['query'] ?? ''}', limit: 6);
            if (hits.isEmpty) return 'No earlier work matches "${a['query']}".';
            return hits.map((h) => '[id ${h['id']}] ${'${h['at']}'.split('T').first} · ${h['agent']}${'${h['caseTitle']}'.isNotEmpty ? ' · ${h['caseTitle']}' : ''}\n'
                'Q: ${h['prompt']}\nA: ${h['excerpt']}').join('\n\n');
          },
        ),
        'add_task': ToolDef(
          'add_task',
          'Add a task, deadline or reminder to the advocate\'s list.',
          _obj({
            'title': _str('What needs doing'),
            'due': _str('YYYY-MM-DD'),
            'caseId': _str('Case id, or empty'),
            'kind': _str('task | deadline | reminder', ['task', 'deadline', 'reminder']),
          }, ['title']),
          (a, s) async {
            final t = _insert('tasks', {
              'title': '${a['title']}',
              'due': '${a['due'] ?? ''}',
              'caseId': '${a['caseId'] ?? ''}',
              'kind': '${a['kind'] ?? 'task'}',
              'done': false,
              'createdBy': s.agent == 'routine' ? 'routine' : 'nerissa',
            });
            s.onEvent?.call('action', 'Added ${t['kind']}: ${t['title']}${'${t['due']}'.isNotEmpty ? ' (due ${t['due']})' : ''}');
            events.add(const AgentEvent('changed'));
            return {'ok': true, 'id': t['id']};
          },
        ),
        'complete_task': ToolDef(
          'complete_task',
          'Mark a task done by its id.',
          _obj({'id': _str('Task id')}, ['id']),
          (a, s) async {
            final t = _find('tasks', '${a['id']}');
            if (t == null) return {'ok': false, 'error': 'No task with that id'};
            t['done'] = true;
            _save();
            s.onEvent?.call('action', 'Marked done: ${t['title']}');
            events.add(const AgentEvent('changed'));
            return {'ok': true};
          },
        ),
        'update_case': ToolDef(
          'update_case',
          'Update a case record: next hearing date, stage, purpose of the next hearing, or notes.',
          _obj({
            'caseId': _str('Case id'),
            'nextHearing': _str('YYYY-MM-DD'),
            'stage': _str('Stage'),
            'purpose': _str('Purpose of the next hearing'),
            'notes': _str('Notes'),
          }, ['caseId']),
          (a, s) async {
            final c = _find('cases', '${a['caseId']}');
            if (c == null) return {'ok': false, 'error': 'No case with that id'};
            final changed = <String>[];
            for (final k in ['nextHearing', 'stage', 'purpose', 'notes']) {
              if (a[k] != null && '${a[k]}'.isNotEmpty) {
                c[k] = '${a[k]}';
                changed.add(k);
              }
            }
            _syncHearingTask(c);
            _save();
            s.onEvent?.call('action', 'Updated ${c['title']}: ${changed.join(', ')}');
            events.add(const AgentEvent('changed'));
            return {'ok': true};
          },
        ),
        'schedule_routine': ToolDef(
          'schedule_routine',
          'Schedule recurring or one-off work that Nerissa runs unattended and reports to the inbox (e.g. a morning brief on weekdays at 8:00, '
              'a weekly deadline sweep). The prompt is what Nerissa should do each time, written as an instruction.',
          _obj({
            'title': _str('Short name'),
            'prompt': _str('Instruction for each run'),
            'kind': _str('daily | weekdays | weekly | once', ['daily', 'weekdays', 'weekly', 'once']),
            'time': _str('HH:MM, 24-hour'),
            'weekday': {'type': 'integer', 'description': '1 = Monday … 7 = Sunday (weekly)'},
            'date': _str('YYYY-MM-DD (once)'),
          }, ['title', 'prompt', 'kind', 'time']),
          (a, s) async {
            final r = _saveRoutine({
              'title': a['title'],
              'prompt': a['prompt'],
              'schedule': {'kind': a['kind'], 'time': a['time'], 'weekday': a['weekday'], 'date': a['date']},
            }, by: 'nerissa');
            s.onEvent?.call('action', 'Scheduled "${r['title']}": ${describeSchedule(r['schedule'] as Map)}');
            events.add(const AgentEvent('changed'));
            return {'ok': true, 'id': r['id'], 'nextRunAt': r['nextRunAt']};
          },
        ),
        'list_routines': ToolDef(
          'list_routines',
          'List scheduled routines.',
          _obj({}),
          (a, s) async => _coll('routines').cast<Map>().map((r) => '${r['id']} · ${r['title']} · ${describeSchedule(r['schedule'] as Map)} · ${r['enabled'] == false ? 'paused' : 'active'}').join('\n'),
        ),
      };
}
