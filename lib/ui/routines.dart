// Routines: work Nerissa does on a schedule, unattended, reporting to the inbox.
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/routines.dart';
import 'theme.dart';
import 'widgets.dart';

class RoutinesScreen extends StatelessWidget {
  const RoutinesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final routines = app.snap.routines;
    final inbox = app.snap.inbox;
    final wide = MediaQuery.sizeOf(context).width >= 1100;

    final list = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle('Scheduled', icon: Icons.schedule, trailing: FilledButton.icon(
        onPressed: () => showRoutineEditor(context, null),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('New routine'),
      )),
      if (routines.isEmpty)
        const Card(child: EmptyState(icon: Icons.alarm_add, title: 'No routines yet', body: 'Start from a template below, or tell Nerissa "every weekday at 8, brief me".'))
      else
        Card(child: Column(children: [for (final r in routines) _RoutineTile(r: r)])),
      const SizedBox(height: 22),
      const SectionTitle('Templates', icon: Icons.auto_awesome_motion_outlined),
      Wrap(spacing: 12, runSpacing: 12, children: [
        for (final t in routineTemplates)
          SizedBox(
            width: 300,
            child: Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showRoutineEditor(context, Map<String, dynamic>.from(t)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(t['action'] == 'portal-sync' ? Icons.sync : Icons.wb_twilight, color: N.brass, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${t['title']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                    ]),
                    const SizedBox(height: 6),
                    Text(describeSchedule(t['schedule'] as Map), style: const TextStyle(color: N.brass, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(t['action'] == 'portal-sync' ? 'Re-sync every case with the court portal. No AI needed.' : '${t['prompt']}',
                        maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: N.muted, fontSize: 12.5)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    ]);

    final inboxCol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle('Inbox', icon: Icons.inbox_outlined),
      if (inbox.isEmpty)
        const Card(child: EmptyState(icon: Icons.mark_email_read_outlined, title: 'Nothing yet', body: 'Reports from routines land here, with a desktop notification.'))
      else
        for (final m in inbox) InboxCard(m: m),
    ]);

    return PageFrame(
      title: 'Routines',
      subtitle: 'Work Nerissa does on its own while the app is open: briefs, deadline sweeps, portal syncs. Each run starts fresh and cannot schedule more routines.',
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: list),
              const SizedBox(width: 24),
              Expanded(flex: 2, child: inboxCol),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [list, const SizedBox(height: 22), inboxCol]),
    );
  }
}

class _RoutineTile extends StatelessWidget {
  const _RoutineTile({required this.r});
  final Map<String, dynamic> r;
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final running = r['running'] == true;
    final enabled = r['enabled'] != false;
    return ListTile(
      onTap: () => showRoutineEditor(context, r),
      leading: running
          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4))
          : Icon(r['action'] == 'portal-sync' ? Icons.sync : Icons.wb_twilight, color: enabled ? N.brass : N.muted),
      title: Text('${r['title']}', style: TextStyle(fontWeight: FontWeight.w600, color: enabled ? N.ink : N.muted)),
      subtitle: Text([
        describeSchedule(r['schedule'] as Map),
        if (running) 'running now' else if (enabled && '${r['nextRunAt']}'.isNotEmpty) 'next ${prettyDate('${r['nextRunAt']}')} ${'${r['nextRunAt']}'.substring(11, 16)}',
        if ('${r['lastRunAt']}'.isNotEmpty) 'last ${prettyDate('${r['lastRunAt']}', weekday: false)}${r['lastStatus'] == 'failed' ? ' (failed)' : ''}',
        if (r['createdBy'] == 'nerissa') 'set up by Nerissa',
      ].join(' · ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Run now',
          icon: const Icon(Icons.play_arrow),
          onPressed: running ? null : () => guard(context, () async => app.act('routines.run', {'id': r['id']})),
        ),
        Switch(
          value: enabled,
          onChanged: (v) => guard(context, () async => app.act('routines.save', {'routine': {...r, 'enabled': v}})),
        ),
      ]),
    );
  }
}

class InboxCard extends StatelessWidget {
  const InboxCard({super.key, required this.m, this.compact = false});
  final Map<String, dynamic> m;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final unread = m['read'] != true;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: unread ? N.brass : N.line, width: unread ? 1.4 : 1),
      ),
      child: ExpansionTile(
        shape: const Border(),
        initiallyExpanded: unread && !compact,
        onExpansionChanged: (open) {
          if (open && unread) app.act('inbox.read', {'id': m['id']});
        },
        leading: Icon(m['ok'] == false ? Icons.error_outline : Icons.mark_email_unread_outlined, color: m['ok'] == false ? N.danger : (unread ? N.brass : N.muted)),
        title: Text('${m['title']}', style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.w500)),
        subtitle: Text(prettyDate('${m['createdAt']}'), style: const TextStyle(fontSize: 12)),
        trailing: IconButton(
          tooltip: 'Delete',
          icon: const Icon(Icons.close, size: 18),
          onPressed: () => app.act('inbox.delete', {'id': m['id']}),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [MarkdownView('${m['text']}')],
      ),
    );
  }
}

