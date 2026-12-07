import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../core/models.dart';
import 'theme.dart';
import 'widgets.dart';

const draftKinds = [
  'Legal notice',
  'Client email',
  'Letter to opposite counsel',
  'Bail application',
  'Adjournment application',
  'Written statement',
  'Reply / counter affidavit',
  'Rejoinder',
  'Writ petition',
  'Synopsis and list of dates',
  'Written submissions',
  'Vakalatnama cover letter',
];

/// Drafting agent: writes in the advocate's own style from their past drafts.
class DraftingScreen extends StatefulWidget {
  const DraftingScreen({super.key, this.initialCaseId = '', this.standalone = false});
  final String initialCaseId;
  final bool standalone;
  @override
  State<DraftingScreen> createState() => _DraftingScreenState();
}

class _DraftingScreenState extends State<DraftingScreen> {
  String kind = draftKinds.first;
  late String caseId = widget.initialCaseId;
  String language = 'English';
  final instructions = TextEditingController();
  final recipient = TextEditingController();
  final run = AgentRun();
  List<DocFile> styles = [];
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _loadStyles();
    }
  }

  @override
  void dispose() {
    run.dispose();
    instructions.dispose();
    recipient.dispose();
    super.dispose();
  }

  Future<void> _loadStyles() async {
    final app = AppScope.read(context);
    final l = await app.engine!.call('style.list') as List;
    if (mounted) setState(() => styles = l.map((e) => DocFile.fromJson(e as Map)).toList());
  }

  Future<void> _generate(AppState app) async {
    if (run.running) return;
    final r = await run.start(app.engine!.stream('draft.create', {
      'kind': kind,
      'caseId': caseId,
      'language': language,
      'instructions': instructions.text.trim(),
      'recipient': recipient.text.trim(),
    }));
    await app.refresh();
    if (r?['draftId'] != null && mounted) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => DraftEditor(draftId: '${r!['draftId']}')));
      run.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final isEmail = kind.contains('email') || kind.contains('Letter');

    final form = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SectionTitle('New draft', icon: Icons.edit_note),
          DropdownButtonFormField<String>(
            initialValue: kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'What are we drafting?'),
            items: draftKinds.map((k) => DropdownMenuItem(value: k, child: Text(k))).toList(),
            onChanged: (v) => setState(() => kind = v!),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: app.snap.caseById(caseId) == null ? '' : caseId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'For case (uses its documents and facts)'),
            items: [
              const DropdownMenuItem(value: '', child: Text('— not linked to a case —')),
              ...app.snap.cases.map((c) => DropdownMenuItem(value: c.id, child: Text(c.title, overflow: TextOverflow.ellipsis))),
            ],
            onChanged: (v) => setState(() => caseId = v ?? ''),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: language,
                decoration: const InputDecoration(labelText: 'Language'),
                items: const ['English', 'Hindi', 'Marathi', 'Tamil', 'Kannada', 'Bengali', 'Gujarati']
                    .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                    .toList(),
                onChanged: (v) => setState(() => language = v!),
              ),
            ),
            if (isEmail) ...[
              const SizedBox(width: 12),
              Expanded(child: TextField(controller: recipient, decoration: const InputDecoration(labelText: 'To'))),
            ],
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: instructions,
            minLines: 5,
            maxLines: 10,
            decoration: const InputDecoration(
              labelText: 'Instructions',
              alignLabelWithHint: true,
              hintText: 'e.g. Adjournment because I am arguing a part-heard matter in Court 2 on the same day. Request a date after the 15th.',
            ),
          ),
          const SizedBox(height: 14),
          ListenableBuilder(
            listenable: run,
            builder: (_, _) => FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: run.running ? null : () => _generate(app),
              icon: const Icon(Icons.auto_awesome),
              label: Text(run.running ? 'Drafting…' : 'Draft it'),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            styles.isEmpty
                ? 'Tip: add a few of your past drafts below so Nerissa writes the way you do.'
                : 'Matches your style using ${styles.length} past draft${styles.length == 1 ? '' : 's'}.',
            style: const TextStyle(fontSize: 12, color: N.muted),
          ),
        ]),
      ),
    );

    final preview = ListenableBuilder(
      listenable: run,
      builder: (context, _) => run.idle
          ? const SizedBox.shrink()
          : Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SectionTitle('Drafting $kind', trailing: run.running ? TextButton(onPressed: run.cancel, child: const Text('Stop')) : null),
                  AgentActivity(run: run),
                ]),
              ),
            ),
    );

    final library = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionTitle('My style library',
              icon: Icons.style_outlined,
              trailing: TextButton.icon(
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Add'),
                onPressed: () => guard(context, () async {
                  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['txt', 'md', 'pdf']);
                  for (final f in files) {
                    await app.engine!.call('style.upload', {'name': f.name, 'b64': base64Encode(await f.readAsBytes())});
                  }
                  await _loadStyles();
                }),
              )),
          const Text('Past petitions, notices and letters (.txt, .md or .pdf). Nerissa copies your structure and phrasing, never your facts.',
              style: TextStyle(fontSize: 12.5, color: N.muted)),
          const SizedBox(height: 8),
          for (final s in styles)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined, size: 20),
              title: Text(s.name),
              trailing: IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => guard(context, () async {
                  await app.engine!.call('style.delete', {'name': s.name});
                  await _loadStyles();
                }),
              ),
            ),
        ]),
      ),
    );

    final history = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SectionTitle('Recent drafts', icon: Icons.history),
          if (app.snap.drafts.isEmpty) const Text('Nothing drafted yet.', style: TextStyle(color: N.muted)),
          for (final d in app.snap.drafts.take(15))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.article_outlined, color: N.brass),
              title: Text(d.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${d.kind} · ${d.language} · ${prettyDate(d.createdAt)}'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DraftEditor(draftId: d.id))),
            ),
        ]),
      ),
    );

    final body = PageFrame(
      title: 'Drafting',
      subtitle: 'Pleadings, applications, notices and emails, in your voice',
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Column(children: [form, const SizedBox(height: 16), preview])),
              const SizedBox(width: 20),
              SizedBox(width: 380, child: Column(children: [library, const SizedBox(height: 16), history])),
            ])
          : Column(children: [form, const SizedBox(height: 12), preview, const SizedBox(height: 12), library, const SizedBox(height: 12), history]),
    );
    return widget.standalone ? Scaffold(appBar: AppBar(), body: body) : body;
  }
}

