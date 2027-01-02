import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/track.dart';
import '../core/venues.dart';
import 'theme.dart';
import 'track_glow.dart';

/// The layout of a track as a small drawing for lists, north up like the maps.
/// The dot is the start line.
class TrackIcon extends StatelessWidget {
  const TrackIcon(this.venue, {super.key, this.color = Kt.good});

  final Venue venue;
  final Color color;

  static const size = 52.0;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(size),
    painter: _Layout(venue.outline, color),
  );
}

/// [outline] as points that fill [size] but for [margin], in the middle and in
/// its real proportions.
List<Offset> fitOutline(
  List<(double, double)> outline,
  Size size, {
  double margin = 0,
}) {
  final (lat, lon) = outline.first;
  final points = [
    for (final (a, o) in outline)
      if (toMetres(a, o, lat, lon) case final p) Offset(p.x, -p.y),
  ];
  var box = Rect.fromPoints(points.first, points.first);
  for (final p in points) {
    box = box.expandToInclude(Rect.fromPoints(p, p));
  }
  // At least a metre, for an outline without any size.
  final scale = math.min(
    (size.width - 2 * margin) / math.max(box.width, 1),
    (size.height - 2 * margin) / math.max(box.height, 1),
  );
  final middle = size.center(Offset.zero);
  return [for (final p in points) (p - box.center) * scale + middle];
}

class _Layout extends CustomPainter {
  const _Layout(this.outline, this.color);

  final List<(double, double)> outline;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final points = fitOutline(outline, size, margin: 4);
    final path = smoothLoop(points);
    Paint line(double width, Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..color = color;
    canvas
      // A glow without blur, which is cheap in a long list.
      ..drawPath(path, line(6, color.withValues(alpha: 0.18)))
      ..drawPath(path, line(2.2, color))
      ..drawCircle(points.first, 2.8, Paint()..color = Kt.text);
  }

  @override
  bool shouldRepaint(_Layout old) =>
      old.outline != outline || old.color != color;
}
