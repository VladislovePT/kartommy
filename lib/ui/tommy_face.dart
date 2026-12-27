import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/tommy_mood.dart';
import '../live_session.dart';
import 'theme.dart';

/// Tommy, the cat of the logo, who follows the lap with his face and looks
/// where the kart turns.
class TommyFace extends StatefulWidget {
  const TommyFace(
    this.session, {
    super.key,
    required this.delta,
    required this.timeUs,
    required this.awake,
  });

  final LiveSession session;

  /// In seconds, as shown.
  final double? delta;
  final int timeUs;

  /// Sleeps while nothing comes in.
  final bool awake;

  @override
  State<TommyFace> createState() => _TommyFaceState();
}

class _TommyFaceState extends State<TommyFace> {
  late TommyMood _mood = _next(TommyMood.ready);

  /// How long he is happy about a new best lap.
  static const _party = 5000000;

  TommyMood _next(TommyMood mood) {
    final timer = widget.session.timer;
    if (!widget.awake || timer == null || !timer.running) {
      return TommyMood.asleep;
    }
    final last = timer.laps.lastOrNull;
    if (timer.laps.length > 1 &&
        identical(last, timer.best) &&
        timer.currentLapUs! < _party) {
      return TommyMood.starry;
    }
    return mood.next(widget.delta);
  }

  @override
  void didUpdateWidget(TommyFace old) {
    super.didUpdateWidget(old);
    _mood = _next(_mood);
  }

  @override
  Widget build(BuildContext context) {
    final look = (widget.session.grip.right / 1.2).clamp(-1.0, 1.0);
    return Column(
      children: [
        Expanded(
          child: RepaintBoundary(
            child: TweenAnimationBuilder(
              tween: Tween(end: _mood == TommyMood.asleep ? 0.0 : look),
              duration: const Duration(milliseconds: 150),
              builder: (context, look, _) => CustomPaint(
                size: Size.infinite,
                painter: _TommyPainter(
                  _mood,
                  look,
                  // A blink now and then.
                  blink: widget.timeUs % 4200000 < 130000,
                ),
              ),
            ),
          ),
        ),
        Text(
          _mood.words,
          maxLines: 1,
          style: Kt.time(
            25,
            color: switch (_mood) {
              TommyMood.cool || TommyMood.happy => Kt.good,
              TommyMood.worried => Kt.losing,
              TommyMood.angry => Kt.danger,
              TommyMood.starry => Kt.best,
              _ => Kt.muted,
            },
          ),
        ),
      ],
    );
  }
}

class _TommyPainter extends CustomPainter {
  const _TommyPainter(this.mood, this.look, {required this.blink});

  final TommyMood mood;

  /// Where he looks, from -1 on the left to 1 on the right.
  final double look;
  final bool blink;

  static const _cream = Color(0xFFF1E0D0), _tan = Color(0xFFD9BCA3);
  static const _ink = Color(0xFF12100F), _nose = Color(0xFFE8303A);
  static final _fill = Paint()..color = _cream;
  static final _dark = Paint()..color = _ink;

  static Paint _line(double width, [Color color = _ink]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Draws the left half's [part] on both sides.
  static void _both(Canvas canvas, void Function(Canvas) part) {
    part(canvas);
    canvas
      ..save()
      ..scale(-1, 1);
    part(canvas);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn 240 wide and 200 high, with the middle between the eyes at zero.
    final scale = min(size.width / 240, size.height / 200);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2 + 14 * scale)
      ..scale(scale)
      // He leans into the corner.
      ..rotate(look * 0.1);
    final flat = switch (mood) {
      TommyMood.angry => 0.62,
      TommyMood.worried => 0.35,
      TommyMood.asleep => 0.2,
      _ => 0.0,
    };
    _both(canvas, (canvas) => _ear(canvas, flat));
    _head(canvas);
    canvas
      ..save()
      // The face turns further than the head.
      ..translate(look * 7, 0);
    _eyes(canvas);
    _muzzle(canvas);
    canvas
      ..restore()
      ..restore();
  }

  void _ear(Canvas canvas, double flat) {
    canvas
      ..save()
      ..translate(-52, -44)
      ..rotate(-flat);
    final outside = Path()
      ..moveTo(-30, 24)
      ..quadraticBezierTo(-36, -26, -26, -60)
      ..quadraticBezierTo(6, -46, 32, -8)
      ..close();
    final inside = Path()
      ..moveTo(-17, 8)
      ..quadraticBezierTo(-22, -20, -17, -42)
      ..quadraticBezierTo(2, -30, 14, -10)
      ..close();
    canvas
      ..drawPath(outside, _line(10, _cream))
      ..drawPath(outside, _dark)
      ..drawPath(inside, _fill)
      ..restore();
  }

