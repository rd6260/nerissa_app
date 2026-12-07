import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../core/hub.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final name = TextEditingController();
  late final fullName = TextEditingController();
  late final enrolment = TextEditingController();
  late final chamber = TextEditingController();
  late final courts = TextEditingController();
  List<String> ips = [];
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final p = AppScope.read(context).snap.profile;
    name.text = p.name;
    fullName.text = p.fullName;
    enrolment.text = p.enrolment;
    chamber.text = p.chamber;
    courts.text = p.courts.join(', ');
    if (!AppState.isMobile) HubServer.lanAddresses().then((v) => mounted ? setState(() => ips = v) : null);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final st = app.snap.settings;
    final local = app.local;
    final model = '${st['model'] ?? ''}';

    return PageFrame(
      title: 'Settings',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _section('Profile', Icons.person_outline, [
          Wrap(spacing: 12, runSpacing: 12, children: [
            _field(name, 'Name for greetings (e.g. Adv. Ansari)'),
            _field(fullName, 'Full name'),
            _field(enrolment, 'Bar enrolment no.'),
            _field(chamber, 'Chamber / office address'),
            _field(courts, 'Courts you practise in (comma separated)', width: 520),
          ]),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () => guard(context, () async {
                await app.act('profile.update', {
                  'patch': {
                    'name': name.text.trim(),
                    'fullName': fullName.text.trim(),
                    'enrolment': enrolment.text.trim(),
                    'chamber': chamber.text.trim(),
                    'courts': courts.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
                  }
                });
                if (context.mounted) toast(context, 'Profile saved');
              }),
              child: const Text('Save profile'),
            ),
          ),
        ]),
        _section('AI engine', Icons.memory, [
          Row(children: [
            Icon(st['claudeVersion'] != null ? Icons.check_circle : Icons.error_outline, color: st['claudeVersion'] != null ? N.ok : N.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(st['claudeVersion'] != null
                  ? 'Claude Code CLI ${st['claudeVersion']}${app.engine!.isLocal ? '' : ' (on your desktop)'}'
                  : 'Claude Code CLI not found. Install it and run `claude` once to log in.'),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            const Text('Model:  '),
            DropdownButton<String>(
              value: const ['', 'sonnet', 'opus', 'haiku', 'fable'].contains(model) ? model : '',
              items: const [
                DropdownMenuItem(value: '', child: Text('Claude Code default')),
                DropdownMenuItem(value: 'sonnet', child: Text('Sonnet: balanced')),
                DropdownMenuItem(value: 'opus', child: Text('Opus: deepest reasoning')),
                DropdownMenuItem(value: 'haiku', child: Text('Haiku: fastest')),
                DropdownMenuItem(value: 'fable', child: Text('Fable')),
              ],
              onChanged: (v) => guard(context, () => app.act('settings.update', {'patch': {'model': v}})),
            ),
          ]),
          const Text('Agents run through your own Claude Code login: no API keys are stored in Nerissa.', style: TextStyle(fontSize: 12, color: N.muted)),
        ]),
        _section('Learning', Icons.psychology_outlined, [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: st['learning'] != false,
            title: const Text('Learn from my work'),
            subtitle: const Text('After a few tasks, or right away when you edit a draft or correct Nerissa, a background review updates its memory and skills. '
                'Every change is listed under Learning and can be undone.'),
            onChanged: (v) => guard(context, () => app.act('settings.update', {'patch': {'learning': v}})),
          ),
          Row(children: [
            const Text('Review after every  '),
            DropdownButton<int>(
              value: const [2, 4, 8, 12].contains(st['reviewEvery']) ? st['reviewEvery'] as int : 4,
              items: [
                for (final n in const [2, 4, 8, 12]) DropdownMenuItem(value: n, child: Text('$n tasks')),
              ],
              onChanged: (v) => guard(context, () => app.act('settings.update', {'patch': {'reviewEvery': v}})),
            ),
            const SizedBox(width: 24),
            const Text('Reviewer model:  '),
            DropdownButton<String>(
              value: const ['', 'sonnet', 'opus', 'haiku'].contains(st['learnModel']) ? '${st['learnModel'] ?? ''}' : '',
              items: const [
                DropdownMenuItem(value: '', child: Text('Same as agents')),
                DropdownMenuItem(value: 'sonnet', child: Text('Sonnet')),
                DropdownMenuItem(value: 'opus', child: Text('Opus')),
                DropdownMenuItem(value: 'haiku', child: Text('Haiku: cheapest')),
              ],
              onChanged: (v) => guard(context, () => app.act('settings.update', {'patch': {'learnModel': v}})),
            ),
          ]),
        ]),
        if (local != null)
          _section('Phone access', Icons.phone_android, [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: st['lanAccess'] == true,
              title: const Text('Let my phone connect over Wi-Fi'),
              subtitle: const Text('The Android app uses this computer as its brain. Only devices with the pairing code can connect.'),
              onChanged: (v) => guard(context, () => app.act('settings.update', {'patch': {'lanAccess': v}})),
            ),
            if (app.hubError != null) Text(app.hubError!, style: const TextStyle(color: N.danger)),
            if (st['lanAccess'] == true) ...[
              const SizedBox(height: 8),
              const Text('In the Nerissa app on your phone, enter:'),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: N.ink, borderRadius: BorderRadius.circular(10)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final ip in ips) SelectableText('Address   $ip:${st['port']}', style: const TextStyle(color: Colors.white, fontFamily: 'monospace', fontSize: 16)),
                  SelectableText('Code      ${local.settings['token']}',
                      style: const TextStyle(color: N.brass, fontFamily: 'monospace', fontSize: 16, fontWeight: FontWeight.w700)),
                ]),
              ),
              TextButton.icon(
                onPressed: () => guard(context, () async {
                  await app.act('settings.newToken');
                  setState(() {});
                }),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('New pairing code (disconnects paired phones)'),
              ),
            ],
          ]),
        if (!app.engine!.isLocal)
          _section('Connection', Icons.link, [
            Text('Connected to Nerissa on ${app.engine!.label}'),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: app.unpair, child: const Text('Disconnect this phone')),
          ]),
        _section('Privacy and data', Icons.lock_outline, [
          Text('Your practice data lives in ${st['dataDir'] ?? 'your Nerissa folder'}${app.engine!.isLocal ? '' : ' on your desktop'}: '
              'one folder per case, with documents, AI briefs and a db.json of tasks and drafts. Nothing is uploaded to a Nerissa server.'),
          const SizedBox(height: 6),
          const Text('When an agent runs, the relevant text goes to Anthropic through Claude Code, under your Claude account\'s terms. '
              'Agents get only the tools they need (read-only file access within the case, or web search for research), '
              'do not load your other MCP servers, and do not save transcripts in Claude Code.',
              style: TextStyle(fontSize: 13, color: N.muted)),
          if (app.engine!.isLocal) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => launchUrl(Uri.file('${st['dataDir']}')),
              icon: const Icon(Icons.folder_open),
              label: const Text('Open Nerissa folder'),
            ),
          ],
        ]),
      ]),
    );
  }

  Widget _field(TextEditingController c, String label, {double width = 254}) =>
      SizedBox(width: width, child: TextField(controller: c, decoration: InputDecoration(labelText: label)));

  Widget _section(String title, IconData icon, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(title, icon: icon), ...children]),
          ),
        ),
      );
}

