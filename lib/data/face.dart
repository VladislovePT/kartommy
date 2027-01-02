import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

/// Reads a picture, the right way up. Dispose of it after use.
Future<ui.Image> readPicture(Uint8List picture) async {
  final codec = await ui.instantiateImageCodec(picture);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// The square of a picture that is probably the face, to start with.
ui.Rect guessFace(ui.Image image) {
  final side = min(image.width, image.height).toDouble();
  return ui.Rect.fromLTWH(
    (image.width - side) / 2,
    // In an upright picture the face is mostly above the middle.
    (image.height - side) / 4,
    side,
    side,
  );
}

/// Makes a small square for a profile from the square [part] of a picture. It
/// is drawn anew, so that nothing else in the file, such as where it was taken,
/// leaves the phone.
Future<Uint8List> makeFace(
  ui.Image image,
  ui.Rect part, {
  int size = 480,
}) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFF171B21), ui.BlendMode.src)
    ..drawImageRect(
      image,
      part,
      ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  final drawing = recorder.endRecording();
  final small = await drawing.toImage(size, size);
  drawing.dispose();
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