  void _head(Canvas canvas) {
    final head = Path()
      ..moveTo(0, -58)
      ..cubicTo(52, -58, 90, -28, 90, 14)
      ..cubicTo(90, 58, 48, 82, 0, 82)
      ..cubicTo(-48, 82, -90, 58, -90, 14)
      ..cubicTo(-90, -28, -52, -58, 0, -58)
      ..close();
    canvas
      ..drawPath(head, _line(13, _ink))
      ..drawPath(head, _fill);
    _both(canvas, (canvas) {
      // The stripes on the cheeks and beside the middle one on top.
      final stripes = Path()
        ..addPolygon(const [
          Offset(-91, 8),
          Offset(-64, 20),
          Offset(-90, 20),
        ], true)
        ..addPolygon(const [
          Offset(-88, 32),
          Offset(-62, 36),
          Offset(-83, 44),
        ], true)
        ..addPolygon(const [
          Offset(-27, -56),
          Offset(-15, -57),
          Offset(-12, -28),
        ], true)
        ..addPolygon(const [
          Offset(-48, -49),
          Offset(-36, -54),
          Offset(-27, -31),
        ], true);
      canvas.drawPath(stripes, _dark);
    });
    canvas.drawPath(
      Path()..addPolygon(const [
        Offset(-6, -58),
        Offset(6, -58),
        Offset(0, -20),
      ], true),
      _dark,
    );
  }

  void _eyes(Canvas canvas) {
    const at = Offset(-38, 8);
    if (mood == TommyMood.cool) return _sunglasses(canvas);
    if (mood == TommyMood.asleep || blink && mood != TommyMood.starry) {
      _both(
        canvas,
        (canvas) => canvas.drawArc(
          Rect.fromCenter(center: at, width: 44, height: 26),
          0.15 * pi,
          0.7 * pi,
          false,
          _line(6),
        ),
      );
      return;
    }
    if (mood == TommyMood.happy) {
      // Closed with joy, but only when he does not have to look.
      if (look.abs() < 0.25) {
        _both(
          canvas,
          (canvas) => canvas.drawArc(
            Rect.fromCenter(
              center: at + const Offset(0, 8),
              width: 44,
              height: 36,
            ),
            1.12 * pi,
            0.76 * pi,
            false,
            _line(7),
          ),
        );
        return;
      }
    }
    for (final side in const [1.0, -1.0]) {
      final centre = Offset(at.dx * side, at.dy);
      final (wide, high) = switch (mood) {
        TommyMood.worried => (50.0, 54.0),
        TommyMood.angry => (52.0, 40.0),
        _ => (50.0, 48.0),
      };
      final eye = Rect.fromCenter(center: centre, width: wide, height: high);
      canvas
        ..save()
        ..drawOval(eye.inflate(5), _dark)
        ..clipPath(Path()..addOval(eye))
        ..drawOval(eye, Paint()..color = const Color(0xFFFFFBF5));
      final iris = centre + Offset(look * 11, 2);
      if (mood == TommyMood.starry) {
        canvas.drawPath(_star(centre, 23), Paint()..color = Kt.slow);
      } else {
        final angry = mood == TommyMood.angry;
        canvas
          ..drawCircle(
            iris,
            19,
            Paint()
              ..color = angry
                  ? const Color(0xFFFFC21F)
                  : const Color(0xFF5B6671),
          )
          ..drawOval(
            Rect.fromCenter(
              center: iris,
              // A thin slit when angry, and small when frightened.
              width: angry ? 8 : (mood == TommyMood.worried ? 17 : 25),
              height: angry ? 34 : (mood == TommyMood.worried ? 17 : 25),
            ),
            _dark,
          )
          ..drawCircle(
            iris + const Offset(-6, -7),
            5,
            Paint()..color = Colors.white,
          );
        if (angry) {
          // The lids come down towards the nose.
          canvas.drawPath(
            Path()..addPolygon([
              centre + const Offset(-40, -40),
              centre + const Offset(40, -40),
              centre + Offset(40, side > 0 ? 2 : -24),
              centre + Offset(-40, side > 0 ? -24 : 2),
            ], true),
            _dark,
          );
        }
      }
      canvas.restore();
    }
    if (mood == TommyMood.worried) {
      _both(
        canvas,
        (canvas) => canvas.drawLine(
          const Offset(-62, -26),
          const Offset(-28, -36),
          _line(6),
        ),
      );
      // Sweat.
      final drop = Path()
        ..moveTo(72, -44)
        ..quadraticBezierTo(86, -20, 72, -17)
        ..quadraticBezierTo(58, -20, 72, -44)
        ..close();
      canvas
        ..drawPath(drop, _line(5))
        ..drawPath(drop, Paint()..color = const Color(0xFF63C7FF));
    }
  }

