import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// AI Clerk: give it a case reference; it fetches, files, reminds and briefs.
class ClerkScreen extends StatefulWidget {
  const ClerkScreen({super.key, required this.openCase});
  final void Function(String) openCase;
  @override
  State<ClerkScreen> createState() => _ClerkScreenState();
}

class _ClerkScreenState extends State<ClerkScreen> {
  final ref = TextEditingController();
  final client = TextEditingController();
  String court = 'Supreme Court of India';
  String side = 'Petitioner';
  final run = AgentRun();

  @override
  void dispose() {
    run.dispose();
    ref.dispose();
    client.dispose();
    super.dispose();
  }

  Future<void> _go(AppState app) async {
    if (ref.text.trim().isEmpty || run.running) return;
    await run.start(app.engine!.stream('clerk.sync', {
      'ref': ref.text.trim(),
      'court': court,
      'client': client.text.trim(),
      'side': side,
    }));
    await app.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final connector = app.snap.connector;
    final courts = (connector['courts'] as List? ?? const ['Supreme Court of India']).cast<String>();
    final demos = (connector['demoCases'] as List? ?? const []).cast<Map>();
    final wide = MediaQuery.sizeOf(context).width >= 1000;

    final form = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SectionTitle('Bring a case in', icon: Icons.download_for_offline_outlined),
          DropdownButtonFormField<String>(
            initialValue: courts.contains(court) ? court : courts.first,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Court'),
            items: courts.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (v) => setState(() => court = v!),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ref,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'CNR / diary number / case number', hintText: 'e.g. DLHC010234562025'),
            onSubmitted: (_) => _go(app),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: client, decoration: const InputDecoration(labelText: 'Client (optional)'))),
            const SizedBox(width: 12),
            DropdownButton<String>(
              value: side,
              items: const ['Petitioner', 'Respondent', 'Appellant', 'Accused', 'Complainant']
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) => setState(() => side = v!),
            ),
          ]),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: run,
            builder: (_, _) => FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: run.running ? null : () => _go(app),
              icon: const Icon(Icons.play_arrow),
              label: Text(run.running ? 'Clerk at work…' : 'Fetch, organise and brief'),
            ),
          ),
          const SizedBox(height: 18),
          const Text('What the Clerk does', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          for (final s in const [
            'Pulls case status, parties and order history from the court portal',
            'Downloads petitions and orders into a folder for the case',
            'Sets reminders for the hearing, the day before, and any deadlines',
            'Reads every document, in any language, and writes a case brief',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.check, size: 16, color: N.brass),
                const SizedBox(width: 6),
                Expanded(child: Text(s, style: const TextStyle(fontSize: 13))),
              ]),
            ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: N.brass.withValues(alpha: .08), borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Prototype: demo connector', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 4),
              const Text(
                  'eCourts portals are behind CAPTCHAs, and API Setu access needs registration. Until then, the clerk uses fictional but realistic case data. Try:',
                  style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final d in demos)
                  ActionChip(
                    label: Text('${d['ref']}\n${d['hint']}', style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => setState(() {
                      ref.text = '${d['ref']}';
                      court = '${d['court']}';
                    }),
                  ),
              ]),
            ]),
          ),
        ]),
      ),
    );

    final log = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: ListenableBuilder(
          listenable: run,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionTitle('Clerk\'s desk',
                icon: Icons.assignment_outlined,
                trailing: run.running ? TextButton(onPressed: run.cancel, child: const Text('Stop')) : null),
            if (run.idle)
              const EmptyState(icon: Icons.work_outline, title: 'Waiting for a case', body: 'Progress and the case brief appear here.')
            else
              AgentActivity(run: run),
            if (run.result?['caseId'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: FilledButton.icon(
                  onPressed: () => widget.openCase('${run.result!['caseId']}'),
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Open case file'),
                ),
              ),
          ]),
        ),
      ),
    );

    return PageFrame(
      title: 'AI Clerk',
      subtitle: 'Give it a case number. It fetches, files, reminds and briefs.',
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 420, child: form),
              const SizedBox(width: 20),
              Expanded(child: log),
            ])
          : Column(children: [form, const SizedBox(height: 16), log]),
    );
  }
}
