import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/venues.dart';
import '../leaderboard/leaderboard.dart';
import 'pages.dart';
import 'profile_screen.dart' show count;
import 'theme.dart';

/// "Heat 12, 4:05 left".
String formatHeat(Leaderboard board) => [
  if (board.title.isNotEmpty) board.title,
  if (board.over) 'finished',
  if (board.secondsLeft case final s? when s > 0)
    '${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')} left',
].join(', ');

/// A driver on the leaderboard, who may only have a kart number.
String nameOfRow(BoardRow r) => r.name.isEmpty ? 'kart ${r.kart}' : r.name;

/// The leaderboard of the track's own timing system, with the user's row.
class LeaderboardScreen extends StatelessWidget {
  const LeaderboardScreen(this.app, this.venue, {super.key});

  final AppController app;
  final Venue venue;

  /// Asks first, because a tap in passing would follow a stranger.
  Future<void> _choose(BuildContext context, BoardRow row) async {
    final personal = isPersonal(row.name);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Are you ${nameOfRow(row)}?'),
        content: Text(
          personal
              ? 'The app remembers this name for ${venue.name}. You can remove '
                    'it again on this page.'
              : 'This counts for this heat only.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Yes, this is me'),
          ),
        ],
      ),
    );
    if (!(yes ?? false)) return;
    app.boardAt(venue).choose(row);
    if (personal) await app.setBoardName(venue, row.name);
  }

  Future<void> _notMe(BoardRow row) async {
    app.boardAt(venue).notMe(row);
    final name = app.boardName(venue);
    if (name != null && findMe([row], name: name) != null) {
      await app.setBoardName(venue, null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final follower = app.boardAt(venue);
    return ListPage(
      app: app,
      title: 'Live timing',
      body: (context, padding) => ListenableBuilder(
        listenable: Listenable.merge([app, follower, app.sync?.friends]),
        builder: (context, _) => RefreshIndicator(
          onRefresh: follower.load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: padding,
            children: _content(context),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context) {
    final follower = app.boardAt(venue);
    final board = follower.board, rows = board?.rows ?? const <BoardRow>[];
    final me = app.meAt(venue);
    return [
      Text(venue.name, style: Theme.of(context).textTheme.titleMedium),
      if (board != null && rows.isNotEmpty)
        Text(
          formatHeat(board),
          style: Kt.label.copyWith(fontFeatures: Kt.digits),
        ),
      const SizedBox(height: 12),
      if (follower.problem case final problem?) ...[
        Text(problem, style: const TextStyle(color: Kt.losing)),
        const SizedBox(height: 12),
      ],
      if (board == null && follower.problem == null)
        const Center(child: CircularProgressIndicator())
      else if (board != null && rows.isEmpty)
        const Text(
          'Nobody is on the track at the moment. The leaderboard appears here '
          'as soon as a race starts.',
          style: Kt.label,
        )
      else if (rows.isNotEmpty) ...[
        if (me case (final row, final how)) ...[
          Row(
            children: [
              Expanded(
                child: Text(switch (how) {
                  BoardMatch.chosen => 'This is you:',
                  BoardMatch.lapTime =>
                    'Found you by your best lap, '
                        '${formatLap(app.recentBestAt(venue, DateTime.now()))} '
                        'on the RaceBox:',
                  BoardMatch.name => 'Found you by name:',
                  BoardMatch.serverName => 'Found you by your server name:',
                }, style: Kt.label),
              ),
              TextButton(
                onPressed: () => _notMe(row),
                child: const Text('Not me'),
              ),
            ],
          ),
          _row(context, row, true),
          const SizedBox(height: 12),
        ] else ...[
          const Text(
            'Are you driving? Tap your name to follow your place.',
            style: Kt.label,
          ),
          const SizedBox(height: 8),
        ],
        for (final r in rows) _row(context, r, identical(r, me?.$1)),
      ],
      const SizedBox(height: 12),
      _options(),
    ];
  }

  Widget _options() {
    final name = app.boardName(venue), server = app.sync?.friends.myName;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            title: const Text('Your name here'),
            subtitle: Text(name ?? 'Not set. Tap your row while you drive.'),
            trailing: name == null
                ? null
                : TextButton(
                    onPressed: () => app.setBoardName(venue, null),
                    child: const Text('Remove'),
                  ),
          ),
          SwitchListTile(
            title: const Text('Look for my server name'),
            subtitle: Text(
              server == null
                  ? 'This needs an account. See Settings > Account and sync.'
                  : '"$server" also finds a longer name that starts like it.',
            ),
            value: app.boardByServerName && server != null,
            onChanged: server == null ? null : app.setBoardByServerName,
          ),
          SwitchListTile(
            title: const Text('Show my position while driving'),
            subtitle: const Text('As a line in every live dashboard.'),
            value: app.liveBoard,
            onChanged: app.setLiveBoard,
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, BoardRow r, bool mine) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      clipBehavior: Clip.antiAlias,
      color: mine ? Kt.best.withValues(alpha: 0.28) : null,
      child: ListTile(
        leading: Text('${r.position ?? '–'}', style: Kt.time(28)),
        title: Text(nameOfRow(r), maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if (r.kart.isNotEmpty) 'kart ${r.kart}',
            if (r.laps case final laps?) count(laps, 'lap', 'laps'),
            if (r.gone)
              'finished'
            else if (r.lastUs != null)
              'last ${formatLap(r.lastUs)}',
          ].join(', '),
          style: const TextStyle(fontFeatures: Kt.digits),
        ),
        trailing: Text(
          formatLap(r.bestUs),
          style: Kt.time(25, color: mine ? Kt.best : Kt.text),
        ),
        onTap: mine ? null : () => _choose(context, r),
      ),
    ),
  );
}
