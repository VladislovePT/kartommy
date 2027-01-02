import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../data/face.dart';
import 'pages.dart';
import 'theme.dart';

/// Lets the user move and zoom a picture below a circle. Gives back the square
/// around that circle, in pixels of the picture.
class CropScreen extends StatefulWidget {
  const CropScreen(this.image, {super.key});

  final ui.Image image;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  static const _maxZoom = 5.0;

  /// Its own, because the page still slides out when the caller is done.
  late final ui.Image _image;
  late final double _shortest;
  late Rect _part;

  /// How wide the part was when the gesture began.
  double _sideBefore = 0;

  @override
  void initState() {
    super.initState();
    _image = widget.image.clone();
    _shortest = min(_image.width, _image.height).toDouble();
    _part = guessFace(_image);
  }

  @override
  void dispose() {
    _image.dispose();
    super.dispose();
  }

  double get _zoom => _shortest / _part.width;

  /// Takes a square of the picture, and keeps it inside.
  void _take(Offset topLeft, double side) => setState(() {
    _part = Rect.fromLTWH(
      topLeft.dx.clamp(0, _image.width - side),
      topLeft.dy.clamp(0, _image.height - side),
      side,
      side,
    );
  });

  double _sideFor(double side) => side.clamp(_shortest / _maxZoom, _shortest);

  void _zoomTo(double zoom) {
    final side = _sideFor(_shortest / zoom);
    _take(_part.center - Offset(side / 2, side / 2), side);
  }

  void _move(ScaleUpdateDetails d, Rect circle) {
    final side = _sideFor(_sideBefore / d.scale);
    // What was below the fingers stays there.
    final before = d.localFocalPoint - d.focalPointDelta - circle.topLeft;
    final below = _part.topLeft + before * (_part.width / circle.width);
    final now = d.localFocalPoint - circle.topLeft;
    _take(below - now * (side / circle.width), side);
  }

  @override
  Widget build(BuildContext context) {
    final sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
    final picture = LayoutBuilder(
      builder: (context, room) {
        final circle = Rect.fromCenter(
          center: room.biggest.center(Offset.zero),
          width: max(1, room.biggest.shortestSide - 32),
          height: max(1, room.biggest.shortestSide - 32),
        );
        return Semantics(
          label: 'Your picture. The circle shows what others see.',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (_) => _sideBefore = _part.width,
            onScaleUpdate: (d) => _move(d, circle),
            child: CustomPaint(
              size: room.biggest,
              painter: _CropPainter(_image, _part, circle),
            ),
          ),
        );
      },
    );
    final controls = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Drag to move, pinch to zoom.', style: Kt.label),
          Row(
            children: [
              const Icon(Icons.photo_outlined, size: 18, color: Kt.muted),
              Expanded(
                child: Slider(
                  value: _zoom.clamp(1, _maxZoom),
                  min: 1,
                  max: _maxZoom,
                  semanticFormatterCallback: (v) =>
                      'Zoom ${v.toStringAsFixed(1)}',
                  onChanged: _zoomTo,
                ),
              ),
              const Icon(Icons.photo_outlined, size: 28, color: Kt.muted),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, _part),
              child: const Text('Use picture'),
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: const TopBar(title: 'Crop picture'),
      body: SafeArea(
        top: false,
        child: Flex(
          direction: sideways ? Axis.horizontal : Axis.vertical,
          children: [
            Expanded(child: picture),
            if (sideways) SizedBox(width: 300, child: controls) else controls,
          ],
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.image, this.part, this.circle);

  final ui.Image image;
  final Rect part, circle;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = circle.width / part.width;
    final room = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(room)
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        (circle.topLeft - part.topLeft * scale) &
            Size(image.width * scale, image.height * scale),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(room)
          ..addOval(circle),
        Paint()..color = const Color(0xB3000000),
      )
      ..drawOval(
        circle,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Kt.text,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.part != part || old.circle != circle || old.image != image;
}
