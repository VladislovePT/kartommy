import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../live/live_sender.dart';
import '../live/live_watcher.dart';
import 'live_drives.dart';
import 'theme.dart';
import 'watch_screen.dart';

/// Who can be watched right now, and the switch for being watched.
class LiveNow extends StatelessWidget {
  const LiveNow(this.app, {super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) => LiveDrives(
    app,
    builder: (context, drives, problem) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Those of an event are in the Sport tab.
          for (final d in drives)
            if (d.event == null) ...[
              _tile(context, d),
              const SizedBox(height: 10),
            ],
          ListenableBuilder(
            listenable: Listenable.merge([app, app.sender]),
            builder: (context, _) => Card(
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                value: app.watchable,
                onChanged: app.setWatchable,
                title: const Text('Friends can watch me live'),
                subtitle: Text(
                  [
                    'While this phone records and has internet. Only the '
                        'friends in this list, nobody else.',
                    ?_report(app.sender),
                  ].join('\n'),
                ),
              ),
            ),
          ),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(problem, style: Kt.label),
            ),
        ],
      ),
    ),
  );

  Widget _tile(BuildContext context, LiveDrive d) => Card(
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: Icon(
        Icons.sensors,
        color: d.seen < LiveWatcher.staleAfter ? Kt.good : Kt.muted,
      ),
      title: Text(
        d.mine && d.info.driver == null
            ? 'You, on another phone'
            : '${d.driver} is driving',
      ),
      subtitle: Text(
        [
          d.info.track?.name ?? 'No track',
          ?d.info.kart,
          if (d.info.simulated) 'simulated',
          if (LapTimer.bestOf(d.info.laps) case final best?)
            'best ${formatLap(best.durationUs)}',
          if (d.seen >= LiveWatcher.staleAfter)
            'last seen ${formatAgo(d.seen)} ago',
        ].join(', '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => WatchScreen(app, d)),
      ),
    ),
  );

  /// How the last drive went, to find out how good the connection is.
  static String? _report(LiveSender sender) {
    final r = sender.report;
    if (r == null || sender.active) return null;
    return 'Last drive ${formatAgo(r.length)}: ${switch (r.gaps) {
      0 => 'always connected.',
      1 => 'offline once, for ${formatAgo(r.longest)}.',
      final n => 'offline $n times, at most ${formatAgo(r.longest)}.',
    }}';
  }
}

/// "40 s", "12 min" or "1 h 5 min".
String formatAgo(Duration d) => d.inSeconds < 100
    ? '${d.inSeconds} s'
    : d.inMinutes < 60
    ? '${d.inMinutes} min'
    : '${d.inHours} h ${d.inMinutes % 60} min';
