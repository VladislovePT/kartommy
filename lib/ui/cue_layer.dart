import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/brake_cue.dart';
import '../core/brake_zones.dart';
import 'brake_zones.dart';

/// Shows when to brake over any dashboard: a bar at each side, which can be seen
/// without looking at it. They fill up from below, and at the moment to brake
/// a bar across the top joins them.
class CueLayer extends StatelessWidget {
  const CueLayer(this.app, {super.key, required this.child});

  final AppController app;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      IgnorePointer(
        child: RepaintBoundary(child: CustomPaint(painter: _CuePainter(app))),
      ),
    ],
  );
}

class _CuePainter extends CustomPainter {
  _CuePainter(this.app) : super(repaint: app.latest);

  final AppController app;

  static const _side = 18.0, _top = 18.0;

  @override
  void paint(Canvas canvas, Size size) {
    final Cue? cue = app.receiving ? app.live?.cue?.now : null;
    if (cue == null) return;
    final paint = Paint()..color = cue.kind.color;
    // Black behind it, for the bright dashboards.
    final back = Paint()..color = const Color(0xB3000000);
    final high = size.height * cue.fill.clamp(0.0, 1.0);
    for (final left in [0.0, size.width - _side]) {
      canvas.drawRect(Rect.fromLTWH(left, 0, _side, size.height), back);
      canvas.drawRect(
        Rect.fromLTWH(left, size.height - high, _side, high),
        paint,
      );
    }
    if (cue.fill >= 1 && cue.kind != ZoneKind.release) {
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, _top), paint);
    }
  }

  @override
  bool shouldRepaint(_CuePainter old) => old.app != app;
}
