import 'dart:math';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/analysis.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import 'delta_chart.dart';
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
  late Lap _reference;
  late Lap _lap;
  LapComparison? _comparison;
  _View _view = _View.time;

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
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: _line(_comparison!.lap),
        padding: const EdgeInsets.all(32),
        maxZoom: 19,
      ),
    );
  }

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
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: _line(_comparison!.lap, zone.first, zone.last),
        padding: const EdgeInsets.all(48),
        maxZoom: 20,
      ),
    );
  }

  static const _losing = Kt.danger, _losingLittle = Color(0xFFFFA04D);

  Color _colour(LapComparison c, int i, double slowest, double fastest) {
    switch (_view) {
      case _View.lines:
        return Kt.slow;
      case _View.speed:
        final f = (c.lap.speed[i] - slowest) / max(fastest - slowest, 1);
        // In steps, so that neighbouring points can share one line.
        return HSVColor.fromAHSV(1, (f * 10).round() * 12, 0.85, 1).toColor();
      case _View.time:
        final rate = c.lossRate(i);
        if (rate > 0.006) return _losing;
        if (rate > 0.002) return _losingLittle;
        return rate < -0.002 ? Kt.good : Colors.white;
    }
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Compare laps'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => SettingsScreen(widget.app)),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: c == null
          ? const Center(child: Text('There is too little GPS data here.'))
          : OrientationBuilder(
              builder: (context, orientation) => Flex(
                direction: orientation == Orientation.portrait
                    ? Axis.vertical
                    : Axis.horizontal,
                children: [
                  Expanded(flex: 6, child: _mapArea(c)),
                  Expanded(flex: 5, child: _panel(c)),
                ],
              ),
            ),
    );
  }

  Widget _mapArea(LapComparison c) {
    final style = MapStyleScope.of(context);
    final points = _line(c.lap);
    final named = c.zones.where((z) => !z.name.startsWith('Corner'));
    return Stack(
      children: [
        TrackMap(
          controller: _map,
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
        ),
        Positioned(
          left: 8,
          top: 8,
          child: SegmentedButton<_View>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              backgroundColor: Kt.background.withValues(alpha: 0.85),
              selectedBackgroundColor: Kt.slow,
              selectedForegroundColor: Colors.black,
            ),
            segments: const [
              ButtonSegment(value: _View.time, label: Text('Time')),
              ButtonSegment(value: _View.speed, label: Text('Speed')),
              ButtonSegment(value: _View.lines, label: Text('Lines')),
            ],
            selected: {_view},
            onSelectionChanged: (s) => setState(() => _view = s.first),
          ),
        ),
        Positioned(left: 8, bottom: 8, child: _legend(c)),
        Positioned(
          right: 8,
          bottom: 26,
          child: ReplayControls(_replay, playLabel: 'Play both karts'),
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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Kt.background.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (colour, text) in entries)
              _entry(Container(width: 14, height: 4, color: colour), text),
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
          ],
        ),
      ),
    );
  }

  static Widget _entry(Widget sign, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      sign,
      const SizedBox(width: 6),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 130),
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
      ),
    ],
  );

  Widget _panel(LapComparison c) {
    final lost =
        c.zones.where((z) => z.lossSeconds >= LapComparison.minLoss).toList()
          ..sort((a, b) => b.lossSeconds.compareTo(a.lossSeconds));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: _picker(
                _lap,
                widget.timer,
                widget.who,
                (l) => _pick(lap: l),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text('vs', style: Kt.label),
            ),
            Expanded(
              child: _picker(
                _reference,
                _otherTimer,
                widget.other?.who,
                (l) => _pick(reference: l),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder(
          valueListenable: _replay.clock,
          builder: (context, now, _) => _moment(c, now),
        ),
        const SizedBox(height: 4),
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
        const SizedBox(height: 20),
        Text(
          lost.isEmpty ? 'No clear time lost anywhere' : 'Where time was lost',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (final z in lost)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                title: Text(z.name),
                subtitle: Text(
                  z.slips.isEmpty
                      ? 'A little slower all the way through'
                      : z.slips.map((s) => s.text).join('\n'),
                ),
                trailing: Text(
                  formatDelta((z.lossSeconds * 1e6).round()),
                  style: Kt.time(20, color: _losingLittle),
                ),
                onTap: () => _show(z),
              ),
            ),
          ),
      ],
    );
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
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatDelta((delta * 1e6).round()),
              style: Kt.time(
                30,
                color: delta.abs() < 0.005
                    ? Kt.text
                    : delta > 0
                    ? _losingLittle
                    : Kt.good,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(switch (widget.other) {
                null =>
                  'Lap ${_lap.number} is $gap\n'
                      '$speed km/h, lap ${_reference.number} did '
                      '$refSpeed here',
                final other =>
                  '${widget.who}: $gap, $speed km/h\n'
                      '${other.who}: $refSpeed km/h here',
              }, style: Kt.label.copyWith(fontFeatures: Kt.digits)),
            ),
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
    decoration: InputDecoration(
      labelText: widget.other == null ? null : who,
      border: const OutlineInputBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    items: [
      for (final l in timer.laps)
        DropdownMenuItem(
          value: l.number,
          child: Text(
            '${l.number}:  ${formatLap(l.durationUs)}',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFeatures: Kt.digits,
              color: identical(l, timer.best) ? Kt.best : Kt.text,
            ),
          ),
        ),
    ],
    onChanged: (n) => onChanged(timer.laps.firstWhere((l) => l.number == n)),
  );
}
