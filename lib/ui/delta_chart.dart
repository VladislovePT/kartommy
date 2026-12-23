import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// One lap in a [DeltaChart]: seconds behind at places along the lap.
class DeltaLine {
  DeltaLine(List<double> metres, this.seconds, {this.color = Kt.slow})
    : x = [for (final m in metres) m / metres.last];

  /// From 0 at the start of the lap to 1 at the end.
  final List<double> x;
  final List<double> seconds;
  final Color color;
}

/// Time differences along the lap. Slower is up, as on a delta display.
class DeltaChart extends StatelessWidget {
  const DeltaChart({
    super.key,
    required this.lines,
    required this.corners,
    required this.cursor,
    required this.onMoved,
  });

  /// Keep the same list while nothing changes, so that moving the cursor does
  /// not draw them all again.
  final List<DeltaLine> lines;

  /// Names with their place, 0 to 1.
  final List<(double, String)> corners;

  /// 0 to 1, like the values given to [onMoved].
  final double cursor;
  final ValueChanged<double> onMoved;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void move(Offset at) => onMoved((at.dx / box.maxWidth).clamp(0.0, 1.0));
      final size = Size(box.maxWidth, 90);
      return Semantics(
        label: 'Time difference along the lap',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => move(d.localPosition),
          onHorizontalDragUpdate: (d) => move(d.localPosition),
          child: Stack(
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  size: size,
                  painter: _LinesPainter(
                    lines,
                    corners,
                    DefaultTextStyle.of(context).style.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Kt.muted,
                    ),
                  ),
                ),
              ),
              CustomPaint(size: size, painter: _CursorPainter(cursor)),
            ],
          ),
        ),
      );
    },
  );
}

class _CursorPainter extends CustomPainter {
  _CursorPainter(this.cursor);

  final double cursor;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawLine(
    Offset(cursor * size.width, 0),
    Offset(cursor * size.width, size.height - 16),
    Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5,
  );

  @override
  bool shouldRepaint(_CursorPainter old) => old.cursor != cursor;
}

class _LinesPainter extends CustomPainter {
  _LinesPainter(this.lines, this.corners, this.label);

  final List<DeltaLine> lines;
  final List<(double, String)> corners;
  final TextStyle label;

  @override
  void paint(Canvas canvas, Size size) {
    var top = 0.05, bottom = -0.05;
    for (final l in lines) {
      top = max(top, l.seconds.reduce(max));
      bottom = min(bottom, l.seconds.reduce(min));
    }
    top *= 1.15;
    bottom *= 1.15;
    // The names go below the lines.
    final height = size.height - 18;
    double y(double d) => (top - d) / (top - bottom) * height;
    canvas.drawLine(
      Offset(0, y(0)),
      Offset(size.width, y(0)),
      Paint()..color = Kt.muted.withValues(alpha: 0.5),
    );
    for (final l in lines) {
      final path = Path()..moveTo(l.x.first * size.width, y(l.seconds.first));
      for (var i = 1; i < l.x.length; i++) {
        path.lineTo(l.x[i] * size.width, y(l.seconds[i]));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = l.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = lines.length > 1 ? 1.75 : 3
          ..strokeJoin = StrokeJoin.round,
      );
    }
    for (final (x, name) in corners) {
      final text = TextPainter(
        text: TextSpan(text: name.replaceFirst('Corner ', ''), style: label),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(x * size.width - text.width / 2, size.height - text.height - 2),
      );
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) =>
      !identical(old.lines, lines) || !identical(old.corners, corners);
}
