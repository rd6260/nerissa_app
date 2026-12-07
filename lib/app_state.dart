import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/engine.dart';
import 'core/hub.dart';
import 'core/models.dart';

/// App-wide state: which engine we talk to, and the latest snapshot.
class AppState extends ChangeNotifier {
  Engine? engine;
  HubServer? hub;
  Snapshot snap = Snapshot.empty();
  String? error;
  String? hubError;
  bool loading = true;

  /// Phones cannot run Claude Code; they pair with a desktop instead.
  static bool get isMobile => Platform.isAndroid || Platform.isIOS;

  Timer? _ticker;
  StreamSubscription<AgentEvent>? _events;

  /// "Nerissa learned …" and routine reports, shown as toasts by the shell.
  final notices = StreamController<AgentEvent>.broadcast();
  Timer? _refreshDebounce;

  Future<void> init() async {
    try {
      if (isMobile) {
        final cfg = await _readPairing();
        if (cfg != null) engine = RemoteEngine(cfg['url']!, cfg['token']!);
      } else {
        final local = await LocalEngine.open();
        hub = HubServer(local);
        local.onSettingsChanged = (s) async {
          hubError = await hub!.apply(s);
          notifyListeners();
        };
        hubError = await hub!.apply(local.settings);
        engine = local;
        _events = local.events.stream.listen((e) {
          if (e.type != 'changed') notices.add(e);
          _refreshDebounce?.cancel();
          _refreshDebounce = Timer(const Duration(milliseconds: 300), refresh);
        });
        unawaited(local.notifyDueTasks());
        _ticker = Timer.periodic(const Duration(minutes: 30), (_) => local.notifyDueTasks());
      }
      if (engine != null) await refresh();
    } catch (e) {
      error = '$e';
    }
    loading = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    if (engine == null) return;
    try {
      snap = Snapshot.fromJson(await engine!.call('snapshot') as Map);
      error = null;
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    }
    notifyListeners();
  }

  /// Run a call, then refresh the snapshot.
  Future<dynamic> act(String method, [Map<String, dynamic> args = const {}]) async {
    final r = await engine!.call(method, args);
    await refresh();
    return r;
  }

  // ---- mobile pairing ---------------------------------------------------------
  Future<File> _pairingFile() async => File('${(await getApplicationSupportDirectory()).path}/pairing.json');

  Future<Map<String, String>?> _readPairing() async {
    final f = await _pairingFile();
    if (!f.existsSync()) return null;
    final j = jsonDecode(await f.readAsString()) as Map;
    return {'url': '${j['url']}', 'token': '${j['token']}'};
  }

  Future<void> pair(String url, String token) async {
    await RemoteEngine.test(url, token);
    await (await _pairingFile()).writeAsString(jsonEncode({'url': url, 'token': token}));
    engine = RemoteEngine(url, token);
    await refresh();
  }

  Future<void> unpair() async {
    final f = await _pairingFile();
    if (f.existsSync()) await f.delete();
    engine = null;
    snap = Snapshot.empty();
    notifyListeners();
  }

  LocalEngine? get local => engine is LocalEngine ? engine as LocalEngine : null;

  @override
  void dispose() {
    _ticker?.cancel();
    _events?.cancel();
    _refreshDebounce?.cancel();
    notices.close();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
