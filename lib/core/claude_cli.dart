// Claude Code CLI as Nerissa's LLM provider (desktop only).
//
// Each agent turn is one `claude -p` process. The prompt goes in on stdin and
// stream-json events come out on stdout; we translate them into AgentEvents.
// Agents run with a Nerissa system prompt, a small allow-listed tool set, no
// MCP servers, and no session persistence: conversation history lives in the
// advocate's Nerissa folder, not in Claude Code's transcript store.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

class ClaudeResult {
  final String text;
  final double costUsd;
  final List<Map<String, String>> tools;
  ClaudeResult(this.text, this.costUsd, this.tools);
}

class ClaudeCli {
  static String? _bin;

  static String get bin {
    if (_bin != null) return _bin!;
    final home = Platform.environment['HOME'] ?? '';
    final candidates = [
      Platform.environment['NERISSA_CLAUDE_BIN'],
      '$home/.local/bin/claude',
      '$home/.claude/local/claude',
      '/usr/local/bin/claude',
      '/opt/homebrew/bin/claude',
      '/usr/bin/claude',
    ];
    for (final c in candidates) {
      if (c != null && c.isNotEmpty && File(c).existsSync()) return _bin = c;
    }
    return _bin = 'claude'; // fall back to PATH
  }

  static Future<String?> version() async {
    try {
      final r = await Process.run(bin, ['--version']).timeout(const Duration(seconds: 15));
      return r.exitCode == 0 ? (r.stdout as String).trim() : null;
    } catch (_) {
      return null;
    }
  }

  /// Run one agent turn, reporting progress through [onEvent].
  static Future<ClaudeResult> run({
    required String prompt,
    required String system,
    required List<String> tools,
    required String cwd,
    List<String> addDirs = const [],
    String model = '',
    String mcpConfig = '',
    List<String> mcpTools = const [],
    required void Function(AgentEvent) onEvent,
    Future<void>? cancel,
  }) async {
    final args = <String>[
      '-p',
      '--output-format', 'stream-json',
      '--verbose',
      '--include-partial-messages',
      '--no-session-persistence',
      '--strict-mcp-config',
      '--disable-slash-commands',
      '--system-prompt', system,
      '--tools', tools.join(','),
      if (mcpConfig.isNotEmpty) ...['--mcp-config', mcpConfig],
      if (tools.isNotEmpty || mcpTools.isNotEmpty) ...['--allowedTools', ...tools, ...mcpTools],
      for (final d in addDirs) ...['--add-dir', d],
      if (model.isNotEmpty) ...['--model', model],
    ];

    final Process proc;
    try {
      await Directory(cwd).create(recursive: true);
      proc = await Process.start(bin, args, workingDirectory: cwd, environment: {'CLAUDE_CODE_ENTRYPOINT': 'nerissa'});
    } on ProcessException catch (e) {
      throw Exception('Could not start Claude Code CLI ($bin). Is it installed and logged in? ${e.message}');
    }
    cancel?.then((_) => proc.kill());

    final toolLog = <Map<String, String>>[];
    final stderr = StringBuffer();
    Map<String, dynamic>? result;
    var lastText = '';

    proc.stderr.transform(utf8.decoder).listen(stderr.write);
    proc.stdin.write(prompt);
    await proc.stdin.close();

    await for (final line in proc.stdout.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      Map<String, dynamic> ev;
      try {
        ev = jsonDecode(line) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }
      switch (ev['type']) {
        case 'stream_event':
          final e = ev['event'] as Map? ?? {};
          final delta = e['delta'] as Map?;
          // Sub-agent (Task) output is not part of this agent's reply.
          if (ev['parent_tool_use_id'] == null && e['type'] == 'content_block_delta' && delta?['type'] == 'text_delta') {
            onEvent(AgentEvent('text', delta!['text'] as String? ?? ''));
          }
        case 'assistant':
          for (final b in (ev['message']?['content'] as List? ?? const [])) {
            if (b['type'] == 'tool_use') {
              final t = {'name': '${b['name']}', 'detail': _summarise('${b['name']}', b['input'] as Map? ?? {})};
              toolLog.add(t);
              onEvent(AgentEvent('tool', t['detail']!, t));
              onEvent(const AgentEvent('text', '\n\n')); // separate pre-tool narration
            } else if (ev['parent_tool_use_id'] == null && b['type'] == 'text' && (b['text'] as String? ?? '').isNotEmpty) {
              lastText = b['text'] as String;
            }
          }
        case 'result':
          result = ev;
      }
    }
    final code = await proc.exitCode;
    if (result != null && result['is_error'] != true) {
      return ClaudeResult((result['result'] as String?) ?? lastText, (result['total_cost_usd'] as num?)?.toDouble() ?? 0, toolLog);
    }
    final err = (result?['result'] as String?) ??
        stderr.toString().trim().split('\n').where((l) => l.isNotEmpty).toList().reversed.take(3).toList().reversed.join(' ');
    throw Exception(err.isEmpty ? 'Claude Code exited with code $code' : err);
  }

  static String _summarise(String name, Map input) => switch (name) {
        'WebSearch' => '${input['query'] ?? ''}',
        'WebFetch' => '${input['url'] ?? ''}',
        'Read' => '${input['file_path'] ?? ''}'.split('/').last,
        'Grep' || 'Glob' => '${input['pattern'] ?? ''}',
        'Task' || 'Agent' => '${input['description'] ?? ''}',
        'mcp__nerissa__skill_view' => '${input['name'] ?? ''}',
        'mcp__nerissa__session_search' => '${input['query'] ?? ''}',
        'mcp__nerissa__memory' => '${input['target'] ?? ''}',
        'mcp__nerissa__skill_manage' => '${input['action'] ?? ''} ${input['name'] ?? ''}',
        'mcp__nerissa__add_task' => '${input['title'] ?? ''}',
        'mcp__nerissa__schedule_routine' => '${input['title'] ?? ''}',
        _ => '',
      };
}

/// Pull a fenced ```tag JSON block out of an agent reply.
({dynamic data, String rest}) extractBlock(String text, String tag) {
  final re = RegExp('```$tag\\s*\\n([\\s\\S]*?)```', multiLine: true);
  final m = re.firstMatch(text);
  if (m == null) return (data: null, rest: text.trim());
  dynamic data;
  try {
    data = jsonDecode(m.group(1)!);
  } catch (_) {}
  return (data: data, rest: text.replaceFirst(m.group(0)!, '').trim());
}
