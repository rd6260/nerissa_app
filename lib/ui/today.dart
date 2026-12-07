import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/models.dart';
import 'theme.dart';
import 'routines.dart';
import 'widgets.dart';

/// The dashboard the advocate wakes up and sleeps to.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, required this.openCase});
  final void Function(String caseId) openCase;
  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  final brief = AgentRun();

  @override
  void dispose() {
    brief.dispose();
    super.dispose();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.snap;
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final open = s.tasks.where((t) => !t.done).toList()..sort((a, b) => (a.due.isEmpty ? 'z' : a.due).compareTo(b.due.isEmpty ? 'z' : b.due));
    final hearingsToday = s.cases.where((c) => daysFromToday(c.nextHearing) == 0).toList();
    final week = s.cases.where((c) {
      final d = daysFromToday(c.nextHearing);
      return d >= 0 && d <= 7;
    }).toList()
      ..sort((a, b) => a.nextHearing.compareTo(b.nextHearing));
    final overdue = open.where((t) => t.overdue).length;

    final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Stats(items: [
        ('In court today', '${hearingsToday.length}', Icons.gavel),
        ('Hearings this week', '${week.length}', Icons.calendar_month),
        ('Open tasks', '${open.length}', Icons.checklist),
        ('Overdue', '$overdue', Icons.warning_amber),
      ]),
      const SizedBox(height: 20),
      for (final m in s.inbox.where((m) => m['read'] != true).take(2)) InboxCard(m: m, compact: true),
      _briefCard(app),
      const SizedBox(height: 20),
      SectionTitle('Cause list: next 7 days', icon: Icons.account_balance),
      if (week.isEmpty)
        const Card(child: EmptyState(icon: Icons.event_available, title: 'No hearings in the next 7 days', body: 'Add cases through the AI Clerk to see them here.'))
      else
        Card(
          child: Column(children: [
            for (final c in week) _HearingRow(c: c, onTap: () => widget.openCase(c.id)),
          ]),
        ),
      const SizedBox(height: 20),
      SectionTitle('Tasks and reminders',
          icon: Icons.notifications_active_outlined,
          trailing: TextButton.icon(onPressed: () => showAddTask(context), icon: const Icon(Icons.add, size: 18), label: const Text('Add'))),
      Card(
        child: open.isEmpty
            ? const EmptyState(icon: Icons.done_all, title: 'Nothing pending', body: 'Ask Nerissa to remind you of anything.')
            : Column(children: [for (final t in open.take(12)) TaskTile(task: t, onOpenCase: widget.openCase)]),
      ),
    ]);

    return PageFrame(
      title: '$_greeting, ${s.profile.name}',
      subtitle: '${longDate(DateTime.now())} · ${s.cases.length} active matter${s.cases.length == 1 ? '' : 's'}',
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: left),
              const SizedBox(width: 24),
              const Expanded(flex: 2, child: SizedBox(height: 720, child: NerissaChat())),
            ])
          : left,
    );
  }

  Widget _briefCard(AppState app) {
    return Card(
      color: N.ink,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: ListenableBuilder(
          listenable: brief,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.auto_awesome, color: N.brass, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Daily brief', style: TextStyle(fontFamily: N.serif, fontSize: 18, color: Colors.white, fontWeight: FontWeight.w600)),
              ),
              if (brief.running)
                TextButton(onPressed: brief.cancel, child: const Text('Stop', style: TextStyle(color: Colors.white70)))
              else
                FilledButton.tonal(
                  style: FilledButton.styleFrom(backgroundColor: N.brass, foregroundColor: Colors.white),
                  onPressed: app.snap.cases.isEmpty && app.snap.tasks.isEmpty
                      ? null
                      : () async {
                          await brief.start(app.engine!.stream('nerissa.brief'));
                        },
                  child: Text(brief.idle ? 'Prepare my brief' : 'Refresh'),
                ),
            ]),
            if (brief.idle)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Nerissa reads your cause list, deadlines and drafts and tells you what matters today.',
                    style: TextStyle(color: Colors.white70)),
              )
            else
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: N.card, borderRadius: BorderRadius.circular(10)),
                child: AgentActivity(run: brief),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.items});
  final List<(String, String, IconData)> items;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final perRow = c.maxWidth > 640 ? 4 : 2;
        final w = (c.maxWidth - (perRow - 1) * 12) / perRow;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final it in items)
            SizedBox(
              width: w,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Icon(it.$3, color: N.brass),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(it.$2, style: const TextStyle(fontFamily: N.serif, fontSize: 24, fontWeight: FontWeight.w700, color: N.ink)),
                        Text(it.$1, style: const TextStyle(fontSize: 12, color: N.muted), overflow: TextOverflow.ellipsis),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
        ]);
      });
}

