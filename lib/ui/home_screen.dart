import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/sample.dart';
import '../device/kart_device.dart';
import 'device_screen.dart';
import 'live_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'sync_screen.dart';
import 'theme.dart';
import 'tracks_screen.dart';

String formatDate(DateTime utc) {
  final d = utc.toLocal();
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

class HomeScreen extends StatelessWidget {
  const HomeScreen(this.app, {super.key});

  final AppController app;

  void _push(BuildContext context, Widget screen) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => screen));

  Future<void> _start(BuildContext context) async {
    await app.startSession();
    if (context.mounted) _push(context, LiveScreen(app));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'KarTommy',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      actions: [
        IconButton(
          tooltip: 'Settings',
          onPressed: () => _push(context, SettingsScreen(app)),
          icon: const Icon(Icons.settings_outlined),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: app,
      builder: (context, _) => PullToSync(
        app.sync,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.sensors,
                  color: app.ready ? Kt.good : Kt.muted,
                ),
                title: Text(app.device?.name ?? 'Connect your RaceBox'),
                subtitle: ValueListenableBuilder(
                  valueListenable: app.latest,
                  builder: (context, s, _) => Text(_status(s)),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _push(context, DeviceScreen(app)),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.flag,
                  color: app.selectedTrack == null ? Kt.muted : Kt.good,
                ),
                title: Text(app.selectedTrack?.name ?? 'Choose a track'),
                subtitle: app.selectedTrack == null
                    ? const Text('You can also record without one')
                    : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _push(context, TracksScreen(app)),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: app.ready ? () => _start(context) : null,
              child: Text(
                app.selectedTrack == null
                    ? 'Record without a track'
                    : 'Start session',
              ),
            ),
            if (app.sync case final sync?)
              ListenableBuilder(
                listenable: sync,
                // Only when it needs the user. The rest is in the settings.
                builder: (context, _) => sync.needsSignIn
                    ? Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: SyncTile(sync),
                      )
                    : const SizedBox.shrink(),
              ),
            const SizedBox(height: 32),
            Text('Profiles', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: Listenable.merge([app.sync, app.sync?.friends]),
              builder: (context, _) => _profiles(),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _profiles() {
    final sync = app.sync;
    final friends = sync?.friends.people ?? const [];
    final hint = sync == null
        ? null
        : !sync.signedIn
        ? 'Sign in to a KarTommy server in the settings to share sessions with '
              'friends.'
        : sync.friends.serverTooOld
        ? 'Your server needs an update before you can share sessions with '
              'friends. Run its installer again.'
        : friends.isEmpty && sync.lastSync != null
        ? 'Friends appear here once they have signed in to the same server.'
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProfileTile(app),
        for (final f in friends)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ProfileTile(app, friend: f),
          ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(hint, style: Kt.label),
          ),
      ],
    );
  }

  String _status(Sample? s) {
    if (app.device == null) return 'Or try the simulated kart';
    if (app.link == LinkState.connecting) return 'Connecting…';
    if (app.link == LinkState.disconnected) {
      return 'Not found. Trying again. Is it switched on?';
    }
    if (!app.receiving || s == null) return 'Connected, waiting for data';
    final battery = 'Battery ${s.battery}%${s.charging ? ', charging' : ''}';
    return s.usable
        ? 'Ready, ${s.satellites} satellites. $battery'
        : 'Waiting for GPS, ${s.satellites} satellites. $battery';
  }
}
