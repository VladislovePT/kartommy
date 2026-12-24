import 'dart:math';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/analysis.dart';
import '../core/consistency.dart';
import '../core/lap_timer.dart';
import '../core/map_style.dart';
import '../core/sample.dart';
import 'delta_chart.dart';
import 'pages.dart';
import 'replay.dart';
import 'lights_view.dart';
import 'style_menu.dart';
import 'theme.dart';
import 'track_detail_screen.dart';
import 'track_map.dart';

/// Every lap of a session on the satellite photo at once, and the corners that
/// are driven differently from lap to lap.
class AllLapsScreen extends StatefulWidget {
  const AllLapsScreen({
    super.key,
    required this.app,
    required this.timer,
    required this.samples,
  });

  final AppController app;
  final LapTimer timer;
  final List<Sample> samples;

  @override
  State<AllLapsScreen> createState() => _AllLapsScreenState();
}

class _AllLapsScreenState extends State<AllLapsScreen>
    with SingleTickerProviderStateMixin {
  final _map = MapController();
  late final _session = SessionLaps(widget.timer, widget.samples);
  late final Map<LapComparison, List<LatLng>> _lines = {
    for (final c in _session.laps) c: _line(c.lap),
  };
  late final Map<LapComparison, Color> _colours = _pace();
  late final Set<LapComparison> _shown = {
    for (final c in _session.laps)
      if (_session.isOnPace(c)) c,
  };

  /// Whether the magnifying lens is on.
  bool _magnify = false;
  bool get _lights => widget.app.compareStyle == CompareStyle.lights;

  final _page = GlobalKey<MapPageState>();

  /// What the bar and the pane cover of the map.
  EdgeInsets _covered = EdgeInsets.zero;

  // Worked out from the laps that are shown, slowest first so that the best
  // lap is drawn on top.
  List<LapComparison> _laps = [];
  List<CornerSpread> _corners = [];
  List<DeltaLine> _deltas = [];
  List<LightLine> _light = [];
  late final List<(double, String)> _names = [
    for (final z in _best.zones)
      (_best.lap.distance[z.apex] / _best.lap.distance.last, z.name),
  ];

  /// The corner being replayed on its own, with all karts entering together.
  CornerSpread? _corner;

  /// Runs from 0, when every kart is at the start line or enters the corner.
  late final Replay _replay = Replay(
    vsync: this,
    map: _map,
    start: () => 0,
    end: () => _laps.map(_duration).fold(0, max),
    kart: () {
      final c = _laps.last;
      return c.lap.positionAt(_entry(c) + _replay.clock.value);
    },
  );

  LapComparison get _best =>
      _session.laps.firstWhere((c) => identical(c.lap, c.reference));

  static List<LatLng> _line(LapTrace t) => [
    for (var i = 0; i < t.length; i++)
      () {
        final (lat, lon) = t.position(i);
        return LatLng(lat, lon);
      }(),
  ];

  /// Purple for the best lap, then green for the fastest to red for the
  /// slowest.
  Map<LapComparison, Color> _pace() {
    final others = [
      for (final c in _session.laps)
        if (!identical(c.lap, c.reference)) c,
    ]..sort((a, b) => a.lap.time.last.compareTo(b.lap.time.last));
    return {
      if (_session.laps.isNotEmpty) _best: Kt.best,
      for (final (i, c) in others.indexed)
        c: HSVColor.fromAHSV(
          1,
          others.length < 2 ? 60 : 130 * (1 - i / (others.length - 1)),
          0.75,
          1,
        ).toColor(),
    };
  }

  @override
  void initState() {
    super.initState();
    _work();
    _replay.reset();
  }

  @override
  void dispose() {
    _replay.dispose();
    _map.dispose();
    super.dispose();
  }

  void _work() {
    _laps = _shown.toList()
      ..sort((a, b) => b.lap.time.last.compareTo(a.lap.time.last));
    final best = _laps.indexWhere((c) => identical(c.lap, c.reference));
    if (best >= 0) _laps.add(_laps.removeAt(best));
    _corners = SessionLaps.corners(_laps);
    final varied = _varied;
    _light = [
      for (final c in _laps)
        if (identical(c, _best))
          LightLine(
            c.lap,
            _colours[c]!,
            // Shines where the laps differ most.
            parts: (i) =>
                varied.any((v) => _isIn(c, v, i)) ? Kt.slow : Colors.white,
            onlyGlow: true,
          )
        else
          LightLine(c.lap, _colours[c]!, width: 0.7, glow: 0.1),
    ];
    _deltas = [
      for (final c in _laps)
        DeltaLine(c.refDistance, c.delta, color: _colours[c]!),
    ];
  }

  /// The corners that vary most. They stand out on the map as well.
  Set<int> get _varied => {
    for (final c in _corners.take(3))
      if (c.deviation >= LapComparison.minLoss) c.refFirst,
  };

  static bool _isIn(LapComparison c, int refFirst, int i) =>
      c.zones.any((z) => z.refFirst == refFirst && i >= z.first && i <= z.last);

  void _toggle(LapComparison c) {
    // One lap has to stay, or there is nothing to show.
    if (_shown.contains(c) && _shown.length == 1) return;
    setState(() {
      _shown.contains(c) ? _shown.remove(c) : _shown.add(c);
      _corner = null;
      _work();
    });
    _replay.reset();
  }

  Zone? _zone(LapComparison c) {
    final corner = _corner;
    return corner == null
        ? null
        : c.zones.where((z) => z.refFirst == corner.refFirst).firstOrNull;
  }

  /// The second of the lap at which the replay begins.
  double _entry(LapComparison c) {
    final z = _zone(c);
    return z == null ? 0 : c.lap.time[z.first];
  }

  double _duration(LapComparison c) {
    final z = _zone(c);
    return z == null
        ? c.lap.time.last
        : c.lap.time[z.last] - c.lap.time[z.first];
  }

  void _show(CornerSpread corner) {
    setState(() => _corner = corner);
    _replay
      ..stopFollowing()
      ..reset();
    _page.currentState?.showMap();
    final z = _best.zones.firstWhere((z) => z.refFirst == corner.refFirst);
    // The lens already enlarges the corner.
    _lights && _magnify
        ? _fit(_lines[_best]!, 28, 19)
        : _fit(_lines[_best]!.sublist(z.first, z.last + 1), 40, 20);
  }

  void _wholeLap() {
    setState(() => _corner = null);
    _replay
      ..stopFollowing()
      ..reset();
    _fit(_lines[_best]!, 28, 19);
  }

  void _fit(List<LatLng> points, double padding, double maxZoom) =>
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: TrackMap.padding(_covered, padding),
          maxZoom: maxZoom,
        ),
      );

  @override
  Widget build(BuildContext context) => _session.laps.isEmpty
      ? ListPage(
          app: widget.app,
          title: 'All laps',
          body: (context, padding) => Padding(
            padding: padding,
            child: const Text('There is too little GPS data here.'),
          ),
        )
      : MapPage(
          key: _page,
          bar: TopBar(
            title: 'All laps',
            actions: [StyleMenu(widget.app, onChosen: () => setState(() {}))],
          ),
          map: (context, covered) {
            _covered = covered;
            return _lights
                ? Stack(fit: StackFit.expand, children: [_mapArea(), _lens()])
                : _mapArea();
          },
          children: _panel(),
        );

  Widget _lens() => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) => Lens(
      map: _map,
      shown: _magnify,
      onShown: (on) {
        setState(() => _magnify = on);
        if (on && _corner != null) _fit(_lines[_best]!, 28, 19);
      },
      size: widget.app.mapStyle.lensSize,
      onSize: (size, {required save}) => widget.app.setMapStyle(
        widget.app.mapStyle.copyWith(lensSize: size),
        save: save,
      ),
      lines: _light,
      tarmac: _best.lap,
      subject: _laps.last.lap,
      zone: _zone(_laps.last),
      clock: _replay.clock,
      karts: (now) => [
        for (final c in _laps) (c.lap, _entry(c) + now, _colours[c]!),
      ],
      covered: _covered,
    ),
  );

  Widget _mapArea() {
    final style = MapStyleScope.of(context);
    final points = _lines[_best]!;
    final varied = _varied;
    return TrackMap(
      controller: _map,
      layer: switch (widget.app.compareStyle) {
        CompareStyle.satellite => MapLayer.satellite,
        CompareStyle.street => MapLayer.street,
        CompareStyle.lights => MapLayer.lights,
      },
      insets: _covered,
      center: points.first,
      fit: points,
      finish: widget.timer.track.finish,
      sectors: _lights ? const [] : widget.timer.track.sectors,
      overlays: [
        if (_lights)
          LightsLayer(lines: _light, tarmac: _best.lap)
        else
          LapLines([
            for (final c in _laps)
              Polyline(
                points: _lines[c]!,
                color: _colours[c]!,
                strokeWidth: identical(c, _best)
                    ? style.lapWidth
                    : style.referenceWidth,
              ),
          ]),
        MarkerLayer(
          rotate: true,
          markers: [
            for (final z in _best.zones)
              if (!z.name.startsWith('Corner'))
                Marker(
                  point: points[z.apex],
                  width: 34,
                  height: 22,
                  alignment: Alignment.topCenter,
                  child: CornerLabel(
                    z.name,
                    color: varied.contains(z.refFirst) ? Kt.slow : Kt.text,
                  ),
                ),
          ],
        ),
        ValueListenableBuilder(
          valueListenable: _replay.clock,
          builder: (context, now, _) => MarkerLayer(
            markers: [
              for (final c in _laps)
                kartMarker(c.lap, _entry(c) + now, _colours[c]!, style),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _panel() {
    final deviation = SessionLaps.lapDeviation(_laps);
    final varied = _corners
        .where((c) => c.deviation >= LapComparison.minLoss)
        .toList();
    return [
      Row(
        children: [
          Text('±${deviation.toStringAsFixed(2)}', style: Kt.time(36)),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'seconds, how much your lap time usually varies over these '
              '${_laps.length} laps',
              style: Kt.label,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      ValueListenableBuilder(
        valueListenable: _replay.clock,
        builder: (context, now, _) => _moment(now),
      ),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FollowButton(_replay),
          const SizedBox(width: 8),
          ReplayControls(_replay, playLabel: 'Play all karts'),
        ],
      ),
      if (_corner case final corner?)
        Row(
          children: [
            Expanded(
              child: Text(
                'Only ${corner.name}, with all karts entering together.',
                style: Kt.label,
              ),
            ),
            TextButton(onPressed: _wholeLap, child: const Text('Whole lap')),
          ],
        ),
      const SizedBox(height: 16),
      Text('Laps', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final c in _session.laps)
            FilterChip(
              showCheckmark: false,
              avatar: KartArrow(
                heading: 0,
                color: _shown.contains(c) ? _colours[c]! : Kt.line,
              ),
              label: Text(
                '${c.lap.lap.number}:  ${formatLap(c.lap.lap.durationUs)}',
                style: const TextStyle(fontFeatures: Kt.digits),
              ),
              selected: _shown.contains(c),
              onSelected: (_) => _toggle(c),
            ),
        ],
      ),
      Text(
        _session.laps.every(_session.isOnPace)
            ? 'Tap a lap to leave it out. Purple is the best, then green '
                  'to red.'
            : 'Tap a lap to add it or leave it out. Laps more than 7% off '
                  'your best start switched off.',
        style: Kt.label,
      ),
      const SizedBox(height: 20),
      Text(
        _laps.length < 2
            ? 'Choose at least two laps'
            : varied.isEmpty
            ? 'Every corner is about the same each lap'
            : 'Where your laps differ most',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      for (final c in varied)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              title: Text(c.name),
              subtitle: Text(_describe(c)),
              trailing: Text(
                '±${c.deviation.toStringAsFixed(2)}',
                style: Kt.time(24, color: Kt.slow),
              ),
              onTap: () => _show(c),
            ),
          ),
        ),
    ];
  }

  static String _describe(CornerSpread c) {
    int kmh(double v) => (v * 3.6).round();
    return [
      'Best on lap ${c.best.number}, '
          '${c.range.toStringAsFixed(2)} s slower on lap ${c.worst.number}',
      if (kmh(c.fastest) - kmh(c.slowest) >= 2)
        'Slowest point between ${kmh(c.slowest)} and ${kmh(c.fastest)} km/h',
      // Less than this can be GPS drift during the session.
      if (c.lineMetres >= 2)
        'Lines up to ${c.lineMetres.toStringAsFixed(1)} m apart',
    ].join('\n');
  }

  /// How far apart the karts are right now, and the chart.
  Widget _moment(double now) {
    double metres(LapComparison c) => c.distanceAt(_entry(c) + now);
    final first = _laps.reduce((a, b) => metres(b) > metres(a) ? b : a);
    final last = _laps.reduce((a, b) => metres(b) < metres(a) ? b : a);
    final gap = (metres(first) - metres(last)).round();
    final reference = _best.lap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DeltaChart(
          lines: _deltas,
          corners: _names,
          cursor:
              _best.distanceAt(_entry(_best) + now) / reference.distance.last,
          onMoved: (x) {
            if (_corner != null) setState(() => _corner = null);
            _replay.seek(reference.timeAt(x * reference.distance.last));
          },
        ),
        const SizedBox(height: 4),
        Text(
          gap < 1
              ? 'Press play, or slide along the chart, to see all karts move.'
              : 'Lap ${first.lap.lap.number} is ahead, '
                    'lap ${last.lap.lap.number} is last, $gap m behind.',
          style: Kt.label.copyWith(fontFeatures: Kt.digits),
        ),
      ],
    );
  }
}
