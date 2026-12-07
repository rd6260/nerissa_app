import 'package:flutter_test/flutter_test.dart';
import 'package:nerissa_app/core/claude_cli.dart';
import 'package:nerissa_app/core/ecourts.dart';
import 'package:nerissa_app/core/engine.dart';

void main() {
  test('extractBlock pulls fenced JSON and leaves the prose', () {
    final r = extractBlock('Hello\n```sources\n[{"n":1}]\n```', 'sources');
    expect(r.data, [{'n': 1}]);
    expect(r.rest, 'Hello');
  });

  test('demo connector returns a full case with documents', () async {
    final c = await fetchCase('DLST020045672024', '');
    expect(c.data['title'], 'Sunita Devi v. Rakesh Kumar');
    expect(c.documents.length, 4);
    final g = await fetchCase('ABCD010000012024', 'District Court, Pune');
    expect(g.data['court'], 'District Court, Pune');
  });

  test('markdown export escapes HTML', () {
    expect(markdownToSimpleHtml('# T\n**b** <x>'), '<h1>T</h1><p><b>b</b> &lt;x&gt;</p>');
  });
}
