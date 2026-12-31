import 'package:material_ui/material_ui.dart';

import '../sync/access_login.dart';
import '../sync/sync_controller.dart';
import 'home_screen.dart';
import 'pages.dart';
import 'storage.dart';
import 'theme.dart';

/// Signing in to the user's own server, and how syncing is going.
class SyncScreen extends StatefulWidget {
  const SyncScreen(this.sync, {super.key});

  final SyncController sync;

  @override
  State<SyncScreen> createState() => _SyncScreenState();

  /// One line for the lists that lead here.
  static String status(SyncController sync) {
    if (!sync.signedIn) return 'Off. Everything is on this phone only.';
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
  Widget build(BuildContext context) => ListPage(
    title: 'Sync',
    body: (context, padding) => ListenableBuilder(
      listenable: widget.sync,
      builder: (context, _) => ListView(
        padding: padding,
        children: widget.sync.signedIn ? _on() : _off(),
      ),
    ),
  );

  List<Widget> _off() {
    final sync = widget.sync;
    return [
      const Text(
        'Keep your tracks and sessions on your own KarTommy server as well, '
        'and on your other phones. You sign in with your browser. Without a '
        'connection the app works as always and catches up later.',
        style: TextStyle(fontSize: 16, height: 1.45),
      ),
      const SizedBox(height: 20),
      TextField(
        controller: _server,
        enabled: !sync.signingIn,
        keyboardType: TextInputType.url,
        autocorrect: false,
        textInputAction: TextInputAction.go,
        onSubmitted: (_) => _signIn(),
        decoration: const InputDecoration(
          labelText: 'Server address',
          hintText: 'kart.example.com',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: sync.signingIn ? null : _signIn,
        child: Text(sync.signingIn ? 'Signing in…' : 'Sign in'),
      ),
      if (sync.problem case final problem?) ...[
        const SizedBox(height: 16),
        Text(problem, style: const TextStyle(color: Kt.danger)),
      ],
      const SizedBox(height: 20),
      const Text(
        'In Cloudflare, allow this redirect address for the app:',
        style: Kt.label,
      ),
      const SelectableText(AccessLogin.redirect),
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
      if (sync.cloud case final cloud?) ...[
        StorageCard(cloud, waiting: sync.withoutRoom.length),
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
        'you record. Simulated laps are only synced while you share them. What you delete here is '
        'also deleted on the server and on your other phones. Signing out '
        'deletes nothing.',
        style: Kt.label,
      ),
    ];
  }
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
        title: const Text('Sync with your server'),
        subtitle: Text(
          [
            SyncScreen.status(sync),
            if (sync.cloud case final cloud?) '${storageUsed(cloud)}.',
          ].join('\n'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => SyncScreen(sync)),
        ),
      ),
    ),
  );
}
