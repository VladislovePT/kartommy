import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import '../core/map_style.dart';
import '../core/track.dart';
import 'glass.dart';
import 'track_map.dart';

/// A lap as a line of light.
class LightLine {
  LightLine(
    this.trace,
    this.colour, {
    this.width = 1,
    this.glow = 0.35,
    this.onlyGlow = false,
    Color Function(int index)? parts,
  }) : path = _path(trace, 0, trace.length - 1) {
    if (parts == null) return;
    var from = 0;
    var now = parts(0);
    for (var i = 1; i < trace.length; i++) {
      final next = parts(i);
      if (next == now && i < trace.length - 1) continue;
      if (now != Colors.white) coloured.add((_path(trace, from, i), now));
      from = i;
      now = next;
    }
  }

  final LapTrace trace;
  final Color colour;

  /// Next to the width chosen in the settings.
  final double width;

  /// How bright the light around the line is, from 0 to 1.
  final double glow;

  /// Whether the [coloured] parts change the light around the line alone.
  final bool onlyGlow;

  /// In metres, with north up.
  final Path path;

  /// The parts that shine in a colour of their own, instead of white.
  final List<(Path, Color)> coloured = [];

  static Path _path(LapTrace t, int from, int to) => Path()
    ..addPolygon([
      for (var i = from; i <= to; i++) Offset(t.points[i].x, t.points[i].y),
    ], false);
}

/// Tarmac is about this wide, in metres.
const _trackWidth = 7.0;

/// Laps as lines of light. Lies on a [TrackMap] with [MapLayer.lights], so it is
/// moved and zoomed like any map.
class LightsLayer extends StatelessWidget {
  const LightsLayer({super.key, required this.lines, required this.tarmac});

  /// The last one is drawn on top.
  final List<LightLine> lines;

  /// The lap that shows where the track is.
  final LapTrace tarmac;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final (lat, lon) = (tarmac.originLat, tarmac.originLon);
    final origin = camera.getOffsetFromOrigin(LatLng(lat, lon));
    const far = 1000.0;
    final (northLat, northLon) = fromMetres(0, far, lat, lon);
    final north = camera.getOffsetFromOrigin(LatLng(northLat, northLon));
    return MobileLayerTransformer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _Lights(
            lines,
            LightLine._path(tarmac, 0, tarmac.length - 1),
            origin,
            (origin.dy - north.dy) / far,
            MapStyleScope.of(context).lapWidth / const MapStyle().lapWidth,
          ),
        ),
      ),
    );
  }
}

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

class _Lights extends CustomPainter {
  _Lights(this.lines, this.tarmac, this.origin, this.scale, this.thickness);

  final List<LightLine> lines;
  final Path tarmac;

  /// Where the metres start on the screen, and pixels per metre.
  final Offset origin;
  final double scale, thickness;

  /// Lines on top of each other instead of a blur, because this is drawn again
  /// for every step of a zoom.
  static const _halo = [
    (30.0, 0.035),
    (23.0, 0.045),
    (17.0, 0.06),
    (12.0, 0.08),
    (7.5, 0.13),
    (3.5, 0.25),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final toScreen = Float64List.fromList([
      ...[scale, 0, 0, 0],
      ...[0, -scale, 0, 0],
      ...[0, 0, 1, 0],
      ...[origin.dx, origin.dy, 0, 1],
    ]);
    void light(
      Path metres,
      Color colour,
      double width,
      double glow, [
      Color? core,
    ]) {
      final path = metres.transform(toScreen);
      for (final (wider, alpha) in _halo) {
        canvas.drawPath(
          path,
          _stroke(colour.withValues(alpha: alpha * glow), width + wider),
        );
      }
      canvas.drawPath(path, _stroke(core ?? colour, width));
    }

    final track = tarmac.transform(toScreen);
    canvas
      ..drawPath(
        track,
        _stroke(const Color(0xFF2A3038), _trackWidth * scale + 2),
      )
      ..drawPath(track, _stroke(const Color(0xFF14181E), _trackWidth * scale));
    for (final line in lines) {
      final width = 3 * thickness * line.width;
      light(line.path, line.colour, width, line.glow);
      for (final (path, colour) in line.coloured) {
        line.onlyGlow
            ? light(path, colour, width, 1, line.colour)
            : light(path, colour, width * 1.3, 1);
      }
    }
  }

