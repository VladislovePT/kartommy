import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import 'glass.dart';
import 'theme.dart';
import 'track_detail_screen.dart';

/// Two laps as lines of light on black. A magnifying lens shows one corner, or
/// follows the kart.
class LightsView extends StatelessWidget {
  const LightsView({
    super.key,
    required this.comparison,
    required this.zone,
    required this.clock,
    required this.shift,
    required this.covered,
    required this.lossColour,
  });

  final LapComparison comparison;

  /// The corner under the lens. Null lets it follow the kart.
  final Zone? zone;

  /// Seconds of the lap being looked at. The reference kart is [shift] behind.
  final ValueListenable<double> clock;
  final double Function() shift;

  /// The parts of the screen that something else covers.
  final EdgeInsets covered;

  /// White where no time was won or lost.
  final Color Function(int index) lossColour;

  static Offset _metres(LapTrace t, double seconds) {
    final (i, f) = t.at(seconds);
    final p = t.points[i] + (t.points[i + 1] - t.points[i]) * f;
    return Offset(p.x, p.y);
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: LayoutBuilder(
      builder: (context, room) {
        final free = covered.deflateRect(Offset.zero & room.biggest);
        if (free.shortestSide < 60) return const SizedBox.shrink();
        final laps = _Laps(comparison, lossColour);
        final whole = _View.fit(laps.bounds, free.deflate(26));
        final radius = min(free.shortestSide * 0.36, 140.0);
        return Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: _WholeLap(laps, whole)),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: clock,
              builder: (context, now, _) {
                final kart = _metres(comparison.lap, now);
                final other = _metres(comparison.reference, now - shift());
                final (middle, scale) = _under(kart, radius);
                final at = whole(middle);
                return Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _Karts([
                          (whole(other), Kt.best),
                          (whole(kart), Colors.white),
                        ]),
                      ),
                    ),
                    if (zone case final z?)
                      Positioned(
                        left: at.dx - 24,
                        top: at.dy - 13,
                        child: SizedBox(
                          width: 48,
                          height: 26,
                          child: CornerLabel(
                            z.name.replaceFirst('Corner ', ''),
                            color: Kt.losing,
                          ),
                        ),
                      ),
                    _place(free, radius, at, scale, middle, whole, laps, [
                      (
                        other,
                        _heading(comparison.reference, now - shift()),
                        Kt.best,
                      ),
                      (kart, _heading(comparison.lap, now), Colors.white),
                    ]),
                  ],
                );
              },
            ),
          ],
        );
      },
    ),
  );

  static double _heading(LapTrace t, double seconds) =>
      t.headingAt(seconds) * pi / 180;

  /// What the lens looks at, in metres, and its pixels per metre.
  (Offset, double) _under(Offset kart, double radius) {
    final z = zone;
    if (z == null) return (kart, radius / 14);
    final p = comparison.lap.points;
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

  /// The lens keeps away from the corner that it magnifies.
  Widget _place(
    Rect free,
    double radius,
    Offset at,
    double scale,
    Offset middle,
    _View whole,
    _Laps laps,
    List<(Offset, double, Color)> karts,
  ) {
    final room = free.deflate(6);
    final upright = free.height >= free.width;
    final low = upright && at.dy < free.center.dy;
    final left = !upright && at.dx > free.center.dx;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOutCubic,
      left: left ? room.left : room.right - 2 * radius,
      top: low || !upright ? room.bottom - 2 * radius : room.top,
      width: radius * 2,
      height: radius * 2,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipOval(
            child: CustomPaint(
              painter: _Magnified(
                laps,
                _View(middle, scale, whole.turned, Offset(radius, radius)),
                karts,
              ),
            ),
          ),
          Glass.lens(radius: radius, child: const SizedBox.expand()),
        ],
      ),
    );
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

/// Places metres, with north up, on the screen.
class _View {
  const _View(this.middle, this.scale, this.turned, this.centre);

  /// Turns a track that is longer from west to east upright if the room is.
  factory _View.fit(Rect metres, Rect room) {
    final turned =
        metres.width > metres.height * 1.15 && room.height > room.width;
    final size = turned ? metres.size.flipped : metres.size;
    return _View(
      metres.center,
      min(room.width / max(size.width, 1), room.height / max(size.height, 1)),
      turned,
      room.center,
    );
  }

