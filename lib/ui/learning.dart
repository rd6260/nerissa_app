// What Nerissa has learned, and every change it made, with undo.
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import 'theme.dart';
import 'widgets.dart';

class LearningScreen extends StatelessWidget {
  const LearningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.snap.learning;
    final reviews = (l['reviews'] as List? ?? const []);
    final status = l['running'] == true
        ? 'Reviewing recent work…'
        : '${l['pending'] ?? 0} run${l['pending'] == 1 ? '' : 's'} waiting for review · ${l['recallCount'] ?? 0} runs searchable';
    return DefaultTabController(
      length: 5,
      child: PageFrame(
        title: 'Learning',
        subtitle: 'What Nerissa remembers about you and your practice, and the skills it has learned. Every change is logged and can be undone.',
        scroll: false,
        actions: [
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(status, style: const TextStyle(color: N.muted, fontSize: 12)),
              const SizedBox(height: 6),
              FilledButton.tonalIcon(
                onPressed: l['running'] == true || (l['pending'] ?? 0) == 0
                    ? null
                    : () => guard(context, () async {
                          final r = await app.act('learning.reviewNow') as Map;
                          if (context.mounted) toast(context, '${r['summary'] ?? 'Done'}'.split('\n').first);
                        }),
                icon: const Icon(Icons.auto_fix_high, size: 18),
                label: const Text('Review now'),
              ),
            ]),
          ),
        ],
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (reviews.isNotEmpty) _LastReview(review: Map<String, dynamic>.from(reviews.first as Map)),
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: N.ink,
            indicatorColor: N.brass,
            tabs: [
              Tab(text: 'Memory'),
              Tab(text: 'Skills'),
              Tab(text: 'Activity'),
              Tab(text: 'Recall'),
              Tab(text: 'Persona'),
            ],
          ),
          const SizedBox(height: 12),
          const Expanded(
            child: TabBarView(children: [_MemoryTab(), _SkillsTab(), _ActivityTab(), _RecallTab(), _PersonaTab()]),
          ),
        ]),
      ),
    );
  }
}

class _LastReview extends StatelessWidget {
  const _LastReview({required this.review});
  final Map<String, dynamic> review;
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: N.brass, width: 1.2)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.auto_awesome, color: N.brass),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Last review · ${prettyDate('${review['at']}')} · after ${review['trigger']}',
                    style: const TextStyle(color: N.brass, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 132),
                  child: SingleChildScrollView(
                    child: MarkdownView('${review['summary'] ?? ''}', selectable: false),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- memory
class _MemoryTab extends StatelessWidget {
  const _MemoryTab();
  static const labels = {
    'advocate': ('About you', 'Who you are and how you like things done.'),
    'practice': ('Your practice', 'Courts, benches, conventions, clients\' standing instructions.'),
  };
  @override
  Widget build(BuildContext context) {
    final mem = AppScope.of(context).snap.memory;
    return LayoutBuilder(builder: (context, c) {
      final cards = [for (final t in ['advocate', 'practice']) _MemoryCard(target: t, data: Map<String, dynamic>.from(mem[t] as Map? ?? {}))];
      if (c.maxWidth < 900) return ListView(children: [for (final w in cards) Padding(padding: const EdgeInsets.only(bottom: 16), child: w)]);
      return SingleChildScrollView(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: cards[0]),
          const SizedBox(width: 16),
          Expanded(child: cards[1]),
        ]),
      );
    });
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({required this.target, required this.data});
  final String target;
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final entries = (data['entries'] as List? ?? const []).map((e) => '$e').toList();
    final used = (data['used'] as num?)?.toInt() ?? 0;
    final limit = (data['limit'] as num?)?.toInt() ?? 1;
    final pct = used / limit;
    final label = _MemoryTab.labels[target]!;

    Future<void> save(List<String> next) => guard(context, () async => app.act('memory.save', {'target': target, 'entries': next}));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionTitle(label.$1,
              icon: target == 'advocate' ? Icons.person_outline : Icons.account_balance_outlined,
              trailing: IconButton(
                tooltip: 'Add',
                icon: const Icon(Icons.add),
                onPressed: () async {
                  final t = await _editText(context, 'Add to "${label.$1}"', '');
                  if (t != null && t.trim().isNotEmpty) await save([...entries, t.trim()]);
                },
              )),
          Text(label.$2, style: const TextStyle(color: N.muted, fontSize: 12.5)),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: pct.clamp(0, 1),
              minHeight: 6,
              backgroundColor: N.line,
              color: pct > .85 ? N.danger : N.brass,
            ),
          ),
          const SizedBox(height: 4),
          Text('$used / $limit characters · kept small on purpose: it goes into every prompt',
              style: const TextStyle(fontSize: 11, color: N.muted)),
          const SizedBox(height: 10),
          if (entries.isEmpty)
            const EmptyState(
              icon: Icons.psychology_outlined,
              title: 'Nothing yet',
              body: 'Tell Nerissa "from now on…" or "remember…", or edit a draft. It will learn from that.',
            ),
          for (var i = 0; i < entries.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(color: N.paper, borderRadius: BorderRadius.circular(10), border: Border.all(color: N.line)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Padding(padding: const EdgeInsets.only(top: 6), child: SelectableText(entries[i], style: const TextStyle(height: 1.4)))),
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () async {
                    final t = await _editText(context, 'Edit memory', entries[i]);
                    if (t != null) await save([...entries]..[i] = t.trim());
                  },
                ),
                IconButton(
                  tooltip: 'Forget',
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => save([...entries]..removeAt(i)),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

Future<String?> _editText(BuildContext context, String title, String initial, {int lines = 4, String hint = ''}) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 640,
        child: TextField(controller: ctl, autofocus: true, minLines: lines, maxLines: lines + 20, decoration: InputDecoration(hintText: hint)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, ctl.text), child: const Text('Save')),
      ],
    ),
  );
}