  @override
  bool shouldRepaint(_Lights old) =>
      !listEquals(old.lines, lines) ||
      old.origin != origin ||
      old.scale != scale ||
      old.thickness != thickness;
}

/// A kart below the lens: its lap, the second of that lap, and its colour.
typedef LensKart = (LapTrace, double, Color);

/// The button for the magnifying lens, and the lens itself. The lens shows one
/// corner, or follows the kart. It can be dragged out of the way and pinched to
/// another size.
class Lens extends StatefulWidget {
  const Lens({
    super.key,
    required this.map,
    required this.shown,
    required this.onShown,
    required this.size,
    required this.onSize,
    required this.lines,
    required this.tarmac,
    required this.subject,
    required this.zone,
    required this.clock,
    required this.karts,
    required this.covered,
  });

  final MapController map;
  final bool shown;
  final ValueChanged<bool> onShown;

  /// The part of the free room that the lens fills, from 0 to 1.
  final double size;

  /// [save] is off while the fingers are still moving.
  final void Function(double size, {required bool save}) onSize;

  final List<LightLine> lines;
  final LapTrace tarmac;

  /// The lap whose corner or kart is under the lens.
  final LapTrace subject;

  /// The corner under the lens. Null lets it follow the kart.
  final Zone? zone;
  final ValueListenable<double> clock;

  /// The last one is the kart of [subject].
  final List<LensKart> Function(double now) karts;

  /// The parts of the screen that something else covers.
  final EdgeInsets covered;

  @override
  State<Lens> createState() => _LensState();
}

class _LensState extends State<Lens> {
  /// Where it was dragged to: its middle, as a share of the free room.
  Offset? _place;
  double _sizeBefore = 1;

