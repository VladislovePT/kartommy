import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/analysis.dart';
import '../core/motion.dart';
import '../core/sample.dart';
import '../core/track.dart';
import '../core/venues.dart';
import '../live_session.dart';
import 'dashboard_art.dart';
import 'theme.dart';

/// The track from behind the kart, like an arcade game of the eighties. The line
/// of the lap to beat lies on the road, red where that lap braked, and its ghost
/// drives in front or shows in the mirror.
class ArcadeRoad extends StatefulWidget {
  const ArcadeRoad(this.app, this.session, {super.key, this.still});

  final AppController app;
  final LiveSession session;

  /// The last readings of a drive, for a picture of that moment that does not
  /// move.
  final List<Sample>? still;

  @override
  State<ArcadeRoad> createState() => _ArcadeRoadState();
}

class _ArcadeRoadState extends State<ArcadeRoad>
    with SingleTickerProviderStateMixin {
  late final Gate? _finish = widget.session.info.track?.finish;
  late final _motion = KartMotion(
    _finish?.latitude ?? 0,
    _finish?.longitude ?? 0,
  );
  final _clock = Stopwatch()..start();
  Ticker? _ticker;
  final _scene = ValueNotifier<_Scene?>(null);

  /// The direction of the view, a little behind that of the kart.
  double? _turn;
  Duration _drawn = Duration.zero;

  /// The middle of the track where it is built in. Elsewhere the lap to beat
  /// takes its place.
  late final List<Point<double>>? _outline = () {
    final track = widget.session.info.track;
    if (track == null) return null;
    final finish = track.finish, venue = venueOf(track);
    return venue == null
        ? null
        : [
            for (final (lat, lon) in [...venue.outline, venue.outline.first])
              toMetres(lat, lon, finish.latitude, finish.longitude),
          ];
  }();
  _Road? _road;
  _Line? _line;

  @override
  void initState() {
    super.initState();
    if (_finish == null) return;
    if (widget.still case final still?) {
      for (final s in still) {
        _motion.add(s, s.timeUs);
      }
      _show(_motion.at(still.last.timeUs), Duration.zero);
      return;
    }
    _add();
    _show(_motion.at(_clock.elapsedMicroseconds), Duration.zero);
    widget.app.latest.addListener(_add);
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    widget.app.latest.removeListener(_add);
    _ticker?.dispose();
    _scene.dispose();
    super.dispose();
  }

  void _add() {
    final s = widget.app.latest.value;
    if (s != null) _motion.add(s, _clock.elapsedMicroseconds);
  }

  void _tick(Duration elapsed) {
    // 60 pictures a second are enough, also where the screen can do 120.
    final step = elapsed - _drawn;
    if (step.inMilliseconds < 12) return;
    _drawn = elapsed;
    _show(_motion.at(_clock.elapsedMicroseconds), step);
  }

  /// [step] is the time since the last picture.
  void _show(KartPlace? kart, Duration step) {
    if (kart == null) return;
    final before = _turn ?? kart.heading;
    final part = 1 - exp(-step.inMicroseconds / 1e6 / 0.25);
    final turn = (kart.heading - before).abs() > 170
        ? kart.heading
        : before + (kart.heading - before) * part;
    _turn = turn;
    final delta = widget.session.delta!, lap = delta.reference;
    if (lap != null && !identical(_line?.lap, lap)) _line = _Line(lap);
    if ((_outline ?? lap?.points) case final middle?
        when !identical(_road?.middle, middle)) {
      _road = _Road(middle);
    }
    final at = delta.ghostAt(kart.timeUs, widget.app.ghostLeadMs / 1000);
    ({Point<double> at, double heading})? ghost;
    if (lap != null && at != null) {
      final (i, f) = lap.at(at);
      ghost = (
        at: lap.points[i] + (lap.points[i + 1] - lap.points[i]) * f,
        heading: lap.headingAt(at),
      );
    }
    _scene.value = _Scene(
      kart: kart,
      turn: turn,
      ghost: ghost,
      road: _road,
      line: _line,
      finish: _finish!,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_finish == null) return const ArtNote('No track to show');
    final unknown = _outline == null && widget.session.delta?.reference == null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _RoadPainter(_scene))),
          if (unknown)
            const Align(
              alignment: Alignment(0, 0.1),
              child: Text(
                'The road appears after your first lap',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}

/// The track in steps of the same length, with its edges.
class _Road {
  _Road(this.middle) {
    final points = <Point<double>>[middle.first];
    var left = _step;
    for (var i = 1; i < middle.length; i++) {
      var from = middle[i - 1];
      final to = middle[i];
      var length = from.distanceTo(to);
      while (length >= left) {
        from = from + (to - from) * (left / length);
        points.add(from);
        length = from.distanceTo(to);
        left = _step;
      }
      left -= length;
    }
    for (var i = 0; i < points.length; i++) {
      final along =
          points[min(i + 1, points.length - 1)] - points[max(i - 1, 0)];
      final length = max(0.01, along.magnitude);
      final right = Point(along.y / length, -along.x / length);
      steps.add((
        at: points[i],
        left: points[i] - right * _half,
        right: points[i] + right * _half,
        kerbLeft: points[i] - right * (_half + 0.7),
        kerbRight: points[i] + right * (_half + 0.7),
      ));
    }
  }

  final List<Point<double>> middle;
  final List<
    ({
      Point<double> at,
      Point<double> left,
      Point<double> right,
      Point<double> kerbLeft,
      Point<double> kerbRight,
    })
  >
  steps = [];

  static const _step = 2.0, _half = 3.5;
}

/// The lap to beat as a line on the road.
class _Line {
  _Line(this.lap) {
    for (var i = 0; i < lap.length; i++) {
      final a = max(0, i - 4), b = min(lap.length - 1, i + 4);
      final seconds = lap.time[b] - lap.time[a];
      braking.add(
        seconds > 0 && (lap.speed[b] - lap.speed[a]) / seconds < -_brakes,
      );
    }
  }

  final LapTrace lap;

  /// For every point of the lap.
  final List<bool> braking = [];

  /// Metres per second squared. Less than this can be a lift or a corner.
  static const _brakes = 2.5;
}

class _Scene {
  const _Scene({
    required this.kart,
    required this.turn,
    required this.ghost,
    required this.road,
    required this.line,
    required this.finish,
  });

  final KartPlace kart;
  final double turn;
  final ({Point<double> at, double heading})? ghost;
  final _Road? road;
  final _Line? line;
  final Gate finish;
}

/// Where a point on the ground shows on the screen.
class _Camera {
  _Camera({
    required this.at,
    required double heading,
    required this.height,
    required this.room,
    required this.horizon,
    required this.focus,
    this.mirror = false,
  }) : ahead = Point(sin(heading * pi / 180), cos(heading * pi / 180));

  final Point<double> at, ahead;

  /// Metres above the ground.
  final double height;
  final Rect room;

  /// The horizon from the top, and the pixels of a metre at a distance of one
  /// metre.
  final double horizon, focus;

  /// Left and right the other way round.
  final bool mirror;

  static const near = 1.2, far = 110.0;

  /// Metres to the right and ahead.
  (double, double) see(Point<double> p) {
    final d = p - at;
    final right = d.x * ahead.y - d.y * ahead.x;
    return (mirror ? -right : right, d.x * ahead.x + d.y * ahead.y);
  }

  Offset show((double, double) seen, [double up = 0]) => Offset(
    room.center.dx + seen.$1 * focus / seen.$2,
    room.top + horizon + (height - up) * focus / seen.$2,
  );

  bool inView((double, double) seen) =>
      seen.$2 > near && seen.$2 < far && seen.$1.abs() < seen.$2 * 3 + 12;
}

class _RoadPainter extends CustomPainter {
  _RoadPainter(this.scene) : super(repaint: scene);

  final ValueListenable<_Scene?> scene;

  static const _pink = Color(0xFFFF3D9A), _cyan = Color(0xFF35E0FF);
  static const _night = Color(0xFF150B33), _ground = Color(0xFF1B0F3B);
  static const _dusk = Color(0xFFB3318F), _tarmac = Color(0xFF231C36);
  static const _braking = Color(0xFFFF4438);

  static Paint _fill(Color color) => Paint()..color = color;

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  @override
  void paint(Canvas canvas, Size size) {
    final room = Offset.zero & size;
    final horizon = size.height * 0.36;
    final s = scene.value;
    _sky(canvas, size, horizon, s?.turn ?? 0);
    if (s == null) return;
    final radians = s.turn * pi / 180;
    final behind = Point(sin(radians), cos(radians)) * 6.0;
    final camera = _Camera(
      at: s.kart.at - behind,
      heading: s.turn,
      height: 3.2,
      room: room,
      horizon: horizon,
      // Not so close that the kart falls off the bottom.
      focus: (size.width * 0.6).clamp(size.height, size.height * 1.08),
    );
    _grid(canvas, camera);
    _track(canvas, s, camera);
    // The road comes out of the haze.
    final haze = Rect.fromLTWH(0, horizon, size.width, size.height * 0.1);
    canvas.drawRect(
      haze,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_dusk, _dusk.withValues(alpha: 0)],
        ).createShader(haze),
    );
    final ghostBehind = _ghost(canvas, s, camera);
    _kart(
      canvas,
      camera.show(camera.see(s.kart.at)),
      camera.focus / 6,
      (s.kart.heading - s.turn) / 45,
      body: Kt.danger,
      helmet: Colors.white,
    );
    if (s.line != null) _mirror(canvas, s, size, ghostBehind);
  }

  static void _sky(Canvas canvas, Size size, double horizon, double turn) {
    final sky = Rect.fromLTWH(0, 0, size.width, horizon);
    canvas
      ..drawRect(Offset.zero & size, _fill(_ground))
      ..drawRect(
        sky,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_night, Color(0xFF4A1A6B), _dusk],
            stops: [0, 0.55, 1],
          ).createShader(sky),
      )
      ..save()
      ..clipRect(sky);
    // The sun moves a little with the turns, but never leaves the picture.
    final radius = horizon * 0.62;
    final sun = Offset(
      size.width * (0.5 - 0.22 * sin(turn * pi / 180)),
      horizon - radius * 0.35,
    );
    final disc = Rect.fromCircle(center: sun, radius: radius);
    canvas.drawCircle(
      sun,
      radius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFE14D), Color(0xFFFF7A45), _pink],
          stops: [0, 0.5, 0.8],
        ).createShader(disc),
    );
    for (var i = 0; i < 5; i++) {
      canvas.drawRect(
        Rect.fromLTWH(
          disc.left,
          sun.dy - radius * 0.35 + i * radius * 0.17,
          disc.width,
          radius * (0.025 + i * 0.014),
        ),
        _fill(const Color(0xFF7A2580)),
      );
    }
    // Hills all the way round, 90 degrees in one width.
    final hills = Path()..moveTo(0, horizon);
    for (var i = 0; i <= 40; i++) {
      final a = (turn + (i / 40 - 0.5) * 90) * pi / 180;
      final up =
          0.5 +
          0.25 * sin(a * 7) +
          0.15 * sin(a * 13 + 1) +
          0.1 * sin(a * 29 + 2);
      hills.lineTo(size.width * i / 40, horizon * (1 - 0.3 * up));
    }
    hills
      ..lineTo(size.width, horizon)
      ..close();
    canvas
      ..drawPath(hills, _fill(const Color(0xFF2A1050)))
      ..drawPath(hills, _stroke(_cyan.withValues(alpha: 0.7), 1.5))
      ..restore();
  }

  /// Squares of ten metres that stay on the ground, which show the speed.
  static void _grid(Canvas canvas, _Camera camera) {
    const step = 10.0, count = 8;
    final x = (camera.at.x / step).round() * step;
    final y = (camera.at.y / step).round() * step;
    final path = Path();
    void line(Point<double> a, Point<double> b) {
      var from = camera.see(a), to = camera.see(b);
      if (from.$2 > to.$2) (from, to) = (to, from);
      if (to.$2 <= _Camera.near) return;
      if (from.$2 < _Camera.near) {
        final f = (_Camera.near - from.$2) / (to.$2 - from.$2);
        from = (from.$1 + (to.$1 - from.$1) * f, _Camera.near);
      }
      final p = camera.show(from), q = camera.show(to);
      path
        ..moveTo(p.dx, p.dy)
        ..lineTo(q.dx, q.dy);
    }

    for (var i = -count; i <= count; i++) {
      final d = i * step;
      line(Point(x + d, y - count * step), Point(x + d, y + count * step));
      line(Point(x - count * step, y + d), Point(x + count * step, y + d));
    }
    canvas.drawPath(path, _stroke(const Color(0x669A4DFF), 1.3));
  }

  static void _track(Canvas canvas, _Scene s, _Camera camera) {
    final road = s.road;
    if (road != null) {
      final tarmac = Path(), kerb = Path(), otherKerb = Path();
      void quad(
        Path path,
        Point<double> a,
        Point<double> b,
        Point<double> c,
        Point<double> d,
      ) {
        final seen = [
          for (final p in [a, b, c, d]) camera.see(p),
        ];
        if (!seen.every(camera.inView)) return;
        path.addPolygon([for (final p in seen) camera.show(p)], true);
      }

      final steps = road.steps;
      for (var i = 0; i < steps.length; i++) {
        // It is a loop, whose last step is shorter.
        final a = steps[i], b = steps[(i + 1) % steps.length];
        if (a.at.distanceTo(camera.at) > _Camera.far ||
            a.at.distanceTo(b.at) > _Road._step * 3) {
          continue;
        }
        quad(tarmac, a.left, a.right, b.right, b.left);
        final edge = i % 4 < 2 ? kerb : otherKerb;
        quad(edge, a.kerbLeft, a.left, b.left, b.kerbLeft);
        quad(edge, a.right, a.kerbRight, b.kerbRight, b.right);
      }
      canvas
        ..drawPath(kerb, _fill(_pink))
        ..drawPath(otherKerb, _fill(Colors.white))
        ..drawPath(tarmac, _fill(_tarmac));
    }

    // The start line, as a row of black and white squares.
    final (from, to) = (s.finish.ends.first, s.finish.ends.last);
    final a = toMetres(from.$1, from.$2, s.finish.latitude, s.finish.longitude);
    final b = toMetres(to.$1, to.$2, s.finish.latitude, s.finish.longitude);
    final along = (b - a) * (1 / max(0.01, a.distanceTo(b)));
    final ahead = Point(-along.y, along.x);
    for (var i = 0; i < 14; i++) {
      final p = (a + b) * 0.5 + along * (i % 7 - 3.5) + ahead * (i ~/ 7 * 1.0);
      final seen = [
        for (final q in [p, p + along, p + along + ahead, p + ahead])
          camera.see(q),
      ];
      if (!seen.every(camera.inView)) continue;
      canvas.drawPath(
        Path()..addPolygon([for (final q in seen) camera.show(q)], true),
        _fill((i + i ~/ 7).isEven ? Colors.white : Colors.black),
      );
    }

    final line = s.line;
    if (line == null) return;
    final free = Path(), braking = Path();
    final points = line.lap.points;
    for (var i = 0; i < points.length - 1; i++) {
      if (points[i].distanceTo(camera.at) > _Camera.far * 0.7) continue;
      final p = camera.see(points[i]), q = camera.see(points[i + 1]);
      if (!camera.inView(p) || !camera.inView(q)) continue;
      // As wide on the screen as it would be lying on the road.
      final wide = 0.28 * camera.focus / p.$2;
      final next = 0.28 * camera.focus / q.$2;
      final o = camera.show(p), e = camera.show(q);
      (line.braking[i] ? braking : free).addPolygon([
        o - Offset(wide, 0),
        o + Offset(wide, 0),
        e + Offset(next, 0),
        e - Offset(next, 0),
      ], true);
    }
    canvas
      ..drawPath(free, _fill(_cyan))
      ..drawPath(braking, _fill(_braking));
  }

  /// Returns whether the ghost is behind the kart, so that only the mirror can
  /// show it.
  static bool _ghost(Canvas canvas, _Scene s, _Camera camera) {
    final ghost = s.ghost;
    if (ghost == null) return false;
    final seen = camera.see(ghost.at);
    if (seen.$2 < 5) return true;
    if (!camera.inView(seen)) return false;
    _kart(
      canvas,
      camera.show(seen),
      camera.focus / seen.$2,
      (ghost.heading - s.turn + 180) % 360 / 45 - 4,
      body: Kt.best,
      helmet: Kt.best,
      ghost: true,
    );
    return false;
  }

  void _mirror(Canvas canvas, _Scene s, Size size, bool ghostBehind) {
    final wide = min(size.width * 0.42, 190.0);
    final room = Rect.fromLTWH(size.width - wide - 10, 10, wide, wide * 0.36);
    final shape = RRect.fromRectAndRadius(room, const Radius.circular(10));
    final camera = _Camera(
      at: s.kart.at,
      heading: s.turn + 180,
      height: 1.6,
      room: room,
      horizon: room.height * 0.3,
      focus: room.width * 0.7,
      mirror: true,
    );
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawRect(room, _fill(_ground))
      ..drawRect(
        Rect.fromLTWH(room.left, room.top, wide, camera.horizon),
        _fill(const Color(0xFF4A1A6B)),
      );
    _track(canvas, s, camera);
    if (ghostBehind) {
      final seen = camera.see(s.ghost!.at);
      if (camera.inView(seen)) {
        _kart(
          canvas,
          camera.show(seen),
          camera.focus / seen.$2,
          0,
          body: Kt.best,
          helmet: Kt.best,
          ghost: true,
        );
      }
    }
    canvas
      ..restore()
      ..drawRRect(shape, _stroke(Colors.white, 3));
  }

  /// A kart from behind, standing on [at], with [metre] pixels for a metre.
  /// [turn] goes from -1 for left to 1 for right.
  static void _kart(
    Canvas canvas,
    Offset at,
    double metre,
    double turn, {
    required Color body,
    required Color helmet,
    bool ghost = false,
  }) {
    final t = turn.clamp(-1.0, 1.0);
    Color shade(Color color) => ghost ? color.withValues(alpha: 0.8) : color;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(metre);
    void box(double x, double top, double w, double h, Color c, double round) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - w / 2, top, w, h),
            Radius.circular(round),
          ),
          _fill(shade(c)),
        );
    if (ghost) {
      canvas.drawOval(
        const Rect.fromLTRB(-1.1, -1.35, 1.1, 0.15),
        _fill(Kt.best.withValues(alpha: 0.25)),
      );
    } else {
      canvas.drawOval(
        const Rect.fromLTRB(-0.95, -0.12, 0.95, 0.14),
        _fill(Colors.black54),
      );
    }
    // The front, which swings out in a corner.
    for (final x in const [-0.5, 0.5]) {
      box(x + t * 0.45, -0.42, 0.2, 0.28, const Color(0xFF15121F), 0.05);
    }
    box(t * 0.45, -0.4, 0.8, 0.18, body, 0.06);
    // The back.
    for (final x in const [-0.62, 0.62]) {
      box(x, -0.34, 0.3, 0.36, const Color(0xFF0B0912), 0.08);
      box(x, -0.22, 0.12, 0.12, const Color(0xFF8A8FA0), 0.06);
    }
    box(0, -0.3, 0.95, 0.2, body, 0.08);
    // The driver.
    box(t * 0.06, -0.86, 0.56, 0.6, const Color(0xFF2B2F3C), 0.16);
    box(t * 0.06, -0.8, 0.12, 0.45, body, 0.03);
    canvas
      ..drawCircle(Offset(t * 0.14, -1.02), 0.22, _fill(shade(helmet)))
      ..drawRect(
        Rect.fromCenter(
          center: Offset(t * 0.14, -1.03),
          width: 0.43,
          height: 0.08,
        ),
        _fill(shade(ghost ? Colors.white : body)),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_RoadPainter old) => old.scene != scene;
}
