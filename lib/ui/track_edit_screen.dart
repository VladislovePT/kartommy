import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../app_controller.dart';
import '../core/sample.dart';
import '../core/track.dart';
import 'glass.dart';
import 'pages.dart';
import 'theme.dart';
import 'track_map.dart';

/// Puts the start/finish and sector lines on the map. Lines go under the
/// crosshair, or where the kart is now.
class TrackEditScreen extends StatefulWidget {
  const TrackEditScreen(
    this.app, {
    super.key,
    this.track,
    this.trace = const [],
  });

  final AppController app;
  final Track? track;

  /// A recorded drive to place lines on. It also gives the driving direction.
  final List<Sample> trace;

  @override
  State<TrackEditScreen> createState() => _TrackEditScreenState();
}

class _TrackEditScreenState extends State<TrackEditScreen> {
  final _map = MapController();
  late final _name = TextEditingController(text: widget.track?.name);
  late Gate? _finish = widget.track?.finish;
  late final List<Gate> _sectors = [...?widget.track?.sectors];

  /// 0 is start/finish, 1 and up are sector lines.
  int _active = 0;

  @override
  void dispose() {
    _name.dispose();
    _map.dispose();
    super.dispose();
  }

  Gate? get _gate => _active == 0
      ? _finish
      : _active <= _sectors.length
      ? _sectors[_active - 1]
      : null;

  void _set(Gate gate) => setState(() {
    if (_active == 0) {
      _finish = gate;
    } else if (_active <= _sectors.length) {
      _sectors[_active - 1] = gate;
    } else {
      _sectors.add(gate);
    }
  });

  void _placeAtCrosshair() {
    final c = _map.camera.center;
    var lat = c.latitude, lon = c.longitude;
    var heading = _gate?.heading ?? 0;
    // Close to a recorded drive, use its exact position and direction.
    Sample? nearest;
    var distance = 15.0;
    for (final s in widget.trace) {
      if (!s.usable || s.speed < 3) continue;
      final d = toMetres(s.latitude, s.longitude, lat, lon).magnitude;
      if (d < distance) {
        distance = d;
        nearest = s;
      }
    }
    if (nearest != null) {
      lat = nearest.latitude;
      lon = nearest.longitude;
      heading = nearest.heading;
    }
    _set(
      Gate(
        latitude: lat,
        longitude: lon,
        heading: heading,
        width: _gate?.width ?? 16,
      ),
    );
  }

  void _placeAtKart(Sample s) {
    _set(
      Gate(
        latitude: s.latitude,
        longitude: s.longitude,
        // A parked kart has no direction, so keep the one already set.
        heading: s.headingKnown ? s.heading : _gate?.heading ?? 0,
        width: _gate?.width ?? 16,
      ),
    );
    _map.move(LatLng(s.latitude, s.longitude), _map.camera.zoom);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final finish = _finish;
    if (finish == null || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            finish == null
                ? 'Place the start/finish line first.'
                : 'Give the track a name first.',
          ),
        ),
      );
      return;
    }
    final track = Track(
      id: widget.track?.id ?? '${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      finish: finish,
      sectors: _sectors,
    );
    await widget.app.saveTrack(track);
    if (mounted) Navigator.pop(context, track);
  }

  LatLng get _start {
    final kart = widget.app.latest.value;
    if (_finish case final f?) return LatLng(f.latitude, f.longitude);
    if (kart != null && kart.positionValid) {
      return LatLng(kart.latitude, kart.longitude);
    }
    return const LatLng(38.75, -9.2);
  }

  @override
  Widget build(BuildContext context) {
    final gate = _gate;
    return Scaffold(
      // The name field is at the top, so the keyboard may cover the controls.
      resizeToAvoidBottomInset: false,
      appBar: TopBar(
        title: widget.track == null ? 'New track' : 'Edit track',
        actions: [
          Glass(
            radius: 24,
            child: SizedBox(
              height: 48,
              child: TextButton(
                onPressed: _save,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('Save', style: TextStyle(fontSize: 17)),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Track name',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: widget.app.latest,
              builder: (context, kart, _) => Stack(
                children: [
                  TrackMap(
                    controller: _map,
                    center: _start,
                    trace: widget.trace,
                    fitTrace: widget.trace.isNotEmpty && widget.track == null,
                    finish: _finish,
                    sectors: _sectors,
                    kart: kart,
                  ),
                  const IgnorePointer(
                    child: Center(
                      child: Icon(
                        Icons.add,
                        size: 44,
                        color: Colors.white,
                        shadows: [Shadow(blurRadius: 4)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ConstrainedBox(
            // Always leaves room for the map, also with large text.
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.45,
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i <= _sectors.length + 1; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(
                                  i == 0
                                      ? 'Start/finish'
                                      : i <= _sectors.length
                                      ? 'Sector line $i'
                                      : 'Add sector line',
                                ),
                                selected: _active == i,
                                onSelected: (_) => setState(() => _active = i),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: _placeAtCrosshair,
                            child: Text(
                              gate == null ? 'Place here' : 'Move here',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ValueListenableBuilder(
                          valueListenable: widget.app.latest,
                          builder: (context, kart, _) => OutlinedButton(
                            onPressed: kart == null || !kart.usable
                                ? null
                                : () => _placeAtKart(kart),
                            child: const Text(
                              'At the kart',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (gate != null) ...[
                      const SizedBox(height: 8),
                      _slider(
                        'Direction',
                        gate.heading % 360,
                        0,
                        360,
                        '°',
                        (v) => _set(gate.copyWith(heading: v)),
                      ),
                      _slider(
                        'Width',
                        gate.width,
                        6,
                        40,
                        ' m',
                        (v) => _set(gate.copyWith(width: v)),
                      ),
                      if (_active > 0)
                        TextButton(
                          onPressed: () => setState(() {
                            _sectors.removeAt(_active - 1);
                            _active = 0;
                          }),
                          child: const Text('Remove this sector line'),
                        ),
                    ] else
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'Move the map until the cross is on the track, then place '
                          'the line. The short stroke must point the way you drive.',
                          style: Kt.label,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    String unit,
    ValueChanged<double> onChanged,
  ) => Row(
    children: [
      SizedBox(width: 84, child: Text(label, style: Kt.label)),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ),
      SizedBox(
        width: 48,
        child: Text('${value.round()}$unit', textAlign: TextAlign.end),
      ),
    ],
  );
}
