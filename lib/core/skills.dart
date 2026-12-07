// Skills: Nerissa's procedural memory (Hermes's SKILL.md / agentskills.io format).
//
//   ~/Nerissa/skills/<name>/SKILL.md     frontmatter (name, description, origin) + body
//   ~/Nerissa/skills/<name>/references/  optional topical depth
//   ~/Nerissa/skills/.archive/<name>/    archived by the curator or the advocate
//   ~/Nerissa/skills/.usage.json         view counts and last use, per skill
//
// Only the name + description index goes into prompts (progressive disclosure);
// agents load a body with the skill_view tool when it matches the task.
import 'dart:convert';
import 'dart:io';

import 'bundled_skills.dart';
import 'ledger.dart';
import 'threats.dart';

class Skill {
  final String name, description, origin, body, path;
  final int uses;
  final String lastUsed, created;
  Skill(this.name, this.description, this.origin, this.body, this.path, this.uses, this.lastUsed, this.created);
  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        'origin': origin,
        'uses': uses,
        'lastUsed': lastUsed,
        'created': created,
        'chars': body.length,
      };
}

class SkillStore {
  SkillStore(this.dir, this.ledger);
  final String dir;
  final Ledger ledger;

  String get _archive => '$dir/.archive';
  File get _usageFile => File('$dir/.usage.json');
  static final nameRe = RegExp(r'^[a-z0-9][a-z0-9-]{1,60}$');

  Future<void> init() async {
    await Directory(_archive).create(recursive: true);
    final usage = _usage();
    var changed = false;
    for (final s in bundledSkills) {
      final d = Directory('$dir/${s.name}');
      final archived = Directory('$_archive/${s.name}');
      if (usage.containsKey(s.name) || d.existsSync() || archived.existsSync()) continue; // never resurrect
      await d.create(recursive: true);
      await File('${d.path}/SKILL.md').writeAsString(s.markdown);
      usage[s.name] = {'uses': 0, 'lastUsed': '', 'created': DateTime.now().toIso8601String(), 'origin': 'bundled'};
      changed = true;
    }
    if (changed) _saveUsage(usage);
  }

  Map<String, dynamic> _usage() {
    try {
      return Map<String, dynamic>.from(jsonDecode(_usageFile.readAsStringSync()) as Map);
    } catch (_) {
      return {};
    }
  }

