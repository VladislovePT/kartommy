import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../competition/race_watch.dart';
import '../competition/team_event.dart';
import '../core/lap_timer.dart';
import '../core/venues.dart';
import '../leaderboard/leaderboard.dart';
import 'event_parts.dart';
import 'leaderboard_screen.dart';
import 'pages.dart';
import 'theme.dart';

/// Says who each member of the team is on the track's own leaderboard. The app
/// only makes suggestions: a stranger must never get linked by itself.
class LinkScreen extends StatefulWidget {
  const LinkScreen(this.app, this.eventId, this.race, {super.key});

  final AppController app;
  final String eventId;

  /// Knows the best laps of those who stream.
  final RaceWatch race;

  @override
  State<LinkScreen> createState() => _LinkScreenState();
}

class _LinkScreenState extends State<LinkScreen> {
  bool _busy = false;

  AppController get app => widget.app;
  TeamEvent? get _event => app.sync?.events[widget.eventId];

  /// The row that is probably [m]'s, and why.
  (BoardRow, String)? _suggestion(
    TeamEvent e,
    TeamMember m,
    List<BoardRow> free,
  ) {
    final driver = widget.race.drivers
        .where((d) => d.memberIn(e)?.id == m.id)
        .firstOrNull;
    final best = LapTimer.bestOf(driver?.watcher.laps ?? const []);
    return switch (findMe(free, bestUs: best?.durationUs, serverName: m.name)) {
      (final row, BoardMatch.lapTime) => (row, 'Same best lap as the RaceBox'),
      (final row, _) => (row, 'Similar name'),
      null => null,
    };
  }

  Future<void> _choose(TeamEvent e, TeamMember m, Venue venue) async {
    final rows = app.boardAt(venue).board?.rows ?? const <BoardRow>[];
    // Nobody can be two members.
    final taken = {
      for (final o in e.members)
        if (o.id != m.id) ?o.board?.find(rows)?.id,
    };
    final free = [
      for (final r in rows)
        if (!taken.contains(r.id)) r,
    ];
    final guess = _suggestion(e, m, free);
    final now = m.board?.find(rows);
    final row = await showModalBottomSheet<(BoardRow?,)>(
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
                m.me ? 'Which one are you?' : 'Which one is ${m.name}?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (m.board != null)
              ListTile(
                leading: const Icon(Icons.link_off_rounded),
                title: const Text('Remove the link'),
                onTap: () => Navigator.pop(context, (null,)),
              ),
            if (free.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  'The names appear here once the heat starts.',
                  style: Kt.label,
                ),
              ),
            for (final r in [
              ?guess?.$1,
              for (final r in free)
                if (r.id != guess?.$1.id) r,
            ])
              ListTile(
                leading: SizedBox(
                  width: 34,
                  child: Text('${r.position ?? '–'}', style: Kt.time(28)),
                ),
                title: Text(nameOfRow(r)),
                subtitle: Text(
                  [
                    if (r.id == guess?.$1.id) guess!.$2,
                    if (r.kart.isNotEmpty) 'kart ${r.kart}',
                    if (r.id == now?.id) 'linked now',
                  ].join(', '),
                  style: r.id == guess?.$1.id
                      ? const TextStyle(color: Kt.slow)
                      : null,
                ),
                trailing: Text(formatLap(r.bestUs), style: Kt.time(24)),
                onTap: () => Navigator.pop(context, (r,)),
              ),
          ],
        ),
      ),
    );
    if (row == null || !mounted) return;
    final chosen = row.$1;
    if (chosen != null && !await _sure(m, chosen)) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    if (m.me) {
      // Also for the user's own dashboards and the next race here.
      if (chosen != null) app.boardAt(venue).choose(chosen);
      await app.setBoardName(
        venue,
        chosen != null && isPersonal(chosen.name) ? chosen.name : null,
      );
    }
    final problem = await app.sync!.linkBoard(
      e,
      m,
      chosen == null ? null : BoardLink.to(chosen),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) say(messenger, problem);
  }

  /// Asks, because a tap in passing would follow a stranger.
  Future<bool> _sure(TeamMember m, BoardRow row) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            m.me
                ? 'Are you ${nameOfRow(row)}?'
                : 'Is ${m.name} ${nameOfRow(row)}?',
          ),
          content: Text(
            isPersonal(row.name)
                ? 'The whole team sees the position, also in later heats of '
                      'this event.'
                : 'The whole team sees the position, for this heat only: '
                      'someone else can have this kart in the next one.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Yes, link'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final venue = AppController.boardVenue(_event?.track);
    return ListPage(
      app: app,
      title: 'Names',
      body: (context, padding) => ListenableBuilder(
        listenable: Listenable.merge([
          app.sync?.events,
          if (venue != null) app.boardAt(venue),
        ]),
        builder: (context, _) {
          final e = _event;
          return ListView(
            padding: padding,
            children: [
              if (e != null && venue != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                  child: Text(
                    'Tell the app who everyone is on the leaderboard of '
                    '${venue.timing!.owner}, and the race shows their '
                    'positions. This also works for friends without a RaceBox.',
                    style: Kt.label,
                  ),
                ),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final (i, m) in e.members.indexed) ...[
                        if (i > 0)
                          const Divider(height: 1, indent: 16, endIndent: 16),
                        _member(e, m, venue),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _member(TeamEvent e, TeamMember m, Venue venue) {
    final board = app.boardAt(venue).board, link = m.board;
    final row = link?.find(board?.rows ?? const []);
    return ListTile(
      leading: Avatar(
        m.name,
        id: m.id,
        photo: app.sync?.picture(m.id, m.photo),
      ),
      title: Text(nameOf(m)),
      subtitle: Text(
        row != null
            ? nameOfRow(row)
            : link != null && isPersonal(link.name)
            ? '${link.name}, not in this heat'
            : 'Not linked',
      ),
      trailing: row == null
          ? const Icon(Icons.chevron_right)
          : Text('P${placeOf(board!, row).position}', style: Kt.time(25)),
      onTap: _busy ? null : () => _choose(e, m, venue),
    );
  }
}
