import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../core/venues.dart';
import '../live/live_watcher.dart';
import 'live_now.dart';
import 'pages.dart';
import 'plain_dashboard.dart';
import 'theme.dart';
import 'track_map.dart';

/// Someone else's drive while it goes on: the kart on the map, speed and laps.
class WatchScreen extends StatefulWidget {
  const WatchScreen(this.app, this.drive, {super.key});

  final AppController app;
  final LiveDrive drive;

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen>
    with SingleTickerProviderStateMixin {
  late final _watcher = LiveWatcher(
    (client) => widget.app.sync?.serverVia(client),
    widget.drive.id,
    info: widget.drive.info,
  );
  final _map = MapController();
  late final Ticker _ticker = createTicker(_tick);
  late final AppLifecycleListener _lifecycle;

  /// Changes with every picture, and about eight times a second.
  final _frame = ValueNotifier(0), _slow = ValueNotifier(0);
  Duration _slowAt = Duration.zero;

  /// The parts of the map that something else covers.
  EdgeInsets _covered = EdgeInsets.zero;

  @override
  void initState() {
    super.initState();
    _ticker.start();
    _lifecycle = AppLifecycleListener(onResume: _watcher.refresh);
    WakelockPlus.enable().catchError((Object _) {});
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _ticker.dispose();
    _watcher.dispose();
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
    _slow.value++;
    _follow();
  }

  /// Moves the map when the kart leaves the part that can be seen, such as on a
  /// road or a track that is not built in.
  void _follow() {
    final kart = _watcher.kart;
    if (kart == null) return;
    final MapCamera camera;
    try {
      camera = _map.camera;
    } catch (_) {
      // The map is not there yet.
      return;
    }
    final free = _covered.deflateRect(Offset.zero & camera.nonRotatedSize);
    if (free.width < 80 || free.height < 80) return;
    final at = LatLng(kart.latitude, kart.longitude);
    if (free.deflate(24).contains(camera.latLngToScreenOffset(at))) return;
    _map.move(
      at,
      camera.zoom,
      offset: free.center - (Offset.zero & camera.nonRotatedSize).center,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _watcher,
    builder: (context, _) {
      final track = _watcher.info.track;
      final finish = track?.finish;
      final venue = finish == null
          ? null
          : venueAt(finish.latitude, finish.longitude);
      final outline = [
        for (final (lat, lon) in venue?.outline ?? const <(double, double)>[])
          LatLng(lat, lon),
      ];
      final first = _watcher.points.firstOrNull;
      return MapPage(
        bar: TopBar(title: _watcher.info.driver ?? widget.drive.name),
        map: (context, covered) {
          _covered = covered;
          return TrackMap(
            controller: _map,
            center: finish != null
                ? LatLng(finish.latitude, finish.longitude)
                : first != null
                ? LatLng(first.latitude, first.longitude)
                : LatLng(
                    batalha.layouts.first.finish.latitude,
                    batalha.layouts.first.finish.longitude,
                  ),
            fit: outline,
            finish: finish,
            sectors: track?.sectors ?? const [],
            insets: covered,
            overlays: [
              if (outline.isNotEmpty) TrackOutline(outline),
              ListenableBuilder(listenable: _slow, builder: (_, _) => _trail()),
              ListenableBuilder(listenable: _frame, builder: (_, _) => _kart()),
            ],
          );
        },
        children: [
          ListenableBuilder(
            listenable: _slow,
            builder: (context, _) => _figures(context),
          ),
        ],
      );
    },
  );

  /// Where the kart was in the last 20 seconds.
  Widget _trail() {
    final now = _watcher.playedUs;
    if (now == null) return const SizedBox.shrink();
    final points = _watcher.points;
    final from = _watcher.countUntil(now - 20 * 1000000);
    // Not across a gap.
    final lines = <List<LatLng>>[[]];
    int? before;
    for (var i = from; i < _watcher.countUntil(now); i++) {
      final p = points[i];
      if (before != null && p.timeUs - before > 1000000) lines.add([]);
      before = p.timeUs;
      lines.last.add(LatLng(p.latitude, p.longitude));
    }
    return LapLines([
      for (final line in lines)
        if (line.length > 1)
          Polyline(points: line, color: Colors.white, strokeWidth: 4),
    ]);
  }

  Widget _kart() {
    final kart = _watcher.kart;
    if (kart == null) return const SizedBox.shrink();
    final size = MapStyleScope.of(context).kartSize * 1.8;
    final color = _watcher.live ? Kt.danger : Kt.muted;
    return MarkerLayer(
      markers: [
        Marker(
          point: LatLng(kart.latitude, kart.longitude),
          width: size,
          height: size,
          child: kart.speed >= Sample.minHeadingSpeed
              ? KartArrow(heading: kart.heading, color: color)
              : Center(
                  child: Icon(Icons.circle, size: size * 0.6, color: color),
                ),
        ),
      ],
    );
  }

  (String, Color) get _status {
    final w = _watcher;
    final seen = w.seen;
    final ago = seen == null ? null : 'Last seen ${formatAgo(seen)} ago';
    if (w.ended) return ('This drive is over', Kt.muted);
    if (w.problem case final problem?) return (problem, Kt.danger);
    if (!w.reachable) {
      return (['No connection on this phone', ?ago].join('. '), Kt.danger);
    }
    if (w.live) {
      final behind = w.behind;
      return (
        behind == null
            ? 'Live'
            : 'Live, ${(behind.inMilliseconds / 1000).toStringAsFixed(1)} s '
                  'behind',
        Kt.good,
      );
    }
    if (w.quiet) {
      return (['Online, but no GPS from the kart', ?ago].join('. '), Kt.slow);
    }
    return (ago ?? 'Connecting…', Kt.slow);
  }

  Widget _figures(BuildContext context) {
    final w = _watcher;
    final (status, color) = _status;
    final kart = w.kart, lap = w.currentLap, laps = w.laps;
    final best = LapTimer.bestOf(laps), last = laps.lastOrNull;
    // What was true a while ago must not look as if it were now.
    final now = w.live;
    final delta = now ? kart?.delta : null;
    Widget figure(String label, String value, {Color color = Kt.text}) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Kt.label, maxLines: 1),
              FittedBox(
                child: Text(value, style: Kt.time(36, color: color)),
              ),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.circle, size: 12, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                status,
                style: TextStyle(
                  color: color,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  fontFeatures: Kt.digits,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            figure('km/h', now ? '${((kart?.speed ?? 0) * 3.6).round()}' : '–'),
            figure(
              lap == null ? 'Lap' : 'Lap ${lap.number}',
              now ? formatTenths(lap?.us) : '–',
            ),
            figure(
              'Delta',
              delta == null ? '–' : formatLiveDelta(delta),
              color: delta == null
                  ? Kt.text
                  : delta < 0
                  ? Kt.good
                  : Kt.danger,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            figure('Last lap', formatLap(last?.durationUs)),
            figure('Best lap', formatLap(best?.durationUs), color: Kt.best),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          [
            w.info.track?.name ?? 'No track',
            ?w.info.kart,
            if (w.info.simulated) 'simulated',
          ].join(', '),
          style: Kt.label,
        ),
        for (final l in laps.reversed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(child: Text('Lap ${l.number}', style: Kt.label)),
                Text(
                  formatLap(l.durationUs),
                  style: Kt.time(
                    22,
                    color: identical(l, best) ? Kt.best : Kt.text,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
