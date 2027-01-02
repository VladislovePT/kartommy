import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../competition/team_event.dart';
import '../core/lap_timer.dart';
import '../live/live_watcher.dart';
import 'event_edit_screen.dart';
import 'event_parts.dart';
import 'event_screen.dart';
import 'join_screen.dart';
import 'live_drives.dart';
import 'live_now.dart';
import 'profile_screen.dart' show count;
import 'race_screen.dart';
import 'theme.dart';
import 'watch_screen.dart';

/// The events of the user's teams, those with someone on track first.
class SportTab extends StatefulWidget {
  const SportTab(this.app, {super.key});

  final AppController app;

  @override
  State<SportTab> createState() => _SportTabState();
}

class _SportTabState extends State<SportTab> {
  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    app.sync?.refreshEvents();
  }

  void _push(Widget screen) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final sync = app.sync;
    if (sync == null || !sync.signedIn) {
      return const Text(
        'Set up a team for a race, watch your teammates live and see where '
        'they lose time to your best driver.\n\n'
        'Press Sync on the Drive tab and sign in to begin.',
        style: Kt.label,
      );
    }
    if (sync.events.serverTooOld) {
      return const Text(
        'Your server needs an update before you can set up a team. Run its '
        'installer again.',
        style: Kt.label,
      );
    }
    return LiveDrives(
      app,
      builder: (context, drives, problem) {
        final live = <TeamEvent, List<LiveDrive>>{};
        for (final d in drives) {
          if (sync.events[d.event] case final event?) {
            (live[event] ??= []).add(d);
          }
        }
        final now = DateTime.now();
        final rest = sync.events.all.where((e) => !live.containsKey(e));
        final next = rest.where((e) => !e.isOver(now)).toList();
        final over = rest.where((e) => e.isOver(now)).toList().reversed;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: event, value: drives) in live.entries) ...[
              _live(event, drives),
              const SizedBox(height: 10),
            ],
            if (next.isNotEmpty) const SectionTitle('Coming up'),
            for (final e in next)
              _tile(e, Icons.calendar_today_outlined, [
                formatStart(e.at, short: true),
                if (e.kind == EventKind.endurance) e.kind.label,
                '${e.members.length} in the team',
              ]),
            if (over.isNotEmpty) const SectionTitle('Finished'),
            for (final e in over)
              _tile(e, Icons.flag_outlined, [
                formatDay(e.at),
                if (e.laps > 0) count(e.laps, 'lap', 'laps'),
                if (e.bestUs case final best?) 'best ${formatLap(best)}',
              ]),
            if (sync.events.all.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 0, 4, 18),
                child: Text(
                  'Set up a normal race or an endurance. Everyone in it can '
                  'watch who is driving, against the best lap of the team.',
                  style: Kt.label,
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _push(EventEditScreen(app)),
                    icon: const Icon(Icons.add),
                    label: const Text('New event'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _push(JoinScreen(app)),
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('Join'),
                  ),
                ),
              ],
            ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
                child: Text(problem, style: Kt.label),
              ),
          ],
        );
      },
    );
  }

  Widget _tile(TeamEvent e, IconData icon, List<String> facts) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: Icon(icon),
        title: Text(e.name),
        subtitle: Text(facts.join(', ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (e.me?.asked != null && !e.isOver(DateTime.now()))
              const Badge(label: Text('Asked')),
            const Icon(Icons.chevron_right),
          ],
        ),
        onTap: () => _push(EventScreen(app, e.id)),
      ),
    ),
  );

  Widget _live(TeamEvent e, List<LiveDrive> drives) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _push(EventScreen(app, e.id)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LiveLabel(
              drives.map((d) => d.seen).reduce((a, b) => a < b ? a : b),
            ),
            const SizedBox(height: 6),
            Text(e.name, style: Theme.of(context).textTheme.titleLarge),
            Text(formatPlace(e.track, e.kart), style: Kt.label),
            if (e.kind == EventKind.race)
              RaceDrives(app, e, drives)
            else
              for (final d in drives) DriveRow(app, d),
          ],
        ),
      ),
    ),
  );
}

/// "Live now", or since when there is no signal.
class LiveLabel extends StatelessWidget {
  const LiveLabel(this.seen, {super.key});

  final Duration seen;

  @override
  Widget build(BuildContext context) {
    final live = seen < LiveWatcher.staleAfter;
    final color = live ? Kt.good : Kt.slow;
    return Row(
      children: [
        Icon(Icons.circle, size: 12, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            live ? 'Live now' : 'Last seen ${formatAgo(seen)} ago',
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// Everyone who is driving in a normal race, with one button to watch them all.
class RaceDrives extends StatelessWidget {
  const RaceDrives(this.app, this.event, this.drives, {super.key});

  final AppController app;
  final TeamEvent event;
  final List<LiveDrive> drives;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final d in drives) ...[
        const SizedBox(height: 14),
        _DriveFacts(app, d),
      ],
      const SizedBox(height: 14),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => RaceScreen(app, event.id, drives: drives),
            ),
          ),
          child: const Text('Watch the race'),
        ),
      ),
    ],
  );
}

/// Who is driving, with the button to watch.
class DriveRow extends StatelessWidget {
  const DriveRow(this.app, this.drive, {super.key});

  final AppController app;
  final LiveDrive drive;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 14),
        _DriveFacts(app, drive),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => WatchScreen(app, drive)),
            ),
            child: const Text('Watch live'),
          ),
        ),
      ],
    );
  }
}

class _DriveFacts extends StatelessWidget {
  const _DriveFacts(this.app, this.drive);

  final AppController app;
  final LiveDrive drive;

  @override
  Widget build(BuildContext context) {
    final best = LapTimer.bestOf(drive.info.laps)?.durationUs;
    return Row(
      children: [
        Avatar(
          drive.driver,
          id: drive.driver,
          // Unless someone else drives with this phone.
          photo: drive.info.driver == null
              ? switch (drive.person) {
                  final person? => app.sync?.picture(person),
                  null => null,
                }
              : null,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                drive.mine && drive.info.driver == null
                    ? 'You are driving'
                    : '${drive.driver} is driving',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              Text(
                [
                  if (drive.info.lapStartUs != null)
                    'Lap ${drive.info.laps.length + 1}'
                  else
                    'Not on a lap yet',
                  if (best != null) 'best ${formatLap(best)}',
                  if (drive.info.simulated) 'simulated',
                ].join(', '),
                style: Kt.label,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
