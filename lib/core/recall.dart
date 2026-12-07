// Cross-session recall: every agent run is stored in SQLite with an FTS5
// index, so Nerissa can find earlier work instead of asking the advocate to
// repeat themselves (Hermes's session_search). No LLM involved: results are
// the actual stored text. Routine runs are demoted so their repetitive text
// does not drown out the advocate's own conversations ("recall blindness").
import 'package:sqlite3/sqlite3.dart';

class RecallStore {
  RecallStore(String path) : db = sqlite3.open(path) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS runs(
        id INTEGER PRIMARY KEY,
        at TEXT NOT NULL,
        agent TEXT NOT NULL,
        case_id TEXT,
        case_title TEXT,
        prompt TEXT,
        reply TEXT
      );
      CREATE VIRTUAL TABLE IF NOT EXISTS runs_fts USING fts5(
        prompt, reply, case_title, content='runs', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
      );
      CREATE TRIGGER IF NOT EXISTS runs_ai AFTER INSERT ON runs BEGIN
        INSERT INTO runs_fts(rowid, prompt, reply, case_title) VALUES (new.id, new.prompt, new.reply, new.case_title);
      END;
      CREATE TRIGGER IF NOT EXISTS runs_ad AFTER DELETE ON runs BEGIN
        INSERT INTO runs_fts(runs_fts, rowid, prompt, reply, case_title) VALUES ('delete', old.id, old.prompt, old.reply, old.case_title);
      END;
    ''');
  }

  final Database db;

  void add({required String agent, String caseId = '', String caseTitle = '', required String prompt, required String reply}) {
    db.execute('INSERT INTO runs(at, agent, case_id, case_title, prompt, reply) VALUES (?,?,?,?,?,?)',
        [DateTime.now().toIso8601String(), agent, caseId, caseTitle, prompt, reply]);
  }

  int get count => db.select('SELECT count(*) c FROM runs').first['c'] as int;

  /// Words become prefix terms joined by OR; FTS5 syntax in user input is neutralised.
  static String toFtsQuery(String q) {
    final words = RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(q).map((m) => m.group(0)!).where((w) => w.length > 1).take(12);
    return words.map((w) => '"$w"*').join(' OR ');
  }

  List<Map<String, dynamic>> search(String query, {int limit = 8, String caseId = ''}) {
    final fts = toFtsQuery(query);
    if (fts.isEmpty) return recent(limit: limit);
    final rows = db.select('''
      SELECT r.id, r.at, r.agent, r.case_id, r.case_title,
             snippet(runs_fts, 0, '»', '«', '…', 14) AS q,
             snippet(runs_fts, 1, '»', '«', '…', 28) AS a,
             bm25(runs_fts) + CASE WHEN r.agent = 'routine' THEN 4.0 ELSE 0 END AS score
      FROM runs_fts JOIN runs r ON r.id = runs_fts.rowid
      WHERE runs_fts MATCH ? ${caseId.isEmpty ? '' : 'AND r.case_id = ?'}
      ORDER BY score LIMIT ?''', [fts, if (caseId.isNotEmpty) caseId, limit]);
    return rows.map((r) => {
          'id': r['id'],
          'at': r['at'],
          'agent': r['agent'],
          'caseId': r['case_id'],
          'caseTitle': r['case_title'],
          'prompt': r['q'],
          'excerpt': r['a'],
        }).toList();
  }

  List<Map<String, dynamic>> recent({int limit = 8}) => db
      .select('SELECT id, at, agent, case_id, case_title, substr(prompt,1,200) q, substr(reply,1,400) a FROM runs ORDER BY id DESC LIMIT ?', [limit])
      .map((r) => {'id': r['id'], 'at': r['at'], 'agent': r['agent'], 'caseId': r['case_id'], 'caseTitle': r['case_title'], 'prompt': r['q'], 'excerpt': r['a']})
      .toList();

  Map<String, dynamic>? read(int id) {
    final rows = db.select('SELECT * FROM runs WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return {'id': r['id'], 'at': r['at'], 'agent': r['agent'], 'caseTitle': r['case_title'], 'prompt': r['prompt'], 'reply': r['reply']};
  }
}