  void _saveUsage(Map<String, dynamic> u) => _usageFile.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(u));

  static ({Map<String, String> meta, String body}) parse(String md) {
    final m = RegExp(r'^---\s*\n([\s\S]*?)\n---\s*\n?').firstMatch(md);
    if (m == null) return (meta: {}, body: md);
    final meta = <String, String>{};
    for (final line in m.group(1)!.split('\n')) {
      final i = line.indexOf(':');
      if (i > 0) meta[line.substring(0, i).trim()] = line.substring(i + 1).trim().replaceAll(RegExp(r'''^["']|["']$'''), '');
    }
    return (meta: meta, body: md.substring(m.end));
  }

  List<Skill> list({bool archived = false}) {
    final base = Directory(archived ? _archive : dir);
    if (!base.existsSync()) return [];
    final usage = _usage();
    final out = <Skill>[];
    for (final d in base.listSync().whereType<Directory>()) {
      final name = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (name.startsWith('.')) continue;
      final f = File('${d.path}/SKILL.md');
      if (!f.existsSync()) continue;
      final md = f.readAsStringSync();
      final p = parse(md);
      final u = (usage[name] as Map?) ?? {};
      out.add(Skill(name, p.meta['description'] ?? '', p.meta['origin'] ?? '${u['origin'] ?? 'learned'}', md, f.path,
          (u['uses'] as num?)?.toInt() ?? 0, '${u['lastUsed'] ?? ''}', '${u['created'] ?? ''}'));
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    return out;
  }

  /// The compact index that goes into every system prompt.
  String index() {
    final skills = list();
    if (skills.isEmpty) return '(no skills yet)';
    return skills.map((s) => '  - ${s.name}: ${s.description}').join('\n');
  }

  String? read(String name, {String filePath = ''}) {
    if (!nameRe.hasMatch(name)) return null;
    final f = File(filePath.isEmpty ? '$dir/$name/SKILL.md' : '$dir/$name/${_safeRel(filePath)}');
    return f.existsSync() ? f.readAsStringSync() : null;
  }

  void markUsed(String name) {
    final u = _usage();
    final rec = Map<String, dynamic>.from((u[name] as Map?) ?? {'created': DateTime.now().toIso8601String(), 'origin': 'learned'});
    rec['uses'] = ((rec['uses'] as num?) ?? 0) + 1;
    rec['lastUsed'] = DateTime.now().toIso8601String();
    u[name] = rec;
    _saveUsage(u);
  }

  static String _safeRel(String p) {
    final clean = p.replaceAll('\\', '/').split('/').where((s) => s.isNotEmpty && s != '..' && s != '.').join('/');
    if (!RegExp(r'^(references|templates)/[\w .-]+$').hasMatch(clean)) throw Exception('file_path must be references/<file> or templates/<file>');
    return clean;
  }

  /// skill_manage: create | patch | rewrite | write_file. Agents never delete.
  Map<String, dynamic> manage(Map a, {required String actor, required Set<String> viewed, String runId = ''}) {
    final action = '${a['action']}';
    final name = '${a['name'] ?? ''}'.trim();
    if (!nameRe.hasMatch(name)) return {'ok': false, 'error': 'name must be lowercase-with-dashes, class-level (e.g. "bail-applications"), not a one-off task'};
    final file = File('$dir/$name/SKILL.md');
    String text(String k) => '${a[k] ?? ''}';

    String? check(String content) {
      final threat = scanForThreats(content);
      if (threat != null) return 'Refused: $threat';
      if (content.length > 24000) return 'Refused: SKILL.md over 24,000 characters. Move depth into references/.';
      return null;
    }

    switch (action) {
      case 'create':
        if (file.existsSync()) return {'ok': false, 'error': 'Skill "$name" exists. skill_view it, then patch it.'};
        if (Directory('$_archive/$name').existsSync()) return {'ok': false, 'error': 'An archived skill has this name; ask the advocate to restore it.'};
        var content = text('content');
        if (!content.trimLeft().startsWith('---')) {
          content = '---\nname: $name\ndescription: ${text('description')}\norigin: learned\n---\n\n$content';
        }
        final p = parse(content);
        if ((p.meta['description'] ?? '').isEmpty) return {'ok': false, 'error': 'Frontmatter needs a one-line description (when to use this skill).'};
        final err = check(content);
        if (err != null) return {'ok': false, 'error': err};
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(content);
        final u = _usage();
        u[name] = {'uses': 0, 'lastUsed': '', 'created': DateTime.now().toIso8601String(), 'origin': 'learned'};
        _saveUsage(u);
        ledger.record(actor: actor, action: 'created skill', target: 'skill:$name', before: '', after: content, note: p.meta['description'] ?? '', runId: runId);
        return {'ok': true, 'result': 'Created skill $name'};
      case 'patch' || 'rewrite':
        if (!file.existsSync()) return {'ok': false, 'error': 'No skill "$name". Use create.'};
        if (!viewed.contains(name)) return {'ok': false, 'error': 'Read before write: call skill_view("$name") in this run first, then base the patch on what it returns.'};
        final before = file.readAsStringSync();
        String after;
        if (action == 'rewrite' || (text('content').isNotEmpty && text('old_string').isEmpty)) {
          after = text('content');
          if (!after.trimLeft().startsWith('---')) return {'ok': false, 'error': 'A rewrite must include the frontmatter.'};
        } else {
          final old = text('old_string');
          final count = old.isEmpty ? 0 : RegExp(RegExp.escape(old)).allMatches(before).length;
          if (count != 1) return {'ok': false, 'error': count == 0 ? 'old_string not found in SKILL.md' : 'old_string matches $count places; include more context'};
          after = before.replaceFirst(old, text('new_string'));
        }
        final err = check(after);
        if (err != null) return {'ok': false, 'error': err};
        file.writeAsStringSync(after);
        ledger.record(actor: actor, action: 'patched skill', target: 'skill:$name', before: before, after: after, note: text('reason'), runId: runId);
        return {'ok': true, 'result': 'Patched $name'};
      case 'write_file':
        if (!file.existsSync()) return {'ok': false, 'error': 'No skill "$name".'};
        final String rel;
        try {
          rel = _safeRel(text('file_path'));
        } catch (e) {
          return {'ok': false, 'error': '$e'.replaceFirst('Exception: ', '')};
        }
        final err = check(text('file_content'));
        if (err != null) return {'ok': false, 'error': err};
        final f = File('$dir/$name/$rel');
        final before = f.existsSync() ? f.readAsStringSync() : '';
        if (before.isNotEmpty && !viewed.contains('$name/$rel')) {
          return {'ok': false, 'error': 'Read before write: skill_view("$name", file_path: "$rel") first.'};
        }
        f.parent.createSync(recursive: true);
        f.writeAsStringSync(text('file_content'));
        ledger.record(actor: actor, action: 'wrote $rel', target: 'skill:$name', before: before, after: text('file_content'), runId: runId);
        return {'ok': true, 'result': 'Wrote $name/$rel'};
    }
    return {'ok': false, 'error': 'Unknown action "$action" (create, patch, rewrite, write_file)'};
  }

  /// UI edit by the advocate.
  void saveByAdvocate(String name, String content) {
    final f = File('$dir/$name/SKILL.md');
    final before = f.existsSync() ? f.readAsStringSync() : '';
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
    if (before.isEmpty) {
      final u = _usage();
      u[name] = {'uses': 0, 'lastUsed': '', 'created': DateTime.now().toIso8601String(), 'origin': 'advocate'};
      _saveUsage(u);
    }
    ledger.record(actor: 'advocate', action: before.isEmpty ? 'created skill' : 'edited skill', target: 'skill:$name', before: before, after: content);
  }

  void archive(String name, {String actor = 'advocate', String note = ''}) {
    final d = Directory('$dir/$name');
    if (!d.existsSync()) return;
    final before = File('${d.path}/SKILL.md').readAsStringSync();
    d.renameSync('$_archive/$name');
    ledger.record(actor: actor, action: 'archived skill', target: 'skill:$name', before: before, after: '', note: note);
  }

  void restoreArchived(String name) {
    final d = Directory('$_archive/$name');
    if (!d.existsSync() || Directory('$dir/$name').existsSync()) return;
    d.renameSync('$dir/$name');
    final u = _usage();
    (u[name] as Map?)?['lastUsed'] = DateTime.now().toIso8601String(); // fresh grace period
    _saveUsage(u);
    ledger.record(actor: 'advocate', action: 'restored skill', target: 'skill:$name', before: '', after: File('$dir/$name/SKILL.md').readAsStringSync());
  }

  /// Undo helper: put SKILL.md back to [content], or remove the skill if it did not exist.
  void restoreContent(String name, String content) {
    final f = File('$dir/$name/SKILL.md');
    if (content.isEmpty) {
      if (f.parent.existsSync()) f.parent.renameSync('$_archive/$name.undone-${DateTime.now().millisecondsSinceEpoch}');
      return;
    }
    if (!f.parent.existsSync() && Directory('$_archive/$name').existsSync()) Directory('$_archive/$name').renameSync('$dir/$name');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  /// The curator's deterministic pass: learned skills unused for [archiveDays]
  /// move to .archive (never bundled or advocate-written ones; never-used
  /// skills get the same grace period counted from creation).
  List<String> curate({int archiveDays = 30}) {
    final now = DateTime.now();
    final archived = <String>[];
    for (final s in list()) {
      if (s.origin != 'learned') continue;
      final last = DateTime.tryParse(s.lastUsed.isNotEmpty ? s.lastUsed : s.created);
      if (last == null || now.difference(last).inDays < archiveDays) continue;
      archive(s.name, actor: 'curator', note: 'unused for ${now.difference(last).inDays} days');
      archived.add(s.name);
    }
    return archived;
  }
}
