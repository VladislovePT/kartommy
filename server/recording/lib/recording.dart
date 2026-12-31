/// Makes recordings small for the server, and brings them back exactly as they
/// were. A recording is the messages of the RaceBox one after the other, as the
/// phone saves them.
///
/// A packed one:
///   4 bytes   KTR and the version of this format, 1
///   4 bytes   how long the recording is
///   for each block of up to [_blockReadings] readings:
///     4 bytes   how much of the recording is in it
///     4 bytes   how long the block is, without these 12 bytes
///     4 bytes   the CRC-32 of that part of the recording
///     the block
/// Numbers are little-endian. Blocks can be unpacked without the ones before, so
/// that a lap can be read without the whole session.
///
/// Raise the version for any change that packs differently, and keep reading the
/// old ones: they are on the server.
library;

import 'dart:typed_data';

import 'src/coder.dart';
import 'src/reading.dart';

const _version = 1;
const _header = 8, _blockHeader = 12;
const _blockReadings = 8192;
const _le = Endian.little;

/// How the bytes of a packed recording start. A RaceBox message starts with B5.
bool isPacked(List<int> start) =>
    start.length >= 4 &&
    start[0] == 0x4B &&
    start[1] == 0x54 &&
    start[2] == 0x52 &&
    start[3] == _version;

/// How many bytes of a packed recording [unpackedLength] needs.
const packedStart = _header;

/// How long the recording is once unpacked, from the start of a packed one.
int unpackedLength(Uint8List start) {
  if (!isPacked(start) || start.length < _header) {
    throw const FormatException('Not a packed recording');
  }
  return ByteData.sublistView(start).getUint32(4, _le);
}

/// The recording made small.
Uint8List pack(Uint8List recording) {
  final out = BytesBuilder(copy: false)
    ..add(
      (ByteData(_header)
            ..setUint32(0, 0x52544B | _version << 24, _le)
            ..setUint32(4, recording.length, _le))
          .buffer
          .asUint8List(),
    );
  for (var from = 0; from < recording.length;) {
    final (to, block) = _packBlock(recording, from);
    out
      ..add(
        (ByteData(_blockHeader)
              ..setUint32(0, to - from, _le)
              ..setUint32(4, block.length, _le)
              ..setUint32(8, _crc(recording, from, to), _le))
            .buffer
            .asUint8List(),
      )
      ..add(block);
    from = to;
  }
  return out.takeBytes();
}

/// Like [pack], but null in the event that it would not come back the same.
Uint8List? tryPack(Uint8List recording) {
  final Uint8List packed, again;
  try {
    packed = pack(recording);
    again = unpack(packed);
  } catch (_) {
    return null;
  }
  for (var i = 0; i < recording.length; i++) {
    if (again[i] != recording[i]) return null;
  }
  return packed;
}

/// The recording, or only its bytes [from] up to [to]. Throws a
/// [FormatException] when it is damaged.
Uint8List unpack(Uint8List packed, [int from = 0, int? to]) {
  final length = unpackedLength(packed);
  final end = to ?? length;
  RangeError.checkValidRange(from, end, length);
  final data = ByteData.sublistView(packed);
  final out = BytesBuilder(copy: false);
  var at = _header, done = 0;
  while (at < packed.length && done < end) {
    if (at + _blockHeader > packed.length) break;
    final size = data.getUint32(at, _le), room = data.getUint32(at + 4, _le);
    final start = at + _blockHeader;
    if (size == 0 || size > length - done || start + room > packed.length) {
      break;
    }
    if (done + size > from) {
      final block = _unpackBlock(
        Uint8List.sublistView(packed, start, start + room),
        size,
      );
      if (_crc(block, 0, size) != data.getUint32(at + 8, _le)) break;
      out.add(
        Uint8List.sublistView(
          block,
          from > done ? from - done : 0,
          end < done + size ? end - done : size,
        ),
      );
    }
    done += size;
    at = start + room;
  }
  if (out.length != end - from) throw const FormatException('Damaged');
  return out.takeBytes();
}

const _frame = ReadingCoder.length + 8;

/// Something other than readings is coded in pieces of up to this many bytes.
const _mostOther = 65536;

