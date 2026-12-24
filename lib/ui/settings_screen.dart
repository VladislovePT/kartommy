import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/analysis.dart';
import '../core/lap_timer.dart';
import '../core/map_style.dart';
import '../core/race_simulator.dart';
import '../core/venues.dart';
import 'glass.dart';
import 'pages.dart';
import 'sync_screen.dart';
import 'theme.dart';
import 'track_map.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen(this.app, {super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final style = app.mapStyle;
      String pixels(double v) =>
          '${v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')} px';
      String percent(double v) => '${(v * 100).round()}%';

      Widget slider(
        String label,
        double value,
        (double, double) range,
        double step,
        String Function(double) text,
        MapStyle Function(double) change,
      ) => _Slider(
        label: label,
        value: value,
        range: range,
        step: step,
        text: text,
        onChanged: (v) => app.setMapStyle(change(v), save: false),
        onDone: () => app.setMapStyle(app.mapStyle),
      );

      return MapPage(
        open: 0.62,
        bar: const TopBar(title: 'Settings'),
        map: (context, covered) =>
            MapStyleScope(style: style, child: _Preview(covered)),
        children: [
          if (app.sync case final sync?) ...[
            SyncTile(sync),
            const SizedBox(height: 16),
          ],
          const _Title('Ghost kart'),
          _Slider(
            label: 'Head start',
            value: app.ghostLeadMs.toDouble(),
            range: (0, AppController.maxGhostLeadMs.toDouble()),
            step: 50,
            text: (v) => '${v.round()} ms',
            onChanged: (v) => app.setGhostLead(v.round(), save: false),
            onDone: () => app.setGhostLead(app.ghostLeadMs),
          ),
          const Text(
            'In live timing, the ghost button shows your best lap driving in '
            'front of you.',
            style: Kt.label,
          ),
          const SizedBox(height: 16),
          const _Title('Track line'),
          slider(
            'Width',
            style.trackWidth,
            MapStyle.trackWidths,
            0.5,
            pixels,
            (v) => style.copyWith(trackWidth: v),
          ),
          slider(
            'Opacity',
            style.trackOpacity,
            MapStyle.opacities,
            0.01,
            percent,
            (v) => style.copyWith(trackOpacity: v),
          ),
          const SizedBox(height: 12),
          const _Title('Lap lines'),
          slider(
            'Width',
            style.lapWidth,
            MapStyle.lapWidths,
            0.25,
            pixels,
            (v) => style.copyWith(lapWidth: v),
          ),
          slider(
            'Opacity',
            style.lapOpacity,
            MapStyle.opacities,
            0.01,
            percent,
            (v) => style.copyWith(lapOpacity: v),
          ),
          const SizedBox(height: 12),
          const _Title('Kart triangle'),
          slider(
            'Size',
            style.kartSize,
            MapStyle.kartSizes,
            1,
            pixels,
            (v) => style.copyWith(kartSize: v),
          ),
          const Text(
            'From ${KartArrow.labelFrom} px the triangle also shows '
            'the lap number.',
            style: Kt.label,
          ),
          const SizedBox(height: 12),
          const _Title('Magnifier'),
          slider(
            'Size',
            style.lensSize,
            MapStyle.lensSizes,
            0.05,
            percent,
            (v) => style.copyWith(lensSize: v),
          ),
          const Text(
            'For the lights style. You can also pinch the magnifier itself.',
            style: Kt.label,
          ),
          const SizedBox(height: 12),
          Card(
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              title: const Text('Full glass effect'),
              subtitle: const Text(
                'Panes blur and bend the map behind them. Can make the app '
                'stutter and uses more battery.',
              ),
              value: app.fullGlass,
              onChanged: Glass.canBend ? app.setFullGlass : null,
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: style == const MapStyle()
                ? null
                : () => app.setMapStyle(const MapStyle()),
            child: const Text('Back to the standard look'),
          ),
        ],
      );
    },
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.titleMedium);
}

class _Slider extends StatelessWidget {
  const _Slider({
    required this.label,
    required this.value,
    required this.range,
    required this.step,
    required this.text,
    required this.onChanged,
    required this.onDone,
  });

  final String label;
  final double value, step;
  final (double, double) range;
  final String Function(double) text;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 72, child: Text(label, style: Kt.label)),
      Expanded(
        child: Semantics(
          label: label,
          child: Slider(
            value: value,
            min: range.$1,
            max: range.$2,
            semanticFormatterCallback: text,
            onChanged: (v) => onChanged(
              ((v / step).round() * step).clamp(range.$1, range.$2),
            ),
            onChangeEnd: (_) => onDone(),
          ),
        ),
      ),
      SizedBox(
        width: 72,
        child: Text(
          text(value),
          textAlign: TextAlign.end,
          style: const TextStyle(fontFeatures: Kt.digits),
        ),
      ),
    ],
  );
}

/// A corner of Batalha with two simulated laps, drawn the way real ones are.
class _Preview extends StatefulWidget {
  const _Preview(this.covered);

  final EdgeInsets covered;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  static final _outline = [
    for (final (lat, lon) in batalha.outline) LatLng(lat, lon),
  ];
  late final LapComparison _laps = _simulate();

  static LapComparison _simulate() {
    final sim = RaceSimulator(
      batalha.outline,
      startUs: 0,
      laps: 2,
      mistakes: exampleMistakes,
    );
    final samples = [
      for (var i = 0; i / 25 < sim.duration; i++) sim.sampleAt(i / 25),
    ];
    final track = batalha.layouts.first;
    final laps = LapTimer.replay(track, samples).laps;
    LapTrace trace(int i) => LapTrace.build(samples, laps[i], track.finish)!;
    return LapComparison(trace(1), trace(0));
  }

  @override
  Widget build(BuildContext context) {
    final style = MapStyleScope.of(context);
    // The corner where the simulated laps are furthest apart.
    final zone = _laps.zones.reduce(
      (a, b) => a.lossSeconds > b.lossSeconds ? a : b,
    );
    List<LatLng> line(LapTrace t) => [
      for (var i = 0; i < t.length; i++)
        () {
          final (lat, lon) = t.position(i);
          return LatLng(lat, lon);
        }(),
    ];
    final lap = line(_laps.lap);
    return TrackMap(
      insets: widget.covered,
      center: lap[zone.apex],
      fit: lap.sublist(zone.first, zone.last + 1),
      overlays: [
        TrackOutline(_outline),
        LapLines([
          Polyline(
            points: line(_laps.reference),
            color: Kt.best,
            strokeWidth: style.referenceWidth,
          ),
          Polyline(
            points: lap,
            color: Kt.slow,
            strokeWidth: style.lapWidth,
            borderColor: Colors.black87,
            borderStrokeWidth: style.lapWidth / 4.5,
          ),
        ]),
        MarkerLayer(
          markers: [
            kartMarker(
              _laps.reference,
              _laps.lap.time[zone.apex],
              Kt.best,
              style,
            ),
            kartMarker(
              _laps.lap,
              _laps.lap.time[zone.apex],
              Colors.white,
              style,
            ),
          ],
        ),
      ],
    );
  }
}
