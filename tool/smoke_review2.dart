import 'dart:io';
import 'package:nerissa_app/core/engine.dart';

Future<void> main() async {
  final e = await LocalEngine.open();
  e.events.stream.listen((ev) { if (ev.type == 'learned') print('<<LEARNED EVENT>> ${ev.text}'); });
  final d = (e.db['drafts'] as List).firstWhere((x) => '${x['kind']}'.startsWith('Application for exemption')) as Map<String, dynamic>;
  var edited = '${d['content']}'.replaceAll('**DEPONENT**', '**DEPONENT**\n(Signature with name in block letters)');
  edited = edited.replaceAll(RegExp(r'\[DAY\] day of \[MONTH, YEAR\]'), '[DD.MM.YYYY]');
  edited = 'INDEX\n1. Application  pg 1-3\n2. Affidavit  pg 4\n3. Annexure A  pg 5\n\n$edited';
  await e.call('draft.update', {'id': d['id'], 'patch': {'content': edited}});
  for (var i = 0; i < 200; i++) {
    await Future.delayed(const Duration(seconds: 2));
    final l = e.db['learningState'] as Map;
    if (l['running'] != true && (l['pending'] as List).isEmpty) break;
  }
  final r = ((e.db['learningState'] as Map)['reviews'] as List).first as Map;
  print('REVIEW trigger=${r['trigger']} changes=${r['changes']}\n${r['summary']}');
  exit(0);
}
