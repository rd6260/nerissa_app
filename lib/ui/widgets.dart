import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/models.dart';
import 'theme.dart';

// ---------------------------------------------------------------- dates
const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String prettyDate(String iso, {bool weekday = true}) {
  final d = parseDay(iso);
  if (d == null) return iso.isEmpty ? '—' : iso;
  final diff = DateTime(d.year, d.month, d.day).difference(today0).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  final base = '${d.day} ${_mon[d.month - 1]}${d.year != today0.year ? ' ${d.year}' : ''}';
  return weekday ? '${_wd[d.weekday - 1]}, $base' : base;
}

String longDate(DateTime d) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return '${days[d.weekday - 1]}, ${d.day} ${months[d.month - 1]} ${d.year}';
}

int daysFromToday(String iso) {
  final d = parseDay(iso);
  return d == null ? 9999 : DateTime(d.year, d.month, d.day).difference(today0).inDays;
}

String isoDay(DateTime d) => d.toIso8601String().substring(0, 10);

// ---------------------------------------------------------------- feedback
void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(msg),
    backgroundColor: error ? N.danger : N.ink,
    behavior: SnackBarBehavior.floating,
  ));
}

Future<void> guard(BuildContext context, Future<void> Function() fn) async {
  try {
    await fn();
  } catch (e) {
    if (context.mounted) toast(context, e.toString().replaceFirst('Exception: ', ''), error: true);
  }
}

// ---------------------------------------------------------------- layout bits
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.icon});
  final String text;
  final Widget? trailing;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 18, color: N.brass), const SizedBox(width: 8)],
          Expanded(child: Text(text, style: const TextStyle(fontFamily: N.serif, fontSize: 18, fontWeight: FontWeight.w600, color: N.ink))),
          ?trailing,
        ]),
      );
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = N.ink, this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: .09), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
          Flexible(child: Text(text, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600))),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.body = '', this.action});
  final IconData icon;
  final String title, body;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 38, color: N.brass),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontFamily: N.serif, fontSize: 18, color: N.ink)),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center, style: const TextStyle(color: N.muted)),
          ],
          if (action != null) ...[const SizedBox(height: 14), action!],
        ]),
      );
}

class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.title, this.subtitle, this.actions = const [], required this.child, this.scroll = true});
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget child;
  final bool scroll;
  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 700;
    final pad = EdgeInsets.fromLTRB(narrow ? 16 : 32, narrow ? 12 : 28, narrow ? 16 : 32, 16);
    final header = Padding(
      padding: EdgeInsets.only(bottom: narrow ? 12 : 20),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontFamily: N.serif, fontSize: narrow ? 24 : 30, fontWeight: FontWeight.w600, color: N.ink)),
            if (subtitle != null) Text(subtitle!, style: const TextStyle(color: N.muted)),
          ]),
        ),
        ...actions,
      ]),
    );
    if (!scroll) {
      return Padding(padding: pad, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, Expanded(child: child)]));
    }
    return ListView(padding: pad, children: [header, child]);
  }
}

// ---------------------------------------------------------------- agent runs
/// Tracks one running agent: streamed text, tools used, steps and actions.
class AgentRun extends ChangeNotifier {
  String text = '';
  final List<AgentEvent> activity = [];
  final List<String> actions = [];
  bool running = false;
  String? error;
  Map<String, dynamic>? result;
  StreamSubscription<AgentEvent>? _sub;

  bool get idle => !running && result == null && error == null;

  Future<Map<String, dynamic>?> start(Stream<AgentEvent> s) {
    _sub?.cancel();
    text = '';
    activity.clear();
    actions.clear();
    error = null;
    result = null;
    running = true;
    notifyListeners();
    final done = Completer<Map<String, dynamic>?>();
    _sub = s.listen((e) {
      switch (e.type) {
        case 'text':
          text += e.text;
        case 'tool' || 'step':
          activity.add(e);
        case 'action':
          actions.add(e.text);
        case 'done':
          result = e.data;
          if (e.data['text'] is String) text = e.data['text'] as String;
        case 'error':
          error = e.text;
      }
      notifyListeners();
    }, onDone: () {
      running = false;
      notifyListeners();
      if (!done.isCompleted) done.complete(result);
    }, onError: (Object err) {
      running = false;
      error = '$err';
      notifyListeners();
      if (!done.isCompleted) done.complete(null);
    });
    return done.future;
  }

  void cancel() {
    _sub?.cancel();
    running = false;
    error = 'Stopped';
    notifyListeners();
  }

