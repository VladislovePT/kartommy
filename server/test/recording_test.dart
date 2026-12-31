import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:kartommy_recording/recording.dart';
import 'package:test/test.dart';

import 'recordings.dart';

void main() {
  /// Packs and unpacks it, and returns how small it was.
  int check(Uint8List recording) {
    final packed = pack(recording);
    expect(isPacked(packed), isTrue);
    expect(unpackedLength(packed), recording.length);
    expect(unpack(packed), recording);
    expect(tryPack(recording), packed);
    return packed.length;
  }

  test('a drive comes back the same and is much smaller', () {
    final recording = drive(10000);
    final size = check(recording);
    expect(size, lessThan(recording.length ~/ 4));
    expect(size, lessThan(gzip.encode(recording).length ~/ 2));
  });

  test('whatever is in it comes back the same', () {
    final random = Random(7);
    Uint8List noise(int n) =>
        Uint8List.fromList([for (var i = 0; i < n; i++) random.nextInt(256)]);
    check(Uint8List(0));
    check(noise(1));
    check(noise(5000));
    check(Uint8List(200000));
    // Readings with anything at all in them, such as impossible dates.
    final wild = BytesBuilder();
    for (var i = 0; i < 2000; i++) {
      wild.add(frame(noise(80)));
    }
    check(wild.takeBytes());
    // Only the extremes.
    for (var i = 0; i < 2000; i++) {
      wild.add(
        frame([
          for (var k = 0; k < 20; k++)
            ...const [
              [0, 0, 0, 0],
              [255, 255, 255, 255],
              [0, 0, 0, 128],
              [255, 255, 255, 127],
            ][random.nextInt(4)],
        ]),
      );
    }
    check(wild.takeBytes());
    // A real drive with gaps, other messages, half ones and damage.
    final good = drive(3000);
    for (var i = 0; i < 3000; i++) {
      final reading = good.sublist(i * 88, i * 88 + 88);
      switch (random.nextInt(60)) {
        case 0:
          wild.add(reading.sublist(0, random.nextInt(88)));
        case 1:
          wild.add(reading..[random.nextInt(88)] ^= 1 << random.nextInt(8));
        case 2:
          wild.add(frame(noise(random.nextInt(300)), id: 0x21));
        case 3:
          i += random.nextInt(200);
        default:
          wild.add(reading);
      }
    }
    check(wild.takeBytes());
  });

  test('numbers with fewer digits take less', () {
    final fine = drive(3000), coarse = BytesBuilder();
    for (var i = 0; i < fine.length; i += 88) {
      final payload = fine.sublist(i + 6, i + 86);
      final d = ByteData.sublistView(payload);
      d.setInt32(36, d.getInt32(36, Endian.little) ~/ 10 * 10, Endian.little);
      coarse.add(frame(payload));
    }
    expect(check(coarse.takeBytes()), lessThan(check(fine)));
  });

  test('a part can be read on its own', () {
    final recording = drive(20000), packed = pack(recording);
    for (final (from, to) in [
      (0, 1),
      (88 * 8000, 88 * 9500),
      (88 * 8192, 88 * 8193),
      (5, recording.length),
      (recording.length - 3, recording.length),
      (7, 7),
    ]) {
      expect(
        unpack(packed, from, to),
        Uint8List.sublistView(recording, from, to),
      );
    }
    expect(() => unpack(packed, 0, recording.length + 1), throwsRangeError);
  });

  test('damage is noticed', () {
    final packed = pack(drive(500)), random = Random(3);
    for (var i = 0; i < 300; i++) {
      final bad = Uint8List.fromList(packed)
        ..[4 + random.nextInt(packed.length - 4)] ^= 1 << random.nextInt(8);
      expect(() => unpack(bad), throwsFormatException);
    }
    for (final length in [0, 3, 7, 8, 15, 20, packed.length - 1]) {
      expect(() => unpack(packed.sublist(0, length)), throwsFormatException);
    }
  });

  test('the format stays the same, because the server is full of it', () {
    // When this fails, phones and servers of different versions no longer
    // understand each other: raise the version and keep reading the old one.
    final packed = pack(drive(2000));
    expect((packed.length, _sum(packed)), (25122, 3173976062));
  });
}

int _sum(Uint8List bytes) =>
    bytes.fold(17, (sum, b) => (sum * 31 + b) & 0xFFFFFFFF);