  final Offset middle, centre;
  final double scale;
  final bool turned;

  Offset call(Offset p) {
    final d = (p - middle) * scale;
    return centre + (turned ? Offset(d.dy, d.dx) : Offset(d.dx, -d.dy));
  }
}

class _Laps {
  _Laps(LapComparison c, Color Function(int) colour)
    : lap = [for (final p in c.lap.points) Offset(p.x, p.y)],
      reference = [for (final p in c.reference.points) Offset(p.x, p.y)] {
    var from = 0;
    var now = colour(0);
    for (var i = 1; i < lap.length; i++) {
      final next = colour(i);
      if (next == now && i < lap.length - 1) continue;
      if (now != Colors.white) coloured.add((from, i, now));
      from = i;
      now = next;
    }
  }

  final List<Offset> lap, reference;

  /// Where time was won or lost: first and last point, and the colour.
  final List<(int, int, Color)> coloured = [];
  late final Rect bounds = _bounds(lap);
}

Path _path(List<Offset> points, _View view, [int from = 0, int? to]) => Path()
  ..addPolygon([
    for (var i = from; i <= (to ?? points.length - 1); i++) view(points[i]),
  ], false);

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// Tarmac is about this wide, in metres.
const _trackWidth = 7.0;

class _WholeLap extends CustomPainter {
  _WholeLap(this.laps, this.view);

  final _Laps laps;
  final _View view;

  @override
  void paint(Canvas canvas, Size size) {
    void glow(Path path, Color color, double width, double strength) {
      for (final (wider, alpha, blur) in const [
        (3.2, 0.5, 14.0),
        (1.5, 0.8, 4.0),
      ]) {
        canvas.drawPath(
          path,
          _stroke(color.withValues(alpha: alpha * strength), width * wider)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
        );
      }
      canvas.drawPath(path, _stroke(color, width));
    }

    final lap = _path(laps.lap, view);
    canvas.drawPath(
      _path(laps.reference, view),
      _stroke(const Color(0xFF14181E), _trackWidth * view.scale),
    );
    glow(lap, const Color(0xFFAEB9C7), 3, 0.35);
    for (final (from, to, colour) in laps.coloured) {
      glow(_path(laps.lap, view, from, to), colour, 4, 1);
    }
  }

  @override
  bool shouldRepaint(_WholeLap old) =>
      !listEquals(old.laps.lap, laps.lap) ||
      !listEquals(old.laps.reference, laps.reference) ||
      old.view.centre != view.centre ||
      old.view.scale != view.scale;
}

/// Small dots, because the lens shows the karts properly.
class _Karts extends CustomPainter {
  _Karts(this.karts);

  final List<(Offset, Color)> karts;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (at, colour) in karts) {
      canvas
        ..drawCircle(at, 6.5, Paint()..color = Colors.black)
        ..drawCircle(at, 4.5, Paint()..color = colour);
    }
  }

  @override
  bool shouldRepaint(_Karts old) => true;
}

class _Magnified extends CustomPainter {
  _Magnified(this.laps, this.view, this.karts);

  final _Laps laps;
  final _View view;

  /// Place in metres, heading and colour.
  final List<(Offset, double, Color)> karts;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(const Color(0xFF07090C), BlendMode.src);
    final reference = _path(laps.reference, view);
    final tarmac = _trackWidth * view.scale;
    canvas
      ..drawPath(reference, _stroke(const Color(0xFF3A414B), tarmac + 4))
      ..drawPath(reference, _stroke(const Color(0xFF1B2027), tarmac))
      ..drawPath(reference, _stroke(Kt.best, 5))
      ..drawPath(_path(laps.lap, view), _stroke(Colors.white, 5));
    for (final (from, to, colour) in laps.coloured) {
      canvas.drawPath(_path(laps.lap, view, from, to), _stroke(colour, 6));
    }
    final arrow = Path()
      ..moveTo(0, -20)
      ..lineTo(13, 13)
      ..lineTo(-13, 13)
      ..close();
    for (final (at, heading, colour) in karts) {
      final p = view(at);
      canvas
        ..save()
        ..translate(p.dx, p.dy)
        ..rotate(heading + (view.turned ? pi / 2 : 0))
        ..drawPath(arrow, _stroke(Colors.black, 6))
        ..drawPath(arrow, Paint()..color = colour)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_Magnified old) => true;
}
