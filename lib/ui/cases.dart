import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../core/models.dart';
import 'drafting.dart';
import 'theme.dart';
import 'today.dart';
import 'widgets.dart';

class CasesScreen extends StatefulWidget {
  const CasesScreen({super.key, required this.openCase, required this.goClerk});
  final void Function(String) openCase;
  final VoidCallback goClerk;
  @override
  State<CasesScreen> createState() => _CasesScreenState();
}

class _CasesScreenState extends State<CasesScreen> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).snap;
    final list = s.cases.where((c) {
      final hay = '${c.title} ${c.cnr} ${c.caseNumber} ${c.court} ${c.client}'.toLowerCase();
      return hay.contains(q.toLowerCase());
    }).toList()
      ..sort((a, b) => (a.nextHearing.isEmpty ? '9' : a.nextHearing).compareTo(b.nextHearing.isEmpty ? '9' : b.nextHearing));
    return PageFrame(
      title: 'Cases',
      subtitle: 'Every matter, organised by the AI Clerk',
      actions: [FilledButton.icon(onPressed: widget.goClerk, icon: const Icon(Icons.add), label: const Text('Add case'))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search by party, CNR, case number, court…'),
          onChanged: (v) => setState(() => q = v),
        ),
        const SizedBox(height: 16),
        if (s.cases.isEmpty)
          Card(
            child: EmptyState(
              icon: Icons.folder_open,
              title: 'No cases yet',
              body: 'Give the AI Clerk a CNR or diary number. It fetches the case, downloads the documents, files them and sets reminders.',
              action: FilledButton(onPressed: widget.goClerk, child: const Text('Open AI Clerk')),
            ),
          )
        else
          LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth > 1100 ? 3 : (box.maxWidth > 700 ? 2 : 1);
            final w = (box.maxWidth - (cols - 1) * 14) / cols;
            return Wrap(spacing: 14, runSpacing: 14, children: [
              for (final c in list) SizedBox(width: w, child: _CaseCard(c: c, onTap: () => widget.openCase(c.id))),
            ]);
          }),
      ]),
    );
  }
}

