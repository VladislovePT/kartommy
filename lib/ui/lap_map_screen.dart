import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/analysis.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'track_detail_screen.dart';
import 'track_map.dart';

enum _View { time, speed, lines }

/// Two laps on the satellite photo: where time was lost, speed, and the lines
/// driven.
class LapMapScreen extends StatefulWidget {
  const LapMapScreen({
    super.key,
    required this.app,
    required this.timer,
    required this.samples,
    this.lapNumber,
  });

  final AppController app;
  final LapTimer timer;
  final List<Sample> samples;
  final int? lapNumber;

  static bool canCompare(LapTimer timer) =>
      timer.laps.length > 1 && timer.best != null;

  @override
  State<LapMapScreen> createState() => _LapMapScreenState();
}

class _LapMapScreenState extends State<LapMapScreen>
    with SingleTickerProviderStateMixin {
  final _map = MapController();
  late Lap _reference = widget.timer.best!;
  late Lap _lap;
  LapComparison? _comparison;
  _View _view = _View.time;

  /// Seconds into the lap. Both karts are drawn at this moment. Kept apart
  /// from setState, so that playing redraws only what moves.
  final _clock = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_tick);
  Duration _ticked = Duration.zero;
  static const _speeds = [0.25, 0.5, 1.0, 2.0];
  double _speed = 1;
  bool _follow = false;
  StreamSubscription<MapEvent>? _gestures;

  /// The corner being replayed on its own, with both karts entering together.
  Zone? _zone;

  List<Lap> get _laps => widget.timer.laps;

  @override
  void initState() {
    super.initState();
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
    _gestures = _map.mapEventStream.listen((e) {
      // Moving the map by hand takes over from following the kart.
      if (_follow && e is MapEventMoveStart) setState(() => _follow = false);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _gestures?.cancel();
    _clock.dispose();
    _map.dispose();
    super.dispose();
  }

  void _compare() {
    final finish = widget.timer.track.finish;
    final a = LapTrace.build(widget.samples, _lap, finish);
    final b = LapTrace.build(widget.samples, _reference, finish);
    _comparison = a == null || b == null ? null : LapComparison(a, b);
    _ticker.stop();
    _zone = null;
    _clock.value = 0;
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

  void _tick(Duration elapsed) {
    final step = (elapsed - _ticked).inMicroseconds / 1e6 * _speed;
    _ticked = elapsed;
    final next = _clock.value + step;
    _clock.value = min(next, _end);
    if (_follow) _centre();
    if (next >= _end) setState(_ticker.stop);
  }

  void _togglePlay() => setState(() {
    if (_ticker.isActive) {
      _ticker.stop();
      return;
    }
    if (_clock.value >= _end) _clock.value = _start;
    _ticked = Duration.zero;
    _ticker.start();
  });

  void _centre() {
    final (lat, lon) = _comparison!.lap.positionAt(_clock.value);
    _map.move(LatLng(lat, lon), _map.camera.zoom);
  }

  void _toggleFollow() {
    setState(() => _follow = !_follow);
    if (!_follow) return;
    final (lat, lon) = _comparison!.lap.positionAt(_clock.value);
    _map.move(LatLng(lat, lon), max(_map.camera.zoom, 19));
  }

  void _wholeLap() {
    setState(() {
      _zone = null;
      _follow = false;
    });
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
    setState(() {
      _ticker.stop();
      _follow = false;
      _zone = zone;
      _clock.value = _start;
    });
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
              valueListenable: _clock,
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
        Positioned(right: 8, bottom: 26, child: _controls()),
      ],
    );
  }

  Widget _controls() => Row(
    children: [
      IconButton.filled(
        tooltip: _follow ? 'Stop following the kart' : 'Follow the kart',
        style: IconButton.styleFrom(
          backgroundColor: _follow ? Kt.slow : Kt.background,
          foregroundColor: _follow ? Colors.black : Kt.text,
        ),
        onPressed: _toggleFollow,
        icon: const Icon(Icons.my_location),
      ),
      TextButton(
        style: TextButton.styleFrom(
          backgroundColor: Kt.background,
          foregroundColor: Kt.text,
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: () => setState(
          () =>
              _speed = _speeds[(_speeds.indexOf(_speed) + 1) % _speeds.length],
        ),
        child: Text(
          switch (_speed) {
            0.25 => '¼×',
            0.5 => '½×',
            _ => '${_speed.round()}×',
          },
          semanticsLabel: 'Speed $_speed',
          textScaler: TextScaler.noScaling,
          style: const TextStyle(fontSize: 17),
        ),
      ),
      const SizedBox(width: 4),
      IconButton.filled(
        tooltip: _ticker.isActive ? 'Pause' : 'Play both karts',
        iconSize: 32,
        onPressed: _togglePlay,
        icon: Icon(_ticker.isActive ? Icons.pause : Icons.play_arrow),
      ),
    ],
  );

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
                'Lap ${lap.number}',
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
      Text(text, style: const TextStyle(fontSize: 12)),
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
            Expanded(child: _picker(_lap, (l) => _pick(lap: l))),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text('vs', style: Kt.label),
            ),
            Expanded(child: _picker(_reference, (l) => _pick(reference: l))),
          ],
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder(
          valueListenable: _clock,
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
              child: Text(
                'Lap ${_lap.number} is $gap\n'
                '${(c.lap.speed[cursor] * 3.6).round()} km/h, lap '
                '${_reference.number} did '
                '${(c.refSpeed[cursor] * 3.6).round()} here',
                style: Kt.label.copyWith(fontFeatures: Kt.digits),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _DeltaChart(
          comparison: c,
          cursor: cursor,
          onMoved: (i) {
            if (_zone != null) setState(() => _zone = null);
            _clock.value = c.lap.time[i];
            if (_follow) _centre();
          },
        ),
      ],
    );
  }

  Widget _picker(Lap value, ValueChanged<Lap> onChanged) =>
      DropdownButtonFormField<int>(
        // Rebuilt when the other picker swaps the laps.
        key: ValueKey((identical(value, _lap), value.number)),
        initialValue: value.number,
        isExpanded: true,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        items: [
          for (final l in _laps)
            DropdownMenuItem(
              value: l.number,
              child: Text(
                '${l.number}:  ${formatLap(l.durationUs)}',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFeatures: Kt.digits,
                  color: identical(l, widget.timer.best) ? Kt.best : Kt.text,
                ),
              ),
            ),
        ],
        onChanged: (n) => onChanged(_laps.firstWhere((l) => l.number == n)),
      );
}

