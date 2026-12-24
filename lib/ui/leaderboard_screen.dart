import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/venues.dart';
import '../leaderboard/leaderboard.dart';
import '../leaderboard/racefacer.dart';
import 'pages.dart';
import 'profile_screen.dart' show count;
import 'theme.dart';

/// The leaderboard of the track's own timing system, with the user's row.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen(this.app, this.venue, {super.key, this.fetch});

  final AppController app;
  final Venue venue;

  /// Only given in tests.
  final Future<Leaderboard> Function()? fetch;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  static const _every = Duration(seconds: 5);

  late final _fetch = widget.fetch ?? Racefacer(widget.venue.racefacer!).fetch;
  late final AppLifecycleListener _lifecycle;
  Timer? _next;
  bool _busy = false, _visible = true;
  Leaderboard? _board;
  String? _problem;
  String? _chosenId;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _visible = false;
        _next?.cancel();
      },
      onShow: () {
        _visible = true;
        _load();
      },
    );
    _load();
  }

  @override
  void dispose() {
    _next?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    _next?.cancel();
    Leaderboard? board;
    String? problem;
    try {
      board = await _fetch();
    } on FormatException {
      problem = 'The track\'s live timing sent something unexpected.';
    } on Object catch (e) {
      if (e is! IOException && e is! TimeoutException) rethrow;
      problem = 'No connection to the track\'s live timing.';
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    setState(() {
      _board = board ?? _board;
      _problem = problem;
    });
    if (_visible) _next = Timer(_every, _load);
  }

  Future<void> _choose(BoardRow row) async {
    setState(() => _chosenId = row.id);
    if (isPersonal(row.name)) {
      await widget.app.setBoardName(widget.venue, row.name);
    }
  }

  static String _left(int seconds) =>
      '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')} left';

  @override
  Widget build(BuildContext context) => ListPage(
    app: widget.app,
    title: 'Live timing',
    body: (context, padding) => ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: padding,
          children: _content(),
        ),
      ),
    ),
  );

  List<Widget> _content() {
    final board = _board, rows = board?.rows ?? const <BoardRow>[];
    final best = widget.app.recentBestAt(widget.venue, DateTime.now());
    final name = widget.app.boardName(widget.venue);
    final me = findMe(rows, chosenId: _chosenId, bestUs: best, name: name);
    return [
      Text(widget.venue.name, style: Theme.of(context).textTheme.titleMedium),
      if (board != null && rows.isNotEmpty)
        Text(
          [
            if (board.title.isNotEmpty) board.title,
            if (board.secondsLeft case final s? when s > 0) _left(s),
          ].join(', '),
          style: Kt.label.copyWith(fontFeatures: Kt.digits),
        ),
      const SizedBox(height: 12),
      if (_problem case final problem?) ...[
        Text(problem, style: const TextStyle(color: Kt.losing)),
        const SizedBox(height: 12),
      ],
      if (board == null && _problem == null)
        const Center(child: CircularProgressIndicator())
      else if (board != null && rows.isEmpty)
        const Text(
          'Nobody is on the track at the moment. The leaderboard appears here '
          'as soon as a race starts.',
          style: Kt.label,
        )
      else if (rows.isNotEmpty) ...[
        Text(switch (me?.$2) {
          BoardMatch.chosen => 'This is you:',
          BoardMatch.lapTime =>
            'Found you by your best lap, ${formatLap(best)} on the RaceBox:',
          BoardMatch.name => 'Found you by name:',
          null => 'Tap your name, so that the app knows you next time.',
        }, style: Kt.label),
        const SizedBox(height: 8),
        if (me != null) ...[_row(me.$1, true), const SizedBox(height: 12)],
        for (final r in rows) _row(r, identical(r, me?.$1)),
      ],
    ];
  }

  Widget _row(BoardRow r, bool mine) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      clipBehavior: Clip.antiAlias,
      color: mine ? Kt.best.withValues(alpha: 0.28) : null,
      child: ListTile(
        leading: Text('${r.position ?? '–'}', style: Kt.time(28)),
        title: Text(
          r.name.isEmpty ? 'Kart ${r.kart}' : r.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            if (r.kart.isNotEmpty) 'kart ${r.kart}',
            if (r.laps case final laps?) count(laps, 'lap', 'laps'),
            if (r.lastUs != null) 'last ${formatLap(r.lastUs)}',
          ].join(', '),
          style: const TextStyle(fontFeatures: Kt.digits),
        ),
        trailing: Text(
          formatLap(r.bestUs),
          style: Kt.time(25, color: mine ? Kt.best : Kt.text),
        ),
        onTap: () => _choose(r),
      ),
    ),
  );
}
