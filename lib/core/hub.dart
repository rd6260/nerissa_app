// LAN bridge between the desktop (which runs Claude Code) and the phone.
//
// The desktop app can expose its engine on the local network. Every request
// needs the pairing code, and nothing leaves the advocate's own network:
// the phone is a remote control for the Nerissa running on their computer.
//
//   GET  /ping                -> {"app":"nerissa"}            (no auth)
//   POST /call/<method>       -> {"ok":true,"result":...}
//   POST /stream/<method>     -> NDJSON AgentEvents
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'engine.dart';
import 'models.dart';

class HubServer {
  HubServer(this.engine);
  final LocalEngine engine;
  HttpServer? _server;

  bool get running => _server != null;

  Future<String?> apply(Map<String, dynamic> settings) async {
    final want = settings['lanAccess'] == true;
    final port = (settings['port'] as num?)?.toInt() ?? 7420;
    if (_server != null && (!want || _server!.port != port)) {
      await _server!.close(force: true);
      _server = null;
    }
    if (want && _server == null) {
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
        _server!.listen(_handle);
      } catch (e) {
        return 'Could not open port $port: $e';
      }
    }
    return null;
  }

  static Future<List<String>> lanAddresses() async {
    final out = <String>[];
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (!a.isLoopback) out.add(a.address);
      }
    }
    return out;
  }

  // Methods the phone may not call: changing the hub itself from the hub.
  static const _blocked = {'settings.newToken'};

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Headers', 'content-type, x-nerissa-token');
    try {
      if (req.method == 'OPTIONS') return await res.close();
      if (req.uri.path == '/ping') {
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'app': 'nerissa', 'version': 1}));
        return await res.close();
      }
      if (req.headers.value('x-nerissa-token') != engine.settings['token']) {
        res.statusCode = HttpStatus.unauthorized;
        res.write(jsonEncode({'ok': false, 'error': 'Wrong pairing code'}));
        return await res.close();
      }
      final seg = req.uri.pathSegments;
      if (req.method != 'POST' || seg.length != 2 || _blocked.contains(seg[1])) {
        res.statusCode = HttpStatus.notFound;
        return await res.close();
      }
      final body = await utf8.decoder.bind(req).join();
      final args = body.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(body) as Map);
      if (seg[1] == 'settings.update') (args['patch'] as Map?)?.removeWhere((k, _) => k != 'model');

      if (seg[0] == 'call') {
        res.headers.contentType = ContentType.json;
        try {
          res.write(jsonEncode({'ok': true, 'result': await engine.call(seg[1], args)}));
        } catch (e) {
          res.write(jsonEncode({'ok': false, 'error': e.toString().replaceFirst('Exception: ', '')}));
        }
        return await res.close();
      }
      if (seg[0] == 'stream') {
        res.headers.contentType = ContentType('application', 'x-ndjson', charset: 'utf-8');
        res.bufferOutput = false;
        final sub = engine.stream(seg[1], args).listen((e) => res.write('${jsonEncode(e.toJson())}\n'));
        // If the phone drops the connection, stop the agent.
        unawaited(res.done.then((_) {}, onError: (_) => sub.cancel()));
        await sub.asFuture<void>();
        return await res.close();
      }
      res.statusCode = HttpStatus.notFound;
      await res.close();
    } catch (e) {
      try {
        res.statusCode = HttpStatus.internalServerError;
        await res.close();
      } catch (_) {}
    }
  }
}

/// Engine used by the Android app: everything runs on the paired desktop.
class RemoteEngine implements Engine {
  RemoteEngine(String base, this.token) : base = Uri.parse(base.contains('://') ? base : 'http://$base');
  final Uri base;
  final String token;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 6);

  @override
  bool get isLocal => false;
  @override
  String get label => base.authority;

  Future<HttpClientResponse> _post(String path, Map<String, dynamic> args) async {
    final req = await _client.postUrl(base.resolve(path));
    req.headers.contentType = ContentType.json;
    req.headers.set('x-nerissa-token', token);
    req.add(utf8.encode(jsonEncode(args)));
    final res = await req.close();
    if (res.statusCode == HttpStatus.unauthorized) throw Exception('The desktop rejected the pairing code');
    if (res.statusCode != 200) throw Exception('Desktop returned HTTP ${res.statusCode}');
    return res;
  }

  @override
  Future<dynamic> call(String method, [Map<String, dynamic> args = const {}]) async {
    final res = await _post('/call/$method', args);
    final j = jsonDecode(await utf8.decoder.bind(res).join()) as Map;
    if (j['ok'] != true) throw Exception(j['error'] ?? 'Request failed');
    return j['result'];
  }

  @override
  Stream<AgentEvent> stream(String method, [Map<String, dynamic> args = const {}]) async* {
    final HttpClientResponse res;
    try {
      res = await _post('/stream/$method', args);
    } catch (e) {
      yield AgentEvent('error', e.toString().replaceFirst('Exception: ', ''));
      return;
    }
    await for (final line in res.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      yield AgentEvent.fromJson(jsonDecode(line) as Map);
    }
  }

  /// Check that a desktop is reachable and the code is right.
  static Future<void> test(String base, String token) async {
    final e = RemoteEngine(base, token);
    await e.call('snapshot');
  }
}
