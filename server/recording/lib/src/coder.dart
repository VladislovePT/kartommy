import 'dart:typed_data';

/// The entropy coder. It guesses every bit from the ones before it, and a bit
/// that was guessed well takes far less than a bit of room. Packing and unpacking
/// run the same code, so both make the same guesses. All of it is in whole
/// numbers: rounding must be the same on every phone and on the server.
abstract class BitCoder {
  /// Codes one bit. [p] is the chance of a 1, out of 65536.
  int code(int bit, int p);

  /// Codes the lowest [count] bits of [value] without guessing.
  int plain(int value, int count) {
    var out = 0;
    for (var i = count - 1; i >= 0; i--) {
      out = out << 1 | code(value >> i & 1, 32768);
    }
    return out;
  }
}

class BitWriter extends BitCoder {
  final _out = BytesBuilder();
  int _low = 0, _high = 0xFFFFFFFF;

  @override
  int code(int bit, int p) {
    final middle = _low + ((_high - _low) * p >> 16);
    if (bit == 1) {
      _high = middle;
    } else {
      _low = middle + 1;
    }
    while ((_low ^ _high) & 0xFF000000 == 0) {
      _out.addByte(_high >> 24);
      _low = _low << 8 & 0xFFFFFFFF;
      _high = _high << 8 & 0xFFFFFFFF | 0xFF;
    }
    return bit;
  }

  Uint8List finish() {
    for (var i = 24; i >= 0; i -= 8) {
      _out.addByte(_low >> i & 0xFF);
    }
    return _out.takeBytes();
  }
}

class BitReader extends BitCoder {
  BitReader(this._bytes) {
    for (var i = 0; i < 4; i++) {
      _value = _value << 8 | _next();
    }
  }

  final Uint8List _bytes;
  int _at = 0, _value = 0, _low = 0, _high = 0xFFFFFFFF;

  int _next() {
    // The end of a good block takes no more than the bytes that are there.
    if (_at >= _bytes.length) throw const FormatException('Cut off');
    return _bytes[_at++];
  }

  @override
  int code(int bit, int p) {
    final middle = _low + ((_high - _low) * p >> 16);
    final out = _value <= middle ? 1 : 0;
    if (out == 1) {
      _high = middle;
    } else {
      _low = middle + 1;
    }
    while ((_low ^ _high) & 0xFF000000 == 0) {
      _low = _low << 8 & 0xFFFFFFFF;
      _high = _high << 8 & 0xFFFFFFFF | 0xFF;
      _value = _value << 8 & 0xFFFFFFFF | _next();
    }
    return out;
  }
}

/// One guess that learns: the chance of a 1 in a certain situation.
class Chances {
  Chances(int size)
    : _p = Uint16List(size)..fillRange(0, size, 32768),
      _seen = Uint8List(size);

  final Uint16List _p;
  final Uint8List _seen;

  int operator [](int i) => _p[i];

  /// Learns fast at first and then slower.
  void learn(int i, int bit) {
    final n = _seen[i];
    if (n < _limit) _seen[i] = n + 1;
    final p = _p[i];
    _p[i] = (p + ((bit << 16) - bit - p) * _rate[n] ~/ 65536).clamp(24, 65511);
  }

  static const _limit = 160;
  static final _rate = Uint16List.fromList([
    for (var n = 0; n <= _limit; n++) 65536 * 2 ~/ (2 * n + 3),
  ]);
}

/// Weighs several guesses about the same bit against each other, and learns
/// which of them to trust.
class Mixer {
  Mixer(this.inputs, int sets)
    : _weights = Int32List(inputs * sets)
        ..fillRange(0, inputs * sets, 65536 * 5 ~/ (4 * inputs)),
      _stretched = Int32List(inputs);

  final int inputs;
  final Int32List _weights, _stretched;
  int _set = 0, _p = 0;

  void add(int input, int p) => _stretched[input] = _stretch[p >> 4];

  int mix(int set) {
    _set = set * inputs;
    var sum = 0;
    for (var i = 0; i < inputs; i++) {
      sum += _weights[_set + i] * _stretched[i];
    }
    return _p = _squash(sum >> 16);
  }

  void learn(int bit) {
    final error = (bit << 16) - bit - _p;
    for (var i = 0; i < inputs; i++) {
      final at = _set + i;
      _weights[at] = (_weights[at] + (_stretched[i] * error >> 14)).clamp(
        -(1 << 20),
        1 << 20,
      );
    }
  }

  /// 65536 / (1 + e^(-x / 256)), from a table.
  static int _squash(int x) {
    if (x >= 2047) return 65500;
    if (x <= -2047) return 36;
    final at = x + 2048 >> 7, part = x + 2048 & 127;
    return ((_curve[at] * (128 - part) + _curve[at + 1] * part) >> 7).clamp(
      36,
      65500,
    );
  }

  static const _curve = [
    22, 36, 60, 98, 162, 267, 439, 720, 1179, 1921, 3108, 4971, 7812, 11972, //
    17625, 24743, 32768, 40793, 47911, 53564, 57724, 60565, 62428, 63615, //
    64357, 64816, 65097, 65269, 65374, 65438, 65476, 65500, 65514,
  ];