/// Seconds behind the other lap, along the lap.
class _DeltaChart extends StatelessWidget {
  const _DeltaChart({
    required this.comparison,
    required this.cursor,
    required this.onMoved,
  });

  final LapComparison comparison;
  final int cursor;
  final ValueChanged<int> onMoved;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void move(Offset at) {
        final metres =
            (at.dx / box.maxWidth).clamp(0.0, 1.0) *
            comparison.lap.distance.last;
        final i = comparison.lap.distance.indexWhere((d) => d >= metres);
        onMoved(i < 0 ? comparison.lap.length - 1 : i);
      }

      return Semantics(
        label: 'Time difference along the lap',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => move(d.localPosition),
          onHorizontalDragUpdate: (d) => move(d.localPosition),
          child: CustomPaint(
            size: Size(box.maxWidth, 90),
            painter: _DeltaPainter(
              comparison,
              cursor,
              DefaultTextStyle.of(context).style
                  .copyWith(fontSize: 10, color: Kt.muted),
            ),
          ),
        ),
      );
    },
  );
}

class _DeltaPainter extends CustomPainter {
  _DeltaPainter(this.c, this.cursor, this.label);

  final LapComparison c;
  final int cursor;
  final TextStyle label;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(area, const Radius.circular(8)),
      Paint()..color = Kt.panel,
    );
    final top = max(c.delta.reduce(max), 0.05) * 1.15;
    final bottom = min(c.delta.reduce(min), -0.05) * 1.15;
    double x(int i) => c.lap.distance[i] / c.lap.distance.last * size.width;
    // Slower is up, as on a delta display.
    double y(double d) => (top - d) / (top - bottom) * size.height;
    canvas.drawLine(
      Offset(0, y(0)),
      Offset(size.width, y(0)),
      Paint()..color = Kt.muted.withValues(alpha: 0.5),
    );
    final path = Path()..moveTo(0, y(c.delta.first));
    for (var i = 1; i < c.lap.length; i++) {
      path.lineTo(x(i), y(c.delta[i]));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Kt.slow
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    canvas.drawLine(
      Offset(x(cursor), 0),
      Offset(x(cursor), size.height),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 1.5,
    );
    for (final z in c.zones) {
      final text = TextPainter(
        text: TextSpan(text: z.name.replaceFirst('Corner ', ''), style: label),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(x(z.apex) - text.width / 2, size.height - text.height - 2),
      );
    }
  }

  @override
  bool shouldRepaint(_DeltaPainter old) => old.c != c || old.cursor != cursor;
}
