import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../data/backup.dart';
import '../data/racechrono.dart';
import '../data/store.dart';
import 'home_screen.dart';
import 'pages.dart';
import 'profile_screen.dart' show count;
import 'theme.dart';

/// Holds only files on their way in or out.
Future<Directory> _folder(String name) async =>
    Directory('${(await getTemporaryDirectory()).path}/$name');

/// Asks where one session should go.
Future<void> exportSession(
  BuildContext context,
  AppController app,
  SessionInfo session,
) => showModalBottomSheet<void>(
  context: context,
  builder: (context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Export this session',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const Text(
            'The file has the whole recording as the RaceBox sent it, with '
            'the track and its lines. KarTommy opens it under Settings, '
            'Backup.',
            style: Kt.label,
          ),
          const SizedBox(height: 16),
          _ExportButtons(app, only: session),
        ],
      ),
    ),
  ),
);

/// Saves sessions to a file, or hands that file to another app.
class _ExportButtons extends StatefulWidget {
  const _ExportButtons(this.app, {this.only});

  final AppController app;

  /// Null for all sessions.
  final SessionInfo? only;

  @override
  State<_ExportButtons> createState() => _ExportButtonsState();
}

class _ExportButtonsState extends State<_ExportButtons> {
  bool _busy = false;
  String? _done, _problem;

  Future<void> _export({required bool save}) async {
    setState(() {
      _busy = true;
      _done = _problem = null;
    });
    String? done, problem;
    try {
      final file = await widget.app.exportSessions(
        await _folder('export'),
        only: widget.only,
      );
      if (save) {
        if (await widget.app.files.save(file)) done = 'Saved.';
      } else {
        await widget.app.files.share(file);
      }
    } on FileSystemException {
      problem = 'Could not make the file. Is there enough space?';
    } on PlatformException catch (e) {
      problem = 'Could not save the file there.\n\nReason: ${e.message}';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = done;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final off =
        _busy ||
        widget.only == null && !widget.app.sessions.any(widget.app.isHere);
    final canSave = widget.app.files.canSave;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canSave) ...[
          FilledButton.icon(
            onPressed: off ? null : () => _export(save: true),
            icon: const Icon(Icons.save_alt),
            label: const Text('Save to a file'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: off ? null : () => _export(save: false),
            icon: const Icon(Icons.share_outlined),
            label: const Text('Share'),
          ),
        ] else
          FilledButton.icon(
            onPressed: off ? null : () => _export(save: false),
            icon: const Icon(Icons.share_outlined),
            label: const Text('Save or share'),
          ),
        if (_busy) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
        ],
        if (_done ?? _problem case final text?) ...[
          const SizedBox(height: 12),
          Text(
            text,
            style: TextStyle(color: _problem == null ? Kt.good : Kt.danger),
          ),
        ],
      ],
    );
  }
}

/// All sessions into a file, and back.
class BackupScreen extends StatefulWidget {
  const BackupScreen(this.app, {super.key});