class _HearingRow extends StatelessWidget {
  const _HearingRow({required this.c, required this.onTap});
  final CaseFile c;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final d = daysFromToday(c.nextHearing);
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 52,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(color: d == 0 ? N.brass : N.ink.withValues(alpha: .07), borderRadius: BorderRadius.circular(8)),
        child: Text(prettyDate(c.nextHearing, weekday: false).replaceAll(' ', '\n'),
            textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: d == 0 ? Colors.white : N.ink)),
      ),
      title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('${c.court} · ${c.caseNumber}\n${c.purpose}', maxLines: 2, overflow: TextOverflow.ellipsis),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
    );
  }
}

class TaskTile extends StatelessWidget {
  const TaskTile({super.key, required this.task, this.onOpenCase});
  final Task task;
  final void Function(String)? onOpenCase;
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = task.caseId.isEmpty ? null : app.snap.caseById(task.caseId);
    final color = N.kindColors[task.kind] ?? N.ink;
    return ListTile(
      dense: true,
      leading: Checkbox(
        value: task.done,
        onChanged: (v) => guard(context, () => app.act('task.update', {'id': task.id, 'patch': {'done': v == true}})),
      ),
      title: Text(task.title,
          style: TextStyle(decoration: task.done ? TextDecoration.lineThrough : null, fontWeight: FontWeight.w500, fontSize: 14)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Pill(task.kind, color: color),
          if (task.due.isNotEmpty) Pill(prettyDate(task.due), color: task.overdue ? N.danger : N.muted, icon: Icons.schedule),
          if (task.createdBy == 'nerissa' || task.createdBy == 'clerk') Pill('by ${task.createdBy}', color: N.brass, icon: Icons.auto_awesome),
          if (c != null)
            InkWell(
              onTap: onOpenCase == null ? null : () => onOpenCase!(c.id),
              child: Text(c.title, style: const TextStyle(fontSize: 12, color: N.muted, decoration: TextDecoration.underline)),
            ),
        ]),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.close, size: 18),
        tooltip: 'Delete',
        onPressed: () => guard(context, () => app.act('task.delete', {'id': task.id})),
      ),
    );
  }
}

Future<void> showAddTask(BuildContext context, {String caseId = ''}) async {
  final app = AppScope.read(context);
  final title = TextEditingController();
  var due = isoDay(DateTime.now().add(const Duration(days: 1)));
  var kind = 'task';
  var cid = caseId;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('New task or reminder'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, autofocus: true, decoration: const InputDecoration(labelText: 'What needs doing?')),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text(prettyDate(due)),
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: ctx,
                        initialDate: DateTime.parse(due),
                        firstDate: DateTime.now().subtract(const Duration(days: 365)),
                        lastDate: DateTime.now().add(const Duration(days: 730)));
                    if (d != null) set(() => due = isoDay(d));
                  },
                ),
              ),
              const SizedBox(width: 12),
              DropdownButton<String>(
                value: kind,
                items: const ['task', 'deadline', 'reminder', 'hearing'].map((k) => DropdownMenuItem(value: k, child: Text(k))).toList(),
                onChanged: (v) => set(() => kind = v!),
              ),
            ]),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: cid,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Case (optional)'),
              items: [
                const DropdownMenuItem(value: '', child: Text('— none —')),
                ...app.snap.cases.map((c) => DropdownMenuItem(value: c.id, child: Text(c.title, overflow: TextOverflow.ellipsis))),
              ],
              onChanged: (v) => cid = v ?? '',
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (title.text.trim().isEmpty) return;
              Navigator.pop(ctx);
              await guard(context, () => app.act('task.add', {'title': title.text.trim(), 'due': due, 'kind': kind, 'caseId': cid}));
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
}

