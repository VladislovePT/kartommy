import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

/// Makes a small square of a picture for a profile. It is drawn anew, so that
/// nothing else in the file, such as where it was taken, leaves the phone.
Future<Uint8List> makeFace(Uint8List picture, {int size = 480}) async {
  final codec = await ui.instantiateImageCodec(picture);
  final ui.Image image;
  try {
    image = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  final side = min(image.width, image.height).toDouble();
  final recorder = ui.PictureRecorder();
  final to = ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
  ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFF171B21), ui.BlendMode.src)
    ..drawImageRect(
      image,
      // In an upright picture the face is mostly above the middle.
      ui.Rect.fromLTWH(
        (image.width - side) / 2,
        (image.height - side) / 4,
        side,
        side,
      ),
      to,
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  final drawing = recorder.endRecording();
  final small = await drawing.toImage(size, size);
  drawing.dispose();
  image.dispose();
  final pixels = (await small.toByteData())!.buffer;
  small.dispose();
  return _encode(pixels, size);
}

Future<Uint8List> _encode(ByteBuffer pixels, int size) => Isolate.run(
  () => img.encodeJpg(
    img.Image.fromBytes(
      width: size,
      height: size,
      bytes: pixels,
      numChannels: 4,
    ),
    quality: 85,
  ),
);
