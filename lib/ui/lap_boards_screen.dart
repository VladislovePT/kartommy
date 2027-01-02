import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/kart.dart';
import '../core/lap_timer.dart';
import '../core/track.dart';
import '../core/weather.dart';
import '../sync/lap_boards.dart';
import 'driver_profile_screen.dart';
import 'event_parts.dart';
import 'kart_picker.dart';
import 'lap_map_screen.dart';
import 'pages.dart';
import 'theme.dart';
import 'weather_picker.dart';

/// The fastest published laps of a track, for each kind of kart and weather.
class LapBoardsScreen extends StatefulWidget {
  const LapBoardsScreen(this.app, this.track, {super.key});

  final AppController app;

  /// One layout, in one direction.
  final Track track;

  @override
  State<LapBoardsScreen> createState() => _LapBoardsScreenState();
}

class _LapBoardsScreenState extends State<LapBoardsScreen> {
  AppController get app => widget.app;
  Track get track => widget.track;

  bool _loading = true;
  String? _problem;

  /// Chosen by the user. Until then the first board that has laps is shown.
  String? _kart;
  Weather? _weather;

  /// The lap being fetched to compare with.
  String? _fetching;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final problem = await app.sync!.refreshBoards(track.id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _problem = problem;
    });
  }

  Future<void> _chooseKart(List<String> karts, String? current) async {
    final chosen = await pickKart(context, karts, current);
    if (chosen != null && mounted) setState(() => _kart = chosen);
  }

  Future<void> _compare(LapBoard board, BoardLap lap) async {
    if (_fetching != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final mine = app.myBestSession(track, board.kart);
    if (mine == null) {
      return say(
        messenger,
        'Drive here with ${board.kart} first, to compare your best lap.',
      );
    }
    setState(() => _fetching = lap.key);
    var problem = await app.sync!.downloadLap(track.id, lap);
    final other = problem != null
        ? null
        : await app.sync!.boards.read(lap, track);
    final samples = other == null ? null : await app.store.loadSamples(mine.id);
    if (!mounted) return;
    setState(() => _fetching = null);
    final timer = samples == null ? null : LapTimer.replay(track, samples);
    if (other == null) {
      problem ??=
          'This lap was timed with other lines, so it cannot be compared.';
    } else if (timer?.best == null) {
      problem = 'Your session has no full laps over the start line.';
    }
    if (problem != null) return say(messenger, problem);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => LapMapScreen(
          app: app,
          timer: timer!,
          samples: samples!,
          lapNumber: timer.best!.number,
          other: OtherLaps(lap.name, other!.$1, other.$2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      app,
      app.sync,
      app.sync!.boards,
      app.sync!.friends,
    ]),
    builder: (context, _) {
      final boards = app.sync!.boards.of(track.id) ?? const <LapBoard>[];
      final karts = app.kartsAt(track);
      for (final b in boards) {
        if (!karts.any((k) => sameKart(k, b.kart))) karts.add(b.kart);
      }
      final first =
          boards.where((b) => sameKart(b.kart, app.selectedKart)).firstOrNull ??
          boards.firstOrNull;
      final kart = _kart ?? first?.kart ?? karts.firstOrNull;
      final weather =
          _weather ??
          (boards.any(
                (b) => sameKart(b.kart, kart) && b.weather == Weather.clear,
              )
              ? Weather.clear
              : first?.weather ?? Weather.clear);
      final board = boards
          .where((b) => sameKart(b.kart, kart) && b.weather == weather)
          .firstOrNull;
      return ListPage(
        app: app,
        title: 'Fastest laps',
        body: (context, padding) => RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: padding,
            children: [
              Text(track.name, style: Kt.label),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.sports_motorsports,
                        color: kart == null ? Kt.muted : Kt.good,
                      ),
                      title: Text(kart ?? 'Choose the kart'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _chooseKart(karts, kart),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    WeatherTile(
                      weather,
                      onChanged: (w) => setState(() => _weather = w),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (_problem case final problem?) ...[
                Text(problem, style: const TextStyle(color: Kt.losing)),
                const SizedBox(height: 12),
              ],
              if (board != null && board.laps.isNotEmpty)
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final (i, l) in board.laps.indexed)
                        _lap(board, l, i),
                    ],
                  ),
                )
              else if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_problem == null)
                const Text('No laps yet.', style: Kt.label),
              const SizedBox(height: 14),
              const Text(
                'To add your laps, open a session and turn on "Leaderboard". '
                'Tap a lap to compare it with your best one, or a picture to see '
                'who drove it.',
                style: Kt.label,
              ),
            ],
          ),
        ),
      );
    },
  );

  /// The picture, which opens the profile.
  Widget _driver(BoardLap lap) {
    final avatar = Avatar(
      lap.name,
      // Someone else who drove gets a colour of their own.
      id: lap.profile || lap.mine ? lap.person : lap.name,
      size: 36,
      photo: lap.profile ? app.sync?.picture(lap.person, lap.photo) : null,
    );
    return lap.profile
        ? IconButton(
            tooltip: 'Profile of ${lap.name}',
            padding: const EdgeInsets.all(4),
            onPressed: () => openDriver(context, app, lap.person, lap.name),
            icon: avatar,
          )
        : SizedBox.square(dimension: 48, child: Center(child: avatar));
  }

  Widget _lap(LapBoard board, BoardLap lap, int i) => ListTile(
    contentPadding: const EdgeInsets.only(left: 8, right: 16),
    horizontalTitleGap: 8,
    leading: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 30,
          child: Text(
            '${i + 1}',
            textAlign: TextAlign.center,
            style: Kt.time(24, color: i == 0 ? Kt.best : Kt.muted),
          ),
        ),
        _driver(lap),
      ],
    ),
    title: Text(
      lap.mine ? '${lap.name} (you)' : lap.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: lap.mine ? Kt.slow : Kt.text),
    ),
    subtitle: Text(
      [
        formatDay(lap.at),
        if (i > 0) formatDelta(lap.us - board.laps.first.us),
      ].join(', '),
      style: const TextStyle(fontFeatures: Kt.digits),
    ),
    trailing: _fetching == lap.key
        ? const SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 3),
          )
        : Text(
            formatLap(lap.us),
            style: Kt.time(27, color: i == 0 ? Kt.best : Kt.text),
          ),
    onTap: () => _compare(board, lap),
  );
}
