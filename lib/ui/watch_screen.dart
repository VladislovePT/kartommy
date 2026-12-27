import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_controller.dart';
import '../competition/team_event.dart';
import '../core/analysis.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../core/venues.dart';
import '../live/lap_against.dart';
import '../live/live_watcher.dart';
import '../live/team_message.dart';
import 'event_parts.dart';
import 'event_screen.dart';
import 'glass.dart';
import 'live_now.dart';
import 'message_view.dart';
import 'messages_screen.dart';
import 'pages.dart';
import 'plain_dashboard.dart';
import 'theme.dart';
import 'track_map.dart';

/// Someone else's drive while it goes on: the kart on the map, speed and laps.
/// In an event also against the lap of the team.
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

  LapAgainst? _against;

  /// The member and revision of the lap that was read for [_against].
  (String, int)? _read;
  List<LatLng> _referenceLine = const [];

  /// The lap that [_against] was last brought up to date for.
  int? _shownLap;

  TeamEvent? get _event => widget.app.sync?.events[widget.drive.event];

  /// Whose lap this drive is compared with.
  TeamMember? get _beat => _against == null ? null : _event?.member(_read!.$1);

  /// The parts of the map that something else covers.
  EdgeInsets _covered = EdgeInsets.zero;

  @override
  void initState() {
    super.initState();
    _ticker.start();
    _watcher.addListener(_compare);
    if (widget.drive.event != null) {
      widget.app.sync!.events.addListener(_readLap);
      _readLap();
      widget.app.sync!.refreshEvents();
    }
    _lifecycle = AppLifecycleListener(onResume: _watcher.refresh);
    WakelockPlus.enable().catchError((Object _) {});
  }

  @override
  void dispose() {
    widget.app.sync?.events.removeListener(_readLap);
    _lifecycle.dispose();
    _ticker.dispose();
    _watcher.dispose();
    _map.dispose();
    _frame.dispose();
    _slow.dispose();
    WakelockPlus.disable().catchError((Object _) {});
    super.dispose();
  }

  /// Reads the lap to beat, again when the team chose another one.
  Future<void> _readLap() async {
    final event = _event, beat = event?.beat;
    if (event == null || beat == null) return;
    final key = (beat.id, beat.lap!.rev);
    if (key == _read || !widget.app.sync!.events.hasLap(event, beat)) return;
    _read = key;
    LapTrace? lap;
    try {
      lap = await widget.app.loadEventLap(event, beat, event.track);
    } catch (e) {
      debugPrint('Could not read the lap to beat: $e');
    }
    if (!mounted || key != _read) return;
    setState(() {
      _against = lap == null ? null : LapAgainst(lap, event.track);
      _referenceLine = [
        if (lap != null)
          for (var i = 0; i < lap.length; i++)
            if (lap.position(i) case (final lat, final lon)) LatLng(lat, lon),
      ];
    });
    _compare();
  }

  void _compare() {
    final lap = _watcher.currentLap, now = _watcher.playedUs;
    _shownLap = lap?.number;
    final from = lap == null || now == null ? null : now - lap.us;
    _against?.update(
      _watcher.points,
      _watcher.laps,
      from,
      _watcher.laps.length < _watcher.info.laps.length && lap != null
          ? _watcher.info.laps[lap.number - 1].endUs
          : null,
    );
  }

  /// Seconds behind the lap to beat, or else behind the driver's own choice.
  double? get _delta {
    final now = _watcher.playedUs;
    if (now == null) return null;
    final against = _against;
    if (against == null) {
      return widget.drive.event == null ? _watcher.kart?.delta : null;
    }
    final i = _watcher.countUntil(now);
    return i == 0 ? null : against.secondsAt(_watcher.points[i - 1].timeUs);
  }

  void _tick(Duration elapsed) {
    _frame.value++;
    if ((elapsed - _slowAt).inMilliseconds < 120) return;
    _slowAt = elapsed;
    if (_watcher.currentLap?.number != _shownLap) _compare();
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
        bar: TopBar(
          title: _driver,
          actions: [
            if (_event case final event?)
              GlassIconButton(
                tooltip: 'Team',
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => EventScreen(widget.app, event.id),
                  ),
                ),
                icon: Icons.people_outline_rounded,
              ),
          ],
        ),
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
            // With room for the legend.
            insets: _event == null
                ? covered
                : covered + const EdgeInsets.only(bottom: 34),
            overlays: [
              if (outline.isNotEmpty) TrackOutline(outline),
              if (_referenceLine.isNotEmpty)
                LapLines([
                  Polyline(
                    points: _referenceLine,
                    color: Kt.best,
                    strokeWidth: 4,
                  ),
                ]),
              ListenableBuilder(listenable: _slow, builder: (_, _) => _trail()),
              ListenableBuilder(listenable: _frame, builder: (_, _) => _kart()),
              if (_beat case final beat?)
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: covered + const EdgeInsets.fromLTRB(14, 0, 14, 6),
                    child: _Legend(driver: _driver, reference: _ofLap(beat)),
                  ),
                ),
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

  String get _driver => _watcher.info.driver ?? widget.drive.name;

  static String _ofLap(TeamMember m) => m.me ? 'Your lap' : 'Lap of ${m.name}';

  /// Where the kart was in this lap, or in the last 20 seconds while there is
  /// nothing to compare with.
  Widget _trail() {
    final now = _watcher.playedUs;
    if (now == null) return const SizedBox.shrink();
    final points = _watcher.points;
    final lap = _against == null ? null : _watcher.currentLap;
    final from = _watcher.countUntil(now - (lap?.us ?? 20 * 1000000));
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

  /// How long the driver has been on track.
  Duration? get _drivingFor {
    final now = _watcher.playedUs;
    final start =
        _watcher.info.laps.firstOrNull?.startUs ?? _watcher.info.lapStartUs;
    return now == null || start == null || now < start
        ? null
        : Duration(microseconds: now - start);
  }

  bool _sending = false;

  Future<void> _message() async {
    final messenger = ScaffoldMessenger.of(context);
    final message = await chooseMessage(context, widget.app, to: _driver);
    if (message == null || !mounted) return;
    setState(() => _sending = true);
    final problem = await _watcher.say(message);
    if (!mounted) return;
    setState(() => _sending = false);
    if (problem != null) say(messenger, problem);
  }

  /// Only for the team, and only while there is someone to read it.
  List<Widget> _messages() {
    if (_event == null || _watcher.ended) return const [];
    final all = _watcher.messages;
    final problem = all == null
        ? _watcher.seen == null
              ? null
              : 'Your server needs an update before you can send messages.'
        : !_watcher.driverCanRead
        ? 'The phone in the kart needs a newer version of KarTommy to show '
              'messages.'
        : null;
    return [
      const SizedBox(height: 14),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _sending || all == null || problem != null
              ? null
              : _message,
          icon: const Icon(Icons.campaign_outlined),
          label: Text(_sending ? 'Sending…' : 'Message $_driver'),
        ),
      ),
      if (problem != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(problem, style: Kt.label),
        ),
      // The newest first.
      for (final m in (all ?? const <SentMessage>[]).reversed.take(3)) _sent(m),
    ];
  }

  Widget _sent(SentMessage m) {
    final (icon, color, text) = switch (_watcher.stateOf(m)) {
      MessageState.waiting => (Icons.schedule, Kt.muted, 'On its way'),
      MessageState.shown => (Icons.done_all, Kt.good, 'Shown to $_driver'),
      MessageState.missed => (
        Icons.error_outline,
        Kt.danger,
        'Did not reach $_driver',
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          MessageDot(urgent: m.message.urgent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${m.message.title}, from ${m.by}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 10),
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 5),
          Text(text, style: Kt.label.copyWith(color: color)),
        ],
      ),
    );
  }

  static Widget _figure(
    String label,
    String value, {
    Color color = Kt.text,
    double size = 36,
    int flex = 1,
  }) => Expanded(
    flex: flex,
    child: Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Kt.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: Kt.time(size, color: color)),
          ),
        ],
      ),
    ),
  );

  Widget _figures(BuildContext context) {
    final w = _watcher;
    final (status, color) = _status;
    final kart = w.kart, lap = w.currentLap, laps = w.laps;
    final best = LapTimer.bestOf(laps), last = laps.lastOrNull;
    // What was true a while ago must not look as if it were now.
    final now = w.live;
    final delta = now ? _delta : null;
    final beat = _beat, driving = _drivingFor;
    final speed = _figure(
      'km/h',
      now ? '${((kart?.speed ?? 0) * 3.6).round()}' : '–',
      flex: 3,
    );
    final lapTime = _figure(
      lap == null ? 'Lap' : 'Lap ${lap.number}',
      now ? formatTenths(lap?.us) : '–',
      flex: 4,
    );
    final name = beat == null
        ? null
        : beat.me
        ? 'you'
        : beat.name;
    final gap = _figure(
      name == null
          ? 'Delta'
          : (delta ?? 0) < 0
          ? 'Ahead of $name'
          : 'Behind $name',
      delta == null ? '–' : formatLiveDelta(delta),
      color: delta == null
          ? Kt.text
          : delta < 0
          ? Kt.good
          : Kt.danger,
      size: name == null ? 36 : 54,
      flex: name == null ? 4 : 6,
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
            if (now && driving != null)
              Text('Driving ${formatAgo(driving)}', style: Kt.label),
          ],
        ),
        if (!now && !w.ended && w.reachable && !w.quiet && w.seen != null)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'No signal from the kart. It keeps recording and catches up '
              'once it is back.',
              style: Kt.label,
            ),
          ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: name == null
              ? [speed, lapTime, gap]
              : [gap, lapTime, speed],
        ),
        ..._messages(),
        const SizedBox(height: 14),
        Row(
          children: [
            _figure('Last lap', formatLap(last?.durationUs), size: 32),
            _figure(
              'Best lap',
              formatLap(best?.durationUs),
              color: name == null ? Kt.best : Kt.text,
              size: 32,
            ),
            if (beat != null)
              _figure(
                nameOf(beat),
                formatLap(_against!.reference.lap.durationUs),
                color: Kt.best,
                size: 32,
              ),
          ],
        ),
        if (_against case final against? when against.last != null)
          ..._losses(against),
        const SizedBox(height: 14),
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

  /// The corners that cost the last lap most.
  List<Widget> _losses(LapAgainst against) {
    final zones = against.losses.take(3).toList();
    final to = _beat!.me ? 'you' : _beat!.name;
    return [
      const SizedBox(height: 14),
      Text(
        zones.isEmpty
            ? 'Lap ${against.lastLap!.number} lost nothing to $to'
            : 'Where lap ${against.lastLap!.number} lost time to $to',
        style: Kt.label,
      ),
      for (final (i, z) in zones.indexed) ...[
        if (i > 0) const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44),
                child: Text(
                  z.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(child: Text(z.slips.firstOrNull?.text ?? '')),
              const SizedBox(width: 10),
              Text(
                '+${z.lossSeconds.toStringAsFixed(2)}',
                style: Kt.time(20, color: Kt.danger),
              ),
            ],
          ),
        ),
      ],
    ];
  }
}

/// Which line is whose.
class _Legend extends StatelessWidget {
  const _Legend({required this.driver, required this.reference});

  final String driver, reference;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const ShapeDecoration(
      shape: StadiumBorder(),
      color: Color(0xCC161C24),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Wrap(
        spacing: 14,
        children: [
          for (final (color, text) in [
            (Colors.white, driver),
            (Kt.best, reference),
          ])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 16, height: 4, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}