  void _sunglasses(Canvas canvas) {
    _both(canvas, (canvas) {
      final glass = Path()
        ..moveTo(-74, -10)
        ..lineTo(-7, -10)
        ..quadraticBezierTo(-6, 32, -36, 32)
        ..quadraticBezierTo(-68, 32, -74, -10)
        ..close();
      canvas
        ..drawLine(const Offset(-88, -6), const Offset(-70, -8), _line(8))
        ..drawPath(glass, _line(5))
        ..drawPath(glass, Paint()..color = const Color(0xFF1C1F27));
    });
    canvas.drawLine(const Offset(-10, -8), const Offset(10, -8), _line(8));
    // The light slides over the glasses in a corner.
    final shine = Paint()..color = Colors.white70;
    for (final x in const [-52.0, 26.0]) {
      final left = x - look * 8;
      canvas.drawPath(
        Path()..addPolygon([
          Offset(left, -5),
          Offset(left + 11, -5),
          Offset(left + 1, 20),
          Offset(left - 6, 14),
        ], true),
        shine,
      );
    }
  }

  static Path _star(Offset at, double radius) => Path()
    ..addPolygon([
      for (var i = 0; i < 10; i++)
        at +
            Offset.fromDirection(
              i * pi / 5 - pi / 2,
              i.isEven ? radius : radius * 0.45,
            ),
    ], true);

  void _muzzle(Canvas canvas) {
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, 55), width: 62, height: 38),
      Paint()..color = _tan.withValues(alpha: 0.5),
    );
    _both(canvas, (canvas) {
      for (final (y, end) in const [(48.0, 40.0), (56.0, 58.0)]) {
        canvas.drawLine(Offset(-42, y), Offset(-104, end), _line(2.5, _tan));
      }
    });
    canvas.drawPath(
      Path()
        ..moveTo(-9, 38)
        ..lineTo(9, 38)
        ..quadraticBezierTo(8, 46, 0, 49)
        ..quadraticBezierTo(-8, 46, -9, 38)
        ..close(),
      Paint()..color = _nose,
    );
    switch (mood) {
      case TommyMood.angry:
        final mouth = Path()
          ..moveTo(-24, 70)
          ..quadraticBezierTo(0, 44, 24, 70)
          ..quadraticBezierTo(0, 76, -24, 70)
          ..close();
        canvas.drawPath(mouth, _dark);
        _both(
          canvas,
          (canvas) => canvas.drawPath(
            Path()..addPolygon(const [
              Offset(-15, 60),
              Offset(-7, 58),
              Offset(-11, 70),
            ], true),
            Paint()..color = Colors.white,
          ),
        );
      case TommyMood.worried:
        canvas.drawPath(
          Path()
            ..moveTo(-15, 65)
            ..quadraticBezierTo(-8, 57, 0, 63)
            ..quadraticBezierTo(8, 69, 15, 61),
          _line(4.5),
        );
      case TommyMood.starry:
        canvas
          ..drawPath(
            Path()
              ..moveTo(-19, 54)
              ..quadraticBezierTo(0, 60, 19, 54)
              ..quadraticBezierTo(14, 78, 0, 78)
              ..quadraticBezierTo(-14, 78, -19, 54)
              ..close(),
            _dark,
          )
          ..drawOval(
            Rect.fromCenter(center: const Offset(0, 72), width: 17, height: 9),
            Paint()..color = _nose,
          );
      default:
        // The two bows of a cat's smile, wider the better it goes.
        final wide = mood == TommyMood.happy || mood == TommyMood.cool
            ? 22.0
            : 13.0;
        canvas.drawPath(
          Path()
            ..moveTo(-wide, 56)
            ..quadraticBezierTo(-wide * 0.6, 68, 0, 58)
            ..quadraticBezierTo(wide * 0.6, 68, wide, 56)
            ..moveTo(0, 48)
            ..lineTo(0, 58),
          _line(4.5),
        );
    }
  }

  @override
  bool shouldRepaint(_TommyPainter old) =>
      old.mood != mood || old.look != look || old.blink != blink;
}
