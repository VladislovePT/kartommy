import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../update/release.dart';
import '../update/updater.dart';
import 'pages.dart';
import 'theme.dart';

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
                _Version(updater, recording: app.live != null),
          ),
      ],
    ),
  );
}

class _Version extends StatelessWidget {
  const _Version(this.updater, {required this.recording});

  final Updater updater;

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