/// First run on Android: pair with the desktop running Claude Code.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});
  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final addr = TextEditingController();
  final code = TextEditingController();
  bool busy = false;
  String? err;

  Future<void> _connect() async {
    setState(() {
      busy = true;
      err = null;
    });
    try {
      final a = addr.text.trim();
      await AppScope.read(context).pair(a.contains(':') ? a : '$a:7420', code.text.trim().toUpperCase());
    } catch (e) {
      err = 'Could not connect: ${e.toString().replaceFirst('Exception: ', '')}';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: N.ink,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Nerissa', textAlign: TextAlign.center, style: TextStyle(fontFamily: N.serif, fontSize: 44, color: Colors.white, fontWeight: FontWeight.w600)),
                const Text('Your practice, in your pocket', textAlign: TextAlign.center, style: TextStyle(color: N.brass, fontSize: 15)),
                const SizedBox(height: 32),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const Text('Pair with your desktop', style: TextStyle(fontFamily: N.serif, fontSize: 19, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      const Text(
                          'Nerissa runs on your computer with Claude Code, and your case files stay there. On the desktop, open Settings → Phone access, switch it on, and enter the details shown.',
                          style: TextStyle(color: N.muted, fontSize: 13)),
                      const SizedBox(height: 16),
                      TextField(
                          controller: addr,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(labelText: 'Address', hintText: '192.168.1.20:7420')),
                      const SizedBox(height: 12),
                      TextField(
                          controller: code,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(labelText: 'Pairing code')),
                      if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: const TextStyle(color: N.danger))),
                      const SizedBox(height: 16),
                      FilledButton(
                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                        onPressed: busy ? null : _connect,
                        child: Text(busy ? 'Connecting…' : 'Connect'),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
