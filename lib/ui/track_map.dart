import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../core/analysis.dart';
import '../core/map_style.dart';
import '../core/sample.dart';
import '../core/track.dart';
import '../core/venues.dart';
import 'glass.dart';
import 'theme.dart';

enum MapLayer { satellite, street, lights }

/// The map used for setting up tracks and looking at sessions.
class TrackMap extends StatefulWidget {
  const TrackMap({
    super.key,
    required this.center,
    this.zoom = 17,
    this.controller,
    this.trace = const [],
    this.highlight = const [],
    this.finish,
    this.sectors = const [],
    this.kart,
    this.fitTrace = false,
    this.fit = const [],
    this.overlays = const [],
    this.insets = EdgeInsets.zero,
    this.layer,
  });

  final LatLng center;
  final double zoom;
  final MapController? controller;
  final List<Sample> trace;
  final List<Sample> highlight;
  final Gate? finish;
  final List<Gate> sectors;
  final Sample? kart;
  final bool fitTrace;

  /// Shows all of these points at first.
  final List<LatLng> fit;

  /// Extra map layers, drawn above the timing lines.
  final List<Widget> overlays;

  /// The parts of the map that something else covers.
  final EdgeInsets insets;

  /// What to draw below the lines. Null lets the map have its own button.
  final MapLayer? layer;

  /// Room around a track that is shown whole.
  static EdgeInsets padding(EdgeInsets insets, [double around = 28]) =>
      insets + EdgeInsets.all(around);

  /// Turns a track that is longer from west to east upright on an upright
  /// phone, so that it fills the screen.
  static double rotationFor(List<LatLng> points, BoxConstraints room) {
    if (points.length < 2) return 0;
    final (width, height) = sizeOf(points);
    return width > height * 1.15 && room.maxHeight > room.maxWidth ? 90 : 0;
  }

  /// West to east and south to north, in degrees of latitude.
  static (double, double) sizeOf(List<LatLng> points) {
    final b = LatLngBounds.fromPoints(points);
    return ((b.east - b.west) * cos(b.center.latitudeInRad), b.north - b.south);
  }

  /// Lets tests draw saved map pictures instead of downloading them.
  @visibleForTesting
  static TileProvider? testTiles;

  @override
  State<TrackMap> createState() => _TrackMapState();
}

class _TrackMapState extends State<TrackMap> {
  bool _own = true;
  bool get _satellite => switch (widget.layer) {
    null => _own,
    final layer => layer == MapLayer.satellite,
  };

  bool get _lights => widget.layer == MapLayer.lights;

  static List<LatLng> _points(List<Sample> samples) => [
    for (final s in samples)
      if (s.positionValid) LatLng(s.latitude, s.longitude),
  ];

  static List<Polyline> _gate(Gate g, Color color) {
    final ends = [for (final (lat, lon) in g.ends) LatLng(lat, lon)];
    final (tipLat, tipLon) = _ahead(g, g.width * 0.6);
    return [
      Polyline(
        points: ends,
        color: color,
        strokeWidth: 5,
        borderColor: Colors.black,
        borderStrokeWidth: 1.5,
      ),
      Polyline(
        points: [LatLng(g.latitude, g.longitude), LatLng(tipLat, tipLon)],
        color: color,
        strokeWidth: 2.5,
        borderColor: Colors.black,
        borderStrokeWidth: 1,
      ),
    ];
  }

  static (double, double) _ahead(Gate g, double metres) {
    // The right-hand end of a gate turned 90° left points straight ahead.
    final (lat, lon) = g
        .copyWith(heading: g.heading - 90, width: metres * 2)
        .ends[1];
    return (lat, lon);
  }

  @override
  Widget build(BuildContext context) {
    final style = MapStyleScope.of(context);
    final trace = _points(widget.trace);
    final highlight = _points(widget.highlight);
    final fit = widget.fitTrace ? trace : widget.fit;
    // Most of the countryside has photos up to zoom 18, known tracks closer.
    final imageryZoom =
        venueAt(widget.center.latitude, widget.center.longitude)?.imageryZoom ??
        18;
    return LayoutBuilder(
      builder: (context, room) => Stack(
        children: [
          FlutterMap(
            // Fitted again when the phone is turned.
            key: ValueKey(
              fit.isEmpty ? null : MediaQuery.orientationOf(context),
            ),
            mapController: widget.controller,
            options: MapOptions(
              initialCenter: widget.center,
              initialZoom: widget.zoom,
              initialRotation: TrackMap.rotationFor(fit, room),
              initialCameraFit: fit.length > 1
                  ? CameraFit.coordinates(
                      coordinates: fit,
                      padding: TrackMap.padding(widget.insets),
                      maxZoom: 19,
                    )
                  : null,
              maxZoom: 21,
              backgroundColor: _lights ? Colors.black : Kt.panel,
              backgroundGridOptions: _lights
                  ? null
                  : const PlaceholderGridOptions(),
            ),
            children: [
              if (!_lights)
                MapTiles(
                  key: ValueKey(_satellite),
                  satellite: _satellite,
                  imageryZoom: imageryZoom,
                ),
              if (trace.length > 1)
                LapLines([
                  Polyline(
                    points: trace,
                    color: Colors.white,
                    strokeWidth: style.lapWidth * 4 / 9,
                  ),
                ]),
              if (highlight.length > 1)
                LapLines([
                  Polyline(
                    points: highlight,
                    color: Kt.best,
                    strokeWidth: style.lapWidth * 7 / 9,
                  ),
                ]),
              PolylineLayer(
                polylines: [
                  for (final s in widget.sectors) ..._gate(s, Kt.slow),
                  if (widget.finish != null) ..._gate(widget.finish!, Kt.good),
                ],
              ),
              if (widget.kart case final k? when k.positionValid)
                if (k.headingKnown)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(k.latitude, k.longitude),
                        width: style.kartSize,
                        height: style.kartSize,
                        child: KartArrow(heading: k.heading, color: Kt.danger),
                      ),
                    ],
                  )
                else
                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: LatLng(k.latitude, k.longitude),
                        radius: style.kartSize / 4,
                        color: Kt.danger,
                        borderColor: Colors.white,
                        borderStrokeWidth: 2,
                      ),
                    ],
                  ),
              ...widget.overlays,
            ],
          ),
          if (!_lights)
            Positioned.fill(
              child: MapCredit(padding: widget.insets.copyWith(top: 0)),
            ),
          if (widget.layer == null)
            Positioned(
              top: widget.insets.top + 12,
              right: widget.insets.right + 12,
              child: GlassIconButton(
                tooltip: _satellite
                    ? 'Show street map'
                    : 'Show satellite photo',
                onPressed: () => setState(() => _own = !_own),
                icon: _satellite ? Icons.map_outlined : Icons.satellite_alt,
              ),
            ),
        ],
      ),
    );
  }
}