  void reset() {
    _sub?.cancel();
    text = '';
    activity.clear();
    actions.clear();
    error = null;
    result = null;
    running = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

IconData toolIcon(String name) => switch (name) {
      'WebSearch' => Icons.travel_explore,
      'WebFetch' => Icons.open_in_new,
      'Read' => Icons.description_outlined,
      'Grep' || 'Glob' => Icons.search,
      _ => Icons.bolt,
    };

String toolVerb(String name) => switch (name) {
      'WebSearch' => 'Searching',
      'WebFetch' => 'Opened',
      'Read' => 'Read',
      'Grep' => 'Searched for',
      'Glob' => 'Looked for',
      _ => name,
    };

/// Shows what an agent is doing: steps, files read, searches, then its answer.
class AgentActivity extends StatelessWidget {
  const AgentActivity({super.key, required this.run, this.showText = true, this.onLink});
  final AgentRun run;
  final bool showText;
  final void Function(int n)? onLink;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: run,
      builder: (context, _) {
        final steps = run.activity.where((e) => e.type == 'step').toList();
        final tools = run.activity.where((e) => e.type == 'tool').toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                (run.running && i == steps.length - 1 && tools.isEmpty && run.text.isEmpty)
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check_circle, size: 16, color: N.ok),
                const SizedBox(width: 8),
                Expanded(child: Text(steps[i].text, style: const TextStyle(fontSize: 13))),
              ]),
            ),
          if (tools.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in tools)
                  Tooltip(
                    message: t.text,
                    child: Pill('${toolVerb('${t.data['name']}')} ${_short(t.text)}', icon: toolIcon('${t.data['name']}'), color: N.muted),
                  ),
              ]),
            ),
          if (run.running && run.text.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10),
                Text('Working…', style: TextStyle(color: N.muted)),
              ]),
            ),
          if (showText && run.text.isNotEmpty) MarkdownView(_stripBlocks(run.text), onCitation: onLink),
          for (final a in run.actions)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                const Icon(Icons.task_alt, size: 16, color: N.brass),
                const SizedBox(width: 8),
                Expanded(child: Text(a, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              ]),
            ),
          if (run.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(run.error!, style: const TextStyle(color: N.danger)),
            ),
        ]);
      },
    );
  }

  static String _short(String s) => s.length > 48 ? '${s.substring(0, 45)}…' : s;
}

/// Hide the machine-readable blocks while a reply is still streaming.
String _stripBlocks(String t) =>
    t.replaceAll(RegExp(r'```(nerissa-actions|clerk-json|sources)[\s\S]*?(```|$)'), '').trimRight();

// ---------------------------------------------------------------- markdown
/// A compact Markdown renderer for agent output: headings, lists, quotes,
/// tables, code, **bold**, *italic*, `code`, links and [n] citation markers.
class MarkdownView extends StatefulWidget {
  const MarkdownView(this.data, {super.key, this.onCitation, this.selectable = true});
  final String data;
  final void Function(int n)? onCitation;
  final bool selectable;
  @override
  State<MarkdownView> createState() => _MarkdownViewState();
}

class _MarkdownViewState extends State<MarkdownView> {
  final _recognizers = <GestureRecognizer>[];

  void _clear() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  static const _base = TextStyle(fontSize: 14.5, height: 1.5, color: Color(0xFF22252B));