// ---------------------------------------------------------------- skills
class _SkillsTab extends StatelessWidget {
  const _SkillsTab();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final skills = app.snap.skills;
    const originColor = {'bundled': N.ink, 'learned': N.brass, 'advocate': N.ok};
    return ListView(children: [
      Row(children: [
        const Expanded(
          child: Text(
            'Skills are Nerissa\'s procedures for each kind of work. Only their names and one-line descriptions go into prompts; '
            'an agent loads the full skill when the task matches. The learning loop patches them when you edit a draft or correct Nerissa.',
            style: TextStyle(color: N.muted, fontSize: 12.5),
          ),
        ),
        const SizedBox(width: 12),
        TextButton.icon(onPressed: () => _showArchived(context), icon: const Icon(Icons.inventory_2_outlined, size: 18), label: const Text('Archived')),
        FilledButton.icon(
          onPressed: () => _openSkill(context, null),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('New skill'),
        ),
      ]),
      const SizedBox(height: 12),
      Card(
        child: Column(children: [
          for (final s in skills)
            ListTile(
              onTap: () => _openSkill(context, '${s['name']}'),
              leading: Icon(s['origin'] == 'learned' ? Icons.auto_awesome : Icons.menu_book_outlined, color: originColor[s['origin']] ?? N.ink),
              title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${s['description']}', maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Pill('${s['origin']}', color: originColor[s['origin']] ?? N.ink),
                Pill('used ${s['uses']}×', color: N.muted),
              ]),
            ),
        ]),
      ),
    ]);
  }

  Future<void> _showArchived(BuildContext context) async {
    final app = AppScope.read(context);
    final list = (await app.engine!.call('skills.archived') as List).cast<Map>();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Archived skills'),
        content: SizedBox(
          width: 560,
          child: list.isEmpty
              ? const Text('None. The curator archives learned skills that go unused for 30 days; nothing is ever deleted.')
              : ListView(shrinkWrap: true, children: [
                  for (final s in list)
                    ListTile(
                      title: Text('${s['name']}'),
                      subtitle: Text('${s['description']}', maxLines: 2),
                      trailing: TextButton(
                        onPressed: () async {
                          await app.act('skills.restore', {'name': s['name']});
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: const Text('Restore'),
                      ),
                    ),
                ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _openSkill(BuildContext context, String? name) async {
    final app = AppScope.read(context);
    final content = name == null
        ? '---\nname: \ndescription: When to use this skill, in one line.\norigin: advocate\n---\n\n# Title\n\n## Procedure\n1. \n\n## Pitfalls\n- \n'
        : '${await app.engine!.call('skills.read', {'name': name})}';
    if (!context.mounted) return;
    final ctl = TextEditingController(text: content);
    final nameCtl = TextEditingController(text: name ?? '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: name == null
            ? TextField(controller: nameCtl, decoration: const InputDecoration(labelText: 'Skill name (lowercase-with-dashes)'))
            : Text(name, style: const TextStyle(fontFamily: N.serif)),
        content: SizedBox(
          width: 820,
          height: 560,
          child: TextField(
            controller: ctl,
            expands: true,
            maxLines: null,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.45),
          ),
        ),
        actions: [
          if (name != null)
            TextButton.icon(
              onPressed: () => guard(ctx, () async {
                await app.act('skills.archive', {'name': name});
                if (ctx.mounted) Navigator.pop(ctx);
              }),
              icon: const Icon(Icons.inventory_2_outlined, size: 18),
              label: const Text('Archive'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => guard(ctx, () async {
              final n = (name ?? nameCtl.text).trim();
              await app.act('skills.save', {'name': n, 'content': ctl.text.replaceFirst(RegExp(r'^name: *$', multiLine: true), 'name: $n')});
              if (ctx.mounted) Navigator.pop(ctx);
            }),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- activity (ledger)
class _ActivityTab extends StatefulWidget {
  const _ActivityTab();
  @override
  State<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<_ActivityTab> {
  List<Map> items = [];
  bool loading = true;
  Object? _snapKey;

  Future<void> _load() async {
    final app = AppScope.read(context);
    final r = await app.engine!.call('ledger.list', {'limit': 150}) as List;
    if (!mounted) return;
    setState(() {
      items = r.cast<Map>();
      loading = false;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final snap = AppScope.of(context).snap;
    if (!identical(snap, _snapKey)) {
      _snapKey = snap;
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) {
      return const EmptyState(icon: Icons.history, title: 'No changes yet', body: 'Every change to memory or skills, by Nerissa or by you, is logged here.');
    }
    const actorColor = {'review': N.brass, 'agent': N.ink, 'advocate': N.ok, 'curator': N.muted};
    const actorLabel = {'review': 'Learning review', 'agent': 'Nerissa', 'advocate': 'You', 'curator': 'Curator'};
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        final e = items[i];
        final undone = items.any((x) => '${x['action']}'.startsWith('undid') && x['target'] == e['target'] && '${x['at']}'.compareTo('${e['at']}') > 0);
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ExpansionTile(
            shape: const Border(),
            leading: Icon(Icons.circle, size: 10, color: actorColor[e['actor']] ?? N.ink),
            title: Text('${actorLabel[e['actor']] ?? e['actor']} ${e['action']} · ${'${e['target']}'.replaceFirst(':', ' › ')}',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            subtitle: Text([prettyDate('${e['at']}'), if ('${e['note'] ?? ''}'.isNotEmpty) '${e['note']}'].join(' · '),
                maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: '${e['action']}'.startsWith('undid') || e['actor'] == 'advocate'
                ? null
                : TextButton.icon(
                    onPressed: undone
                        ? null
                        : () => guard(context, () async {
                              await AppScope.read(context).act('ledger.undo', {'id': e['id']});
                              if (context.mounted) toast(context, 'Undone');
                            }),
                    icon: const Icon(Icons.undo, size: 16),
                    label: Text(undone ? 'Undone' : 'Undo'),
                  ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [_Diff(before: '${e['before']}', after: '${e['after']}')],
          ),
        );
      },
    );
  }
}

/// Shows only the lines that changed between two versions.
class _Diff extends StatelessWidget {
  const _Diff({required this.before, required this.after});
  final String before, after;
  @override
  Widget build(BuildContext context) {
    final a = before.split('\n'), b = after.split('\n');
    final aSet = a.toSet(), bSet = b.toSet();
    final removed = a.where((l) => l.trim().isNotEmpty && !bSet.contains(l)).toList();
    final added = b.where((l) => l.trim().isNotEmpty && !aSet.contains(l)).toList();
    Widget line(String t, bool add) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          color: add ? const Color(0xFFE6F4EA) : const Color(0xFFFCE8E6),
          child: SelectableText('${add ? '+' : '−'} $t', style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
        );
    if (removed.isEmpty && added.isEmpty) return const Text('No visible change.', style: TextStyle(color: N.muted));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final l in removed.take(40)) line(l, false),
      for (final l in added.take(60)) line(l, true),
    ]);
  }
}

// ---------------------------------------------------------------- recall
class _RecallTab extends StatefulWidget {
  const _RecallTab();
  @override
  State<_RecallTab> createState() => _RecallTabState();
}

class _RecallTabState extends State<_RecallTab> {
  final ctl = TextEditingController();
  List<Map> hits = [];
  bool searched = false;

  Future<void> _search() async {
    final r = await AppScope.read(context).engine!.call('recall.search', {'query': ctl.text}) as List;
    if (mounted) {
      setState(() {
        hits = r.cast<Map>();
        searched = true;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _search());
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: ctl,
        onSubmitted: (_) => _search(),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: 'Search every earlier conversation, draft, research answer and case brief (English or Hindi)',
          suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _search),
        ),
      ),
      const SizedBox(height: 6),
      const Text('This is the same full-text index Nerissa searches when you say "the notice we drafted last week". It runs on this computer (SQLite FTS5).',
          style: TextStyle(color: N.muted, fontSize: 12)),
      const SizedBox(height: 12),
      Expanded(
        child: hits.isEmpty
            ? EmptyState(icon: Icons.manage_search, title: searched ? 'No matches' : 'Search your history')
            : ListView(children: [
                for (final h in hits)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      onTap: () => _open((h['id'] as num).toInt()),
                      title: Text('${h['prompt']}'.replaceAll(RegExp(r'[»«]'), ''), maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const SizedBox(height: 4),
                        _Highlighted('${h['excerpt']}'),
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, children: [
                          Pill('${h['agent']}'),
                          Pill(prettyDate('${h['at']}'), color: N.muted),
                          if ('${h['caseTitle'] ?? ''}'.isNotEmpty) Pill('${h['caseTitle']}', color: N.brass),
                        ]),
                      ]),
                    ),
                  ),
              ]),
      ),
    ]);
  }

  Future<void> _open(int id) async {
    final r = await AppScope.read(context).engine!.call('recall.read', {'id': id}) as Map?;
    if (r == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${r['agent']} · ${prettyDate('${r['at']}')}'),
        content: SizedBox(
          width: 760,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['prompt']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const Divider(height: 24),
              MarkdownView('${r['reply']}'),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }
}

class _Highlighted extends StatelessWidget {
  const _Highlighted(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    final re = RegExp(r'»(.*?)«');
    var i = 0;
    for (final m in re.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(i, m.start)));
      spans.add(TextSpan(text: m.group(1), style: const TextStyle(backgroundColor: Color(0x33A9812F), fontWeight: FontWeight.w600, color: N.ink)));
      i = m.end;
    }
    spans.add(TextSpan(text: text.substring(i)));
    return Text.rich(TextSpan(style: const TextStyle(color: N.muted, height: 1.35), children: spans), maxLines: 3, overflow: TextOverflow.ellipsis);
  }
}

// ---------------------------------------------------------------- persona
class _PersonaTab extends StatefulWidget {
  const _PersonaTab();
  @override
  State<_PersonaTab> createState() => _PersonaTabState();
}

class _PersonaTabState extends State<_PersonaTab> {
  final ctl = TextEditingController();
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final t = await AppScope.read(context).engine!.call('soul.read');
      if (mounted) {
        setState(() {
          ctl.text = '$t';
          loaded = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Center(child: CircularProgressIndicator());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text(
        'Nerissa\'s persona opens every prompt, for every agent. Write it the way you would brief a new junior: tone, priorities, what to never do. Stored as SOUL.md in your data folder.',
        style: TextStyle(color: N.muted, fontSize: 12.5),
      ),
      const SizedBox(height: 12),
      Expanded(child: TextField(controller: ctl, expands: true, maxLines: null, textAlignVertical: TextAlignVertical.top, style: const TextStyle(height: 1.5))),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton(
          onPressed: () => guard(context, () async {
            await AppScope.read(context).act('soul.save', {'text': ctl.text});
            if (context.mounted) toast(context, 'Persona saved. It applies from the next task.');
          }),
          child: const Text('Save persona'),
        ),
      ),
    ]);
  }
}
