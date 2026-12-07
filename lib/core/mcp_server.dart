// Nerissa's own tools, served to Claude Code over MCP (streamable HTTP, JSON
// responses) on 127.0.0.1. Each agent run gets a one-time bearer token that
// decides which tools it may see, so a routine cannot schedule routines and a
// research run cannot touch case records.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

class ToolDef {
  final String name, description;
  final Map<String, dynamic> schema;
  final Future<Object?> Function(Map<String, dynamic> args, RunScope scope) handler;
  const ToolDef(this.name, this.description, this.schema, this.handler);
}

/// What one agent run is allowed to do, and what it did.
class RunScope {
  RunScope({required this.id, required this.agent, required this.tools, this.caseId = '', this.onEvent});
  final String id, agent, caseId;
  final Set<String> tools;
  final void Function(String type, String text)? onEvent;
  final Set<String> viewedSkills = {};
  final List<String> actions = [];
}

class McpServer {
  McpServer(this.defs);
  final Map<String, ToolDef> defs;
  HttpServer? _server;
  final _scopes = <String, RunScope>{};

  int get port => _server!.port;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handle);
  }

  /// Register a run; returns the --mcp-config JSON and the allowed tool names.
  ({String config, List<String> allowed, RunScope scope}) open(RunScope Function(String id) make) {
    final token = List.generate(32, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
    final scope = make(token.substring(0, 8));
    _scopes[token] = scope;
    final config = jsonEncode({
      'mcpServers': {
        'nerissa': {
          'type': 'http',
          'url': 'http://127.0.0.1:$port/mcp',
          'headers': {'Authorization': 'Bearer $token'},
        }
      }
    });
    return (config: config, allowed: scope.tools.map((t) => 'mcp__nerissa__$t').toList(), scope: scope);
  }

  void close(RunScope scope) => _scopes.removeWhere((_, s) => identical(s, scope));

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final auth = req.headers.value('authorization') ?? '';
    final scope = _scopes[auth.replaceFirst('Bearer ', '')];
    if (scope == null) {
      res.statusCode = HttpStatus.unauthorized;
      return res.close();
    }
    if (req.method != 'POST') {
      res.statusCode = HttpStatus.methodNotAllowed;
      return res.close();
    }
    final Map msg;
    try {
      msg = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
    } catch (_) {
      res.statusCode = HttpStatus.badRequest;
      return res.close();
    }
    if (msg['id'] == null) {
      res.statusCode = HttpStatus.accepted; // notification
      return res.close();
    }
    Map<String, dynamic> reply(Object result) => {'jsonrpc': '2.0', 'id': msg['id'], 'result': result};
    Map<String, dynamic> out;
    switch (msg['method']) {
      case 'initialize':
        out = reply({
          'protocolVersion': (msg['params'] as Map?)?['protocolVersion'] ?? '2025-06-18',
          'capabilities': {'tools': {}},
          'serverInfo': {'name': 'nerissa', 'version': '0.2.0'},
        });
      case 'tools/list':
        out = reply({
          'tools': [
            for (final t in scope.tools)
              if (defs[t] != null) {'name': t, 'description': defs[t]!.description, 'inputSchema': defs[t]!.schema},
          ]
        });
      case 'tools/call':
        final p = msg['params'] as Map;
        final name = '${p['name']}';
        final def = scope.tools.contains(name) ? defs[name] : null;
        if (def == null) {
          out = reply({'isError': true, 'content': [{'type': 'text', 'text': 'Tool $name is not available in this run.'}]});
        } else {
          try {
            final r = await def.handler(Map<String, dynamic>.from(p['arguments'] as Map? ?? {}), scope);
            final text = r is String ? r : const JsonEncoder.withIndent(' ').convert(r);
            final failed = r is Map && r['ok'] == false;
            out = reply({'isError': failed, 'content': [{'type': 'text', 'text': text}]});
          } catch (e) {
            out = reply({'isError': true, 'content': [{'type': 'text', 'text': 'Error: $e'}]});
          }
        }
      case 'ping':
        out = reply({});
      default:
        out = {'jsonrpc': '2.0', 'id': msg['id'], 'error': {'code': -32601, 'message': 'Method not found'}};
    }
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(out));
    await res.close();
  }
}
