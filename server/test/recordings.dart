import 'dart:math';
import 'dart:typed_data';

/// A message as the RaceBox sends it.
Uint8List frame(List<int> payload, {int id = 1}) {
  final out = Uint8List(payload.length + 8)
    ..setAll(0, [0xB5, 0x62, 0xFF, id])
    ..[4] = payload.length & 0xFF
    ..[5] = payload.length >> 8
    ..setAll(6, payload);
  var a = 0, b = 0;
  for (var i = 2; i < out.length - 2; i++) {
    a = a + out[i] & 0xFF;
    b = b + a & 0xFF;
  }
  return out
    ..[out.length - 2] = a
    ..[out.length - 1] = b;
}

/// A drive in circles, west to east past north, with shaking sensors.
Uint8List drive(int readings, {int seed = 1}) {
  final random = Random(seed), out = BytesBuilder();
  const le = Endian.little, second = 1000000000;
  // Just before midnight at the end of a year.
  var time = DateTime.utc(2026, 12, 31, 23, 59, 30).microsecondsSinceEpoch;
  var latitude = 39.664, longitude = -8.849;
  for (var i = 0; i < readings; i++) {
    final heading = (i * 0.8) % 360, speed = 15 + 5 * sin(i / 90);
    latitude += speed * cos(heading * pi / 180) * 0.04 / 111320;
    longitude +=
        speed * sin(heading * pi / 180) * 0.04 / 111320 / cos(latitude / 57.3);
    final payload = Uint8List(80), d = ByteData.sublistView(payload);
    final t = DateTime.fromMicrosecondsSinceEpoch(time, isUtc: true);
    d
      ..setUint32(0, 345000000 + i * 40, le)
      ..setUint16(4, t.year, le);
    payload.setAll(6, [t.month, t.day, t.hour, t.minute, t.second, 7]);
    // Sometimes a little before the full second.
    final nanos = t.microsecondsSinceEpoch % 1000000 * 1000;
    d
      ..setUint32(12, 25, le)
      ..setInt32(16, (nanos + random.nextInt(400) - 200) % second, le);
    payload
      ..[20] = 3
      ..[21] = 1
      ..[23] = 14
      ..[67] = 80;
    int noise(int n) => random.nextInt(2 * n + 1) - n;
    d
      ..setInt32(24, (longitude * 1e7).round(), le)
      ..setInt32(28, (latitude * 1e7).round(), le)
      ..setInt32(32, 180000 + noise(20), le)
      ..setInt32(36, 126000 + noise(20), le)
      ..setUint32(40, 350 + noise(5), le)
      ..setUint32(44, 500 + noise(5), le)
      ..setInt32(48, (speed * 1000).round() + noise(20), le)
      ..setInt32(52, (heading * 1e5).round(), le);
    for (var k = 68; k < 80; k += 2) {
      d.setInt16(k, noise(300), le);
    }
    out.add(frame(payload));
    time += 40000;
  }
  return out.takeBytes();
}
