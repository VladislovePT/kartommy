import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app_controller.dart';
import '../competition/plan_room.dart';
import '../competition/team_event.dart';
import '../core/lap_timer.dart';
import '../live/live_watcher.dart';
import '../sync/sync_controller.dart';
import 'beat_screen.dart';
import 'sport_tab.dart';
import 'device_screen.dart';
import 'event_edit_screen.dart';
import 'driver_profile_screen.dart';
import 'event_parts.dart';
import 'glass.dart';
import 'live_drives.dart';
import 'live_screen.dart';
import 'pages.dart';
import 'pit_card.dart';
import 'profile_screen.dart' show count;
import 'race_screen.dart';
import 'theme.dart';

/// One event: the team, the lap to beat, and the start of a drive in it.
class EventScreen extends StatefulWidget {
  const EventScreen(this.app, this.id, {super.key});

  final AppController app;
  final String id;

  @override
  State<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends State<EventScreen> {
  Timer? _timer;
  bool _busy = false;

  /// The plan of an endurance race.
  PlanRoom? _room;
  PlanRoom _roomOf(TeamEvent e) => _room ??= PlanRoom.of(_sync, e.id);

  AppController get app => widget.app;
  SyncController get _sync => app.sync!;

  @override
  void initState() {
    super.initState();
    unawaited(_sync.refreshEvents());
    // Teammates join and share while the page is open.
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (ModalRoute.of(context)?.isCurrent ?? false) _sync.refreshEvents();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _room?.release();
    super.dispose();
  }

  Future<void> _push(Widget screen) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => screen));

  Future<bool> _do(Future<String?> change) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await change;
    if (mounted) setState(() => _busy = false);
    if (problem != null) say(messenger, problem);
    return problem == null;
  }

  Future<void> _start(TeamEvent event) async {
    if (!app.ready) return _push(DeviceScreen(app));
    await app.startSession(event: event);
    if (mounted) await _push(LiveScreen(app));
  }

  void _send(TeamEvent e) => SharePlus.instance.share(
    ShareParams(
      text:
          'Join my team for ${e.name} (${formatStart(e.at)}) in KarTommy: '
          'Sport, then Join.\nTeam code: ${e.code}',
      // Where a tablet shows the list of apps.
      sharePositionOrigin: const Rect.fromLTWH(20, 80, 200, 80),
    ),
  );

  /// Asks before something that others notice too.
  Future<bool> _sure(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _end(TeamEvent e) async {
    final navigator = Navigator.of(context);
    final sure = e.mine
        ? await _sure(
            'Delete ${e.name}?',
            'It disappears for the whole team. Everyone keeps their own '
                'sessions.',
            'Delete',
          )
        : await _sure(
            'Leave the team?',
            'You can join again with the code. Your sessions stay on your '
                'phone.',
            'Leave',
          );
    if (!sure || !mounted) return;
    final done = await _do(
      e.mine ? _sync.deleteEvent(e) : _sync.removeMember(e, e.me!),
    );
    if (done && mounted) navigator.pop();
  }

  /// Whoever drives first also does so in the plan, unless somebody shared out
  /// the stints by hand.
  Future<String?> _setRole(TeamEvent e, TeamMember m, Role role) async {
    final problem = await _sync.setRole(e, m, role);
    final room = _room;
    if (problem == null && role == Role.first && room != null) {
      room.change(
        (p) => p.clock.started || p.indexOf(m.id) < 1 || !p.sharedOutByItself
            ? p
            : p.moveDriver(m.id, 0, 0),
      );
    }
    return problem;
  }

  Future<void> _member(TeamEvent e, TeamMember m) async {
    final action = await showModalBottomSheet<Future<String?> Function()>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                nameOf(m),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Driver profile'),
              onTap: () => Navigator.pop(context, () async {
                await openDriver(this.context, app, m.id, m.name);
                return null;
              }),
            ),
            const Divider(indent: 16, endIndent: 16),
            for (final role in Role.values)
              // In a normal race nobody drives first.
              if (e.kind == EventKind.endurance || role != Role.first)
                ListTile(
                  leading: Icon(
                    e.labelOf(m.role) == role.label
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                    color: Kt.slow,
                  ),
                  title: Text(role.label),
                  onTap: () =>
                      Navigator.pop(context, () => _setRole(e, m, role)),
                ),
            if (e.mine && !m.me)
              ListTile(
                leading: const Icon(Icons.person_remove_outlined),
                title: const Text('Take out of the team'),
                onTap: () =>
                    Navigator.pop(context, () => _sync.removeMember(e, m)),
              ),
          ],
        ),
      ),
    );
    if (action != null && mounted) await _do(action());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app, _sync, _sync.events]),
    builder: (context, _) {
      final e = _sync.events[widget.id];
      if (e == null) {
        return ListPage(
          app: app,
          title: 'Event',
          body: (context, padding) => ListView(
            padding: padding,
            children: const [
              Text(
                'This event was deleted, or you are no longer in its team.',
                style: Kt.label,
              ),
            ],
          ),
        );
      }
      final over = e.isOver(DateTime.now());
      return ListPage(
        app: app,
        title: e.name,
        actions: [
          GlassMenu<VoidCallback>(
            icon: Icons.more_horiz_rounded,
            tooltip: 'More',
            onSelected: (action) => action(),
            items: (_) => [
              if (e.mine)
                PopupMenuItem(
                  value: () => _push(EventEditScreen(app, event: e)),
                  child: const Text('Change event'),
                ),
              PopupMenuItem(
                value: () => _end(e),
                child: Text(e.mine ? 'Delete event' : 'Leave the team'),
              ),
            ],
          ),
        ],
        bottom: over
            ? null
            : FilledButton(
                onPressed: app.live != null ? null : () => _start(e),
                child: Text(
                  app.ready ? 'Start driving' : 'Connect the RaceBox',
                ),
              ),
        body: (context, padding) => ListView(
          padding: padding,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '${e.kind.label} at ${formatPlace(e.track, e.kart)}. '
                '${formatStart(e.at, short: true)}',
                style: Kt.label,
              ),
            ),
            const SizedBox(height: 12),
            if (e.kind == EventKind.endurance) ...[
              PitCard(app, e, _roomOf(e)),
              const SizedBox(height: 12),
            ] else if (e.qualifying != null && !over) ...[
              _Schedule(e),
              const SizedBox(height: 12),
            ],
            LiveDrives(app, builder: (context, drives, _) => _live(e, drives)),
            if (e.me?.asked case final name? when !over) ...[
              _asked(e, name),
              const SizedBox(height: 12),
            ],
            if (!over) ...[_code(e), const SizedBox(height: 12)],
            _beat(e),
            const SizedBox(height: 12),
            _team(e),
            const SizedBox(height: 12),
            if (e.results.isNotEmpty) ...[
              _results(e),
              const SizedBox(height: 12),
            ],
            if (!over) ...[
              ShareSwitch(
                value: e.me?.shares ?? false,
                bestUs: app.bestFor(e.track, e.kart),
                onChanged: _busy
                    ? null
                    : (on) => _do(_sync.setSharesLap(e, on)),
              ),
              const SizedBox(height: 14),
              _saved(e),
            ],
          ],
        ),
      );
    },
  );

  Widget _live(TeamEvent e, List<LiveDrive> all) {
    final drives = all.where((d) => d.event == e.id).toList();
    final race = e.kind == EventKind.race;
    if (drives.isEmpty && !(race && canWatchRace(e, DateTime.now()))) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              if (drives.isEmpty)
                const Text(
                  'Nobody streams yet. Positions of everyone who is linked to '
                  'the leaderboard show already.',
                  style: Kt.label,
                )
              else
                LiveLabel(
                  drives.map((d) => d.seen).reduce((a, b) => a < b ? a : b),
                ),
              if (race)
                RaceDrives(app, e, drives)
              else
                for (final d in drives) DriveRow(app, d),
            ],
          ),
        ),
      ),
    );
  }

  Widget _asked(TeamEvent e, String name) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      child: Row(
        children: [
          Expanded(child: Text('$name asks for your best lap here.')),
          const SizedBox(width: 12),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 46)),
            onPressed: _busy ? null : () => _do(_sync.setSharesLap(e, true)),
            child: const Text('Share'),
          ),
        ],
      ),
    ),
  );

  Widget _code(TeamEvent e) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Team code', style: Kt.label),
                FittedBox(
                  child: SelectableText(
                    e.code,
                    style: Kt.time(
                      34,
                      color: Kt.slow,
                    ).copyWith(letterSpacing: 3),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: () => _send(e),
            icon: const Icon(Icons.ios_share, size: 20),
            label: const Text('Send'),
          ),
        ],
      ),
    ),
  );

  Widget _beat(TeamEvent e) {
    final beat = e.beat, lap = beat?.lap;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Lap to beat', style: Kt.label),
            const SizedBox(height: 8),
            if (beat == null || lap == null)
              const Text('Nobody shares a lap here yet.')
            else
              Row(
                children: [
                  Avatar(
                    beat.name,
                    id: beat.id,
                    photo: app.sync?.picture(beat.id, beat.photo),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${nameOf(beat)}, ${formatDay(lap.at)}',
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        Text(
                          [
                            e.beatId == null
                                ? 'The fastest lap of the team'
                                : 'Everyone compares with this lap',
                            if (lap.simulated) 'simulated',
                          ].join(', '),
                          style: Kt.label,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(formatLap(lap.us), style: Kt.time(30, color: Kt.best)),
                ],
              ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => _push(BeatScreen(app, e.id)),
                child: Text(lap == null ? 'Ask for a lap' : 'Change lap'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _team(TeamEvent e) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (i, m) in e.members.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
          ListTile(
            leading: Avatar(
              m.name,
              id: m.id,
              photo: app.sync?.picture(m.id, m.photo),
            ),
            title: Text(nameOf(m)),
            subtitle: Text(
              m.id == e.captain
                  ? 'Captain, ${e.labelOf(m.role).toLowerCase()}'
                  : e.labelOf(m.role),
            ),
            trailing: m.lap == null
                ? null
                : Text(
                    formatLap(m.lap!.us),
                    style: Kt.time(
                      25,
                      color: m.id == e.beat?.id ? Kt.best : Kt.text,
                    ),
                  ),
            onTap: _busy ? null : () => _member(e, m),
          ),
        ],
      ],
    ),
  );

  Widget _results(TeamEvent e) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
          child: Text(
            'Driven so far, ${count(e.laps, 'lap', 'laps')}',
            style: Kt.label,
          ),
        ),
        for (final r in e.results)
          ListTile(
            title: Text(r.driver),
            subtitle: Text(
              [
                if (r.qualifying) 'Qualifying',
                formatClock(r.at),
                count(r.laps, 'lap', 'laps'),
              ].join(', '),
            ),
            trailing: Text(
              formatLap(r.bestUs),
              style: Kt.time(
                25,
                color: r.bestUs != null && r.bestUs == e.bestUs
                    ? Kt.best
                    : Kt.text,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _saved(TeamEvent e) {
    final beat = e.beat;
    final here = beat == null || _sync.events.hasLap(e, beat);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Icon(
            here ? Icons.download_done_rounded : Icons.downloading_rounded,
            color: here ? Kt.good : Kt.slow,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              here
                  ? 'Saved on this phone, so it also works without internet.'
                  : 'The lap to beat is not on this phone yet. It comes with '
                        'the next connection.',
              style: Kt.label,
            ),
          ),
        ],
      ),
    );
  }
}

/// The qualifying and the race of a normal event.
class _Schedule extends StatefulWidget {
  const _Schedule(this.event);

  final TeamEvent event;

  @override
  State<_Schedule> createState() => _ScheduleState();
}

class _ScheduleState extends State<_Schedule> {
  late final Timer _timer = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: SizedBox(
        width: double.infinity,
        child: Before(widget.event, DateTime.now()),
      ),
    ),
  );
}
