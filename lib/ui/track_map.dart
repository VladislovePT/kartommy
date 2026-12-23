import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../core/sample.dart';
import '../core/track.dart';
import '../core/venues.dart';
import 'theme.dart';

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

  /// Lets tests draw saved map pictures instead of downloading them.
  @visibleForTesting
  static TileProvider? testTiles;

  @override
  State<TrackMap> createState() => _TrackMapState();
}

class _TrackMapState extends State<TrackMap> {
  bool _satellite = true;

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
    final trace = _points(widget.trace);
    final highlight = _points(widget.highlight);
    final fit = widget.fitTrace ? trace : widget.fit;
    // Most of the countryside has photos up to zoom 18, known tracks closer.
    final imageryZoom =
        venueAt(widget.center.latitude, widget.center.longitude)?.imageryZoom ??
        18;
    return Stack(
      children: [
        FlutterMap(
          mapController: widget.controller,
          options: MapOptions(
            initialCenter: widget.center,
            initialZoom: widget.zoom,
            initialCameraFit: fit.length > 1
                ? CameraFit.coordinates(
                    coordinates: fit,
                    padding: const EdgeInsets.all(32),
                    maxZoom: 19,
                  )
                : null,
            maxZoom: 21,
            backgroundColor: Kt.panel,
          ),
          children: [
            TileLayer(
              key: ValueKey(_satellite),
              urlTemplate: _satellite
                  ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
                  : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              maxNativeZoom: _satellite ? imageryZoom : 19,
              tileProvider: TrackMap.testTiles,
              userAgentPackageName: 'pt.kartommy.kartommy',
            ),
            if (trace.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: trace,
                    color: Colors.white.withValues(alpha: 0.75),
                    strokeWidth: 2,
                  ),
                ],
              ),
            if (highlight.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(points: highlight, color: Kt.best, strokeWidth: 3.5),
                ],
              ),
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
                      width: KartArrow.size,
                      height: KartArrow.size,
                      child: KartArrow(heading: k.heading, color: Kt.danger),
                    ),
                  ],
                )
              else
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: LatLng(k.latitude, k.longitude),
                      radius: 7,
                      color: Kt.danger,
                      borderColor: Colors.white,
                      borderStrokeWidth: 2,
                    ),
                  ],
                ),
            ...widget.overlays,
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                color: Kt.background.withValues(alpha: 0.7),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  _satellite
                      ? 'Esri, Maxar, Earthstar Geographics'
                      : '© OpenStreetMap contributors',
                  style: const TextStyle(fontSize: 11, color: Kt.text),
                ),
              ),
            ),
          ],
        ),
        Positioned(
          top: 8,
          right: 8,
          child: IconButton.filledTonal(
            tooltip: _satellite ? 'Show street map' : 'Show satellite photo',
            onPressed: () => setState(() => _satellite = !_satellite),
            icon: Icon(_satellite ? Icons.map_outlined : Icons.satellite_alt),
          ),
        ),
      ],
    );
  }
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

  static const size = 40.0;

  /// Degrees clockwise from north.
  final double heading;
  final Color color;

  /// Stays upright, whichever way the triangle points.
  final String label;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ArrowPainter(heading * pi / 180, color),
    child: Center(
      child: Text(
        label,
        textScaler: TextScaler.noScaling,
        style: const TextStyle(
          fontSize: 11,
          height: 1,
          color: Colors.black,
          fontWeight: FontWeight.w700,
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