  final AppController app;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  String? _done, _problem;

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _done = _problem = null;
    });
    String? done, problem;
    Directory? folder;
    try {
      folder = await _folder('import');
      final file = await widget.app.files.pick(
        File('${folder.path}/sessions.zip'),
      );
      if (file != null) {
        final backup = await Backup.read(file);
        if (!mounted) return;
        if (widget.app.missingFrom(backup).isEmpty && !backup.complete) {
          done = 'Already on this phone.';
        } else if (await _sure(backup)) {
          final wanted = widget.app.missingFrom(backup).length;
          final added = await widget.app.restore(backup);
          final lost = wanted - added + backup.unreadable;
          done = added == 0
              ? 'No sessions were missing.'
              : '${count(added, 'session', 'sessions')} restored.';
          if (lost > 0) {
            problem =
                '${count(lost, 'session', 'sessions')} in the file could not '
                'be read.';
            if (added == 0) done = null;
          }
        }
      }
    } on BackupProblem catch (e) {
      problem = e.text;
    } on FileSystemException {
      problem = 'Could not save the sessions. Is there enough space?';
    } on PlatformException catch (e) {
      problem = 'Could not open that file.\n\nReason: ${e.message}';
    } finally {
      try {
        await folder?.delete(recursive: true);
      } on FileSystemException {
        // Nothing was chosen.
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = done;
      _problem = problem;
    });
  }

  Future<bool> _sure(Backup backup) async {
    final missing = widget.app.missingFrom(backup);
    final here = backup.sessions.length - missing.length;
    final shared = missing.where((s) => s.shared).length;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              missing.isEmpty
                  ? 'No sessions are missing'
                  : 'Restore ${count(missing.length, 'session', 'sessions')}?',
            ),
            content: Text(
              [
                'The file is from ${formatDate(backup.madeAt)}.',
                if (missing.isEmpty)
                  'You can still bring back tracks and pit zones that this '
                      'phone does not have.'
                else ...[
                  if (here > 0)
                    '${count(here, 'session is', 'sessions are')} already on '
                        'this phone and will not change.',
                  'What you restore counts as your own laps.',
                  if (shared > 0)
                    '${count(shared, 'session was', 'sessions were')} shared '
                        'with friends and will be shared again.',
                ],
              ].join('\n\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Restore'),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) => ListPage(
    title: 'Backup',
    body: (context, padding) => ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) {
        final sessions = widget.app.sessions.where(widget.app.isHere).length;
        return ListView(
          padding: padding,
          children: [
            Text('Back up', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      sessions == 0
                          ? 'There are no sessions on this phone yet.'
                          : '${count(sessions, 'session', 'sessions')} with '
                                'the whole recordings, your tracks and your '
                                'pit zones.',
                    ),
                    const SizedBox(height: 16),
                    _ExportButtons(widget.app),
                    const SizedBox(height: 12),
                    const Text(
                      'For a single session, open it and choose "Export to a '
                      'file" in its menu.',
                      style: Kt.label,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text('Restore', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Adds the sessions of a file that are not on this phone. '
                      'Nothing here is replaced or deleted.',
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _restore,
                      icon: const Icon(Icons.restore),
                      label: const Text('Choose a file'),
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(),
                    ],
                    if (_done case final done?) ...[
                      const SizedBox(height: 12),
                      Text(done, style: const TextStyle(color: Kt.good)),
                    ],
                    if (_problem case final problem?) ...[
                      const SizedBox(height: 12),
                      Text(problem, style: const TextStyle(color: Kt.danger)),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Settings, events and sessions that you downloaded from friends '
              'are not in the file.',
              style: Kt.label,
            ),
            const SizedBox(height: 24),
            Text(
              'Import from RaceChrono',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            _RaceChronoCard(widget.app),
          ],
        );
      },
    ),
  );
}

/// Adds drives that RaceChrono recorded.
class _RaceChronoCard extends StatefulWidget {
  const _RaceChronoCard(this.app);

  final AppController app;

  @override
  State<_RaceChronoCard> createState() => _RaceChronoCardState();
}

class _RaceChronoCardState extends State<_RaceChronoCard> {
  bool _busy = false;
  String? _done, _problem;

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _done = _problem = null;
    });
    String? done, problem;
    Directory? folder;
    try {
      folder = await _folder('racechrono');
      final file = await widget.app.files.pick(
        File('${folder.path}/drive'),
        any: true,
      );
      if (file != null) {
        final drives = await widget.app.readRaceChrono(file);
        if (!mounted) return;
        final missing = widget.app.newDrives(drives);
        if (missing.isEmpty) {
          done = 'Already on this phone.';
        } else if (await _sure(missing, drives.length - missing.length)) {
          final added = await widget.app.addDrives(missing);
          done = '${count(added.length, 'session', 'sessions')} imported.';
        }
      }
    } on BackupProblem catch (e) {
      problem = e.text;
    } on FileSystemException {
      problem = 'Could not save the session. Is there enough space?';
    } on PlatformException catch (e) {
      problem = 'Could not open that file.\n\nReason: ${e.message}';
    } finally {
      try {
        await folder?.delete(recursive: true);
      } on FileSystemException {
        // Nothing was chosen.
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = done;
      _problem = problem;
    });
  }

  static String _about(SessionInfo s) => [
    formatDate(s.startedAt),
    if (s.track case final track?) ...[
      track.name,
      count(s.lapCount, 'lap', 'laps'),
      if (s.bestLapUs case final best?) 'best ${formatLap(best)}',
    ] else
      'no known track, so without laps. Open the session to choose one',
  ].join(', ');

  Future<bool> _sure(List<RaceChronoDrive> drives, int here) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text('Import ${count(drives.length, 'session', 'sessions')}?'),
          content: Text(
            [
              for (final d in drives) '${_about(d.info)}.',
              if (here > 0)
                '${count(here, 'session is', 'sessions are')} already on '
                    'this phone and will not change.',
              'What you import counts as your own laps.',
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Import'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'In RaceChrono, export the session as NMEA. Then choose the .nmea '
            'file here, or a zip with it.',
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('Choose a RaceChrono file'),
          ),
          if (_busy) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
          if (_done ?? _problem case final text?) ...[
            const SizedBox(height: 12),
            Text(
              text,
              style: TextStyle(color: _problem == null ? Kt.good : Kt.danger),
            ),
          ],
        ],
      ),
    ),
  );
}
