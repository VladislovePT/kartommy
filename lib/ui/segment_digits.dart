import 'package:material_ui/material_ui.dart';

/// Text like on an old LCD, with the segments that are off just visible. Knows
/// what a time or a delta needs, and leaves out anything else.
class SegmentDigits extends StatelessWidget {
  const SegmentDigits(this.text, {super.key, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    label: text,
    child: CustomPaint(
      size: Size([for (final c in text.split('')) _width(c)].fold(0, _add), 86),
      painter: _SegmentPainter(text, color),
    ),
  );

  static double _add(double a, double b) => a + b;

  static double _width(String c) => switch (c) {
    '.' => 16,
    ':' => 22,
    '−' || '+' || '–' => 44,
    _ => 58,
  };
}

class _SegmentPainter extends CustomPainter {
  const _SegmentPainter(this.text, this.color);

  final String text;
  final Color color;

  /// The lit segments: a on top, then clockwise to f, and g in the middle.
  static const _lit = {
    '0': 'abcdef',
    '1': 'bc',
    '2': 'abged',
    '3': 'abgcd',
    '4': 'fgbc',
    '5': 'afgcd',
    '6': 'afgedc',
    '7': 'abc',
    '8': 'abcdefg',
    '9': 'abcdfg',
    'R': 'eg',
    'E': 'adefg',
    'C': 'adef',
  };

  static const _thick = 11.0;

  /// A bar with pointed ends.
  static Path _bar(Offset from, Offset to) {
    const half = _thick / 2, gap = 1.2;
    return from.dy == to.dy
        ? (Path()..addPolygon([
            Offset(from.dx + gap, from.dy),
            Offset(from.dx + half + gap, from.dy - half),
            Offset(to.dx - half - gap, to.dy - half),
            Offset(to.dx - gap, to.dy),
            Offset(to.dx - half - gap, to.dy + half),
            Offset(from.dx + half + gap, from.dy + half),
          ], true))
        : (Path()..addPolygon([
            Offset(from.dx, from.dy + gap),
            Offset(from.dx + half, from.dy + half + gap),
            Offset(to.dx + half, to.dy - half - gap),
            Offset(to.dx, to.dy - gap),
            Offset(to.dx - half, to.dy - half - gap),
            Offset(from.dx - half, from.dy + half + gap),
          ], true));
  }

  static final _segments = () {
    const left = 7.0, right = 47.0, top = 6.0, middle = 43.0, bottom = 80.0;
    const a = Offset(left, top), b = Offset(right, top);
    const c = Offset(left, middle), d = Offset(right, middle);
    const e = Offset(left, bottom), f = Offset(right, bottom);
    return {
      'a': _bar(a, b),
      'b': _bar(b, d),
      'c': _bar(d, f),
      'd': _bar(e, f),
      'e': _bar(c, e),
      'f': _bar(a, c),
      'g': _bar(c, d),
    };
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final on = Paint()..color = color;
    final off = Paint()..color = color.withValues(alpha: 0.07);
    canvas
      ..save()
      // Leaning a little, like the real ones.
      ..translate(5, 0)
      ..skew(-0.07, 0)
      ..translate(3, 0);
    for (final c in text.split('')) {
      switch (c) {
        case '.':
          canvas.drawRect(const Rect.fromLTWH(1, 75, 11, 11), on);
        case ':':
          canvas
            ..drawRect(const Rect.fromLTWH(4, 22, 11, 11), on)
            ..drawRect(const Rect.fromLTWH(4, 54, 11, 11), on);
        case '−' || '+' || '–':
          canvas.drawRect(const Rect.fromLTWH(3, 37.5, 34, _thick), on);
          if (c == '+') {
            canvas
              ..drawRect(const Rect.fromLTWH(14.5, 26, _thick, 12), on)
              ..drawRect(const Rect.fromLTWH(14.5, 48, _thick, 12), on);
          }
        default:
          final lit = _lit[c] ?? '';
          for (final MapEntry(key: name, value: path) in _segments.entries) {
            canvas.drawPath(path, lit.contains(name) ? on : off);
          }
      }
      canvas.translate(SegmentDigits._width(c), 0);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SegmentPainter old) =>
      old.text != text || old.color != color;
}

/// Rising blocks that fill with speed, as on the digital dashboards of the
/// eighties. Every block is five km/h.
class SpeedStairs extends StatelessWidget {
  const SpeedStairs({
    super.key,
    required this.kmh,
    required this.top,
    required this.color,
  });

  final double kmh;

  /// Where the scale ends.
  final int top;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _StairsPainter((kmh / 5).round(), top ~/ 5, color),
  );
}

class _StairsPainter extends CustomPainter {
  const _StairsPainter(this.lit, this.count, this.color);

  final int lit, count;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 4.0;
    final width = (size.width + gap) / count - gap;
    for (var i = 0; i < count; i++) {
      final part = i / (count - 1);
      final height = size.height * (0.3 + 0.7 * part * part);
      canvas.drawRect(
        Rect.fromLTWH(i * (width + gap), size.height - height, width, height),
        Paint()..color = color.withValues(alpha: i < lit ? 1 : 0.1),
      );
    }
  }

  @override
  bool shouldRepaint(_StairsPainter old) =>
      old.lit != lit || old.count != count || old.color != color;
}