class _CaseCard extends StatelessWidget {
  const _CaseCard({required this.c, required this.onTap});
  final CaseFile c;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final d = daysFromToday(c.nextHearing);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(c.court, style: const TextStyle(fontSize: 12, color: N.muted), overflow: TextOverflow.ellipsis)),
              if (c.source == 'demo-ecourts') const Pill('demo data', color: N.muted),
            ]),
            const SizedBox(height: 6),
            Text(c.title, style: const TextStyle(fontFamily: N.serif, fontSize: 17, fontWeight: FontWeight.w600, color: N.ink)),
            Text(c.caseNumber, style: const TextStyle(fontSize: 13, color: N.muted)),
            const SizedBox(height: 10),
            if (c.summary.isNotEmpty) Text(c.summary, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(c.stage.isEmpty ? 'Stage not set' : c.stage, color: N.ink),
              if (c.nextHearing.isNotEmpty)
                Pill('Next: ${prettyDate(c.nextHearing)}', color: d == 0 ? N.brass : (d < 0 ? N.danger : N.muted), icon: Icons.event),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ======================================================================= detail
class CaseDetailScreen extends StatefulWidget {
  const CaseDetailScreen({super.key, required this.caseId});
  final String caseId;
  @override
  State<CaseDetailScreen> createState() => _CaseDetailScreenState();
}

class _CaseDetailScreenState extends State<CaseDetailScreen> {
  final briefRun = AgentRun();
  String brief = '';
  List<DocFile> docs = [];
  bool loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!loaded) {
      loaded = true;
      _load();
    }
  }

  @override
  void dispose() {
    briefRun.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    try {
      final b = await app.engine!.call('brief.read', {'caseId': widget.caseId});
      final d = await app.engine!.call('docs.list', {'caseId': widget.caseId}) as List;
      if (!mounted) return;
      setState(() {
        brief = '$b';
        docs = d.map((e) => DocFile.fromJson(e as Map)).toList();
      });
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  Future<void> _rebrief(AppState app) async {
    await briefRun.start(app.engine!.stream('clerk.brief', {'caseId': widget.caseId}));
    await app.refresh();
    await _load();
    if (briefRun.error == null) briefRun.reset();
  }

  Future<void> _resync(AppState app, CaseFile c) async {
    await briefRun.start(app.engine!.stream('clerk.sync', {'ref': c.cnr, 'court': c.court, 'brief': false}));
    await app.refresh();
    await _load();
    if (briefRun.error == null) briefRun.reset();
    if (mounted) toast(context, 'Synced with the court portal');
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = app.snap.caseById(widget.caseId);
    if (c == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Case not found')));
    final narrow = MediaQuery.sizeOf(context).width < 700;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(c.title, style: const TextStyle(fontFamily: N.serif)),
          actions: [
            if (!narrow)
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DraftingScreen(initialCaseId: c.id, standalone: true))),
                icon: const Icon(Icons.edit_note),
                label: const Text('Draft for this case'),
              ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'draft':
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => DraftingScreen(initialCaseId: c.id, standalone: true)));
                  case 'sync':
                    await _resync(app, c);
                  case 'brief':
                    await _rebrief(app);
                  case 'hearing':
                    final d = await showDatePicker(
                        context: context,
                        initialDate: c.nextHearingDate ?? DateTime.now(),
                        firstDate: DateTime.now().subtract(const Duration(days: 30)),
                        lastDate: DateTime.now().add(const Duration(days: 730)));
                    if (d != null && context.mounted) await guard(context, () => app.act('case.update', {'id': c.id, 'patch': {'nextHearing': isoDay(d)}}));
                  case 'delete':
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Remove this case?'),
                        content: const Text('The case, its tasks and its conversations are removed from Nerissa. Its documents stay in the case folder on disk.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
                        ],
                      ),
                    );
                    if (ok == true && context.mounted) {
                      await app.act('case.delete', {'id': c.id});
                      if (context.mounted) Navigator.pop(context);
                    }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'draft', child: Text('Draft for this case')),
                PopupMenuItem(value: 'sync', child: Text('Re-sync from court portal')),
                PopupMenuItem(value: 'brief', child: Text('Regenerate AI brief')),
                PopupMenuItem(value: 'hearing', child: Text('Change next hearing date')),
                PopupMenuItem(value: 'delete', child: Text('Remove case')),
              ],
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [Tab(text: 'Overview'), Tab(text: 'Documents'), Tab(text: 'Ask the documents'), Tab(text: 'Tasks')],
          ),
        ),
        body: TabBarView(children: [
          _overview(c, narrow),
          _documents(app, c),
          DocsChat(caseId: c.id),
          _tasks(app, c),
        ]),
      ),
    );
  }

  Widget _overview(CaseFile c, bool narrow) {
    final facts = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LabeledValue('Next hearing', '${prettyDate(c.nextHearing)}${c.purpose.isNotEmpty ? ' · ${c.purpose}' : ''}'),
          LabeledValue('Court / bench', '${c.court}\n${c.bench}'),
          LabeledValue('Case number', '${c.caseNumber}${c.cnr.isNotEmpty ? '\nCNR ${c.cnr}' : ''}'),
          LabeledValue('Type', c.caseType),
          LabeledValue('Stage', c.stage),
          LabeledValue('We act for', '${c.client} (${c.side})'),
          LabeledValue('Petitioner(s)', c.petitioners.join('\n')),
          LabeledValue('Respondent(s)', c.respondents.join('\n')),
          LabeledValue('Provisions', c.acts.join('\n')),
          LabeledValue('Filed', prettyDate(c.filingDate)),
          if (c.syncedAt.isNotEmpty) LabeledValue('Last synced', c.syncedAt.replaceFirst('T', ' ').split('.').first),
        ]),
      ),
    );
    final history = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SectionTitle('Proceedings', icon: Icons.timeline),
          for (final h in c.history.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 92, child: Text(prettyDate(h.date, weekday: false), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(h.purpose, style: const TextStyle(color: N.brass, fontWeight: FontWeight.w600, fontSize: 13)),
                    Text(h.outcome, style: const TextStyle(fontSize: 13.5)),
                  ]),
                ),
              ]),
            ),
        ]),
      ),
    );
    final briefCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: ListenableBuilder(
          listenable: briefRun,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionTitle('AI case brief',
                icon: Icons.auto_awesome,
                trailing: briefRun.running
                    ? TextButton(onPressed: briefRun.cancel, child: const Text('Stop'))
                    : TextButton.icon(
                        onPressed: () => _rebrief(AppScope.read(context)),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(brief.isEmpty ? 'Generate' : 'Regenerate'))),
            if (!briefRun.idle)
              AgentActivity(run: briefRun)
            else if (brief.isEmpty)
              const Text('No brief yet. The AI Clerk reads every document and prepares one.', style: TextStyle(color: N.muted))
            else
              MarkdownView(brief),
          ]),
        ),
      ),
    );
    final pad = EdgeInsets.all(narrow ? 12 : 24);
    if (narrow) {
      return ListView(padding: pad, children: [facts, const SizedBox(height: 12), briefCard, const SizedBox(height: 12), history]);
    }
    return SingleChildScrollView(
      padding: pad,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 3, child: Column(children: [briefCard, const SizedBox(height: 16), history])),
        const SizedBox(width: 20),
        Expanded(flex: 2, child: facts),
      ]),
    );
  }

  Widget _documents(AppState app, CaseFile c) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: Text('${docs.length} document${docs.length == 1 ? '' : 's'} in this case folder', style: const TextStyle(color: N.muted)),
        ),
        if (app.engine!.isLocal)
          TextButton.icon(
            icon: const Icon(Icons.folder_open, size: 18),
            label: const Text('Open folder'),
            onPressed: () async {
              final p = await app.engine!.call('docs.path', {'caseId': c.id});
              await launchUrl(Uri.file('$p'));
            },
          ),
        FilledButton.icon(
          icon: const Icon(Icons.upload_file, size: 18),
          label: const Text('Add documents'),
          onPressed: () => guard(context, () async {
            final files = await FilePicker.pickFiles();
            for (final f in files) {
              await app.engine!.call('docs.upload', {'caseId': c.id, 'name': f.name, 'b64': base64Encode(await f.readAsBytes())});
            }
            await _load();
          }),
        ),
      ]),
      const SizedBox(height: 12),
      Card(
        child: docs.isEmpty
            ? const EmptyState(icon: Icons.description_outlined, title: 'No documents', body: 'Add PDFs or text files. Any Indian language works.')
            : Column(children: [
                for (final d in docs)
                  ListTile(
                    leading: Icon(d.name.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_outlined : Icons.description_outlined, color: N.brass),
                    title: Text(d.name),
                    subtitle: Text('${(d.size / 1024).toStringAsFixed(1)} KB · ${prettyDate(d.modified)}'),
                    onTap: () => _preview(app, c, d),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => guard(context, () async {
                        await app.engine!.call('docs.delete', {'caseId': c.id, 'name': d.name});
                        await _load();
                      }),
                    ),
                  ),
              ]),
      ),
    ]);
  }

  Future<void> _preview(AppState app, CaseFile c, DocFile d) => guard(context, () async {
        if (!d.name.toLowerCase().endsWith('.txt') && !d.name.toLowerCase().endsWith('.md')) {
          if (app.engine!.isLocal) {
            final p = await app.engine!.call('docs.path', {'caseId': c.id});
            await launchUrl(Uri.file('$p/${d.name}'));
          } else if (mounted) {
            toast(context, 'Open this file on the desktop. You can still ask questions about it here.');
          }
          return;
        }
        final b64 = await app.engine!.call('docs.read', {'caseId': c.id, 'name': d.name});
        final text = utf8.decode(base64Decode('$b64'), allowMalformed: true);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(d.name, style: const TextStyle(fontSize: 16)),
            content: SizedBox(width: 720, child: SingleChildScrollView(child: SelectableText(text, style: const TextStyle(height: 1.5)))),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
          ),
        );
      });

  Widget _tasks(AppState app, CaseFile c) {
    final tasks = app.snap.tasks.where((t) => t.caseId == c.id).toList()..sort((a, b) => a.due.compareTo(b.due));
    final drafts = app.snap.drafts.where((d) => d.caseId == c.id).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      SectionTitle('Tasks and reminders',
          trailing: TextButton.icon(onPressed: () => showAddTask(context, caseId: c.id), icon: const Icon(Icons.add), label: const Text('Add'))),
      Card(
        child: tasks.isEmpty
            ? const EmptyState(icon: Icons.checklist, title: 'No tasks for this case')
            : Column(children: [for (final t in tasks) TaskTile(task: t)]),
      ),
      const SizedBox(height: 20),
      const SectionTitle('Drafts'),
      Card(
        child: drafts.isEmpty
            ? const EmptyState(icon: Icons.edit_note, title: 'No drafts for this case yet')
            : Column(children: [
                for (final d in drafts)
                  ListTile(
                    leading: const Icon(Icons.article_outlined),
                    title: Text(d.title),
                    subtitle: Text(prettyDate(d.createdAt)),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DraftEditor(draftId: d.id))),
                  ),
              ]),
      ),
    ]);
  }
}