  /// The other way round, for chances out of 4096.
  static final _stretch = () {
    final table = Int16List(4096);
    var next = 0;
    for (var x = -2047; x <= 2047; x++) {
      final p = _squash(x) >> 4;
      while (next <= p) {
        table[next++] = x;
      }
    }
    while (next < 4096) {
      table[next++] = 2047;
    }
    return table;
  }();
}

/// Codes one kind of number that is mostly small, such as how far off a
/// prediction was. It goes by how large the last ones were.
class NumberCoder {
  static const _sizes = 40, _levels = 48;

  // How many bits the number has, step by step through a tree.
  final _byFast = Chances(_levels * 64),
      _bySlow = Chances(_levels * 64),
      _byLast = Chances(_sizes * 64);
  // Its highest bits.
  final _top = Chances(_sizes * 16), _topBySlow = Chances(_sizes * 16 * 4);
  final _sign = Chances(9);
  final _sizeMixer = Mixer(3, 64), _topMixer = Mixer(2, _sizes);

  int _fast = 0, _slow = 0, _last = 0, _signs = 0;

  /// The average size in steps of about a fifth.
  static int _level(int average) {
    if (average < 4) return average;
    final bits = average.bitLength;
    final level = (bits - 2) * 4 + (average >> bits - 3 & 3);
    return level < _levels ? level : _levels - 1;
  }

  int code(BitCoder coder, int value) {
    final size = value.abs().bitLength;
    final fast = _level(_fast) * 64, slow = _level(_slow) * 64;
    final last = _last * 64;
    var node = 1;
    for (var i = 5; i >= 0; i--) {
      final a = fast + node, b = slow + node, c = last + node;
      _sizeMixer
        ..add(0, _byFast[a])
        ..add(1, _bySlow[b])
        ..add(2, _byLast[c]);
      final bit = coder.code(size >> i & 1, _sizeMixer.mix(node));
      _sizeMixer.learn(bit);
      _byFast.learn(a, bit);
      _bySlow.learn(b, bit);
      _byLast.learn(c, bit);
      node = node << 1 | bit;
    }
    final bits = node - 64;
    if (bits >= _sizes) throw const FormatException('Damaged');
    var out = 0;
    if (bits > 0) {
      out = 1;
      final wide = value.abs();
      var left = bits - 1;
      for (var i = 0; i < 3 && left > 0; i++) {
        left--;
        final a = bits * 16 + out, b = (bits * 4 + (slow >> 6 & 3)) * 16 + out;
        _topMixer
          ..add(0, _top[a])
          ..add(1, _topBySlow[b]);
        final bit = coder.code(wide >> left & 1, _topMixer.mix(bits));
        _topMixer.learn(bit);
        _top.learn(a, bit);
        _topBySlow.learn(b, bit);
        out = out << 1 | bit;
      }
      while (left > 0) {
        final n = left > 15 ? 15 : left;
        left -= n;
        out = out << n | coder.plain(wide >> left, n);
      }
      final minus = coder.code(value < 0 ? 1 : 0, _sign[_signs]);
      _sign.learn(_signs, minus);
      _signs = _signs % 3 * 3 + 1 + minus;
      if (minus == 1) out = -out;
    } else {
      _signs = _signs % 3 * 3;
    }
    _last = bits;
    final large = out.abs() << 4;
    _fast += (large - _fast) ~/ 4;
    _slow += (large - _slow) ~/ 24;
    return out;
  }
}

/// Codes a yes or no that is nearly always the same.
class FlagCoder {
  final _chance = Chances(8);
  int _before = 0;

  bool code(BitCoder coder, bool value) {
    final bit = coder.code(value ? 1 : 0, _chance[_before]);
    _chance.learn(_before, bit);
    _before = (_before << 1 | bit) & 7;
    return bit == 1;
  }
}

/// Guesses the next number from what is known so far, and learns from how far
/// off it was.
class Predictor {
  Predictor(this.size, {int first = 0, this.speed = 8})
    : _weights = Int32List(size)..[0] = first,
      inputs = Int64List(size);

  final int size, speed;
  final Int32List _weights;

  /// Filled in by the caller. Limited, so that nothing overflows.
  final Int64List inputs;
  static const one = 65536;
  static const _most = 1 << 20;

  int predict() {
    var sum = 0;
    for (var i = 0; i < size; i++) {
      if (inputs[i] > _most || inputs[i] < -_most) {
        inputs[i] = inputs[i] > 0 ? _most : -_most;
      }
      sum += _weights[i] * inputs[i];
    }
    return sum + 32768 >> 16;
  }

  /// [error] is the number minus the prediction.
  void learn(int error) {
    var energy = 16;
    for (var i = 0; i < size; i++) {
      energy += inputs[i] * inputs[i];
    }
    final e = error.clamp(-_most, _most);
    // Keeps the weight change within 63 bits.
    final step = (e << 24) ~/ energy;
    for (var i = 0; i < size; i++) {
      _weights[i] = (_weights[i] + (step * inputs[i] >> speed + 8)).clamp(
        -8 * one,
        8 * one,
      );
    }
  }

  /// Moves the inputs from [from] on by one, for a history.
  void push(int from, int to, int value) {
    for (var i = to - 1; i > from; i--) {
      inputs[i] = inputs[i - 1];
    }
    inputs[from] = value;
  }
}
