import 'dart:io';
import 'package:nerissa_app/core/engine.dart';

Future<String> run(LocalEngine e, String m, Map<String, dynamic> a) async {
  print('\n===== $m ${a['message'] ?? a['kind'] ?? ''}');
  var out = '';
  await for (final ev in e.stream(m, a)) {
    if (ev.type == 'tool') print('[tool] ${ev.data['name']} ${ev.text}');
    if (ev.type == 'action' || ev.type == 'error') print('[${ev.type}] ${ev.text}');
    if (ev.type == 'done') out = '${ev.data['text'] ?? ''}';
  }
  return out;
}

Future<void> main() async {
  final e = await LocalEngine.open();
  e.events.stream.listen((ev) { if (ev.type != 'changed') print('<<EVENT ${ev.type}>> ${ev.text.split('\n').first}'); });
  final c = (e.db['cases'] as List).first as Map;
  final d = await run(e, 'draft.create', {'kind': 'Application for exemption from personal appearance', 'caseId': c['id'], 'instructions': 'Petitioner No. 1 cannot attend the next date as she is hospitalised. Seek exemption for that date only.', 'language': 'English'});
  print('Ld. Court used: ${d.contains('Ld. Court')} · Hon\'ble used: ${d.contains("Hon'ble")} · ACT OF KINDNESS: ${d.toUpperCase().contains('ACT OF KINDNESS')} · Through: ${d.contains('Through')}');
  print(d.length > 900 ? d.substring(d.length - 900) : d);
  final r = await run(e, 'nerissa.chat', {'message': 'What did we say in the adjournment application we drafted earlier about why counsel could not appear?'});
  print('REPLY: $r');
  // a routine run
  final routine = (e.db['routines'] as List).first as Map;
  print('\n===== routine ${routine['title']}');
  await e.call('routines.run', {'id': routine['id']});
  for (var i = 0; i < 200; i++) { await Future.delayed(const Duration(seconds: 2)); if (routine['running'] != true && '${routine['lastRunAt']}'.isNotEmpty) break; }
  final inbox = (e.db['inbox'] as List).first as Map;
  print('INBOX ok=${inbox['ok']}: ${inbox['text']}');
  print('next=${routine['nextRunAt']}');
  exit(0);
}