/// Q&A over a case's documents, in the advocate's language of choice.
class DocsChat extends StatefulWidget {
  const DocsChat({super.key, required this.caseId});
  final String caseId;
  @override
  State<DocsChat> createState() => _DocsChatState();
}

class _DocsChatState extends State<DocsChat> {
  final input = TextEditingController();
  final run = AgentRun();
  String pending = '';
  String language = 'English';

  @override
  void dispose() {
    run.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> _ask(AppState app, [String? text]) async {
    final q = (text ?? input.text).trim();
    if (q.isEmpty || run.running) return;
    input.clear();
    setState(() => pending = q);
    await run.start(app.engine!.stream('docs.ask', {'caseId': widget.caseId, 'question': q, 'language': language}));
    await app.refresh();
    if (run.error == null) run.reset();
    if (mounted) setState(() => pending = '');
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final msgs = app.snap.thread('docs', caseId: widget.caseId)?.messages ?? const <ChatMessage>[];
    const suggestions = [
      'List every date and deadline mentioned in these documents',
      'What are the weaknesses in the other side\'s case?',
      'Summarise the Hindi documents in English',
      'What did the last order direct, and has it been complied with?',
    ];
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (msgs.isEmpty && pending.isEmpty) ...[
            const Text('Ask anything about this case. Answers cite the document they come from. Documents in any Indian language are supported.',
                style: TextStyle(color: N.muted)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in suggestions) ActionChip(label: Text(s), onPressed: () => _ask(app, s)),
            ]),
          ],
          for (final m in msgs) _DocMsg(m),
          if (pending.isNotEmpty) ...[_DocMsg(ChatMessage('user', pending)), AgentActivity(run: run)],
        ]),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          DropdownButton<String>(
            value: language,
            underline: const SizedBox(),
            items: const ['English', 'Hindi', 'Marathi', 'Tamil', 'Telugu', 'Kannada', 'Bengali', 'Gujarati', 'Malayalam', 'Punjabi']
                .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                .toList(),
            onChanged: (v) => setState(() => language = v!),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: input,
              onSubmitted: (_) => _ask(app),
              decoration: const InputDecoration(hintText: 'Ask the documents…'),
            ),
          ),
          const SizedBox(width: 8),
          ListenableBuilder(
            listenable: run,
            builder: (_, _) => run.running
                ? IconButton.filled(onPressed: run.cancel, icon: const Icon(Icons.stop))
                : IconButton.filled(onPressed: () => _ask(app), icon: const Icon(Icons.arrow_upward)),
          ),
        ]),
      ),
    ]);
  }
}

class _DocMsg extends StatelessWidget {
  const _DocMsg(this.m);
  final ChatMessage m;
  @override
  Widget build(BuildContext context) {
    if (m.role == 'user') {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 6),
        child: Text(m.text, style: const TextStyle(fontFamily: N.serif, fontSize: 17, fontWeight: FontWeight.w600, color: N.ink)),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (m.tools.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(spacing: 4, runSpacing: 4, children: [
                for (final t in m.tools.take(8)) Pill(t.length > 44 ? '${t.substring(0, 42)}…' : t, color: N.muted, icon: Icons.description_outlined),
              ]),
            ),
          MarkdownView(m.text),
        ]),
      ),
    );
  }
}
