import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../core/models.dart';
import 'theme.dart';
import 'widgets.dart';

/// Research agent: cited answers. Every source is marked "opened" only if the
/// agent actually fetched that page in this run; anything else is flagged.
class ResearchScreen extends StatefulWidget {
  const ResearchScreen({super.key});
  @override
  State<ResearchScreen> createState() => _ResearchScreenState();
}

class _ResearchScreenState extends State<ResearchScreen> {
  final q = TextEditingController();
  final run = AgentRun();
  String caseId = '';
  bool deep = false;
  String? selectedId;

  @override
  void dispose() {
    run.dispose();
    q.dispose();
    super.dispose();
  }

  Future<void> _ask(AppState app, [String? text]) async {
    final query = (text ?? q.text).trim();
    if (query.isEmpty || run.running) return;
    q.text = query;
    setState(() => selectedId = null);
    final r = await run.start(app.engine!.stream('research.ask', {'query': query, 'caseId': caseId, 'deep': deep}));
    await app.refresh();
    if (r?['researchId'] != null && mounted) {
      setState(() => selectedId = '${r!['researchId']}');
      run.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final entry = selectedId == null ? null : app.snap.research.where((r) => r.id == selectedId).firstOrNull;
    const examples = [
      'Is default bail under S.187 BNSS available if the chargesheet is filed without the FSL report?',
      'Can GST registration be cancelled retrospectively without reasons? Recent Delhi HC view',
      'Maintenance to wife: how are income affidavits under Rajnesh v. Neha used to fix quantum?',
      'Parity as a ground for bail in economic offences: recent Supreme Court decisions',
    ];

    final ask = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: q,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(hintText: 'Ask a legal question. Nerissa searches, opens and cites the authorities.'),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: caseId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'In the context of'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('General research')),
                  ...app.snap.cases.map((c) => DropdownMenuItem(value: c.id, child: Text(c.title, overflow: TextOverflow.ellipsis))),
                ],
                onChanged: (v) => setState(() => caseId = v ?? ''),
              ),
            ),
            const SizedBox(width: 12),
            Tooltip(
              message: 'Splits the question into sub-questions and researches them in parallel with sub-agents. Slower, more thorough.',
              child: FilterChip(
                avatar: const Icon(Icons.account_tree_outlined, size: 16),
                label: const Text('Deep research'),
                selected: deep,
                onSelected: (v) => setState(() => deep = v),
              ),
            ),
            const SizedBox(width: 12),
            ListenableBuilder(
              listenable: run,
              builder: (_, _) => run.running
                  ? OutlinedButton.icon(onPressed: run.cancel, icon: const Icon(Icons.stop), label: const Text('Stop'))
                  : FilledButton.icon(
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16)),
                      onPressed: () => _ask(app),
                      icon: const Icon(Icons.travel_explore),
                      label: const Text('Research'),
                    ),
            ),
          ]),
        ]),
      ),
    );

    Widget body;
    if (!run.idle) {
      body = Card(child: Padding(padding: const EdgeInsets.all(18), child: AgentActivity(run: run)));
    } else if (entry != null) {
      body = ResearchResult(entry: entry);
    } else {
      body = Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SectionTitle('Try asking', icon: Icons.lightbulb_outline),
            for (final e in examples)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ActionChip(label: Text(e, style: const TextStyle(fontSize: 13)), onPressed: () => _ask(app, e)),
              ),
            const SizedBox(height: 8),
            const Text(
              'Sources come from the open web (Indian Kanoon, SCI, High Court sites, India Code) until Nerissa\'s own corpus and licensed data APIs are connected.',
              style: TextStyle(fontSize: 12, color: N.muted),
            ),
          ]),
        ),
      );
    }

    final historyList = Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SectionTitle('History', icon: Icons.history),
          if (app.snap.research.isEmpty) const Text('No research yet.', style: TextStyle(color: N.muted)),
          for (final r in app.snap.research.take(20))
            ListTile(
              dense: true,
              selected: r.id == selectedId,
              contentPadding: EdgeInsets.zero,
              title: Text(r.query, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${r.sources.length} sources · ${prettyDate(r.createdAt)}'),
              onTap: () {
                run.reset();
                setState(() => selectedId = r.id);
              },
            ),
        ]),
      ),
    );

    return ListenableBuilder(
      listenable: run,
      builder: (context, _) => PageFrame(
        title: 'Research',
        subtitle: 'Cited answers. Every source is checked to see whether it was actually opened.',
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(children: [ask, const SizedBox(height: 16), body])),
                const SizedBox(width: 20),
                SizedBox(width: 320, child: historyList),
              ])
            : Column(children: [ask, const SizedBox(height: 12), body, const SizedBox(height: 12), historyList]),
      ),
    );
  }
}

class ResearchResult extends StatelessWidget {
  const ResearchResult({super.key, required this.entry});
  final ResearchEntry entry;

  void _openSource(BuildContext context, int n) {
    final s = entry.sources.where((s) => s.n == n).firstOrNull;
    if (s != null && s.url.isNotEmpty) launchUrl(Uri.parse(s.url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final opened = entry.sources.where((s) => s.opened).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(entry.query, style: const TextStyle(fontFamily: N.serif, fontSize: 18, fontWeight: FontWeight.w600, color: N.ink))),
              IconButton(tooltip: 'Copy answer', icon: const Icon(Icons.copy, size: 18), onPressed: () => copyText(context, _asText())),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () => guard(context, () => app.act('research.delete', {'id': entry.id})),
              ),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill('${entry.searches.length} searches', color: N.muted, icon: Icons.travel_explore),
              Pill('$opened of ${entry.sources.length} sources opened and read', color: opened == entry.sources.length ? N.ok : N.danger, icon: Icons.verified_outlined),
            ]),
            const Divider(height: 28),
            MarkdownView(entry.answer, onCitation: (n) => _openSource(context, n)),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      if (entry.sources.isNotEmpty) ...[
        const SectionTitle('Sources', icon: Icons.menu_book_outlined),
        for (final s in entry.sources)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              onTap: s.url.isEmpty ? null : () => launchUrl(Uri.parse(s.url), mode: LaunchMode.externalApplication),
              leading: CircleAvatar(
                radius: 15,
                backgroundColor: N.ink,
                child: Text('${s.n}', style: const TextStyle(color: N.brass, fontWeight: FontWeight.w700, fontSize: 13)),
              ),
              title: Text(s.title, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text([s.citation, s.court, s.year].where((x) => x.isNotEmpty).join(' · ')),
                if (s.note.isNotEmpty) Text(s.note, style: const TextStyle(fontStyle: FontStyle.italic)),
                const SizedBox(height: 4),
                s.opened
                    ? const Pill('Opened and read by Nerissa', color: N.ok, icon: Icons.verified)
                    : const Pill('Not opened: verify before relying on it', color: N.danger, icon: Icons.report_gmailerrorred),
              ]),
              isThreeLine: true,
              trailing: s.url.isEmpty ? null : const Icon(Icons.open_in_new, size: 18),
            ),
          ),
      ],
    ]);
  }

  String _asText() {
    final b = StringBuffer('${entry.query}\n\n${entry.answer}\n\nSources:\n');
    for (final s in entry.sources) {
      b.writeln('[${s.n}] ${s.title}${s.citation.isNotEmpty ? ', ${s.citation}' : ''} ${s.url}');
    }
    return b.toString();
  }
}