/// Conversation with Nerissa, the chief-of-staff agent.
class NerissaChat extends StatefulWidget {
  const NerissaChat({super.key});
  @override
  State<NerissaChat> createState() => _NerissaChatState();
}

class _NerissaChatState extends State<NerissaChat> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final run = AgentRun();
  String pending = '';

  @override
  void dispose() {
    run.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _send(AppState app, [String? text]) async {
    final msg = (text ?? input.text).trim();
    if (msg.isEmpty || run.running) return;
    input.clear();
    setState(() => pending = msg);
    _toEnd();
    run.addListener(_toEnd);
    await run.start(app.engine!.stream('nerissa.chat', {'message': msg}));
    run.removeListener(_toEnd);
    await app.refresh();
    if (run.error == null) run.reset();
    if (mounted) setState(() => pending = '');
    _toEnd();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      });

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final msgs = app.snap.thread('nerissa')?.messages ?? const <ChatMessage>[];
    const suggestions = [
      'What do I have this week, and what should I prepare first?',
      'Remind me to call the client in the Qureshi matter tomorrow',
      'Which matters have pleadings pending?',
      'Summarise where the GST writ stands',
    ];
    return Card(
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(children: [
            const CircleAvatar(radius: 14, backgroundColor: N.ink, child: Text('N', style: TextStyle(color: N.brass, fontFamily: N.serif))),
            const SizedBox(width: 10),
            const Expanded(child: Text('Ask Nerissa', style: TextStyle(fontFamily: N.serif, fontSize: 17, fontWeight: FontWeight.w600))),
            if (msgs.isNotEmpty)
              IconButton(
                tooltip: 'New conversation',
                icon: const Icon(Icons.restart_alt, size: 20),
                onPressed: () => guard(context, () => app.act('thread.clear', {'kind': 'nerissa'})),
              ),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: msgs.isEmpty && pending.isEmpty
              ? ListView(padding: const EdgeInsets.all(16), children: [
                  const Text('Your chief of staff. Nerissa knows every case, hearing and deadline and can set reminders or update records for you.',
                      style: TextStyle(color: N.muted)),
                  const SizedBox(height: 14),
                  for (final s in suggestions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ActionChip(label: Text(s, style: const TextStyle(fontSize: 13)), onPressed: () => _send(app, s)),
                    ),
                ])
              : ListView(controller: scroll, padding: const EdgeInsets.all(14), children: [
                  for (final m in msgs) _Bubble(m),
                  if (pending.isNotEmpty) ...[
                    _Bubble(ChatMessage('user', pending)),
                    Padding(padding: const EdgeInsets.only(bottom: 12), child: AgentActivity(run: run)),
                  ],
                ]),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: input,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(app),
                decoration: const InputDecoration(hintText: 'Ask, or tell Nerissa what to do…'),
              ),
            ),
            const SizedBox(width: 8),
            ListenableBuilder(
              listenable: run,
              builder: (_, _) => run.running
                  ? IconButton.filled(onPressed: run.cancel, icon: const Icon(Icons.stop))
                  : IconButton.filled(onPressed: () => _send(app), icon: const Icon(Icons.arrow_upward)),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final ChatMessage m;
  @override
  Widget build(BuildContext context) {
    final mine = m.role == 'user';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 560),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: mine ? N.ink : Colors.white,
          border: mine ? null : Border.all(color: N.line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: mine
            ? SelectableText(m.text, style: const TextStyle(color: Colors.white))
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (m.tools.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(spacing: 4, runSpacing: 4, children: [
                      for (final t in m.tools.take(6)) Pill(t.length > 40 ? '${t.substring(0, 38)}…' : t, color: N.muted, icon: Icons.description_outlined),
                    ]),
                  ),
                MarkdownView(m.text),
                for (final a in m.actions)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      const Icon(Icons.task_alt, size: 16, color: N.brass),
                      const SizedBox(width: 6),
                      Expanded(child: Text(a, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                    ]),
                  ),
              ]),
      ),
    );
  }
}
