// Plain data models. Everything round-trips through JSON so the same objects
// travel between the desktop engine, the LAN hub and the Android app.

String _s(dynamic v) => v?.toString() ?? '';
List<String> _ls(dynamic v) => (v as List? ?? const []).map((e) => e.toString()).toList();

DateTime? parseDay(String s) => s.isEmpty ? null : DateTime.tryParse(s);

DateTime get today0 {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

class Hearing {
  final String date, purpose, outcome;
  const Hearing(this.date, this.purpose, this.outcome);
  factory Hearing.fromJson(Map j) => Hearing(_s(j['date']), _s(j['purpose']), _s(j['outcome']));
  Map<String, dynamic> toJson() => {'date': date, 'purpose': purpose, 'outcome': outcome};
}

class CaseFile {
  final Map<String, dynamic> raw;
  CaseFile(this.raw);
  factory CaseFile.fromJson(Map j) => CaseFile(Map<String, dynamic>.from(j));
  Map<String, dynamic> toJson() => raw;

  String get id => _s(raw['id']);
  String get cnr => _s(raw['cnr']);
  String get title => _s(raw['title']);
  String get court => _s(raw['court']);
  String get bench => _s(raw['bench']);
  String get caseType => _s(raw['caseType']);
  String get caseNumber => _s(raw['caseNumber']);
  String get client => _s(raw['client']);
  String get side => _s(raw['side']);
  String get stage => _s(raw['stage']);
  String get status => _s(raw['status']);
  String get nextHearing => _s(raw['nextHearing']);
  String get purpose => _s(raw['purpose']);
  String get filingDate => _s(raw['filingDate']);
  String get summary => _s(raw['summary']);
  String get notes => _s(raw['notes']);
  String get folder => _s(raw['folder']);
  String get source => _s(raw['source']);
  String get syncedAt => _s(raw['syncedAt']);
  List<String> get acts => _ls(raw['acts']);
  List<String> get petitioners => _ls((raw['parties'] as Map?)?['petitioners']);
  List<String> get respondents => _ls((raw['parties'] as Map?)?['respondents']);
  List<Hearing> get history => (raw['history'] as List? ?? const []).map((e) => Hearing.fromJson(e as Map)).toList();
  DateTime? get nextHearingDate => parseDay(nextHearing);
}

class Task {
  final Map<String, dynamic> raw;
  Task(this.raw);
  factory Task.fromJson(Map j) => Task(Map<String, dynamic>.from(j));
  Map<String, dynamic> toJson() => raw;

  String get id => _s(raw['id']);
  String get title => _s(raw['title']);
  String get due => _s(raw['due']);
  String get caseId => _s(raw['caseId']);
  String get kind => _s(raw['kind']).isEmpty ? 'task' : _s(raw['kind']);
  String get createdBy => _s(raw['createdBy']);
  bool get done => raw['done'] == true;
  DateTime? get dueDate => parseDay(due);
  bool get overdue {
    final d = dueDate;
    return !done && d != null && d.isBefore(today0);
  }
}

class Draft {
  final Map<String, dynamic> raw;
  Draft(this.raw);
  factory Draft.fromJson(Map j) => Draft(Map<String, dynamic>.from(j));
  String get id => _s(raw['id']);
  String get kind => _s(raw['kind']);
  String get title => _s(raw['title']);
  String get content => _s(raw['content']);
  String get caseId => _s(raw['caseId']);
  String get language => _s(raw['language']);
  String get instructions => _s(raw['instructions']);
  String get createdAt => _s(raw['createdAt']);
}

class Source {
  final int n;
  final String title, court, year, citation, url, note;
  final bool opened;
  const Source({required this.n, required this.title, this.court = '', this.year = '', this.citation = '', this.url = '', this.note = '', this.opened = false});
  factory Source.fromJson(Map j) => Source(
        n: int.tryParse(_s(j['n'])) ?? 0,
        title: _s(j['title']),
        court: _s(j['court']),
        year: _s(j['year']),
        citation: _s(j['citation']),
        url: _s(j['url']),
        note: _s(j['note']),
        opened: j['opened'] == true,
      );
  Map<String, dynamic> toJson() =>
      {'n': n, 'title': title, 'court': court, 'year': year, 'citation': citation, 'url': url, 'note': note, 'opened': opened};
}

class ResearchEntry {
  final Map<String, dynamic> raw;
  ResearchEntry(this.raw);
  factory ResearchEntry.fromJson(Map j) => ResearchEntry(Map<String, dynamic>.from(j));
  String get id => _s(raw['id']);
  String get query => _s(raw['query']);
  String get answer => _s(raw['answer']);
  String get createdAt => _s(raw['createdAt']);
  List<Source> get sources => (raw['sources'] as List? ?? const []).map((e) => Source.fromJson(e as Map)).toList();
  List<String> get searches => _ls(raw['searches']);
}

class ChatMessage {
  final String role; // user | assistant
  final String text;
  final List<String> tools;
  final List<String> actions;
  const ChatMessage(this.role, this.text, {this.tools = const [], this.actions = const []});
  factory ChatMessage.fromJson(Map j) =>
      ChatMessage(_s(j['role']), _s(j['text']), tools: _ls(j['tools']), actions: _ls(j['actions']));
  Map<String, dynamic> toJson() => {'role': role, 'text': text, 'tools': tools, 'actions': actions};
}

class Thread {
  final Map<String, dynamic> raw;
  Thread(this.raw);
  factory Thread.fromJson(Map j) => Thread(Map<String, dynamic>.from(j));
  String get id => _s(raw['id']);
  String get kind => _s(raw['kind']);
  String get caseId => _s(raw['caseId']);
  List<ChatMessage> get messages => (raw['messages'] as List? ?? const []).map((e) => ChatMessage.fromJson(e as Map)).toList();
}

class Profile {
  final Map<String, dynamic> raw;
  Profile(this.raw);
  String get name => _s(raw['name']).isEmpty ? 'Advocate' : _s(raw['name']);
  String get fullName => _s(raw['fullName']);
  String get enrolment => _s(raw['enrolment']);
  String get email => _s(raw['email']);
  String get chamber => _s(raw['chamber']);
  List<String> get courts => _ls(raw['courts']);
}

/// What the UI renders: one consistent picture of the advocate's practice.
class Snapshot {
  final Profile profile;
  final Map<String, dynamic> settings;
  final List<CaseFile> cases;
  final List<Task> tasks;
  final List<Draft> drafts;
  final List<ResearchEntry> research;
  final List<Thread> threads;
  final Map<String, dynamic> connector;

  /// Learning, routines and inbox, kept as plain JSON.
  final Map<String, dynamic> raw;
  Map<String, dynamic> get memory => Map<String, dynamic>.from(raw['memory'] as Map? ?? {});
  List<Map<String, dynamic>> get skills => _maps(raw['skills']);
  List<Map<String, dynamic>> get routines => _maps(raw['routines']);
  List<Map<String, dynamic>> get inbox => _maps(raw['inbox']);
  Map<String, dynamic> get learning => Map<String, dynamic>.from(raw['learning'] as Map? ?? {});
  static List<Map<String, dynamic>> _maps(Object? l) => (l as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  Snapshot({
    this.raw = const {},
    required this.profile,
    required this.settings,
    required this.cases,
    required this.tasks,
    required this.drafts,
    required this.research,
    required this.threads,
    required this.connector,
  });

  factory Snapshot.fromJson(Map j) => Snapshot(
        profile: Profile(Map<String, dynamic>.from(j['profile'] ?? {})),
        settings: Map<String, dynamic>.from(j['settings'] ?? {}),
        cases: (j['cases'] as List? ?? []).map((e) => CaseFile.fromJson(e)).toList(),
        tasks: (j['tasks'] as List? ?? []).map((e) => Task.fromJson(e)).toList(),
        drafts: (j['drafts'] as List? ?? []).map((e) => Draft.fromJson(e)).toList(),
        research: (j['research'] as List? ?? []).map((e) => ResearchEntry.fromJson(e)).toList(),
        threads: (j['threads'] as List? ?? []).map((e) => Thread.fromJson(e)).toList(),
        connector: Map<String, dynamic>.from(j['connector'] ?? {}),
        raw: Map<String, dynamic>.from(j),
      );

  static Snapshot empty() => Snapshot.fromJson(const {});

  CaseFile? caseById(String id) {
    for (final c in cases) {
      if (c.id == id) return c;
    }
    return null;
  }

  Thread? thread(String kind, {String caseId = ''}) {
    for (final t in threads) {
      if (t.kind == kind && t.caseId == caseId) return t;
    }
    return null;
  }
}

/// One event from a running agent.
class AgentEvent {
  final String type; // text | tool | step | action | done | error
  final String text;
  final Map<String, dynamic> data;
  const AgentEvent(this.type, [this.text = '', this.data = const {}]);
  factory AgentEvent.fromJson(Map j) =>
      AgentEvent(_s(j['type']), _s(j['text']), Map<String, dynamic>.from(j['data'] ?? {}));
  Map<String, dynamic> toJson() => {'type': type, 'text': text, 'data': data};
}

class DocFile {
  final String name;
  final int size;
  final String modified;
  const DocFile(this.name, this.size, this.modified);
  factory DocFile.fromJson(Map j) => DocFile(_s(j['name']), (j['size'] as num?)?.toInt() ?? 0, _s(j['modified']));
  Map<String, dynamic> toJson() => {'name': name, 'size': size, 'modified': modified};
}
