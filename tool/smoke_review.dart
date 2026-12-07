import 'dart:io';
import 'package:nerissa_app/core/engine.dart';

Future<void> main() async {
  final e = await LocalEngine.open();
  await e.call('settings.update', {'patch': {'reviewEvery': 12}});
  e.events.stream.listen((ev) { if (ev.type == 'learned') print('<<LEARNED EVENT>> ${ev.text}'); });
  await for (final ev in e.stream('nerissa.chat', {'message': 'Note for the future: in the Saket Family Court, the PO of Family Court-South sits only in the afternoon, so never schedule client meetings there before 2 pm. And keep your replies to me shorter.'})) {
    if (ev.type == 'action') print('[action] ${ev.text}');
  }
  for (var i = 0; i < 200; i++) {
    await Future.delayed(const Duration(seconds: 2));
    final l = e.db['learningState'] as Map;
    if (l['running'] != true && (l['pending'] as List).isEmpty) break;
  }
  final r = ((e.db['learningState'] as Map)['reviews'] as List).first as Map;
  print('REVIEW trigger=${r['trigger']} changes=${r['changes']}\n${r['summary']}');
  print(e.memory.snapshot());
  exit(0);
}