Future<void> showRoutineEditor(BuildContext context, Map<String, dynamic>? initial) async {
  final app = AppScope.read(context);
  final r = Map<String, dynamic>.from(initial ?? {'title': '', 'action': 'agent', 'prompt': '', 'schedule': {'kind': 'weekdays', 'time': '08:00'}});
  final schedule = Map<String, dynamic>.from(r['schedule'] as Map);
  final title = TextEditingController(text: '${r['title']}');
  final prompt = TextEditingController(text: '${r['prompt']}');
  final isNew = '${r['id'] ?? ''}'.isEmpty;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
      final t = '${schedule['time'] ?? '08:00'}'.split(':');
      return AlertDialog(
        title: Text(isNew ? 'New routine' : 'Edit routine'),
        content: SizedBox(
          width: 560,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: title, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'agent', label: Text('Nerissa does a task'), icon: Icon(Icons.auto_awesome)),
                ButtonSegment(value: 'portal-sync', label: Text('Court-portal sync'), icon: Icon(Icons.sync)),
              ],
              selected: {'${r['action']}'},
              onSelectionChanged: (s) => setState(() => r['action'] = s.first),
            ),
            const SizedBox(height: 12),
            if (r['action'] == 'agent')
              TextField(
                controller: prompt,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'What should Nerissa do each time?', alignLabelWithHint: true),
              ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: '${schedule['kind'] ?? 'daily'}',
                  decoration: const InputDecoration(labelText: 'Repeat'),
                  items: const [
                    DropdownMenuItem(value: 'daily', child: Text('Every day')),
                    DropdownMenuItem(value: 'weekdays', child: Text('Weekdays')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                    DropdownMenuItem(value: 'once', child: Text('Once')),
                  ],
                  onChanged: (v) => setState(() {
                    schedule['kind'] = v;
                    if (v == 'weekly') schedule['weekday'] ??= 1;
                    if (v == 'once') schedule['date'] ??= isoDay(DateTime.now().add(const Duration(days: 1)));
                  }),
                ),
              ),
              const SizedBox(width: 12),
              if (schedule['kind'] == 'weekly')
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: (schedule['weekday'] as num?)?.toInt() ?? 1,
                    decoration: const InputDecoration(labelText: 'Day'),
                    items: [
                      for (final (i, d) in const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'].indexed)
                        DropdownMenuItem(value: i + 1, child: Text(d)),
                    ],
                    onChanged: (v) => setState(() => schedule['weekday'] = v),
                  ),
                ),
              if (schedule['kind'] == 'once')
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(prettyDate('${schedule['date']}')),
                    onPressed: () async {
                      final d = await showDatePicker(
                          context: ctx, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)), initialDate: DateTime.tryParse('${schedule['date']}'));
                      if (d != null) setState(() => schedule['date'] = isoDay(d));
                    },
                  ),
                ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.access_time, size: 18),
                label: Text('${schedule['time'] ?? '08:00'}'),
                onPressed: () async {
                  final p = await showTimePicker(context: ctx, initialTime: TimeOfDay(hour: int.tryParse(t[0]) ?? 8, minute: int.tryParse(t[1]) ?? 0));
                  if (p != null) setState(() => schedule['time'] = '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}');
                },
              ),
            ]),
          ]),
        ),
        actions: [
          if (!isNew)
            TextButton(
              onPressed: () => guard(ctx, () async {
                await app.act('routines.delete', {'id': r['id']});
                if (ctx.mounted) Navigator.pop(ctx);
              }),
              child: const Text('Delete', style: TextStyle(color: N.danger)),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => guard(ctx, () async {
              if (title.text.trim().isEmpty) throw Exception('Give the routine a name');
              if (r['action'] == 'agent' && prompt.text.trim().isEmpty) throw Exception('Say what Nerissa should do');
              await app.act('routines.save', {
                'routine': {...r, 'title': title.text.trim(), 'prompt': prompt.text.trim(), 'schedule': schedule},
              });
              if (ctx.mounted) Navigator.pop(ctx);
            }),
            child: Text(isNew ? 'Schedule' : 'Save'),
          ),
        ],
      );
    }),
  );
}
