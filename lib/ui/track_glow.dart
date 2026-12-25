import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

/// The layout as a glowing tube in the red of the logo. A light runs round it
/// once when it appears; after that nothing moves, which spares the battery.
class TrackGlow extends StatefulWidget {
  const TrackGlow(this.outline, {super.key});

  final List<LatLng> outline;

  @override
  State<TrackGlow> createState() => _TrackGlowState();
}

class _TrackGlowState extends State<TrackGlow>
    with SingleTickerProviderStateMixin {
  late final _lap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_lap.value > 0) return;
    MediaQuery.disableAnimationsOf(context) ? _lap.value = 1 : _lap.forward();
  }

  @override
  void dispose() {
    _lap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final path = smoothLoop([
      for (final p in widget.outline) camera.latLngToScreenOffset(p),
    ]);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Apart, so that the blur is not drawn again while the light runs.
        RepaintBoundary(child: CustomPaint(painter: _Tube(path))),
        RepaintBoundary(child: CustomPaint(painter: _Light(path, _lap))),
      ],
    );
  }
}

/// A round line through [points], closed. Every point first moves a little
/// towards its neighbours, which takes out the small kinks.
Path smoothLoop(List<Offset> points) {
  final n = points.length;
  if (n < 3) return Path()..addPolygon(points, true);
  Offset at(List<Offset> from, int i) => from[(i + n) % n];
  final calm = [
    for (var i = 0; i < n; i++)
      (at(points, i - 1) + points[i] * 2 + at(points, i + 1)) / 4,
  ];
  final path = Path()..moveTo(calm.first.dx, calm.first.dy);
  for (var i = 0; i < n; i++) {
    final from = calm[i], to = at(calm, i + 1);
    final a = from + (to - at(calm, i - 1)) / 6;
    final b = to - (at(calm, i + 2) - from) / 6;
    path.cubicTo(a.dx, a.dy, b.dx, b.dy, to.dx, to.dy);
  }
  return path..close();
}

Paint _stroke(double width, Color color, [double blur = 0]) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..strokeWidth = width
  ..color = color
  ..maskFilter = blur == 0 ? null : MaskFilter.blur(BlurStyle.normal, blur);

class _Tube extends CustomPainter {
  const _Tube(this.path);

  final Path path;

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..drawPath(path, _stroke(20, const Color(0x73FF1E1E), 13))
    ..drawPath(path, _stroke(8, const Color(0xB3FF2A26), 4))
    ..drawPath(path, _stroke(4.5, const Color(0xFFF0302E)))
    ..drawPath(path, _stroke(1.6, const Color(0xFFFFC9BF)));

  @override
  bool shouldRepaint(_Tube old) => old.path != path;
}

/// The running light with a tail that fades.
class _Light extends CustomPainter {
  _Light(this.path, this.lap) : super(repaint: lap);

  final Path path;
  final Animation<double> lap;

  static const _pieces = 12;

  @override
  void paint(Canvas canvas, Size size) {
    if (lap.value <= 0 || lap.value >= 1) return;
    final metric = path.computeMetrics().firstOrNull;
    if (metric == null) return;
    final tail = metric.length * 0.16;
    final head = Curves.easeInOut.transform(lap.value) * (metric.length + tail);
    for (var i = 0; i < _pieces; i++) {
      final start = head - tail * (1 - i / _pieces);
      final piece = metric.extractPath(start, start + tail / _pieces);
      final strength = (i + 1) / _pieces;
      canvas.drawPath(
        piece,
        _stroke(2 + 3.5 * strength, Color.fromRGBO(255, 244, 236, strength)),
      );
    }
  }

  @override
  bool shouldRepaint(_Light old) => old.path != path;
}
