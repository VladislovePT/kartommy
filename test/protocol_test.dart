import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/core/racebox_protocol.dart';
import 'package:kartommy/core/sample.dart';

/// The example message in RaceBox's protocol documentation.
final example = Uint8List.fromList([
  for (final h
      in ('B5 62 FF 01 50 00 '
              'A0 E7 0C 07 E6 07 01 0A 08 33 08 37 19 00 00 00 2A AD 4D 0E '
              '03 01 EA 0B C6 93 E1 0D 3B 37 6F 19 61 8C 09 00 0F 01 09 00 '
              '9C 03 00 00 2C 07 00 00 23 00 00 00 00 00 00 00 D0 00 00 00 '
              '88 A9 DD 00 2C 01 00 59 FD FF 71 00 CE 03 2F FF 56 00 FC FF '
              '06 DB')
          .split(' '))
    int.parse(h, radix: 16),
]);

void main() {
  test('decodes the documented example', () {
    final messages = RaceBoxParser().add(example);
    expect(messages, hasLength(1));
    expect(messages.single.isLiveData, isTrue);
    final s = decodeLiveData(messages.single.payload);
    expect(
      DateTime.fromMicrosecondsSinceEpoch(s.timeUs, isUtc: true),
      DateTime.utc(2022, 1, 10, 8, 51, 8, 239, 972),
    );
    expect(s.usable, isTrue);
    expect(s.satellites, 11);
    expect(s.longitude, closeTo(23.2887238, 1e-9));
    expect(s.latitude, closeTo(42.6719035, 1e-9));
    expect(s.altitude, 590.095);
    expect(s.horizontalAccuracy, 0.924);
    expect(s.speed, 0.035);
    expect((s.battery, s.charging), (89, false));
    expect((s.gX, s.gY, s.gZ), (-0.003, 0.113, 0.974));
    expect((s.rotX, s.rotY, s.rotZ), (-2.09, 0.86, -0.04));
  });

  test('reassembles messages at every split point', () {
    final two = [...example, ...example];
    for (var cut = 0; cut <= two.length; cut++) {
      final p = RaceBoxParser();
      expect(
        p.add(two.sublist(0, cut)).length + p.add(two.sublist(cut)).length,
        2,
        reason: 'cut at $cut',
      );
      expect(p.corrupt, 0);
    }
  });

  test('skips noise and damaged messages, then recovers', () {
    final bad = Uint8List.fromList(example)..[30] ^= 1;
    final p = RaceBoxParser();
    expect(p.add([0, 0xB5, 1, ...bad, ...example]), hasLength(1));
    expect(p.corrupt, greaterThan(0));
  });

  test('encoding and decoding agree', () {
    const s = Sample(
      timeUs: 1766000000120000,
      latitude: -38.1234567,
      longitude: -9.7654321,
      speed: 21.5,
      heading: 271.25,
      battery: 50,
      charging: true,
      gY: -1.75,
    );
    final r = decodeLiveData(encodeLiveData(s));
    expect(r.timeUs, s.timeUs);
    expect((r.latitude, r.longitude), (s.latitude, s.longitude));
    expect((r.speed, r.heading, r.gY), (21.5, 271.25, -1.75));
    expect((r.battery, r.charging, r.usable), (50, true, true));
  });
}
