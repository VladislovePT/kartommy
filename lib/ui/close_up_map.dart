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
import 'theme.dart';

/// The track as lights, close by and turning with the kart, with the line of the
/// lap that the delta compares with. A ghost can drive that lap, with a head
/// start.
class CloseUpMap extends StatefulWidget {
  const CloseUpMap(
    this.app,
    this.session, {
    super.key,
    required this.upright,
    required this.ghost,
    this.still,
  });

  final AppController app;
  final LiveSession session;

  /// Fades into the figures above instead of those on the left.
  final bool upright;

  /// Shows the ghost kart.
  final bool ghost;

  /// The last readings of a drive, for a picture of that moment that does not
  /// move.
  final List<Sample>? still;

  @override
  State<CloseUpMap> createState() => _CloseUpMapState();
}

class _CloseUpMapState extends State<CloseUpMap>
    with SingleTickerProviderStateMixin {
  late final _finish = widget.session.info.track!.finish;
  late final _motion = KartMotion(_finish.latitude, _finish.longitude);
  final _clock = Stopwatch()..start();
  Ticker? _ticker;
  final _scene = ValueNotifier<_Scene?>(null);

  /// The turn of the picture. It follows the kart a little softer than the
  /// kart itself turns, so that it does not shake.
  double? _turn;
  Duration _drawn = Duration.zero;

  /// Where the kart just was.
  final List<Point<double>> _trail = [];

  late final List<Point<double>> _outline = () {
    final venue = venueOf(widget.session.info.track!);
    return [
      if (venue != null)
        for (final (lat, lon) in [...venue.outline, venue.outline.first])
          toMetres(lat, lon, _finish.latitude, _finish.longitude),
    ];
  }();

  @override
  void initState() {
    super.initState();
    if (widget.still case final still?) {
      for (final s in still) {
        _follow(s, s.timeUs);
      }
      _show(_motion.at(still.last.timeUs), Duration.zero);
      return;
    }
    _add();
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
    if (s != null) _follow(s, _clock.elapsedMicroseconds);
  }

  void _follow(Sample s, int phoneUs) {
    if (!s.usable) return;
    _motion.add(s, phoneUs);
    _trail.add(
      toMetres(s.latitude, s.longitude, _finish.latitude, _finish.longitude),
    );
    if (_trail.length > 100) _trail.removeAt(0);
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
    final part = 1 - exp(-step.inMicroseconds / 1e6 / 0.18);
    final turn = (kart.heading - before).abs() > 170
        ? kart.heading
        : before + (kart.heading - before) * part;
    _turn = turn;
    final delta = widget.session.delta!;
    final lead = widget.app.ghostLeadMs / 1000;
    final at = delta.ghostAt(kart.timeUs, lead);
    final line = delta.reference;
    ({Point<double> at, double heading})? ghost;
    if (widget.ghost && line != null && at != null) {
      final (i, f) = line.at(at);
      final p = line.points[i] + (line.points[i + 1] - line.points[i]) * f;
      ghost = (at: p, heading: line.headingAt(at));
    }
    _scene.value = _Scene(
      kart: kart,
      turn: turn,
      ghost: ghost,
      line: line,
      trail: _trail,
    );
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: ClipRect(
            child: CustomPaint(
              painter: _CloseUpPainter(
                _scene,
                _outline,
                _finish,
                widget.upright,
              ),
            ),
          ),
        ),
        // The picture changes every frame, the text hardly ever.
        ListenableBuilder(
          listenable: widget.app.latest,
          builder: (context, _) {
            final text = _text();
            return text == null
                ? const SizedBox.shrink()
                : Align(
                    alignment: const Alignment(0, -0.82),
                    child: Container(
                      margin: EdgeInsets.only(
                        left: widget.upright ? 16 : 44,
                        right: 16,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: const ShapeDecoration(
                        shape: StadiumBorder(),
                        color: Color(0xCC1B2027),
                      ),
                      child: Text(
                        text,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Kt.best,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
          },
        ),
      ],
    ),
  );

  /// What the picture cannot show: why there is no ghost, or how far away one
  /// is that left the picture.
  String? _text() {
    final delta = widget.session.delta!;
    if (!widget.ghost) {
      return delta.reference == null && _outline.isEmpty
          ? 'The track appears after your first lap'
          : null;
    }
    if (delta.reference == null) {
      return widget.session.timer!.running
          ? 'The ghost starts after this lap'
          : 'The ghost starts at the line';
    }
    final seconds = delta.seconds;
    if (seconds == null) return null;
    final gap = seconds + widget.app.ghostLeadMs / 1000;
    if (gap > 1.5) return 'Ghost ${gap.toStringAsFixed(1)} s ahead';
    if (gap < -0.7) return 'Ghost ${(-gap).toStringAsFixed(1)} s behind';
    return null;
  }
}

class _Scene {
  const _Scene({
    required this.kart,
    required this.turn,
    required this.ghost,
    required this.line,
    required this.trail,
  });

  final KartPlace kart;
  final double turn;
  final ({Point<double> at, double heading})? ghost;

  /// The lap that the ghost drives.
  final LapTrace? line;

  final List<Point<double>> trail;
}

class _CloseUpPainter extends CustomPainter {
  _CloseUpPainter(this.scene, this.outline, this.finish, this.upright)
    : super(repaint: scene);

  final ValueListenable<_Scene?> scene;
  final List<Point<double>> outline;
  final Gate finish;
  final bool upright;

  /// Pixels per metre. At 60 km/h, 300 ms are 5 metres.
  static const _scale = 9.0;

  /// How far the kart is from the lower edge, to see most of what is ahead and
  /// a ghost just behind.
  static const _below = 90.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(Colors.black, BlendMode.src);
    final s = scene.value;
    if (s == null) return;
    final left = upright ? 0.0 : 30.0;
    final centre = Offset((left + size.width) / 2, size.height - _below);
    Offset place(Point<double> p) =>
        Offset(p.x - s.kart.at.x, s.kart.at.y - p.y) * _scale;

    canvas
      ..save()
      ..translate(centre.dx, centre.dy)
      ..rotate(-s.turn * pi / 180);

    // Only what can be in the picture.
    final reach = (Offset(size.width, size.height).distance + 40) / _scale;
    Path near(List<Point<double>> points) {
      final path = Path();
      var drawing = false;
      for (final p in points) {
        if (p.distanceTo(s.kart.at) > reach) {
          drawing = false;
          continue;
        }
        final o = place(p);
        drawing ? path.lineTo(o.dx, o.dy) : path.moveTo(o.dx, o.dy);
        drawing = true;
      }
      return path;
    }

    final line = s.line;
    // Until there is a lap, a track that is not built in is unknown.
    final tarmac = near(
      outline.isNotEmpty ? outline : line?.points ?? const [],
    );
    const width = 7.0 * _scale;
    canvas
      ..drawPath(tarmac, _stroke(const Color(0xFF3A414B), width + 4))
      ..drawPath(tarmac, _stroke(const Color(0xFF14181E), width));
    final gate = Path();
    for (final (i, (lat, lon)) in finish.ends.indexed) {
      final o = place(toMetres(lat, lon, finish.latitude, finish.longitude));
      i == 0 ? gate.moveTo(o.dx, o.dy) : gate.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(gate, _stroke(Kt.good, 5));
    if (line != null) {
      final path = near(line.points);
      for (final (wider, alpha) in const [
        (22.0, 0.07),
        (13.0, 0.12),
        (6.0, 0.25),
      ]) {
        canvas.drawPath(
          path,
          _stroke(Kt.best.withValues(alpha: alpha), 4 + wider),
        );
      }
      canvas.drawPath(path, _stroke(Kt.best, 4));
    }
    final trail = near(s.trail);
    canvas
      ..drawPath(trail, _stroke(Colors.white24, 11))
      ..drawPath(trail, _stroke(Colors.white, 3.5));
    if (s.ghost case final g?) {
      _kart(canvas, place(g.at), g.heading, Kt.best, ghost: true);
    }
    _kart(canvas, Offset.zero, s.kart.heading, Colors.white);
    canvas.restore();

    // Black where the figures begin.
    final edge = upright
        ? Rect.fromLTWH(0, 0, size.width, 56)
        : Rect.fromLTWH(0, 0, 56, size.height);
    canvas.drawRect(
      edge,
      Paint()
        ..shader = LinearGradient(
          begin: upright ? Alignment.topCenter : Alignment.centerLeft,
          end: upright ? Alignment.bottomCenter : Alignment.centerRight,
          colors: const [Colors.black, Color(0x00000000)],
        ).createShader(edge),
    );
  }

  static void _kart(
    Canvas canvas,
    Offset at,
    double heading,
    Color colour, {
    bool ghost = false,
  }) {
    final arrow = Path()
      ..moveTo(0, -19)
      ..lineTo(12, 13)
      ..lineTo(-12, 13)
      ..close();
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(heading * pi / 180);
    if (ghost) {
      canvas
        ..drawPath(arrow, _stroke(colour.withValues(alpha: 0.2), 22))
        ..drawPath(arrow, _stroke(colour.withValues(alpha: 0.3), 11));
    }
    canvas
      ..drawPath(arrow, _stroke(Colors.black, 6))
      ..drawPath(arrow, Paint()..color = colour)
      ..restore();
  }

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  bool shouldRepaint(_CloseUpPainter old) =>
      old.upright != upright || old.scene != scene;
}

/// A little ghost, because the icon font has none.
class GhostIcon extends StatelessWidget {
  const GhostIcon({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(28),
    painter: _GhostIconPainter(color),
  );
}

class _GhostIconPainter extends CustomPainter {
  const _GhostIconPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final body = Path()
      ..moveTo(4, 21)
      ..lineTo(4, 11)
      ..arcToPoint(const Offset(20, 11), radius: const Radius.circular(8))
      ..lineTo(20, 21)
      ..lineTo(17.3, 18.6)
      ..lineTo(14.7, 21)
      ..lineTo(12, 18.6)
      ..lineTo(9.3, 21)
      ..lineTo(6.7, 18.6)
      ..close();
    final eyes = Path()
      ..addOval(Rect.fromCircle(center: const Offset(9.2, 11), radius: 1.7))
      ..addOval(Rect.fromCircle(center: const Offset(14.8, 11), radius: 1.7));
    canvas.drawPath(
      Path.combine(PathOperation.difference, body, eyes),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_GhostIconPainter old) => old.color != color;
}
