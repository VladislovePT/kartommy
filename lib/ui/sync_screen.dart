import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../sync/access_login.dart';
import '../sync/sync_controller.dart';
import 'delete_account_screen.dart';
import 'home_screen.dart';
import 'pages.dart';
import 'storage.dart';
import 'theme.dart';

void openSyncScreen(BuildContext context, SyncController sync) =>
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => SyncScreen(sync)),
    );

/// What an account is good for and signing in, or how syncing is going.
class SyncScreen extends StatefulWidget {
  const SyncScreen(this.sync, {super.key});

  final SyncController sync;

  @override
  State<SyncScreen> createState() => _SyncScreenState();

  /// One line for the lists that lead here.
  static String status(SyncController sync) {
    if (!sync.signedIn) return 'Optional. Everything is saved on this phone.';
    if (sync.syncing) return 'Syncing…';
    if (sync.problem case final problem?) return problem;
    final last = sync.lastSync;
    return last == null ? 'On' : 'Up to date, ${formatDate(last.toUtc())}';
  }
}

class _SyncScreenState extends State<SyncScreen> {
  late final _server = TextEditingController(
    text: widget.sync.address ?? SyncController.standardServer,
  );

  static final _hosting = Uri.parse(
    'https://github.com/VladislovePT/kartommy/tree/main/server',
  );

  /// Whether to show the field for the address of another server.
  late bool _choosing = _server.text != SyncController.standardServer;

  @override
  void dispose() {
    _server.dispose();
    super.dispose();
  }

  void _signIn() {
    FocusScope.of(context).unfocus();
    widget.sync.signIn(_server.text);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.sync,
    builder: (context, _) => ListPage(
      title: 'Account',
      body: (context, padding) => ListView(
        padding: padding,
        children: widget.sync.signedIn ? _on() : _off(),
      ),
    ),
  );

  List<Widget> _off() {
    final sync = widget.sync;
    final standard =
        AccessLogin.parseServer(_server.text)?.host ==
        SyncController.standardServer;
    return [
      Text(
        'You do not need an account',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 6),
      const Text(
        'Timing, comparing laps and all dashboards work without one, and '
        'without a connection. An account adds this:',
        style: TextStyle(fontSize: 16, height: 1.45),
      ),
      const SizedBox(height: 16),
      _Benefit(
        Icons.cloud_done_outlined,
        'Your sessions in the cloud',
        'Safe if you lose your phone, and the same on all your phones.'
            '${standard ? ' 20 MB for free, roughly 10 to 20 hours of '
                      'driving.' : ''}',
      ),
      const _Benefit(
        Icons.people_outline,
        'Friends',
        'Share sessions, compare your laps with theirs and watch each other '
            'live.',
      ),
      const _Benefit(
        Icons.emoji_events_outlined,
        'Leaderboards',
        'Put your fastest laps up and race against those of others.',
      ),
      const _Benefit(
        Icons.flag_outlined,
        'Team races',
        'Follow your team live, send the driver messages and plan pit stops '
            'together.',
      ),
      const _Benefit(
        Icons.route_outlined,
        'Your own tracks',
        'Send in a track that you built, so that everyone can drive it. '
            'Downloading tracks needs no account.',
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: sync.signingIn ? null : _signIn,
        child: Text(
          sync.signingIn ? 'Signing in…' : 'Sign in or create an account',
        ),
      ),
      if (sync.problem case final problem?) ...[
        const SizedBox(height: 16),
        Text(problem, style: const TextStyle(color: Kt.danger)),
      ],
      const SizedBox(height: 16),
      Text(
        standard
            ? 'You are signing in to our default server, '
                  '${SyncController.standardServer}. You can also host your own.'
            : 'You are signing in to a server of your own choice.',
        style: Kt.label,
      ),
      Wrap(
        spacing: 8,
        children: [
          if (!_choosing)
            TextButton(
              onPressed: () => setState(() => _choosing = true),
              child: const Text('Use another server'),
            ),
          TextButton(
            onPressed: () =>
                launchUrl(_hosting, mode: LaunchMode.externalApplication),
            child: const Text('How to host your own'),
          ),
        ],
      ),
      if (_choosing) ...[
        const SizedBox(height: 12),
        TextField(
          controller: _server,
          enabled: !sync.signingIn,
          keyboardType: TextInputType.url,
          autocorrect: false,
          textInputAction: TextInputAction.go,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _signIn(),
          decoration: const InputDecoration(
            labelText: 'Server address',
            hintText: 'kart.example.com',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    ];
  }

  List<Widget> _on() {
    final sync = widget.sync;
    return [
      Text(sync.email ?? '', style: Theme.of(context).textTheme.titleLarge),
      Text(sync.address ?? '', style: Kt.label),
      const SizedBox(height: 20),
      Text(
        SyncScreen.status(sync),
        style: TextStyle(
          fontSize: 16,
          color: sync.problem != null && !sync.syncing ? Kt.danger : Kt.text,
        ),
      ),
      const SizedBox(height: 12),
      ServerNotice(sync),
      if (sync.cloud case final cloud?) ...[
        StorageCard(
          cloud,
          waiting: sync.withoutRoom.length,
          serverFull: sync.serverFull,
        ),
        const SizedBox(height: 12),
      ],
      if (sync.needsSignIn)
        FilledButton(
          onPressed: sync.signingIn ? null : _signIn,
          child: Text(sync.signingIn ? 'Signing in…' : 'Sign in again'),
        )
      else
        FilledButton(
          onPressed: sync.syncing ? null : sync.syncNow,
          child: const Text('Sync now'),
        ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: sync.signingIn ? null : sync.signOut,
        child: const Text('Sign out'),
      ),
      const SizedBox(height: 16),
      const Text(
        'Syncs by itself after each session and each change, but never while '
        'you record. Simulated laps are only synced while you share them. What you delete '
        'everywhere also goes from your other phones. Signing out '
        'deletes nothing.',
        style: Kt.label,
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: TextButton.styleFrom(foregroundColor: Kt.danger),
          onPressed: sync.signingIn
              ? null
              : () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => DeleteAccountScreen(sync)),
                ),
          child: const Text('Delete account'),
        ),
      ),
    ];
  }
}

class _Benefit extends StatelessWidget {
  const _Benefit(this.icon, this.title, this.text);

  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Kt.slow, size: 26),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(text, style: Kt.label),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Leads to the [SyncScreen].
class SyncTile extends StatelessWidget {
  const SyncTile(this.sync, {super.key});

  final SyncController sync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) => Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(
          sync.problem != null ? Icons.sync_problem : Icons.sync,
          color: !sync.signedIn
              ? Kt.muted
              : sync.problem != null
              ? Kt.danger
              : Kt.good,
        ),
        title: const Text('Account and sync'),
        subtitle: Text(
          [
            SyncScreen.status(sync),
            if (sync.cloud case final cloud?) '${storageUsed(cloud)}.',
          ].join('\n'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openSyncScreen(context, sync),
      ),
    ),
  );
}
