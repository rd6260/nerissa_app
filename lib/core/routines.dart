// Routines: scheduled work, after Hermes's cron. Each run is a fresh agent with
// no conversation history; its output lands in the inbox and as a desktop
// notification. Routines cannot create more routines (no runaway scheduling).
//
// schedule = {kind: daily | weekdays | weekly | once, time: "HH:MM", weekday: 1-7, date: "YYYY-MM-DD"}
// action   = agent (run the prompt) | portal-sync (re-sync every case; no LLM)

const routineTemplates = [
  {
    'title': 'Morning brief',
    'action': 'agent',
    'prompt': 'Write my morning brief: what is in court today and what must be ready, deadlines due today or overdue, and the one thing to start on first.',
    'schedule': {'kind': 'weekdays', 'time': '08:00'},
  },
  {
    'title': 'Evening check for tomorrow',
    'action': 'agent',
    'prompt': 'Look at tomorrow\'s hearings. For each, read the case brief and say what is still unprepared. Add a task for anything missing.',
    'schedule': {'kind': 'weekdays', 'time': '19:00'},
  },
  {
    'title': 'Weekly deadline sweep',
    'action': 'agent',
    'prompt': 'Review every open case for deadlines, compliance dates and limitation in the next 14 days, from the case briefs and documents. Add tasks for anything not already tracked.',
    'schedule': {'kind': 'weekly', 'time': '09:00', 'weekday': 1},
  },
  {
    'title': 'Nightly court-portal sync',
    'action': 'portal-sync',
    'prompt': '',
    'schedule': {'kind': 'daily', 'time': '22:00'},
  },
];

DateTime? nextRun(Map schedule, DateTime after) {
  final kind = '${schedule['kind'] ?? 'daily'}';
  final parts = '${schedule['time'] ?? '08:00'}'.split(':');
  final h = int.tryParse(parts.first) ?? 8, m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
  if (kind == 'once') {
    final d = DateTime.tryParse('${schedule['date']}');
    if (d == null) return null;
    final at = DateTime(d.year, d.month, d.day, h, m);
    return at.isAfter(after) ? at : null;
  }
  for (var i = 0; i < 8; i++) {
    final day = DateTime(after.year, after.month, after.day + i, h, m);
    if (!day.isAfter(after)) continue;
    final ok = switch (kind) {
      'weekdays' => day.weekday <= DateTime.friday,
      'weekly' => day.weekday == ((schedule['weekday'] as num?)?.toInt() ?? 1),
      _ => true,
    };
    if (ok) return day;
  }
  return null;
}

String describeSchedule(Map s) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  final t = '${s['time'] ?? '08:00'}';
  return switch ('${s['kind']}') {
    'weekdays' => 'Weekdays at $t',
    'weekly' => 'Every ${days[(((s['weekday'] as num?)?.toInt() ?? 1) - 1).clamp(0, 6)]} at $t',
    'once' => 'Once, ${s['date']} at $t',
    _ => 'Every day at $t',
  };
}
