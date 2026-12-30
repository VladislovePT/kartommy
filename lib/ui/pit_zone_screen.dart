import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/pit_zone.dart';
import '../core/sample.dart';
import '../core/track.dart';
import 'glass.dart';
import 'pages.dart';
import 'theme.dart';
import 'track_map.dart';

/// The pit lane on the map.
class PitZoneLayer extends StatelessWidget {
  const PitZoneLayer(this.zone, {super.key});

  final PitZone zone;

  @override
  Widget build(BuildContext context) => PolygonLayer(
    polygons: [
      Polygon(
        points: [for (final (lat, lon) in zone.corners) LatLng(lat, lon)],
        color: Kt.slow.withValues(alpha: 0.35),
        borderColor: Kt.slow,
        borderStrokeWidth: 2.5,
      ),
    ],
  );
}

/// Draws the pit zone corner by corner. A corner goes under the crosshair, or
/// where the RaceBox is now.
class PitZoneScreen extends StatefulWidget {
  const PitZoneScreen(this.app, this.track, {super.key});

  final AppController app;
  final Track track;

  @override
  State<PitZoneScreen> createState() => _PitZoneScreenState();
}

class _PitZoneScreenState extends State<PitZoneScreen> {
  final _map = MapController();
  late List<(double, double)> _corners = [
    ...?widget.app.pitZone(widget.track)?.corners,
  ];
  int _active = 0;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  void _box() {
    final c = _map.camera.center;
    setState(() {
      _corners = PitZone.box(
        c.latitude,
        c.longitude,
        widget.track.finish.heading,
      ).corners;
      _active = 0;
    });
  }

  void _move((double, double) to) =>
      setState(() => _corners = [..._corners]..[_active] = to);

  void _moveToCrosshair() {
    final c = _map.camera.center;
    _move((c.latitude, c.longitude));
  }

  void _select(int i) {
    setState(() => _active = i);
    _map.move(LatLng(_corners[i].$1, _corners[i].$2), _map.camera.zoom);
  }

  /// Halfway to the next one.
  void _add() {
    final (a, b) = (
      _corners[_active],
      _corners[(_active + 1) % _corners.length],
    );
    _corners = [..._corners]
      ..insert(_active + 1, ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2));
    _select(_active + 1);
  }

  void _remove() => setState(() {
    _corners = [..._corners]..removeAt(_active);
    _active %= _corners.length;
  });

  Future<void> _save() async {
    if (_corners.length < 3) return;
    await widget.app.setPitZone(widget.track, PitZone(_corners));
    if (mounted) Navigator.pop(context);
  }

  Future<void> _reset() async {
    await widget.app.setPitZone(widget.track, null);
    if (mounted) Navigator.pop(context);
  }

  LatLng get _center {
    if (_corners.isNotEmpty) {
      return LatLng(_corners.first.$1, _corners.first.$2);
    }
    return LatLng(widget.track.finish.latitude, widget.track.finish.longitude);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: TopBar(
      title: 'Pit zone',
      actions: [
        if (_corners.isNotEmpty)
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
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: widget.app.latest,
            builder: (context, kart, _) => Stack(
              children: [
                TrackMap(
                  controller: _map,
                  center: _center,
                  zoom: 19,
                  finish: widget.track.finish,
                  kart: kart,
                  overlays: [
                    if (_corners.length > 2) PitZoneLayer(PitZone(_corners)),
                    MarkerLayer(
                      rotate: true,
                      markers: [
                        for (final (i, (lat, lon)) in _corners.indexed)
                          Marker(
                            point: LatLng(lat, lon),
                            width: 40,
                            height: 40,
                            child: _Corner(
                              i + 1,
                              active: i == _active,
                              onTap: () => _select(i),
                            ),
                          ),
                      ],
                    ),
                  ],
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
                children: _corners.isEmpty ? _start() : _edit(),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  List<Widget> _start() => [
    const Text(
      'Move the map until the cross is in the middle of the pit lane.',
      style: Kt.label,
    ),
    const SizedBox(height: 12),
    FilledButton(onPressed: _box, child: const Text('Draw the zone here')),
  ];

  List<Widget> _edit() => [
    Text(
      'Corner ${_active + 1} of ${_corners.length}. Tap another corner on the '
      'map to choose it. The ends of the zone belong on the lines where the pit '
      'time begins and ends.',
      style: Kt.label,
    ),
    const SizedBox(height: 12),
    Row(
      children: [
        Expanded(
          child: FilledButton(
            onPressed: _moveToCrosshair,
            child: const Text('Move here', textAlign: TextAlign.center),
          ),
        ),
        const SizedBox(width: 8),
        ValueListenableBuilder<Sample?>(
          valueListenable: widget.app.latest,
          builder: (context, kart, _) => OutlinedButton(
            onPressed: kart == null || !kart.usable
                ? null
                : () => _move((kart.latitude, kart.longitude)),
            child: const Text('At the RaceBox', textAlign: TextAlign.center),
          ),
        ),
      ],
    ),
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      children: [
        TextButton(onPressed: _add, child: const Text('Add a corner')),
        TextButton(
          onPressed: _corners.length > 3 ? _remove : null,
          child: const Text('Remove this corner'),
        ),
        if (widget.app.ownPitZone(widget.track))
          TextButton(onPressed: _reset, child: const Text('Reset the zone')),
      ],
    ),
  ];
}

class _Corner extends StatelessWidget {
  const _Corner(this.number, {required this.active, required this.onTap});

  final int number;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Corner $number',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Container(
          width: active ? 24 : 16,
          height: active ? 24 : 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? Kt.danger : Kt.slow,
            border: Border.all(color: Colors.black, width: 2),
          ),
        ),
      ),
    ),
  );
}