/// View, edit, export or email a draft.
class DraftEditor extends StatefulWidget {
  const DraftEditor({super.key, required this.draftId});
  final String draftId;
  @override
  State<DraftEditor> createState() => _DraftEditorState();
}

class _DraftEditorState extends State<DraftEditor> {
  final ctrl = TextEditingController();
  bool editing = false;
  bool _init = false;

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final d = app.snap.drafts.where((x) => x.id == widget.draftId).firstOrNull;
    if (d == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Draft not found')));
    if (!_init) {
      ctrl.text = d.content;
      _init = true;
    }
    final c = app.snap.caseById(d.caseId);
    return Scaffold(
      appBar: AppBar(
        title: Text(d.title, style: const TextStyle(fontFamily: N.serif)),
        actions: [
          IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy), onPressed: () => copyText(context, ctrl.text)),
          IconButton(
            tooltip: 'Email',
            icon: const Icon(Icons.mail_outline),
            onPressed: () {
              final m = RegExp(r'^Subject:\s*(.+)$', multiLine: true).firstMatch(ctrl.text);
              final body = m == null ? ctrl.text : ctrl.text.replaceFirst(m.group(0)!, '').trim();
              launchUrl(Uri(scheme: 'mailto', query: 'subject=${Uri.encodeComponent(m?.group(1) ?? d.title)}&body=${Uri.encodeComponent(body)}'));
            },
          ),
          IconButton(
            tooltip: 'Export for Word (.doc)',
            icon: const Icon(Icons.download),
            onPressed: () => guard(context, () async {
              await app.engine!.call('draft.update', {'id': d.id, 'patch': {'content': ctrl.text}});
              final path = await app.engine!.call('draft.exportDoc', {'id': d.id});
              if (!context.mounted) return;
              toast(context, app.engine!.isLocal ? 'Saved $path' : 'Saved on your desktop: $path');
              if (app.engine!.isLocal) await launchUrl(Uri.file('$path'));
            }),
          ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => guard(context, () async {
              await app.act('draft.delete', {'id': d.id});
              if (context.mounted) Navigator.pop(context);
            }),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(d.kind),
              Pill(d.language, color: N.muted),
              if (c != null) Pill(c.title, color: N.brass, icon: Icons.folder_outlined),
              if ((d.raw['styleSamples'] ?? 0) > 0) Pill('styled on ${d.raw['styleSamples']} past drafts', color: N.ok, icon: Icons.style),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              const Spacer(),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Read'), icon: Icon(Icons.visibility_outlined)),
                  ButtonSegment(value: true, label: Text('Edit'), icon: Icon(Icons.edit_outlined)),
                ],
                selected: {editing},
                onSelectionChanged: (s) async {
                  if (editing && !s.first) await app.act('draft.update', {'id': d.id, 'patch': {'content': ctrl.text}});
                  setState(() => editing = s.first);
                },
              ),
            ]),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: editing
                    ? TextField(
                        controller: ctrl,
                        maxLines: null,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 13.5, height: 1.5),
                        decoration: const InputDecoration(border: InputBorder.none, filled: false),
                      )
                    : MarkdownView(ctrl.text),
              ),
            ),
            const SizedBox(height: 10),
            const Text('Check every fact, name and date before filing. Placeholders in [BRACKETS] mark details Nerissa did not have.',
                style: TextStyle(fontSize: 12, color: N.muted)),
          ]),
        ),
      ),
    );
  }
}