  @override
  void didUpdateWidget(Lens old) {
    super.didUpdateWidget(old);
    if (!widget.shown) _place = null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final free = widget.covered
          .deflateRect(Offset.zero & room.biggest)
          .deflate(6);
      return Stack(
        fit: StackFit.expand,
        children: [
          if (widget.shown && free.shortestSide > 60)
            // The map can be turned and moved below it.
            StreamBuilder<void>(
              stream: widget.map.mapEventStream,
              builder: (context, _) => ValueListenableBuilder(
                valueListenable: widget.clock,
                builder: (context, now, _) => _lens(free, now),
              ),
            ),
          Positioned(
            top: widget.covered.top + 12,
            right: widget.covered.right + 12,
            child: GlassIconButton(
              tooltip: widget.shown ? 'Hide the magnifier' : 'Magnifier',
              selected: widget.shown,
              onPressed: () => widget.onShown(!widget.shown),
              icon: Icons.search_rounded,
            ),
          ),
        ],
      );
    },
  );

  Widget _lens(Rect free, double now) {
    final radius = free.shortestSide * widget.size / 2;
    final karts = widget.karts(now);
    final (middle, scale) = _under(now, radius);
    // The room in which the middle of the lens can be.
    final centres = Rect.fromLTRB(
      free.left + radius,
      free.top + radius,
      free.right - radius,
      free.bottom - radius,
    );
    final Offset centre;
    if (_place case final p?) {
      final at = free.topLeft + Offset(p.dx * free.width, p.dy * free.height);
      centre = Offset(
        at.dx.clamp(centres.left, centres.right),
        at.dy.clamp(centres.top, centres.bottom),
      );
    } else {
      // Away from what it magnifies.
      final (lat, lon) = fromMetres(
        middle.dx,
        middle.dy,
        widget.subject.originLat,
        widget.subject.originLon,
      );
      final at = widget.map.camera.latLngToScreenOffset(LatLng(lat, lon));
      centre = Offset(
        at.dx > free.center.dx ? centres.left : centres.right,
        at.dy > free.center.dy ? centres.top : centres.bottom,
      );
    }
    return Stack(
      children: [
        AnimatedPositioned(
          duration: _place == null
              ? const Duration(milliseconds: 350)
              : Duration.zero,
          curve: Curves.easeInOutCubic,
          left: centre.dx - radius,
          top: centre.dy - radius,
          width: radius * 2,
          height: radius * 2,
          child: GestureDetector(
            onScaleStart: (_) => _sizeBefore = widget.size,
            onScaleUpdate: (d) {
              final moved = centre + d.focalPointDelta - free.topLeft;
              setState(
                () => _place = Offset(
                  moved.dx / free.width,
                  moved.dy / free.height,
                ),
              );
              if (d.pointerCount < 2) return;
              final (least, most) = MapStyle.lensSizes;
              widget.onSize(
                (_sizeBefore * d.scale).clamp(least, most),
                save: false,
              );
            },
            onScaleEnd: (_) {
              if (widget.size != _sizeBefore) {
                widget.onSize(widget.size, save: true);
              }
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipOval(
                  child: CustomPaint(
                    painter: _Magnified(
                      widget.lines,
                      widget.tarmac,
                      middle,
                      scale,
                      widget.map.camera.rotationRad,
                      [
                        for (final (lap, at, colour) in karts)
                          (
                            _metres(lap, at),
                            lap.headingAt(at) * pi / 180,
                            colour,
                          ),
                      ],
                    ),
                  ),
                ),
                IgnorePointer(
                  child: Glass.lens(
                    radius: radius,
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static Offset _metres(LapTrace t, double seconds) {
    final (i, f) = t.at(seconds);
    final p = t.points[i] + (t.points[i + 1] - t.points[i]) * f;
    return Offset(p.x, p.y);
  }

  /// What the lens looks at, in metres, and its pixels per metre.
  (Offset, double) _under(double now, double radius) {
    final z = widget.zone;
    if (z == null) {
      final (lap, at, _) = widget.karts(now).last;
      return (_metres(lap, at), max(radius / 18, 8));
    }
    final p = widget.subject.points;
    final corner = _bounds([
      for (var i = z.first; i <= z.last; i++) Offset(p[i].x, p[i].y),
    ]);
    // Long corners do not fit, so then it stays with the slowest part.
    const most = 20.0;
    if (corner.longestSide / 2 > most) {
      return (Offset(p[z.apex].x, p[z.apex].y), radius / most);
    }
    return (corner.center, radius / max(corner.longestSide / 2 + 3, 9));
  }
}

Rect _bounds(Iterable<Offset> points) {
  var left = double.infinity, top = double.infinity;
  var right = -double.infinity, bottom = -double.infinity;
  for (final p in points) {
    left = min(left, p.dx);
    right = max(right, p.dx);
    top = min(top, p.dy);
    bottom = max(bottom, p.dy);
  }
  return Rect.fromLTRB(left, top, right, bottom);
}

class _Magnified extends CustomPainter {
  _Magnified(
    this.lines,
    this.tarmac,
    this.middle,
    this.scale,
    this.turn,
    this.karts,
  );

  final List<LightLine> lines;
  final LapTrace tarmac;
  final Offset middle;
  final double scale, turn;

  /// Place in metres, heading and colour.
  final List<(Offset, double, Color)> karts;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawColor(const Color(0xFF07090C), BlendMode.src)
      ..translate(size.width / 2, size.height / 2)
      ..rotate(turn);
    final toScreen = Float64List.fromList([
      ...[scale, 0, 0, 0],
      ...[0, -scale, 0, 0],
      ...[0, 0, 1, 0],
      ...[-middle.dx * scale, middle.dy * scale, 0, 1],
    ]);
    final track = LightLine._path(
      tarmac,
      0,
      tarmac.length - 1,
    ).transform(toScreen);
    const width = _trackWidth;
    canvas
      ..drawPath(track, _stroke(const Color(0xFF3A414B), width * scale + 4))
      ..drawPath(track, _stroke(const Color(0xFF1B2027), width * scale));
    final thick = lines.length > 2 ? 3.5 : 5.0;
    for (final line in lines) {
      canvas.drawPath(
        line.path.transform(toScreen),
        _stroke(line.colour, thick),
      );
      if (line.onlyGlow) continue;
      for (final (path, colour) in line.coloured) {
        canvas.drawPath(path.transform(toScreen), _stroke(colour, thick + 1));
      }
    }
    final arrow = Path()
      ..moveTo(0, -20)
      ..lineTo(13, 13)
      ..lineTo(-13, 13)
      ..close();
    for (final (at, heading, colour) in karts) {
      canvas
        ..save()
        ..translate((at.dx - middle.dx) * scale, (middle.dy - at.dy) * scale)
        ..rotate(heading)
        ..scale(min(1, size.width / 280))
        ..drawPath(arrow, _stroke(Colors.black, 6))
        ..drawPath(arrow, Paint()..color = colour)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_Magnified old) => true;
}