(int, Uint8List) _packBlock(Uint8List all, int from) {
  final parts = <(bool, Uint8List)>[];
  var at = from;
  while (parts.length < _blockReadings && at < all.length) {
    if (_isReading(all, at)) {
      parts.add((true, Uint8List.sublistView(all, at + 6, at + _frame - 2)));
      at += _frame;
      continue;
    }
    var end = at + 1;
    while (end < all.length && end - at < _mostOther && !_isReading(all, end)) {
      end++;
    }
    parts.add((false, Uint8List.sublistView(all, at, end)));
    at = end;
  }
  final writer = BitWriter();
  final block = _Block(writer, [
    for (final (isReading, bytes) in parts)
      if (isReading) bytes,
  ]);
  for (final (isReading, bytes) in parts) {
    isReading ? block.reading(bytes) : block.other(bytes);
  }
  return (at, writer.finish());
}

Uint8List _unpackBlock(Uint8List packed, int size) {
  final block = _Block(BitReader(packed), const []),
      out = BytesBuilder(copy: false);
  while (out.length < size) {
    out.add(block.next());
  }
  if (out.length != size) throw const FormatException('Damaged');
  return out.takeBytes();
}

/// Whether a whole and undamaged live data message starts at [at].
bool _isReading(Uint8List b, int at) {
  if (at + _frame > b.length ||
      b[at] != 0xB5 ||
      b[at + 1] != 0x62 ||
      b[at + 2] != 0xFF ||
      b[at + 3] != 0x01 ||
      b[at + 4] != ReadingCoder.length ||
      b[at + 5] != 0) {
    return false;
  }
  final (x, y) = _checksum(b, at);
  return b[at + _frame - 2] == x && b[at + _frame - 1] == y;
}

(int, int) _checksum(Uint8List b, int at) {
  var x = 0, y = 0;
  for (var i = at + 2; i < at + _frame - 2; i++) {
    x += b[i];
    y += x;
  }
  return (x & 0xFF, y & 0xFF);
}

class _Block {
  _Block(this._coder, List<Uint8List> readings) {
    _readings.units(_coder, readings);
  }

  final BitCoder _coder;
  final _kind = FlagCoder();
  final _readings = ReadingCoder();
  final _size = NumberCoder();
  late final _bytes = Chances(65536);
  int _byte = 0;

  void reading(Uint8List payload) {
    _kind.code(_coder, true);
    // Never changes it, see [ReadingCoder.code].
    _readings.code(_coder, payload);
  }

  void other(Uint8List bytes) {
    _kind.code(_coder, false);
    _size.code(_coder, bytes.length);
    bytes.forEach(_code);
  }

  Uint8List next() {
    if (!_kind.code(_coder, false)) {
      final size = _size.code(_coder, 0);
      if (size < 1 || size > _mostOther) throw const FormatException('Damaged');
      final out = Uint8List(size);
      for (var i = 0; i < size; i++) {
        out[i] = _code(0);
      }
      return out;
    }
    final out = Uint8List(_frame)
      ..setAll(0, const [0xB5, 0x62, 0xFF, 0x01, ReadingCoder.length, 0]);
    _readings.code(_coder, Uint8List.sublistView(out, 6, _frame - 2));
    final (x, y) = _checksum(out, 0);
    out[_frame - 2] = x;
    out[_frame - 1] = y;
    return out;
  }

  int _code(int byte) {
    var node = 1;
    for (var i = 7; i >= 0; i--) {
      final at = _byte << 8 | node;
      final bit = _coder.code(byte >> i & 1, _bytes[at]);
      _bytes.learn(at, bit);
      node = node << 1 | bit;
    }
    return _byte = node & 0xFF;
  }
}

int _crc(Uint8List bytes, int from, int to) {
  var crc = 0xFFFFFFFF;
  for (var i = from; i < to; i++) {
    crc = _crcTable[(crc ^ bytes[i]) & 0xFF] ^ crc >> 8;
  }
  return crc ^ 0xFFFFFFFF;
}

final _crcTable = Uint32List.fromList([
  for (var n = 0; n < 256; n++)
    Iterable<int>.generate(
      8,
    ).fold(n, (c, _) => c & 1 == 1 ? 0xEDB88320 ^ c >> 1 : c >> 1),
]);
