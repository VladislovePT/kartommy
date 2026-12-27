import 'dart:convert';
import 'dart:typed_data';

import '../core/sample.dart';

/// One reading as it is sent to those who watch: 22 bytes instead of the 88
/// that the RaceBox sends.
class LivePoint {
  const LivePoint({
    required this.timeUs,
    required this.latitude,
    required this.longitude,
    required this.speed,
    required this.heading,
    this.delta,
  });

  factory LivePoint.of(Sample s, double? delta) => LivePoint(
    timeUs: s.timeUs,
    latitude: s.latitude,
    longitude: s.longitude,
    speed: s.speed,
    heading: s.heading,
    delta: delta,
  );

  /// UTC, from the GPS clock.
  final int timeUs;
  final double latitude, longitude, speed, heading;

  /// Seconds behind the lap that the driver compares with.
  final double? delta;

  Sample toSample() => Sample(
    timeUs: timeUs,
    latitude: latitude,
    longitude: longitude,
    speed: speed,
    heading: heading,
  );

  static const _size = 22;
  static const _noDelta = 0x7FFF;

  static String encode(List<LivePoint> points) {
    final d = ByteData(points.length * _size);
    const le = Endian.little;
    for (final (i, p) in points.indexed) {
      final at = i * _size;
      final delta = p.delta;
      d
        ..setInt64(at, p.timeUs, le)
        ..setInt32(at + 8, (p.latitude * 1e7).round(), le)
        ..setInt32(at + 12, (p.longitude * 1e7).round(), le)
        ..setUint16(at + 16, (p.speed * 100).round().clamp(0, 0xFFFF), le)
        ..setUint16(at + 18, (p.heading % 360 * 100).round(), le)
        ..setInt16(
          at + 20,
          delta == null
              ? _noDelta
              : (delta * 100).round().clamp(-0x7FFF, _noDelta - 1),
          le,
        );
    }
    return base64Encode(d.buffer.asUint8List());
  }

  static List<LivePoint> decode(String text) {
    final d = ByteData.sublistView(base64Decode(text));
    const le = Endian.little;
    return [
      for (var at = 0; at + _size <= d.lengthInBytes; at += _size)
        LivePoint(
          timeUs: d.getInt64(at, le),
          latitude: d.getInt32(at + 8, le) / 1e7,
          longitude: d.getInt32(at + 12, le) / 1e7,
          speed: d.getUint16(at + 16, le) / 100,
          heading: d.getUint16(at + 18, le) / 100,
          delta: switch (d.getInt16(at + 20, le)) {
            _noDelta => null,
            final delta => delta / 100,
          },
        ),
    ];
  }
}
