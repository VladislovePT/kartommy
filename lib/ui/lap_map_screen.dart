import 'dart:math';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/analysis.dart';
import '../core/lap_timer.dart';
import '../core/map_style.dart';
import '../core/sample.dart';
import 'delta_chart.dart';
import 'glass.dart';
import 'lights_view.dart';
import 'pages.dart';
import 'replay.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'track_detail_screen.dart';
import 'track_map.dart';

enum _View { time, speed, lines }

/// The laps to compare with when they are not from the same session. Timed with
/// the same track.
class OtherLaps {
  const OtherLaps(this.who, this.timer, this.samples);

  final String who;
  final LapTimer timer;
  final List<Sample> samples;
}

/// Two laps on the satellite photo: where time was lost, speed, and the lines
/// driven.
class LapMapScreen extends StatefulWidget {
  const LapMapScreen({
    super.key,
    required this.app,
    required this.timer,
    required this.samples,
    this.lapNumber,
    this.who = 'You',
    this.other,
  });

  final AppController app;
  final LapTimer timer;
  final List<Sample> samples;
  final int? lapNumber;

  /// Who drove [timer]'s laps. Only shown next to the [other] driver.
  final String who;
  final OtherLaps? other;

  static bool canCompare(LapTimer timer) =>
      timer.laps.length > 1 && timer.best != null;

  @override
  State<LapMapScreen> createState() => _LapMapScreenState();
}

