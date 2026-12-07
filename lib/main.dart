import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'ui/cases.dart';
import 'ui/clerk.dart';
import 'dart:async';
import 'dart:io';

import 'core/models.dart';
import 'ui/drafting.dart';
import 'ui/learning.dart';
import 'ui/routines.dart';
import 'ui/research.dart';
import 'ui/settings.dart';
import 'ui/theme.dart';
import 'ui/today.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState()..init();
  runApp(NerissaApp(state: state));
}

class NerissaApp extends StatelessWidget {
  const NerissaApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'Nerissa',
        debugShowCheckedModeBanner: false,
        theme: N.theme(),
        home: const _Root(),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (app.loading) {
      return const Scaffold(backgroundColor: N.ink, body: Center(child: CircularProgressIndicator(color: N.brass)));
    }
    if (app.engine == null) {
      if (AppState.isMobile) return const ConnectScreen();
      return Scaffold(body: Center(child: Text(app.error ?? 'Could not start Nerissa')));
    }
    return const Shell();
  }
}

class _Dest {
  final String label;
  final IconData icon, selected;
  const _Dest(this.label, this.icon, this.selected);
}

const _dests = [
  _Dest('Today', Icons.wb_sunny_outlined, Icons.wb_sunny),
  _Dest('Cases', Icons.folder_outlined, Icons.folder),
  _Dest('AI Clerk', Icons.badge_outlined, Icons.badge),
  _Dest('Drafting', Icons.edit_note_outlined, Icons.edit_note),
  _Dest('Research', Icons.menu_book_outlined, Icons.menu_book),
  _Dest('Routines', Icons.schedule_outlined, Icons.schedule),
  _Dest('Learning', Icons.psychology_outlined, Icons.psychology),
  _Dest('Settings', Icons.settings_outlined, Icons.settings),
];

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  /// `NERISSA_TAB=n` opens a given screen at start (handy for demos).
  int index = int.tryParse(Platform.environment['NERISSA_TAB'] ?? '') ?? 0;
  StreamSubscription<AgentEvent>? _notices;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _notices ??= AppScope.read(context).notices.stream.listen(_onNotice);
  }

  @override
  void dispose() {
    _notices?.cancel();
    super.dispose();
  }

  void _onNotice(AgentEvent e) {
    if (!mounted) return;
    final (icon, title, go) = switch (e.type) {
      'learned' => (Icons.auto_awesome, 'Nerissa learned something', 6),
      'routine' => (Icons.mark_email_unread_outlined, 'Routine finished: ${e.text}', 5),
      _ => (Icons.info_outline, e.text, -1),
    };
    final body = e.type == 'learned' ? e.text.split('\n').where((l) => l.trim().isNotEmpty).take(3).join('\n') : '';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: N.ink,
      duration: const Duration(seconds: 8),
      width: 520,
      content: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: N.brass),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (body.isNotEmpty) Text(body, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
          ]),
        ),
      ]),
      action: go < 0 ? null : SnackBarAction(label: 'View', textColor: N.brass, onPressed: () => setState(() => index = go)),
    ));
  }

  void openCase(String id) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CaseDetailScreen(caseId: id)));
  }

  Widget _page() => switch (index) {
        0 => TodayScreen(openCase: openCase),
        1 => CasesScreen(openCase: openCase, goClerk: () => setState(() => index = 2)),
        2 => ClerkScreen(openCase: openCase),
        3 => const DraftingScreen(),
        4 => const ResearchScreen(),
        5 => const RoutinesScreen(),
        6 => const LearningScreen(),
        _ => const SettingsScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final page = KeyedSubtree(key: ValueKey(index), child: _page());
    final banner = app.error == null
        ? null
        : MaterialBanner(
            backgroundColor: const Color(0xFFFDECEA),
            content: Text(app.engine!.isLocal ? app.error! : 'Can\'t reach your desktop: ${app.error}'),
            actions: [TextButton(onPressed: app.refresh, child: const Text('Retry'))],
          );

    if (width < 760) {
      // Phone layout: bottom navigation, Nerissa chat behind a button.
      return Scaffold(
        appBar: AppBar(
          title: const Text('Nerissa', style: TextStyle(fontFamily: N.serif, fontWeight: FontWeight.w600)),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: app.refresh),
            IconButton(icon: const Icon(Icons.settings_outlined), onPressed: () => setState(() => index = 7)),
          ],
        ),
        body: Column(children: [?banner, Expanded(child: RefreshIndicator(onRefresh: app.refresh, child: page))]),
        floatingActionButton: index == 0
            ? FloatingActionButton.extended(
                backgroundColor: N.ink,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.auto_awesome, color: N.brass),
                label: const Text('Ask Nerissa'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Ask Nerissa', style: TextStyle(fontFamily: N.serif))),
                    body: const Padding(padding: EdgeInsets.all(8), child: NerissaChat()),
                  ),
                )),
              )
            : null,
        bottomNavigationBar: NavigationBar(
          selectedIndex: index > 4 ? 0 : index,
          onDestinationSelected: (i) => setState(() => index = i),
          destinations: [
            for (final d in _dests.take(5)) NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: d.label),
          ],
        ),
      );
    }

    return Scaffold(
      body: Row(children: [
        NavigationRail(
          extended: width >= 1200,
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => index = i),
          unselectedIconTheme: const IconThemeData(color: Colors.white70),
          selectedIconTheme: const IconThemeData(color: Colors.white),
          unselectedLabelTextStyle: const TextStyle(color: Colors.white70),
          selectedLabelTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          labelType: width >= 1200 ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: width >= 1200
                ? const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Nerissa', style: TextStyle(fontFamily: N.serif, fontSize: 28, color: Colors.white, fontWeight: FontWeight.w600)),
                    Text('for solo advocates', style: TextStyle(color: N.brass, fontSize: 12)),
                  ])
                : const Text('N', style: TextStyle(fontFamily: N.serif, fontSize: 30, color: N.brass, fontWeight: FontWeight.w700)),
          ),
          trailing: Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Tooltip(
                  message: app.snap.settings['claudeVersion'] != null ? 'Claude Code ${app.snap.settings['claudeVersion']}' : 'Claude Code not found',
                  child: Icon(Icons.circle, size: 10, color: app.snap.settings['claudeVersion'] != null ? Colors.greenAccent : Colors.redAccent),
                ),
              ),
            ),
          ),
          destinations: [
            for (final d in _dests) NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
          ],
        ),
        Expanded(child: Column(children: [?banner, Expanded(child: page)])),
      ]),
    );
  }
}
