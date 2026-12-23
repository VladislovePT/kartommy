import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/track.dart';
import '../core/venues.dart';
import '../live_session.dart';
import 'theme.dart';
import 'track_map.dart';

/// A dark photo of the track that shows where the kart is. Fades to black
/// where it meets the figures.
class LiveMap extends StatefulWidget {
  const LiveMap(this.app, this.session, {super.key, required this.upright});

  final AppController app;
  final LiveSession session;
  final bool upright;

  @override
  State<LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends State<LiveMap> {
  Timer? _timer;

  late final Track _track = widget.session.info.track!;
  late final Venue? _venue = venueAt(
    _track.finish.latitude,
    _track.finish.longitude,
  );

  @override
  void initState() {
    super.initState();
    // A few times a second is enough here and saves the battery, because the
    // glass above has to be drawn again as well.
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (widget.app.receiving) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// The layout, or the best lap where the layout is not known.
  List<LatLng> get _line {
    if (_venue case final v?) {
      return [
        for (final (lat, lon) in [...v.outline, v.outline.first])
          LatLng(lat, lon),
      ];
    }
    final best = widget.session.delta?.reference;
    return [
      if (best != null)
        for (var i = 0; i < best.length; i++)
          () {
            final (lat, lon) = best.position(i);
            return LatLng(lat, lon);
          }(),
    ];
  }

  /// Lays a long track along the strip that the map has.
  double _rotation(List<LatLng> line) {
    if (line.length < 2) return 0;
    final (width, height) = TrackMap.sizeOf(line);
    return (widget.upright ? height > width : width > height) ? 90 : 0;
  }

  @override
  Widget build(BuildContext context) {
    final line = _line, finish = _track.finish;
    final kart = widget.app.latest.value;
    return RepaintBoundary(
      child: IgnorePointer(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (box) => LinearGradient(
            begin: widget.upright ? Alignment.topCenter : Alignment.centerLeft,
            end: widget.upright
                ? Alignment.bottomCenter
                : Alignment.centerRight,
            stops: const [0, 0.35],
            colors: const [Colors.transparent, Colors.black],
          ).createShader(box),
          child: LayoutBuilder(
            builder: (context, room) => FlutterMap(
              // Fitted again once the first lap shows the layout.
              key: ValueKey((line.isEmpty, room.biggest)),
              options: MapOptions(
                initialCenter: LatLng(finish.latitude, finish.longitude),
                initialZoom: 16.5,
                initialRotation: _rotation(line),
                initialCameraFit: line.length < 2
                    ? null
                    : CameraFit.coordinates(
                        coordinates: line,
                        padding: widget.upright
                            ? const EdgeInsets.fromLTRB(24, 58, 24, 92)
                            : const EdgeInsets.fromLTRB(52, 20, 24, 94),
                        maxZoom: 19,
                      ),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
                maxZoom: 21,
                backgroundColor: Colors.black,
              ),
              children: [
                MapTiles(imageryZoom: _venue?.imageryZoom ?? 18),
                const ColoredBox(
                  color: Color(0x99000000),
                  child: SizedBox.expand(),
                ),
                if (line.length > 1)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: line,
                        color: Colors.white,
                        strokeWidth: 3,
                      ),
                    ],
                  ),
                if (kart != null && kart.positionValid)
                  MarkerLayer(
                    rotate: true,
                    markers: [
                      Marker(
                        point: LatLng(kart.latitude, kart.longitude),
                        width: 30,
                        height: 30,
                        child: Builder(
                          builder: (context) => KartArrow(
                            heading:
                                kart.heading + MapCamera.of(context).rotation,
                            color: Kt.good,
                          ),
                        ),
                      ),
                    ],
                  ),
                const MapCredit(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
