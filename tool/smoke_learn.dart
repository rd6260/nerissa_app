import 'dart:async';
import 'dart:io';
import 'package:nerissa_app/core/engine.dart';

Future<void> runStream(LocalEngine e, String m, Map<String, dynamic> a) async {
  print('\n===== $m');
  final sw = Stopwatch()..start();
  await for (final ev in e.stream(m, a)) {
    if (ev.type == 'text') continue;
    if (ev.type == 'done') { final t = '${ev.data['text'] ?? ''}'; print('DONE ${sw.elapsed.inSeconds}s: ${t.length > 500 ? '${t.substring(0, 500)}…' : t}'); }
    else print('[${ev.type}] ${ev.text} ${ev.data.isEmpty ? '' : ev.data}');
  }
}

Future<void> waitReview(LocalEngine e) async {
  for (var i = 0; i < 300; i++) {
    await Future.delayed(const Duration(seconds: 2));
    final l = (e.db['learningState'] as Map);
    if (l['running'] != true && (l['pending'] as List).isEmpty) return;
  }
}

Future<void> main(List<String> args) async {
  final e = await LocalEngine.open();
  e.events.stream.listen((ev) { if (ev.type != 'changed') print('<<EVENT ${ev.type}>> ${ev.text}'); });
  await e.call('settings.update', {'patch': {'model': 'sonnet', 'learnModel': 'sonnet'}});
  print('skills: ${e.skills.list().map((s) => s.name).toList()}');
  final step = args.isEmpty ? 'all' : args.first;
  if (step == 'all' || step == 'chat') {
    await runStream(e, 'nerissa.chat', {'message': 'From now on, always write dates in my drafts as 10.12.2026 style (DD.MM.YYYY). Also set up a routine: every weekday at 8:00 give me a morning brief.'});
    await waitReview(e);
  }
  if (step == 'all' || step == 'draft') {
    final c = (e.db['cases'] as List).first as Map;
    String? id;
    await for (final ev in e.stream('draft.create', {'kind': 'Adjournment application', 'caseId': c['id'], 'instructions': 'Seek adjournment of the next date because counsel is unwell. Request any date after two weeks.', 'language': 'English'})) {
      if (ev.type == 'tool') print('[tool] ${ev.data['name']} ${ev.text}');
      if (ev.type == 'done') id = '${ev.data['draftId']}';
    }
    final d = (e.db['drafts'] as List).firstWhere((x) => x['id'] == id) as Map;
    // The advocate's edits: shorter, adds "MOST RESPECTFULLY SHOWETH", removes the signature-block place/date line style, adds old CrPC refs.
    var edited = '${d['content']}';
    edited = edited.replaceFirst(RegExp(r'\n'), '\n\nMOST RESPECTFULLY SHOWETH:\n');
    edited = edited.replaceAll(RegExp(r'Hon.ble Court', caseSensitive: false), "Ld. Court");
    edited = '$edited\n\nThrough: Counsel for the Petitioner\n(Enrolment No. D/1234/2015)';
    final lines = edited.split('\n');
    edited = lines.where((l) => !l.toLowerCase().contains('kindness')).join('\n');
    print('\n===== editing draft $id');
    await e.call('draft.update', {'id': id, 'patch': {'content': edited}});
    await waitReview(e);
  }
  print('\n===== REVIEWS');
  for (final r in ((e.db['learningState'] as Map)['reviews'] as List)) print('- ${r['trigger']}: ${r['summary']}\n  changes=${r['changes']}');
  print('\n===== MEMORY'); print(e.memory.snapshot());
  print('\n===== LEDGER'); for (final l in e.ledger.entries(limit: 20)) print('- ${l['actor']} ${l['action']} ${l['target']} :: ${'${l['note']}'.length > 150 ? '${l['note']}'.substring(0,150) : l['note']}');
  print('\n===== ROUTINES'); for (final r in e.db['routines'] as List) print('- ${r['title']} ${r['schedule']} next=${r['nextRunAt']}');
  print('\n===== RECALL "adjournment"'); for (final h in e.recall.search('adjournment unwell')) print('- ${h['agent']} ${h['excerpt']}'.substring(0, 160 > '- ${h['agent']} ${h['excerpt']}'.length ? '- ${h['agent']} ${h['excerpt']}'.length : 160));
  exit(0);
}