  List<InlineSpan> _inline(String s, TextStyle style) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|(?<![\w*])\*(?!\s)(.+?)\*(?!\w)|`([^`]+)`|\[([^\]]+)\]\((https?://[^)\s]+)\)|\[(\d{1,2})\]|(https?://[^\s)]+)');
    var i = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > i) spans.add(TextSpan(text: s.substring(i, m.start), style: style));
      if (m[1] != null) {
        spans.addAll(_inline(m[1]!, style.copyWith(fontWeight: FontWeight.w700)));
      } else if (m[2] != null) {
        spans.addAll(_inline(m[2]!, style.copyWith(fontStyle: FontStyle.italic)));
      } else if (m[3] != null) {
        spans.add(TextSpan(text: m[3], style: style.copyWith(fontFamily: 'monospace', backgroundColor: const Color(0x14000000))));
      } else if (m[4] != null || m[7] != null) {
        final url = m[5] ?? m[7]!;
        final r = TapGestureRecognizer()..onTap = () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        _recognizers.add(r);
        spans.add(TextSpan(
            text: m[4] ?? url,
            recognizer: r,
            style: style.copyWith(color: const Color(0xFF2357A6), decoration: TextDecoration.underline)));
      } else if (m[6] != null) {
        final n = int.parse(m[6]!);
        final r = TapGestureRecognizer()..onTap = () => widget.onCitation?.call(n);
        _recognizers.add(r);
        spans.add(TextSpan(
            text: '[$n]',
            recognizer: r,
            style: style.copyWith(color: N.brass, fontWeight: FontWeight.w700, fontSize: (style.fontSize ?? 14) * .85)));
      }
      i = m.end;
    }
    if (i < s.length) spans.add(TextSpan(text: s.substring(i), style: style));
    return spans;
  }

  Widget _rich(String s, TextStyle style) => Text.rich(TextSpan(children: _inline(s, style)));

  @override
  Widget build(BuildContext context) {
    _clear();
    final blocks = <Widget>[];
    final lines = widget.data.replaceAll('\r', '').split('\n');
    var para = <String>[];
    void flush() {
      if (para.isEmpty) return;
      blocks.add(Padding(padding: const EdgeInsets.only(bottom: 8), child: _rich(para.join(' '), _base)));
      para = [];
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final t = line.trim();
      if (t.startsWith('```')) {
        flush();
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          code.add(lines[i]);
          i++;
        }
        blocks.add(Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0x0F000000), borderRadius: BorderRadius.circular(8)),
          child: Text(code.join('\n'), style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
        ));
        continue;
      }
      if (t.isEmpty) {
        flush();
        continue;
      }
      final h = RegExp(r'^(#{1,4})\s+(.*)').firstMatch(t);
      if (h != null) {
        flush();
        final level = h[1]!.length;
        final size = [22.0, 19.0, 16.5, 15.0][level - 1];
        blocks.add(Padding(
          padding: EdgeInsets.only(top: blocks.isEmpty ? 0 : 8, bottom: 6),
          child: _rich(h[2]!, _base.copyWith(fontFamily: N.serif, fontSize: size, fontWeight: FontWeight.w700, color: N.ink)),
        ));
        continue;
      }
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(t)) {
        flush();
        blocks.add(const Divider(height: 20));
        continue;
      }
      final li = RegExp(r'^(\s*)([-*•]|\d+[.)])\s+(.*)').firstMatch(line);
      if (li != null) {
        flush();
        final indent = (li[1]!.length ~/ 2).clamp(0, 4);
        final marker = RegExp(r'\d').hasMatch(li[2]!) ? li[2]! : '•';
        blocks.add(Padding(
          padding: EdgeInsets.only(left: 4.0 + indent * 18, bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: marker == '•' ? 16 : 24, child: Text(marker, style: _base.copyWith(color: N.brass, fontWeight: FontWeight.w700))),
            Expanded(child: _rich(li[3]!, _base)),
          ]),
        ));
        continue;
      }
      if (t.startsWith('>')) {
        flush();
        blocks.add(Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.only(left: 12),
          decoration: const BoxDecoration(border: Border(left: BorderSide(color: N.brass, width: 3))),
          child: _rich(t.replaceFirst(RegExp(r'^>\s?'), ''), _base.copyWith(fontStyle: FontStyle.italic, color: N.muted)),
        ));
        continue;
      }
      if (t.startsWith('|')) {
        flush();
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          final cells = lines[i].trim().replaceAll(RegExp(r'^\||\|$'), '').split('|').map((c) => c.trim()).toList();
          if (!cells.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c))) rows.add(cells);
          i++;
        }
        i--;
        if (rows.isEmpty) continue;
        final cols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
        blocks.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.all(color: N.line),
              children: [
                for (var r = 0; r < rows.length; r++)
                  TableRow(
                    decoration: BoxDecoration(color: r == 0 ? const Color(0x0A16213A) : null),
                    children: [
                      for (var c = 0; c < cols; c++)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: _rich(c < rows[r].length ? rows[r][c] : '',
                                _base.copyWith(fontSize: 13, fontWeight: r == 0 ? FontWeight.w700 : null)),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ));
        continue;
      }
      para.add(t);
    }
    flush();
    final col = Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks);
    return widget.selectable ? SelectionArea(child: col) : col;
  }
}

// ---------------------------------------------------------------- misc
Future<void> copyText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) toast(context, 'Copied');
}

class LabeledValue extends StatelessWidget {
  const LabeledValue(this.label, this.value, {super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: const TextStyle(fontSize: 10.5, letterSpacing: .8, color: N.muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          SelectableText(value.isEmpty ? '—' : value, style: const TextStyle(fontSize: 14)),
        ]),
      );
}
