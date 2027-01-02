import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../sync/sync_controller.dart';
import '../update/release.dart';
import '../update/updater.dart';
import 'licenses.dart';
import 'pages.dart';
import 'storage.dart';
import 'theme.dart';
import 'track_map.dart';

/// What the app is, its version, and updating it.
class AboutScreen extends StatelessWidget {
  const AboutScreen(this.app, {super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) => ListPage(
    title: 'About',
    body: (context, padding) => ListView(
      padding: padding,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: Image(
            image: AssetImage('assets/logo.png'),
            height: 110,
            filterQuality: FilterQuality.medium,
            semanticLabel: 'KarTommy',
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'A kart lap timer for the RaceBox Mini and Mini S. It shows live '
          'laps while you drive, and afterwards where on the track you won or '
          'lost time, alone or against your friends.',
          style: TextStyle(fontSize: 16, height: 1.45),
        ),
        const SizedBox(height: 24),
        if (app.updater case final updater?)
          ListenableBuilder(
            listenable: Listenable.merge([app, updater]),
            builder: (context, _) =>
                _Version(updater, app.sync, recording: app.live != null),
          ),
        const SizedBox(height: 14),
        if (app.sync case final sync?)
          ListenableBuilder(
            listenable: sync,
            builder: (context, _) => switch (sync.support) {
              final page? => TextButton(
                onPressed: () => openSupport(page),
                child: const Text('Support KarTommy'),
              ),
              null => const SizedBox.shrink(),
            },
          ),
        TextButton(
          onPressed: () => showMapCredits(context),
          child: const Text('Map credits'),
        ),
        TextButton(
          onPressed: () =>
              showLicenses(context, version: app.updater?.installed),
          child: const Text('Licenses'),
        ),
      ],
    ),
  );
}

class _Version extends StatelessWidget {
  const _Version(this.updater, this.sync, {required this.recording});

  final Updater updater;
  final SyncController? sync;

  /// Android closes the app to update it, which would end the session.
  final bool recording;

  @override
  Widget build(BuildContext context) {
    final release = updater.release;
    final title = Theme.of(context).textTheme.titleMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Version ${updater.installed}', style: title),
        if (updater.step == UpdateStep.upToDate)
          const Text(
            'This is the latest version.',
            style: TextStyle(color: Kt.good),
          ),
        if (sync case final sync?)
          ListenableBuilder(
            listenable: sync,
            // Asks again when another server or person signs in.
            builder: (context, _) => _ServerVersion(
              sync,
              updater,
              key: ValueKey((sync.address, sync.email)),
            ),
          ),
        const SizedBox(height: 14),
        if (release != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Version ${release.version} is out', style: title),
                  if (release.notes.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(release.notes, style: Kt.label),
                  ],
                  const SizedBox(height: 16),
                  ..._action(release),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        // With an update to install, that button is the one to press.
        if (release == null || release.file == null || !updater.canInstall)
          FilledButton(
            onPressed: updater.busy ? null : updater.check,
            child: Text(
              updater.step == UpdateStep.checking
                  ? 'Checking…'
                  : 'Check for updates',
            ),
          ),
        if (updater.problem case final problem?) ...[
          const SizedBox(height: 14),
          Text(problem, style: const TextStyle(color: Kt.danger)),
        ],
      ],
    );
  }

  List<Widget> _action(AppRelease release) {
    if (!updater.canInstall) {
      return const [
        Text(
          'An iPhone does not let an app update itself. Install this version '
          'from a Mac, as described on ${AppRelease.page}.',
        ),
      ];
    }
    if (release.file == null) {
      return const [
        Text(
          'This version has no app file on GitHub yet. Check again later, or '
          'look at ${AppRelease.page}.',
        ),
      ];
    }
    if (recording) {
      return const [Text('Finish your session first, then update.')];
    }
    if (updater.step == UpdateStep.downloading) {
      final progress = updater.progress ?? 0;
      return [
        LinearProgressIndicator(
          value: release.size == null ? null : progress,
          semanticsLabel: 'Download',
        ),
        const SizedBox(height: 8),
        Text(
          release.size == null
              ? 'Downloading…'
              : 'Downloading, ${(progress * 100).round()}%',
          style: Kt.label.copyWith(fontFeatures: Kt.digits),
        ),
      ];
    }
    final size = release.size;
    return [
      FilledButton(
        onPressed: updater.busy ? null : updater.update,
        child: Text(
          updater.step == UpdateStep.installing
              ? 'Install again'
              : size == null
              ? 'Update'
              : 'Update (${(size / 1e6).round()} MB)',
        ),
      ),
      const SizedBox(height: 10),
      Text(
        updater.step == UpdateStep.installing
            ? 'Android asks you to confirm. If you see nothing, press again.'
            : 'Your sessions and settings stay. The first time, Android asks '
                  'you to allow installs from KarTommy.',
        style: Kt.label,
      ),
    ];
  }
}

/// Which version the user's own server runs, asked each time the page opens.
class _ServerVersion extends StatefulWidget {
  const _ServerVersion(this.sync, this.updater, {super.key});

  final SyncController sync;
  final Updater updater;

  @override
  State<_ServerVersion> createState() => _ServerVersionState();
}

class _ServerVersionState extends State<_ServerVersion> {
  late final _answer = widget.sync.signedIn
      ? widget.sync.serverVersion()
      : null;

  /// Asked after the version is known, so that the version shows at once.
  late final _latest = _answer?.then(
    (answer) => switch (answer.$1) {
      final version? => widget.updater.serverIsLatest(version),
      null => null,
    },
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _answer,
    builder: (context, snapshot) {
      final (version, problem) = snapshot.data ?? (null, null);
      final note = _answer == null
          ? 'Sign in to your server to see its version.'
          : problem;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Text(
            _answer == null
                ? 'Server not connected'
                : snapshot.connectionState != ConnectionState.done
                ? 'Server: checking…'
                : 'Server ${version ?? 'version unknown'}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (note != null) Text(note, style: Kt.label),
          if (version != null)
            FutureBuilder(
              future: _latest,
              builder: (context, latest) => switch (latest.data) {
                _ when latest.connectionState != ConnectionState.done =>
                  const Text('Looking for a newer one…', style: Kt.label),
                true => const Text(
                  'This is the latest server version.',
                  style: TextStyle(color: Kt.good),
                ),
                false => const Text(
                  'A newer server version is out. To update, press “Update '
                  'server” on GitHub.',
                  style: TextStyle(color: Kt.slow),
                ),
                null => const Text(
                  'Could not check whether this is the latest server version.',
                  style: Kt.label,
                ),
              },
            ),
        ],
      );
    },
  );
}
