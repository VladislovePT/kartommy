import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_controller.dart';
import '../competition/race_watch.dart';
import '../competition/team_event.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../core/venues.dart';
import '../leaderboard/leaderboard.dart';
import '../live/live_watcher.dart';
import 'event_screen.dart';
import 'glass.dart';
import 'leaderboard_screen.dart';
import 'link_screen.dart';
import 'live_drives.dart';
import 'live_now.dart';
import 'pages.dart';
import 'theme.dart';
import 'track_map.dart';
import 'watch_screen.dart';

/// Whether there is something to watch without anyone streaming: the track's
/// own leaderboard, on the day.
bool canWatchRace(TeamEvent e, DateTime now) =>
    AppController.boardVenue(e.track) != null &&
    now.isAfter(e.at.subtract(const Duration(hours: 3))) &&
    !e.isOver(now);

/// Easy to tell apart on the photo, and all light enough for black letters.
const _colors = [
  Color(0xFF52C4FF),
  Color(0xFFFF9640),
  Color(0xFFB9F24B),
  Color(0xFFFF7DBE),
  Color(0xFFF4F6F8),
  Color(0xFF2FE3C2),
  Color(0xFFFFE066),
  Color(0xFFB9A2FF),
];

Color colorOf(RaceDriver driver) => _colors[driver.slot % _colors.length];

/// Everyone who streams in a normal race on one map, with their positions when
/// the track has a leaderboard.
class RaceScreen extends StatefulWidget {
  const RaceScreen(this.app, this.eventId, {super.key, this.drives = const []});

  final AppController app;
  final String eventId;

  /// Those that are known already.
  final List<LiveDrive> drives;

  @override
  State<RaceScreen> createState() => _RaceScreenState();
}