/// The photo or street map below everything else.
class MapTiles extends StatelessWidget {
  const MapTiles({super.key, this.satellite = true, this.imageryZoom = 18});

  static const _photos =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';

  final bool satellite;
  final int imageryZoom;

  @override
  Widget build(BuildContext context) => TileLayer(
    urlTemplate: satellite
        ? _photos
        : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    maxNativeZoom: satellite ? imageryZoom : 19,
    tileProvider: TrackMap.testTiles,
    userAgentPackageName: 'pt.kartommy.kartommy',
  );
}

/// A small button in the corner of a map that tells who made its pictures. Esri
/// and OpenStreetMap both ask for that, so every map needs one.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomRight,
    child: Padding(
      padding: padding,
      child: IconButton(
        tooltip: 'Map credits',
        onPressed: () => showMapCredits(context),
        iconSize: 20,
        color: Kt.text,
        icon: const Icon(
          Icons.info_outline,
          shadows: [Shadow(blurRadius: 4), Shadow(blurRadius: 2)],
        ),
      ),
    ),
  );
}

/// The names are those in the copyrightText of Esri's World Imagery service.
Future<void> showMapCredits(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Map credits'),
    scrollable: true,
    content: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Satellite photos', style: Kt.label),
        Text(
          'Powered by Esri\n'
          'Source: Esri, Vantor, Earthstar Geographics, and the GIS User '
          'Community',
        ),
        SizedBox(height: 16),
        Text('Street map', style: Kt.label),
        Text(
          '© OpenStreetMap contributors\n'
          'openstreetmap.org/copyright',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  ),
);

/// Hands the look chosen in the settings to every map below it.
class MapStyleScope extends InheritedWidget {
  const MapStyleScope({super.key, required this.style, required super.child});

  final MapStyle style;

  static MapStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MapStyleScope>()?.style ??
      const MapStyle();

  @override
  bool updateShouldNotify(MapStyleScope old) => old.style != style;
}

/// The drawn layout of a track.
class TrackOutline extends StatelessWidget {
  const TrackOutline(this.points, {super.key});

  final List<LatLng> points;

  @override
  Widget build(BuildContext context) {
    final style = MapStyleScope.of(context);
    return Opacity(
      opacity: style.trackOpacity,
      child: PolylineLayer(
        polylines: [
          Polyline(
            points: [...points, points.first],
            color: Colors.white,
            strokeWidth: style.trackWidth,
            borderColor: Colors.black54,
            borderStrokeWidth: 1.5,
          ),
        ],
      ),
    );
  }
}

/// Driven laps. Made see-through together, because one by one the places where
/// two lines meet would stand out.
class LapLines extends StatelessWidget {
  const LapLines(this.lines, {super.key});

  final List<Polyline> lines;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: MapStyleScope.of(context).lapOpacity,
    child: PolylineLayer(polylines: lines),
  );
}

/// The kart of [lap], [seconds] after it began.
Marker kartMarker(LapTrace lap, double seconds, Color color, MapStyle style) {
  final (lat, lon) = lap.positionAt(seconds);
  return Marker(
    point: LatLng(lat, lon),
    width: style.kartSize,
    height: style.kartSize,
    rotate: true,
    child: Builder(
      builder: (context) => KartArrow(
        heading: lap.headingAt(seconds) + MapCamera.of(context).rotation,
        color: color,
        label: '${lap.lap.number}',
      ),
    ),
  );
}

/// A triangle on the map that points the way a kart is moving. The kart is at
/// the middle of the widget.
class KartArrow extends StatelessWidget {
  const KartArrow({
    super.key,
    required this.heading,
    required this.color,
    this.label = '',
  });

  /// The smallest triangle with room for a readable [label].
  static const labelFrom = 32;

  /// Degrees clockwise from north.
  final double heading;
  final Color color;

  /// Stays upright, whichever way the triangle points.
  final String label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => CustomPaint(
      size: box.biggest,
      painter: _ArrowPainter(heading * pi / 180, color),
      child: box.maxWidth < labelFrom
          ? null
          : Center(
              child: Text(
                label,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: box.maxWidth * 0.275,
                  height: 1,
                  color: Colors.black,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
    ),
  );
}

class _ArrowPainter extends CustomPainter {
  _ArrowPainter(this.angle, this.color);

  final double angle;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(angle);
    canvas.scale(size.width / 40);
    final path = Path()
      ..moveTo(0, -18)
      ..lineTo(11, 9)
      ..lineTo(-11, 9)
      ..close();
    // The black outline also rounds the corners.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArrowPainter old) =>
      old.angle != angle || old.color != color;
}
