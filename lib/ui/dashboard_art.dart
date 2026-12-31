import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import '../core/grip.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../core/track.dart';
import '../core/venues.dart';
import '../live_session.dart';
import 'plain_dashboard.dart' show formatTenths;
import 'theme.dart';

Paint _stroke(Color color, double width, [StrokeCap cap = StrokeCap.round]) =>
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = cap
      ..strokeJoin = StrokeJoin.round;

TextPainter _words(String text, TextStyle style) => TextPainter(
  text: TextSpan(text: text, style: style),
  textDirection: TextDirection.ltr,
)..layout();

extension on TextPainter {
  void middleAt(Canvas canvas, Offset at) =>
      paint(canvas, at - Offset(width / 2, height / 2));
}

/// The end of a speed scale in km/h, with some room above [topSpeed], which is
/// in metres per second.
int speedScale(double topSpeed) =>
    max(80, ((topSpeed * 3.6 + 3) / 20).ceil() * 20);

/// A speedometer with a second needle, which shows how fast the lap to beat was
/// at this place.
class SpeedDial extends StatelessWidget {
  const SpeedDial(this.session, this.now, {super.key});

  final LiveSession session;
  final Sample? now;

  @override
  Widget build(BuildContext context) {
    final top = speedScale(session.topSpeed);
    final speed = now?.speedKmh ?? 0;
    final other = session.delta?.referenceSpeed;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _DialPainter(top))),
          // Fills in the movement between two readings.
          TweenAnimationBuilder(
            tween: Tween(end: speed),
            duration: const Duration(milliseconds: 120),
            builder: (context, speed, _) => TweenAnimationBuilder(
              tween: Tween(end: (other ?? 0) * 3.6),
              duration: const Duration(milliseconds: 120),
              builder: (context, best, _) => CustomPaint(
                painter: _NeedlePainter(
                  speed,
                  other == null ? null : best,
                  top,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the parts of the speedometer go. It is open at the bottom.
class _Dial {
  _Dial(Size size, this.top)
    : radius = min(size.width / 2, size.height / 1.72) - 4 {
    centre = Offset(size.width / 2, (size.height - radius * 1.72) / 2 + radius);
  }

  final double radius;
  late final Offset centre;
  final int top;

  static const _begin = pi * 0.78, _sweep = pi * 1.44;

  double angle(double kmh) => _begin + _sweep * (kmh / top).clamp(0.0, 1.0);

  Offset at(double angle, double part) =>
      centre + Offset(cos(angle), sin(angle)) * (radius * part);
}

class _DialPainter extends CustomPainter {
  const _DialPainter(this.top);

  final int top;

  @override
  void paint(Canvas canvas, Size size) {
    final d = _Dial(size, top);
    final r = d.radius;
    canvas.drawArc(
      Rect.fromCircle(center: d.centre, radius: r * 0.985),
      _Dial._begin,
      _Dial._sweep,
      false,
      _stroke(Kt.line, r * 0.03, StrokeCap.butt),
    );
    for (var v = 0; v <= top; v += 5) {
      final large = v % 20 == 0;
      final a = d.angle(v.toDouble());
      canvas.drawLine(
        d.at(a, 0.97),
        d.at(a, large ? 0.84 : 0.91),
        _stroke(
          large ? Kt.text : Kt.muted.withValues(alpha: 0.6),
          large ? r * 0.028 : r * 0.014,
          StrokeCap.butt,
        ),
      );
      if (large) {
        _words(
          '$v',
          Kt.time(r * 0.15, color: Kt.muted),
        ).middleAt(canvas, d.at(a, 0.71));
      }
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.top != top;
}

class _NeedlePainter extends CustomPainter {
  const _NeedlePainter(this.speed, this.best, this.top);

  final double speed;
  final double? best;
  final int top;

  @override
  void paint(Canvas canvas, Size size) {
    final d = _Dial(size, top);
    final r = d.radius;
    void needle(double kmh, Color color, double width, double from) {
      final a = d.angle(kmh);
      final side = Offset(-sin(a), cos(a)) * width;
      canvas.drawPath(
        Path()..addPolygon([
          d.at(a, 0.95),
          d.at(a, from) + side,
          d.at(a, from) - side,
        ], true),
        Paint()..color = color,
      );
    }

    if (best case final best?) {
      // The room between the needles: green where the kart is faster.
      final a = d.angle(best), b = d.angle(speed);
      canvas.drawArc(
        Rect.fromCircle(center: d.centre, radius: r * 0.905),
        a,
        b - a,
        false,
        _stroke(speed >= best ? Kt.good : Kt.danger, r * 0.13, StrokeCap.butt),
      );
      needle(best, Kt.best, r * 0.04, 0.42);
    }
    needle(speed, Kt.text, r * 0.05, 0.42);

    _words('${speed.round()}', Kt.time(r * 0.46)).middleAt(canvas, d.centre);
    _words(
      'km/h',
      Kt.label.copyWith(fontFamily: 'Barlow', fontSize: r * 0.12),
    ).middleAt(canvas, d.centre + Offset(0, r * 0.25));
    if (best case final best?) {
      _words(
        'Best lap ${best.round()}',
        Kt.time(r * 0.16, color: Kt.best),
      ).middleAt(canvas, d.centre + Offset(0, r * 0.52));
    }
  }

  @override
  bool shouldRepaint(_NeedlePainter old) =>
      old.speed != speed || old.best != best || old.top != top;
}

/// A ball that rolls to where the kart throws you, over the shape of the most
/// that the tyres have given so far.
class GripCircle extends StatelessWidget {
  const GripCircle(this.grip, {super.key});

  final Grip grip;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: TweenAnimationBuilder(
      // Thrown forward by braking, and to the left by a right turn.
      tween: Tween(end: Offset(-grip.right, grip.forward)),
      duration: const Duration(milliseconds: 120),
      builder: (context, ball, _) => CustomPaint(
        size: Size.infinite,
        painter: _GripPainter(
          ball,
          grip.total,
          grip.peak,
          [
            for (final (i, g) in grip.reach.indexed)
              Offset.fromDirection(i / Grip.directions * 2 * pi + pi / 2, g),
          ],
          [for (final t in grip.trail) Offset(-t.right, t.forward)],
        ),
      ),
    ),
  );
}

class _GripPainter extends CustomPainter {
  const _GripPainter(this.ball, this.total, this.peak, this.reach, this.trail);

  /// In g, on the screen's axes.
  final Offset ball;
  final double total, peak;
  final List<Offset> reach, trail;

  @override
  void paint(Canvas canvas, Size size) {
    // The figures go in the corners, or above the circle where those are small.
    final corners = size.width > size.height * 1.4;
    final r = corners
        ? size.height / 2 - 4
        : min(size.width / 2, size.height / 2.36) - 4;
    final centre = corners
        ? size.center(Offset.zero)
        : Offset(size.width / 2, size.height - r - 4);
    final scale = max(1.5, (peak * 2 + 0.4).ceil() / 2);
    Offset at(Offset g) {
      final o = g * (r / scale);
      return centre + (o.distance > r ? o / o.distance * r : o);
    }

    for (var g = 0.5; g <= scale; g += 0.5) {
      final edge = g == scale;
      canvas.drawCircle(
        centre,
        r * g / scale,
        _stroke(edge ? Kt.muted : Kt.line, edge ? 3 : 1.5),
      );
    }
    canvas
      ..drawLine(
        centre - Offset(r, 0),
        centre + Offset(r, 0),
        _stroke(Kt.line, 1.5),
      )
      ..drawLine(
        centre - Offset(0, r),
        centre + Offset(0, r),
        _stroke(Kt.line, 1.5),
      );

    final shape = Path()..addPolygon([for (final g in reach) at(g)], true);
    canvas
      ..drawPath(shape, Paint()..color = Kt.best.withValues(alpha: 0.28))
      ..drawPath(shape, _stroke(Kt.best, 2.5));

    for (var i = 1; i < trail.length; i++) {
      final fresh = i / trail.length;
      canvas.drawLine(
        at(trail[i - 1]),
        at(trail[i]),
        _stroke(Kt.slow.withValues(alpha: fresh * 0.8), 2 + 5 * fresh),
      );
    }
    canvas
      ..drawCircle(at(ball), r * 0.115, Paint()..color = Colors.black)
      ..drawCircle(at(ball), r * 0.095, Paint()..color = Kt.slow);

    final small = Kt.time(r * 0.15, color: Kt.best);
    final large = Kt.time(r * 0.3);
    _words('${total.toStringAsFixed(1)} g', large).paint(
      canvas,
      Offset(corners ? max(0, centre.dx - r * 1.45) : centre.dx - r, 0),
    );
    final most = _words('Most ${peak.toStringAsFixed(1)}', small);
    most.paint(
      canvas,
      corners
          ? Offset(
              min(size.width - most.width, centre.dx + r * 0.85),
              size.height - most.height,
            )
          : Offset(centre.dx + r - most.width, r * 0.1),
    );
  }

  @override
  bool shouldRepaint(_GripPainter old) => true;
}

/// The whole track, painted green where this lap gained on the lap to beat and
/// red where it lost. What is still to come shows the lap before, faintly.
class PaintedTrack extends StatefulWidget {
  const PaintedTrack(this.session, this.now, {super.key});

  final LiveSession session;
  final Sample? now;

  @override
  State<PaintedTrack> createState() => _PaintedTrackState();
}

class _PaintedTrackState extends State<PaintedTrack> {
  Object? _shapeOf;
  List<Point<double>> _shape = const [];

  /// The line of the lap to beat, or the track until there is one.
  List<Point<double>> _points(Track track, LapTrace? line) {
    final finish = track.finish;
    if (line != null) {
      if (!identical(_shapeOf, line)) _shape = line.points;
      _shapeOf = line;
    } else if (!identical(_shapeOf, finish)) {
      _shapeOf = finish;
      final venue = venueOf(track);
      _shape = [
        if (venue != null)
          for (final (lat, lon) in [...venue.outline, venue.outline.first])
            toMetres(lat, lon, finish.latitude, finish.longitude),
      ];
    }
    return _shape;
  }

  @override
  Widget build(BuildContext context) {
    final delta = widget.session.delta;
    if (delta == null) return const ArtNote('No track to show');
    final finish = delta.timer.track.finish;
    final points = _points(delta.timer.track, delta.reference);
    if (points.length < 2) {
      return const ArtNote('The track appears after your first lap');
    }
    final now = widget.now;
    final ghost = now == null ? null : delta.ghostAt(now.timeUs, 0);
    final line = delta.reference;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _PaintedTrackPainter(
          points: points,
          line: line,
          losses: delta.partLosses,
          before: delta.lastPartLosses,
          kart: now == null
              ? null
              : toMetres(
                  now.latitude,
                  now.longitude,
                  finish.latitude,
                  finish.longitude,
                ),
          ghost: ghost == null ? null : _between(line!, ghost),
        ),
      ),
    );
  }

  static Point<double> _between(LapTrace line, double seconds) {
    final (i, f) = line.at(seconds);
    return line.points[i] + (line.points[i + 1] - line.points[i]) * f;
  }
}

class _PaintedTrackPainter extends CustomPainter {
  const _PaintedTrackPainter({
    required this.points,
    required this.line,
    required this.losses,
    required this.before,
    required this.kart,
    required this.ghost,
  });

  final List<Point<double>> points;
  final LapTrace? line;
  final List<double?> losses, before;
  final Point<double>? kart, ghost;

  /// Turns the track so that it fills the room best.
  static (double, double, Offset) _fit(List<Point<double>> points, Size size) {
    var best = (0.0, 0.0, Offset.zero);
    for (var turn = 0; turn < 12; turn++) {
      final a = turn * pi / 12;
      var box = Rect.fromPoints(
        _turned(points.first, a),
        _turned(points[1], a),
      );
      for (var i = 2; i < points.length; i += 3) {
        final o = _turned(points[i], a);
        box = box.expandToInclude(o & Size.zero);
      }
      final scale = min(size.width / box.width, size.height / box.height);
      if (scale > best.$2) best = (a, scale, box.center);
    }
    return best;
  }

  static Offset _turned(Point<double> p, double a) =>
      Offset(p.x * cos(a) - p.y * sin(a), -p.x * sin(a) - p.y * cos(a));

  static Color _colour(double? loss) => switch (loss) {
    null => Kt.muted,
    < -0.005 => Kt.good,
    > 0.005 => Kt.danger,
    _ => Kt.muted,
  };

  @override
  void paint(Canvas canvas, Size size) {
    const edge = 18.0;
    final room = Size(
      max(1, size.width - edge * 2),
      max(1, size.height - edge * 2),
    );
    final (turn, scale, middle) = _fit(points, room);
    Offset place(Point<double> p) =>
        (_turned(p, turn) - middle) * scale + size.center(Offset.zero);
    final width = (size.shortestSide * 0.05).clamp(9.0, 18.0);

    Path path(int from, int to) {
      final start = place(points[from]);
      final path = Path()..moveTo(start.dx, start.dy);
      for (var i = from + 1; i <= to; i++) {
        final o = place(points[i]);
        path.lineTo(o.dx, o.dy);
      }
      return path;
    }

    canvas.drawPath(
      path(0, points.length - 1),
      _stroke(const Color(0xFF2A313B), width),
    );
    if (line case final line?) {
      final part = line.time.last / LiveDelta.parts;
      final cuts = [
        for (var i = 0; i <= LiveDelta.parts; i++)
          i == LiveDelta.parts ? line.length - 1 : line.at(i * part).$1,
      ];
      void draw(int i, Color colour, double width) => canvas.drawPath(
        path(cuts[i], cuts[i + 1]),
        _stroke(colour, width, StrokeCap.butt),
      );
      for (var i = losses.length; i < before.length; i++) {
        draw(i, _colour(before[i]).withValues(alpha: 0.35), width * 0.5);
      }
      for (final (i, loss) in losses.indexed) {
        draw(i, _colour(loss), width);
      }
    }
    // The start line.
    final a = place(points.first), b = place(points[1]);
    final along = (b - a) / max(0.01, (b - a).distance);
    final across = Offset(-along.dy, along.dx) * width;
    canvas.drawLine(
      a - across,
      a + across,
      _stroke(Kt.text, 4, StrokeCap.butt),
    );
    void dot(Point<double>? at, Color colour, double radius) {
      if (at == null) return;
      canvas
        ..drawCircle(place(at), radius + 3, Paint()..color = Colors.black)
        ..drawCircle(place(at), radius, Paint()..color = colour);
    }

    dot(ghost, Kt.best, width * 0.6);
    dot(kart, Colors.white, width * 0.72);
  }

  @override
  bool shouldRepaint(_PaintedTrackPainter old) => true;
}

/// Why there is no picture.
class ArtNote extends StatelessWidget {
  const ArtNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Kt.label.copyWith(fontSize: 17),
    ),
  );
}

/// The laps of this session as on television, with the running one where it
/// would end up.
class TimingTower extends StatelessWidget {
  const TimingTower(
    this.session, {
    super.key,
    required this.predictedUs,
    required this.against,
  });

  final LiveSession session;
  final int? predictedUs;

  /// Whose lap the delta compares with, when it is not of this session.
  final String? against;

  static const _running = 0, _other = -1;

  @override
  Widget build(BuildContext context) {
    final timer = session.timer;
    if (timer == null) return const ArtNote('No track chosen, so no laps');
    final running = timer.running, reference = session.delta?.reference;
    final rows = <({int id, String name, int us})>[
      for (final lap in timer.laps)
        if (!lap.approximate)
          (id: lap.number, name: 'Lap ${lap.number}', us: lap.durationUs),
      if (against != null && reference != null)
        (id: _other, name: against!, us: reference.lap.durationUs),
      if (running && predictedUs != null)
        (id: _running, name: 'Now', us: predictedUs!),
    ]..sort((a, b) => a.us.compareTo(b.us));
    if (rows.isEmpty) {
      return ArtNote(
        running
            ? 'Your first lap opens the list'
            : 'Your laps line up here, the fastest on top',
      );
    }
    final now = rows.indexWhere((r) => r.id == _running);
    return LayoutBuilder(
      builder: (context, room) {
        final most = max(2, room.maxHeight ~/ 38);
        final shown = min(most, rows.length);
        final height = min(54.0, room.maxHeight / shown);
        // The fastest always, and the ones around the running lap.
        final from = now < 0
            ? 1
            : (now - (shown - 1) ~/ 2).clamp(1, rows.length - shown + 1);
        int? slot(int i) => i == 0
            ? 0
            : i >= from && i < from + shown - 1
            ? i - from + 1
            : null;
        return ClipRect(
          child: Stack(
            children: [
              for (final (i, row) in rows.indexed)
                if (slot(i) case final at?)
                  AnimatedPositioned(
                    key: ValueKey(row.id),
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                    left: 0,
                    right: 0,
                    top: at * height,
                    height: height,
                    child: _row(i, row, rows.first.us),
                  ),
            ],
          ),
        );
      },
    );
  }

  static Widget _row(
    int place,
    ({int id, String name, int us}) row,
    int fastest,
  ) {
    final running = row.id == _running;
    final ink = running ? Colors.black : Kt.text;
    Widget words(String text, Color color, {bool right = false}) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: right ? Alignment.centerRight : Alignment.centerLeft,
      child: Text(text, style: Kt.time(27, color: color)),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: ColoredBox(
        color: running ? Kt.slow : const Color(0xFF1B2027),
        child: Row(
          children: [
            Container(
              width: 44,
              alignment: Alignment.center,
              color: running
                  ? Colors.black26
                  : place == 0
                  ? Kt.best
                  : const Color(0xFF39424E),
              child: words('${place + 1}', place == 0 ? Colors.black : ink),
            ),
            const SizedBox(width: 10),
            Expanded(flex: 5, child: words(row.name, ink)),
            const SizedBox(width: 8),
            Expanded(
              flex: 6,
              child: words(
                // The running lap in tenths, like everywhere.
                running
                    ? formatTenths(row.us)
                    : place == 0
                    ? formatLap(row.us)
                    : '+${formatLap(row.us - fastest)}',
                ink,
                right: true,
              ),
            ),
            const SizedBox(width: 10),
          ],
        ),
      ),
    );
  }
}