class _RaceScreenState extends State<RaceScreen>
    with SingleTickerProviderStateMixin {
  late final _race = RaceWatch((client) => widget.app.sync?.serverVia(client))
    ..update(widget.drives);
  final _map = MapController();
  late final Ticker _ticker = createTicker(_tick);
  late final AppLifecycleListener _lifecycle;

  /// Changes with every picture, and about eight times a second.
  final _frame = ValueNotifier(0), _slow = ValueNotifier(0);
  Duration _slowAt = Duration.zero;
  Timer? _refresh;

  /// Another page is on top.
  bool _away = false;

  /// From the last slow tick.
  List<RaceEntry> _entries = const [];

  /// The names on the map. Kept, because laying out text for every picture
  /// would be slow.
  final Map<RaceDriver, (String, Widget)> _names = {};

  EdgeInsets _covered = EdgeInsets.zero;

  /// What the map was last moved to, on a track without a drawn layout.
  LatLngBounds? _fitted;

  AppController get app => widget.app;
  TeamEvent? get _event => app.sync?.events[widget.eventId];
  late final Venue? _venue = AppController.boardVenue(_event?.track);

  @override
  void initState() {
    super.initState();
    _ticker.start();
    unawaited(app.sync?.refreshEvents());
    // Someone may link a name on another phone.
    _refresh = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!_away) app.sync?.refreshEvents();
    });
    _lifecycle = AppLifecycleListener(
      onHide: _race.pause,
      onShow: () {
        if (!_away) _race.resume();
      },
    );
    WakelockPlus.enable().catchError((Object _) {});
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _lifecycle.dispose();
    _ticker.dispose();
    _race.dispose();
    _map.dispose();
    _frame.dispose();
    _slow.dispose();
    WakelockPlus.disable().catchError((Object _) {});
    super.dispose();
  }

  void _tick(Duration elapsed) {
    _frame.value++;
    if ((elapsed - _slowAt).inMilliseconds < 120) return;
    _slowAt = elapsed;
    _race.align();
    _slow.value++;
    _keepInView();
  }

  /// Shows everything that was driven, on a road or a track that is not built
  /// in. The user can still zoom in.
  void _keepInView() {
    if (_outline.isNotEmpty) return;
    final shown = [
      for (final d in _race.drivers)
        if (_onMap(d)) ?d.watcher.kart,
    ];
    final fitted = _fitted;
    if (shown.isEmpty ||
        fitted != null &&
            shown.every(
              (k) => fitted.contains(LatLng(k.latitude, k.longitude)),
            )) {
      return;
    }
    final all = [
      if (fitted != null) ...[fitted.northWest, fitted.southEast],
      for (final d in _race.drivers)
        if (_onMap(d))
          for (final p in d.watcher.points) LatLng(p.latitude, p.longitude),
    ];
    try {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: all,
          padding: TrackMap.padding(_covered, 40),
          maxZoom: 18,
        ),
      );
      _fitted = LatLngBounds.fromPoints(all);
    } catch (_) {
      // The map is not there yet.
    }
  }

  static bool _onMap(RaceDriver d) => !d.hidden && !d.watcher.ended;

  late final List<LatLng> _outline = switch (_event?.track.finish) {
    final finish? => [
      for (final (lat, lon)
          in venueAt(finish.latitude, finish.longitude)?.outline ??
              const <(double, double)>[])
        LatLng(lat, lon),
    ],
    null => const [],
  };

  Future<void> _open(Widget page) async {
    _away = true;
    _race.pause();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    _away = false;
    if (mounted) _race.resume();
  }

  void _watch(RaceDriver d) => _open(WatchScreen(app, d.drive));

  void _link() => _open(LinkScreen(app, widget.eventId, _race));

  @override
  Widget build(BuildContext context) => LiveDrives(
    app,
    onDrives: (all) =>
        _race.update(all.where((d) => d.event == widget.eventId)),
    builder: (context, _, problem) => ListenableBuilder(
      listenable: Listenable.merge([
        _race,
        app.sync?.events,
        if (_venue case final venue?) app.boardAt(venue),
      ]),
      builder: (context, _) {
        final event = _event, finish = event?.track.finish;
        return MapPage(
          bar: TopBar(
            title: event?.name ?? 'Race',
            actions: [
              if (_venue != null && event != null)
                GlassIconButton(
                  tooltip: 'Names on the leaderboard',
                  onPressed: _link,
                  icon: Icons.link_rounded,
                ),
              if (event != null)
                GlassIconButton(
                  tooltip: 'Team',
                  onPressed: () => _open(EventScreen(app, event.id)),
                  icon: Icons.people_outline_rounded,
                ),
            ],
          ),
          map: (context, covered) {
            _covered = covered;
            return TrackMap(
              controller: _map,
              center: finish == null
                  ? const LatLng(0, 0)
                  : LatLng(finish.latitude, finish.longitude),
              fit: _outline,
              finish: finish,
              insets: covered,
              overlays: [
                if (_outline.isNotEmpty) TrackOutline(_outline),
                ListenableBuilder(
                  listenable: _frame,
                  builder: (context, _) => _karts(context),
                ),
              ],
            );
          },
          children: [
            ListenableBuilder(
              listenable: _slow,
              builder: (context, _) => _list(context, problem),
            ),
          ],
        );
      },
    ),
  );

  /// Whoever is in front is drawn last, so on top.
  Widget _karts(BuildContext context) {
    final style = MapStyleScope.of(context);
    final size = style.kartSize * 2.2;
    final turned = MapCamera.of(context).rotation;
    return MarkerLayer(
      markers: [
        for (final e in _entries.reversed)
          if (e.driver case final d? when _onMap(d))
            if (d.watcher.kart case final kart?)
              Marker(
                point: LatLng(kart.latitude, kart.longitude),
                width: 130,
                height: size + 52,
                rotate: true,
                child: Column(
                  children: [
                    SizedBox(height: 26, child: _nameOnMap(e, d)),
                    SizedBox.square(
                      dimension: size,
                      child: kart.speed >= Sample.minHeadingSpeed
                          ? KartArrow(
                              heading: kart.heading + turned,
                              color: d.watcher.live ? colorOf(d) : Kt.muted,
                            )
                          : Icon(
                              Icons.circle,
                              size: size * 0.6,
                              color: d.watcher.live ? colorOf(d) : Kt.muted,
                            ),
                    ),
                  ],
                ),
              ),
      ],
    );
  }

  Widget _nameOnMap(RaceEntry e, RaceDriver d) {
    final position = e.position;
    final text = position == null ? d.name : '$position  ${d.name}';
    final live = d.watcher.live;
    final key = '$text $live';
    if (_names[d] case (final old, final widget) when old == key) return widget;
    final widget = Center(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: live ? colorOf(d) : Kt.muted,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
              color: Colors.black,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
    _names[d] = (key, widget);
    return widget;
  }

  Widget _list(BuildContext context, String? problem) {
    final event = _event, venue = _venue;
    final follower = venue == null ? null : app.boardAt(venue);
    final board = follower?.board;
    final entries = _entries = raceEntries(event, _race.drivers, board);
    int? best;
    for (final e in entries) {
      final us = e.bestUs;
      if (us != null && (best == null || us < best)) best = us;
    }
    final shown = _race.drivers.where((d) => !d.hidden);
    final offline =
        shown.isNotEmpty && shown.every((d) => !d.watcher.reachable);
    final trouble = offline ? 'No connection on this phone' : problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (trouble != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(trouble, style: Kt.label.copyWith(color: Kt.danger)),
          ),
        Text(
          venue == null
              ? 'By best lap'
              : '${venue.timing!.owner}: ${switch (board) {
                  _ when follower!.problem != null => 'no connection',
                  null => 'loading',
                  _ when board.rows.isEmpty => 'nobody on the track',
                  _ => formatHeat(board),
                }}',
          style: Kt.label.copyWith(fontFeatures: Kt.digits),
        ),
        const SizedBox(height: 6),
        if (entries.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'Nobody streams right now. Drivers appear here once they press '
              '"Start driving" in the event.',
            ),
          ),
        for (final (i, e) in entries.indexed) ...[
          if (i > 0) const Divider(height: 1),
          _row(e, best),
        ],
        if (board != null &&
            board.rows.isNotEmpty &&
            entries.any(_needsLink)) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _link,
              icon: const Icon(Icons.link_rounded),
              label: const Text('Link names to show positions'),
            ),
          ),
        ],
      ],
    );
  }

  /// Streams, but is nobody on the leaderboard yet. A driver with a real name
  /// there is perhaps just not in this heat.
  static bool _needsLink(RaceEntry e) {
    final link = e.member?.board;
    return e.driver != null &&
        !e.driver!.watcher.ended &&
        e.member != null &&
        e.row == null &&
        (link == null || !isPersonal(link.name));
  }

  Widget _row(RaceEntry e, int? best) {
    final d = e.driver;
    final hidden = d?.hidden ?? false;
    final me = e.member?.me ?? false;
    final (text, color) = _facts(e);
    final us = e.bestUs;
    return InkWell(
      onTap: d == null ? null : () => _watch(d),
      child: Opacity(
        opacity: hidden ? 0.5 : 1,
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${e.position ?? '–'}',
                  textScaler: TextScaler.noScaling,
                  style: Kt.time(28),
                ),
              ),
            ),
            Container(
              width: 6,
              height: 34,
              margin: const EdgeInsets.only(right: 12),
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: d == null ? Kt.cardLine : colorOf(d),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      me ? 'You' : d?.name ?? e.member!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Kt.label.copyWith(
                        color: color,
                        fontFeatures: Kt.digits,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatLap(us),
              style: Kt.time(
                25,
                color: us != null && us == best ? Kt.best : Kt.text,
              ),
            ),
            SizedBox(
              width: 48,
              child: d == null || d.watcher.ended
                  ? null
                  : IconButton(
                      tooltip: hidden
                          ? 'Show ${d.name} on the map'
                          : 'Hide ${d.name} from the map',
                      onPressed: () => _race.setHidden(d, !hidden),
                      icon: Icon(
                        hidden
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: Kt.muted,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// The line below the name.
  static (String, Color) _facts(RaceEntry e) {
    final w = e.driver?.watcher;
    if (e.driver?.hidden ?? false) return ('Hidden', Kt.muted);
    if (e.row?.gone ?? false) return ('Finished', Kt.muted);
    final last = e.lastUs;
    final lap = last == null ? null : 'Last ${formatLap(last)}';
    if (w == null) return (lap ?? 'Not on the map', Kt.muted);
    if (w.ended) return ('Stopped driving', Kt.muted);
    if (w.live) return (lap ?? 'First lap', Kt.muted);
    if (w.quiet) return ('No GPS from the kart', Kt.slow);
    final seen = w.seen;
    return (
      seen == null ? 'Connecting…' : 'Last seen ${formatAgo(seen)} ago',
      Kt.slow,
    );
  }
}
