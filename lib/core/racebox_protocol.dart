import 'dart:typed_data';

import 'sample.dart';

/// RaceBox Mini / Mini S / Micro protocol (official documentation, revision 9).
///
/// Frames are UBX style: B5 62, class, id, little-endian length, payload and a
/// two-byte Fletcher checksum over everything between the sync and checksum.
abstract final class RaceBoxProtocol {
  static const serviceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const rxUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const txUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';
  static const maxPayload = 504;
  static const dataMessageLength = 80;

  static Uint8List frame(int cls, int id, List<int> payload) {
    final out = Uint8List(payload.length + 8);
    out[0] = 0xB5;
    out[1] = 0x62;
    out[2] = cls;
    out[3] = id;
    out[4] = payload.length & 0xFF;
    out[5] = payload.length >> 8;
    out.setAll(6, payload);
    final (a, b) = _checksum(out, 2, out.length - 2);
    out[out.length - 2] = a;
    out[out.length - 1] = b;
    return out;
  }

  static (int, int) _checksum(List<int> bytes, int start, int end) {
    var a = 0, b = 0;
    for (var i = start; i < end; i++) {
      a = (a + bytes[i]) & 0xFF;
      b = (b + a) & 0xFF;
    }
    return (a, b);
  }
}

class RaceBoxMessage {
  const RaceBoxMessage(this.cls, this.id, this.payload);

  final int cls;
  final int id;
  final Uint8List payload;

  bool get isLiveData =>
      cls == 0xFF &&
      id == 0x01 &&
      payload.length == RaceBoxProtocol.dataMessageLength;

  Uint8List toFrame() => RaceBoxProtocol.frame(cls, id, payload);
}

/// Reassembles messages from Bluetooth notifications, which can split a message
/// or carry several. Damaged data is skipped up to the next valid message.
class RaceBoxParser {
  Uint8List _buffer = Uint8List(0);

  /// Number of messages dropped because of a bad checksum or length.
  int corrupt = 0;

  void reset() => _buffer = Uint8List(0);

  List<RaceBoxMessage> add(List<int> chunk) {
    final data = Uint8List(_buffer.length + chunk.length)
      ..setAll(0, _buffer)
      ..setAll(_buffer.length, chunk);
    final messages = <RaceBoxMessage>[];
    var i = 0;
    while (i < data.length) {
      if (data[i] != 0xB5) {
        i++;
        continue;
      }
      if (i + 1 < data.length && data[i + 1] != 0x62) {
        i++;
        continue;
      }
      if (i + 6 > data.length) break;
      final length = data[i + 4] | (data[i + 5] << 8);
      if (length > RaceBoxProtocol.maxPayload) {
        corrupt++;
        i++;
        continue;
      }
      final end = i + 8 + length;
      if (end > data.length) break;
      final (a, b) = RaceBoxProtocol._checksum(data, i + 2, end - 2);
      if (a != data[end - 2] || b != data[end - 1]) {
        corrupt++;
        i++;
        continue;
      }
      messages.add(
        RaceBoxMessage(
          data[i + 2],
          data[i + 3],
          Uint8List.sublistView(data, i + 6, end - 2),
        ),
      );
      i = end;
    }
    _buffer = Uint8List.fromList(Uint8List.sublistView(data, i));
    return messages;
  }
}

/// Decodes the payload of a live data message (FF 01).
Sample decodeLiveData(Uint8List payload) {
  if (payload.length != RaceBoxProtocol.dataMessageLength) {
    throw ArgumentError('Expected 80 bytes, got ${payload.length}');
  }
  final d = ByteData.sublistView(payload);
  const le = Endian.little;
  final time = DateTime.utc(
    d.getUint16(4, le),
    payload[6],
    payload[7],
    payload[8],
    payload[9],
    payload[10],
  ).microsecondsSinceEpoch;
  final validity = payload[11];
  return Sample(
    // The nanosecond field is signed and corrects the whole second.
    timeUs: time + (d.getInt32(16, le) / 1000).round(),
    // Date valid, time valid and UTC fully resolved. Before that the clock can
    // still jump, which would corrupt a lap time.
    timeValid: validity & 0x07 == 0x07,
    positionValid:
        payload[20] == 3 && payload[21] & 1 == 1 && payload[66] & 1 == 0,
    satellites: payload[23],
    longitude: d.getInt32(24, le) / 1e7,
    latitude: d.getInt32(28, le) / 1e7,
    altitude: d.getInt32(36, le) / 1000,
    horizontalAccuracy: d.getUint32(40, le) / 1000,
    speed: d.getInt32(48, le) / 1000,
    heading: d.getInt32(52, le) / 1e5,
    charging: payload[67] & 0x80 != 0,
    battery: payload[67] & 0x7F,
    gX: d.getInt16(68, le) / 1000,
    gY: d.getInt16(70, le) / 1000,
    gZ: d.getInt16(72, le) / 1000,
    rotX: d.getInt16(74, le) / 100,
    rotY: d.getInt16(76, le) / 100,
    rotZ: d.getInt16(78, le) / 100,
  );
}

/// Inverse of [decodeLiveData], used by the simulated kart.
Uint8List encodeLiveData(Sample s) {
  final payload = Uint8List(RaceBoxProtocol.dataMessageLength);
  final d = ByteData.sublistView(payload);
  const le = Endian.little;
  final t = DateTime.fromMicrosecondsSinceEpoch(s.timeUs, isUtc: true);
  d.setUint16(4, t.year, le);
  payload.setAll(6, [t.month, t.day, t.hour, t.minute, t.second]);
  payload[11] = s.timeValid ? 0x07 : 0;
  d.setInt32(16, (t.millisecond * 1000 + t.microsecond) * 1000, le);
  payload[20] = s.positionValid ? 3 : 0;
  payload[21] = s.positionValid ? 1 : 0;
  payload[23] = s.satellites;
  d.setInt32(24, (s.longitude * 1e7).round(), le);
  d.setInt32(28, (s.latitude * 1e7).round(), le);
  d.setInt32(36, (s.altitude * 1000).round(), le);
  d.setUint32(40, (s.horizontalAccuracy * 1000).round(), le);
  d.setInt32(48, (s.speed * 1000).round(), le);
  d.setInt32(52, (s.heading * 1e5).round(), le);
  payload[66] = s.positionValid ? 0 : 1;
  payload[67] = (s.battery & 0x7F) | (s.charging ? 0x80 : 0);
  d.setInt16(68, (s.gX * 1000).round(), le);
  d.setInt16(70, (s.gY * 1000).round(), le);
  d.setInt16(72, (s.gZ * 1000).round(), le);
  d.setInt16(74, (s.rotX * 100).round(), le);
  d.setInt16(76, (s.rotY * 100).round(), le);
  d.setInt16(78, (s.rotZ * 100).round(), le);
  return payload;
}