class _LapMapScreenState extends State<LapMapScreen>
    with SingleTickerProviderStateMixin {
  final _map = MapController();
  final _page = GlobalKey<MapPageState>();
  late Lap _reference;
  late Lap _lap;
  LapComparison? _comparison;
  _View _view = _View.time;

  /// What the bar and the pane cover of the map.
  EdgeInsets _covered = EdgeInsets.zero;

  CompareStyle get _style => widget.app.compareStyle;
  bool get _lights => _style == CompareStyle.lights;

  // The chart, kept while the same laps are compared.
  List<DeltaLine> _deltas = [];
  List<(double, String)> _corners = [];

  /// Runs in seconds of [_lap].
  late final Replay _replay = Replay(
    vsync: this,
    map: _map,
    start: () => _start,
    end: () => _end,
    kart: () => _comparison!.lap.positionAt(_replay.clock.value),
  );

  /// The corner being replayed on its own, with both karts entering together.
  Zone? _zone;

  List<Lap> get _laps => widget.timer.laps;
  LapTimer get _otherTimer => widget.other?.timer ?? widget.timer;

  String _name(Lap lap) {
    final other = widget.other;
    if (other == null) return 'Lap ${lap.number}';
    return '${identical(lap, _lap) ? widget.who : other.who}, '
        'lap ${lap.number}';
  }

  @override
  void initState() {
    super.initState();
    _reference = _otherTimer.best ?? _otherTimer.laps.first;
    // Opened from the best lap, compare it with the runner-up: it still shows
    // where the best lap could have been better.
    _lap = _laps.firstWhere(
      (l) => l.number == widget.lapNumber,
      orElse: () => _laps.last,
    );
    if (identical(_lap, _reference)) {
      final others = _laps.where((l) => !identical(l, _lap)).toList();
      _reference = LapTimer.bestOf(others) ?? others.first;
    }
    _compare();
  }

  @override
  void dispose() {
    _replay.dispose();
    _map.dispose();
    super.dispose();
  }

  void _compare() {
    final finish = widget.timer.track.finish;
    final a = LapTrace.build(widget.samples, _lap, finish);
    final b = LapTrace.build(
      widget.other?.samples ?? widget.samples,
      _reference,
      finish,
    );
    final c = a == null || b == null ? null : LapComparison(a, b);
    _comparison = c;
    _zone = null;
    _replay.reset();
    if (c == null) return;
    _deltas = [DeltaLine(c.lap.distance, c.delta)];
    _corners = [
      for (final z in c.zones)
        (c.lap.distance[z.apex] / c.lap.distance.last, z.name),
    ];
  }

  void _pick({Lap? lap, Lap? reference}) => setState(() {
    final oldLap = _lap, oldReference = _reference;
    _lap = lap ?? _lap;
    _reference = reference ?? _reference;
    // Choosing the same lap twice swaps the two.
    if (identical(_lap, _reference)) {
      lap != null ? _reference = oldLap : _lap = oldReference;
    }
    _compare();
  });

  /// How much later the reference kart is started, so that both reach the
  /// replayed corner together.
  double get _shift {
    final z = _zone;
    return z == null ? 0 : _comparison!.delta[z.first];
  }

  double get _start {
    final z = _zone;
    return z == null ? 0 : _comparison!.lap.time[z.first];
  }

  /// When both karts are through.
  double get _end {
    final c = _comparison!, z = _zone;
    return z == null
        ? max(c.lap.time.last, c.reference.time.last)
        : c.lap.time[z.last] + max(0, -z.lossSeconds);
  }

  void _wholeLap() {
    setState(() => _zone = null);
    _replay.stopFollowing();
    _fit(_line(_comparison!.lap), 28, 19);
  }

  void _fit(List<LatLng> points, double around, double maxZoom) {
    if (_lights) return;
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: TrackMap.padding(_covered, around),
        maxZoom: maxZoom,
      ),
    );
  }

  void _choose(CompareStyle style) {
    _replay.stopFollowing();
    setState(() {
      widget.app.setCompareStyle(style);
    });
    // The lens needs something to look at.
    if (style == CompareStyle.lights && _zone == null) {
      if (_lost.firstOrNull case final worst?) _show(worst);
    }
  }

  /// Corners that cost time, the worst first.
  List<Zone> get _lost =>
      _comparison!.zones
          .where((z) => z.lossSeconds >= LapComparison.minLoss)
          .toList()
        ..sort((a, b) => b.lossSeconds.compareTo(a.lossSeconds));

  static List<LatLng> _line(LapTrace t, [int from = 0, int? to]) => [
    for (var i = from; i <= (to ?? t.length - 1); i++)
      () {
        final (lat, lon) = t.position(i);
        return LatLng(lat, lon);
      }(),
  ];

  void _show(Zone zone) {
    setState(() => _zone = zone);
    _replay
      ..stopFollowing()
      ..reset();
    _page.currentState?.showMap();
    _fit(_line(_comparison!.lap, zone.first, zone.last), 40, 20);
  }

  static const _losing = Kt.danger, _losingLittle = Kt.losing;

  Color _colour(LapComparison c, int i, double slowest, double fastest) {
    switch (_view) {
      case _View.lines:
        return Kt.slow;
      case _View.speed:
        final f = (c.lap.speed[i] - slowest) / max(fastest - slowest, 1);
        // In steps, so that neighbouring points can share one line.
        return HSVColor.fromAHSV(1, (f * 10).round() * 12, 0.85, 1).toColor();
      case _View.time:
        return _lossColour(c, i);
    }
  }

  static Color _lossColour(LapComparison c, int i) {
    final rate = c.lossRate(i);
    if (rate > 0.006) return _losing;
    if (rate > 0.002) return _losingLittle;
    return rate < -0.002 ? Kt.good : Colors.white;
  }

  /// The driven lap, cut where its colour changes.
  List<Polyline> _coloured(LapComparison c, double width) {
    final slowest = c.lap.speed.reduce(min), fastest = c.lap.speed.reduce(max);
    final result = <Polyline>[];
    var from = 0;
    var colour = _colour(c, 0, slowest, fastest);
    for (var i = 1; i < c.lap.length; i++) {
      final next = _colour(c, i, slowest, fastest);
      if (next == colour && i < c.lap.length - 1) continue;
      result.add(
        Polyline(
          points: _line(c.lap, from, i),
          color: colour,
          strokeWidth: width,
          borderColor: Colors.black87,
          borderStrokeWidth: width / 4.5,
        ),
      );
      from = i;
      colour = next;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final c = _comparison;
    if (c == null) {
      return ListPage(
        app: widget.app,
        title: 'Compare laps',
        body: (context, padding) => Padding(
          padding: padding,
          child: const Text('There is too little GPS data here.'),
        ),
      );
    }
    return MapPage(
      key: _page,
      open: _lights ? 0.47 : 0.44,
      bar: TopBar(
        title: _lights ? 'Compare laps' : '',
        // With the lights the corners are chosen instead.
        middle: _lights
            ? null
            : GlassTabs(
                values: const {
                  _View.time: 'Time',
                  _View.speed: 'Speed',
                  _View.lines: 'Lines',
                },
                selected: _view,
                onChanged: (v) => setState(() => _view = v),
              ),
        actions: [_styleMenu()],
      ),
      map: (context, covered) {
        _covered = covered;
        return _lights ? _lens(c) : _mapArea(c);
      },
      children: _lights ? _lightsPanel(c) : _panel(c),
    );
  }

  Widget _styleMenu() => GlassMenu<VoidCallback>(
    icon: Icons.layers_outlined,
    tooltip: 'Style',
    onSelected: (action) => action(),
    items: (_) => [
      for (final (style, icon, name) in const [
        (
          CompareStyle.satellite,
          Icons.satellite_alt_outlined,
          'Satellite photo',
        ),
        (CompareStyle.lights, Icons.search, 'Lights and lens'),
        (CompareStyle.street, Icons.map_outlined, 'Street map'),
      ])
        PopupMenuItem(
          value: () => _choose(style),
          child: Row(
            children: [
              Icon(icon, color: style == _style ? Kt.slow : Kt.muted),
              const SizedBox(width: 14),
              Text(
                name,
                style: TextStyle(color: style == _style ? Kt.slow : Kt.text),
              ),
            ],
          ),
        ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => SettingsScreen(widget.app)),
        ),
        child: const Row(
          children: [
            Icon(Icons.tune, color: Kt.muted),
            SizedBox(width: 14),
            Text('Settings'),
          ],
        ),
      ),
    ],
  );

  Widget _lens(LapComparison c) => LightsView(
    comparison: c,
    zone: _zone,
    clock: _replay.clock,
    shift: () => _shift,
    covered: _covered,
    lossColour: (i) => _lossColour(c, i),
  );

  Widget _mapArea(LapComparison c) {
    final style = MapStyleScope.of(context);
    final points = _line(c.lap);
    final named = c.zones.where((z) => !z.name.startsWith('Corner'));
    return TrackMap(
      controller: _map,
      layer: _style == CompareStyle.street
          ? MapLayer.street
          : MapLayer.satellite,
      insets: _covered,
      center: points.first,
      fit: points,
      finish: widget.timer.track.finish,
      sectors: widget.timer.track.sectors,
      overlays: [
        LapLines([
          Polyline(
            points: _line(c.reference),
            color: Kt.best,
            strokeWidth: style.referenceWidth,
          ),
          ..._coloured(c, style.lapWidth),
        ]),
        MarkerLayer(
          rotate: true,
          markers: [
            for (final z in named)
              Marker(
                point: points[z.apex],
                width: 34,
                height: 22,
                alignment: Alignment.topCenter,
                child: CornerLabel(
                  z.name,
                  color: z.lossSeconds >= LapComparison.minLoss
                      ? _losingLittle
                      : Kt.text,
                ),
              ),
          ],
        ),
        ValueListenableBuilder(
          valueListenable: _replay.clock,
          builder: (context, now, _) => MarkerLayer(
            markers: [
              kartMarker(c.reference, now - _shift, Kt.best, style),
              kartMarker(c.lap, now, Colors.white, style),
            ],
          ),
        ),
      ],
    );
  }

  Widget _legend(LapComparison c) {
    final entries = switch (_view) {
      _View.time => [
        (_losing, 'Losing time'),
        (_losingLittle, 'Losing a little'),
        (Kt.good, 'Gaining'),
      ],
      _View.speed => [
        (
          const Color(0xFFFF2626),
          '${(c.lap.speed.reduce(min) * 3.6).round()} km/h',
        ),
        (
          const Color(0xFF26FF26),
          '${(c.lap.speed.reduce(max) * 3.6).round()} km/h',
        ),
      ],
      _View.lines => <(Color, String)>[],
    };
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        // The karts, which may be too small to carry their lap number.
        for (final (colour, lap) in [
          (Colors.white, _lap),
          (Kt.best, _reference),
        ])
          _entry(
            SizedBox.square(
              dimension: 14,
              child: KartArrow(heading: 0, color: colour),
            ),
            _name(lap),
          ),
        if (!_lights)
          for (final (colour, text) in entries)
            _entry(Container(width: 14, height: 4, color: colour), text),
      ],
    );
  }

  static Widget _entry(Widget sign, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      sign,
      const SizedBox(width: 6),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 150),
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, color: Kt.muted),
        ),
      ),
    ],
  );

  List<Widget> _panel(LapComparison c) => [
    ValueListenableBuilder(
      valueListenable: _replay.clock,
      builder: (context, now, _) => _moment(c, now),
    ),
    const SizedBox(height: 8),
    _choices(),
    const SizedBox(height: 8),
    if (_zone case final z?)
      Row(
        children: [
          Expanded(
            child: Text(
              'Only ${z.name}, with both karts entering together.',
              style: Kt.label,
            ),
          ),
          TextButton(onPressed: _wholeLap, child: const Text('Whole lap')),
        ],
      )
    else
      const Text(
        'Press play, or slide along the chart, to see both karts move.',
        style: Kt.label,
      ),
    const SizedBox(height: 10),
    _legend(c),
    const Divider(height: 28),
    ..._losses(),
  ];

  List<Widget> _lightsPanel(LapComparison c) {
    final z = _zone;
    return [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  z?.name ?? 'Whole lap',
                  style: const TextStyle(
                    fontSize: 26,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(switch (z) {
                  null => 'The lens follows your kart',
                  _ when z.lossSeconds < LapComparison.minLoss =>
                    'No clear time lost here',
                  _ when z.slips.isEmpty =>
                    'A little slower all the way through',
                  _ => z.slips.map((s) => s.text).join(', '),
                }, style: Kt.label),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatDelta(((z?.lossSeconds ?? c.delta.last) * 1e6).round()),
            style: Kt.time(
              38,
              color: (z?.lossSeconds ?? c.delta.last) > 0.005
                  ? _losingLittle
                  : Kt.good,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            _corner('Whole lap', z == null, _wholeLap),
            for (final zone in c.zones)
              _corner(
                zone.name,
                identical(zone, z),
                () => _show(zone),
                lost: zone.lossSeconds >= LapComparison.minLoss,
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      _choices(),
      const SizedBox(height: 10),
      ValueListenableBuilder(
        valueListenable: _replay.clock,
        builder: (context, now, _) => _moment(c, now),
      ),
      const SizedBox(height: 6),
      _legend(c),
      const Divider(height: 28),
      ..._losses(),
    ];
  }

  Widget _corner(
    String name,
    bool selected,
    VoidCallback onTap, {
    bool lost = false,
  }) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      showCheckmark: false,
      label: Text(
        name,
        style: TextStyle(color: lost ? _losingLittle : Kt.text),
      ),
      selected: selected,
      onSelected: (_) => onTap(),
    ),
  );

  /// Which laps to compare, and the buttons that play them.
  Widget _choices() => LayoutBuilder(
    builder: (context, room) {
      final laps = Row(
        children: [
          Expanded(
            child: _picker(
              _lap,
              widget.timer,
              widget.who,
              (l) => _pick(lap: l),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _picker(
              _reference,
              _otherTimer,
              widget.other?.who,
              (l) => _pick(reference: l),
            ),
          ),
        ],
      );
      final play = ReplayControls(_replay, playLabel: 'Play both karts');
      // A small phone or large text needs two rows.
      if (room.maxWidth < MediaQuery.textScalerOf(context).scale(310)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [laps, const SizedBox(height: 8), play],
        );
      }
      return Row(
        children: [
          Expanded(child: laps),
          const SizedBox(width: 10),
          play,
        ],
      );
    },
  );

  List<Widget> _losses() {
    final lost = _lost;
    return [
      Text(
        lost.isEmpty ? 'No clear time lost anywhere' : 'Where time was lost',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      for (final z in lost)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              title: Text(z.name),
              subtitle: Text(
                z.slips.isEmpty
                    ? 'A little slower all the way through'
                    : z.slips.map((s) => s.text).join('\n'),
              ),
              trailing: Text(
                formatDelta((z.lossSeconds * 1e6).round()),
                style: Kt.time(24, color: _losingLittle),
              ),
              onTap: () => _show(z),
            ),
          ),
        ),
    ];
  }

  /// The difference between the karts right now, and the chart.
  Widget _moment(LapComparison c, double now) {
    final (index, fraction) = c.lap.at(now);
    final cursor = fraction < 0.5 ? index : index + 1;
    final delta = c.delta[cursor] - _shift;
    final speed = (c.lap.speed[cursor] * 3.6).round();
    final refSpeed = (c.refSpeed[cursor] * 3.6).round();
    final metres = c.gapMetres(now, now - _shift).round();
    final gap = switch (metres) {
      0 => 'side by side',
      > 0 => '$metres m behind',
      _ => '${-metres} m ahead',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              formatDelta((delta * 1e6).round()),
              style: Kt.time(
                _lights ? 26 : 40,
                color: delta.abs() < 0.005
                    ? Kt.text
                    : delta > 0
                    ? _losingLittle
                    : Kt.good,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(switch (widget.other) {
                null =>
                  'Lap ${_lap.number} is $gap\n'
                      '$speed km/h, lap ${_reference.number} did '
                      '$refSpeed here',
                final other =>
                  '${widget.who}: $gap\n'
                      '$speed km/h, ${other.who} did $refSpeed here',
              }, style: Kt.label.copyWith(fontFeatures: Kt.digits)),
            ),
            if (!_lights) FollowButton(_replay),
          ],
        ),
        const SizedBox(height: 8),
        DeltaChart(
          lines: _deltas,
          corners: _corners,
          cursor: c.lap.distance[cursor] / c.lap.distance.last,
          onMoved: (x) {
            if (_zone != null) setState(() => _zone = null);
            _replay.seek(c.lap.timeAt(x * c.lap.distance.last));
          },
        ),
      ],
    );
  }

  Widget _picker(
    Lap value,
    LapTimer timer,
    String? who,
    ValueChanged<Lap> onChanged,
  ) => DropdownButtonFormField<int>(
    // Rebuilt when the other picker swaps the laps.
    key: ValueKey((identical(value, _lap), value.number)),
    initialValue: value.number,
    isExpanded: true,
    iconSize: 20,
    dropdownColor: Kt.raised,
    borderRadius: BorderRadius.circular(18),
    decoration: InputDecoration(
      labelText: widget.other == null ? null : who,
      isDense: true,
      border: InputBorder.none,
      contentPadding: EdgeInsets.zero,
    ),
    items: [
      for (final l in timer.laps)
        DropdownMenuItem(
          value: l.number,
          child: Text(
            '${l.number}: ${formatLap(l.durationUs)}',
            overflow: TextOverflow.ellipsis,
            style: Kt.time(
              19,
              color: identical(l, timer.best) ? Kt.best : Kt.text,
            ),
          ),
        ),
    ],
    onChanged: (n) => onChanged(timer.laps.firstWhere((l) => l.number == n)),
  );
}
