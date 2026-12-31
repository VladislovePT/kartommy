import 'dart:typed_data';

import 'coder.dart';

/// Codes the readings of a RaceBox one after the other. Each number is guessed
/// from the readings before it, and only the difference is kept. Nothing is
/// rounded: the reading comes back exactly as it was, whatever is in it.
///
/// The places of the numbers are from RaceBox's protocol, revision 9.
class ReadingCoder {
  static const length = 80;
  static const _le = Endian.little;

  static const _wide = [12, 16, 24, 28, 32, 36, 40, 44, 48, 52, 56, 60];
  static const _narrow = [68, 70, 72, 74, 76, 78];

  /// What each number is a multiple of, by its place. A number from a file with
  /// fewer digits, such as an import, is always a multiple of ten, for example.
  final _units = Uint32List(length)..fillRange(0, length, 1);

  /// Finds the units in all [readings] to come and passes them on. A reader has
  /// none to give.
  void units(BitCoder coder, List<Uint8List> readings) {
    for (final i in [..._wide, ..._narrow]) {
      var unit = 0;
      for (final reading in readings) {
        final data = ByteData.sublistView(reading);
        unit = unit.gcd(
          i < 68 ? data.getInt32(i, _le).abs() : data.getInt16(i, _le).abs(),
        );
        if (unit == 1) break;
      }
      // Otherwise it would not fit once round.
      if (i == 52) unit = unit.gcd(_round);
      unit = _unitSizes.code(coder, unit < 1 ? 1 : unit);
      if (unit < 1) throw const FormatException('Damaged');
      _units[i] = unit;
    }
  }

  final _unitSizes = NumberCoder();
  static const _most = 1 << 32;

  /// Codes how far the number at [at] is from its [guess], and returns it.
  int _code(BitCoder coder, int at, int value, int guess) {
    final unit = _units[at];
    // A strange reading before this one can lead to any guess.
    guess = guess.clamp(-_most, _most);
    final near = unit == 1 ? guess : (guess + unit ~/ 2) ~/ unit * unit;
    return near + unit * _numbers[at].code(coder, (value - near) ~/ unit);
  }

  Uint8List _was = Uint8List(length);
  late ByteData _before = ByteData.sublistView(_was);

  final _sameClock = FlagCoder(), _sameState = FlagCoder();
  final _numbers = [for (var i = 0; i < length; i++) NumberCoder()];

  static const _clock = [6, 7, 8, 9, 10];

  /// Validity, fix, satellites, battery and so on.
  static const _state = [11, 20, 21, 22, 23, 66, 67];

  /// How accurate the GPS thinks it is.
  static const _accuracy = [12, 40, 44, 56, 60];

  final _accuracies = [for (final _ in _accuracy) Predictor(3, speed: 6)];
  final _speed = Predictor(10, first: Predictor.one, speed: 7);
  final _heading = Predictor(10, first: Predictor.one, speed: 7);
  final _north = Predictor(12, speed: 7), _east = Predictor(12, speed: 7);
  final _height = Predictor(8, first: Predictor.one, speed: 7);
  final _motion = [for (var i = 0; i < 6; i++) Predictor(_motionInputs)];
  static const _history = 16, _motionInputs = _history + 6 + 5 + 3;

  /// Codes [reading] in place: a writer leaves it as it is, a reader fills it.
  void code(BitCoder coder, Uint8List reading) {
    final now = ByteData.sublistView(reading);
    _time(coder, reading, now);
    if (!_sameState.code(coder, _equal(reading, _state))) {
      for (final i in _state) {
        reading[i] = _was[i] + _numbers[i].code(coder, reading[i] - _was[i]);
      }
    } else {
      for (final i in _state) {
        reading[i] = _was[i];
      }
    }
    for (var k = 0; k < _accuracy.length; k++) {
      final i = _accuracy[k], was = _before.getInt32(i, _le);
      final p = _accuracies[k], guess = was + p.predict();
      final value = _code(coder, i, now.getInt32(i, _le), guess);
      now.setInt32(i, value, _le);
      p
        ..learn(value - guess)
        ..push(0, 3, value - was);
    }
    now.setUint16(
      64,
      _before.getUint16(64, _le) +
          _numbers[64].code(
            coder,
            now.getUint16(64, _le) - _before.getUint16(64, _le),
          ),
      _le,
    );
    _drive(coder, now);
    _motions(coder, now);
    _was = Uint8List.fromList(reading);
    _before = ByteData.sublistView(_was);
  }

  bool _equal(Uint8List reading, List<int> places) {
    for (final i in places) {
      if (reading[i] != _was[i]) return false;
    }
    return true;
  }

  /// Milliseconds since the last reading, as far as that makes sense.
  int _step = 40;

  /// Whether the last readings counted the time of the week.
  void _time(BitCoder coder, Uint8List reading, ByteData now) {
    final week = _before.getUint32(0, _le) + _weekStep;
    now.setUint32(
      0,
      week + _numbers[0].code(coder, now.getUint32(0, _le) - week),
      _le,
    );
    _weekStep = now.getUint32(0, _le) - _before.getUint32(0, _le);
    // Files from elsewhere may leave the time of the week out.
    final byWeek = _weekStep > 0 && _weekStep < 3600000;
    final nanos =
        _before.getInt32(16, _le) + (byWeek ? _weekStep : _step) * _ms;
    // The fraction is a little below zero when the clock is just before a full
    // second, so half a millisecond decides.
    final seconds = (nanos + _ms ~/ 2) ~/ _second;
    final guess = seconds == 0 ? _secondsBefore : _secondsBefore + seconds;
    final date = DateTime.fromMillisecondsSinceEpoch(guess * 1000, isUtc: true);
    final wanted = [date.month, date.day, date.hour, date.minute, date.second];
    var same = now.getUint16(4, _le) == date.year;
    for (var k = 0; k < 5; k++) {
      same = same && reading[_clock[k]] == wanted[k];
    }
    if (_sameClock.code(coder, same)) {
      now.setUint16(4, date.year, _le);
      reading.setAll(6, wanted);
      _secondsBefore = guess;
    } else {
      final year = _before.getUint16(4, _le);
      now.setUint16(
        4,
        year + _numbers[4].code(coder, now.getUint16(4, _le) - year),
        _le,
      );
      for (final i in _clock) {
        reading[i] = _was[i] + _numbers[i].code(coder, reading[i] - _was[i]);
      }
      _secondsBefore =
          DateTime.utc(
            now.getUint16(4, _le),
            reading[6],
            reading[7],
            reading[8],
            reading[9],
            reading[10],
          ).millisecondsSinceEpoch ~/
          1000;
    }
    final fraction = nanos - seconds * _second + _drift;
    final exact = _code(coder, 16, now.getInt32(16, _le), fraction);
    now.setInt32(16, exact, _le);
    final off = exact - fraction;
    // The clock of the RaceBox runs a little fast or slow, steadily.
    if (off.abs() < _ms) _drift += off ~/ 8;
    final passed =
        (now.getInt32(16, _le) -
            _before.getInt32(16, _le) +
            seconds * _second) ~/
        _ms;
    _step = byWeek
        ? _weekStep
        : passed > 0 && passed < 3600000
        ? passed
        : 40;
  }

  int _weekStep = 0, _secondsBefore = 0, _drift = 0;
  static const _ms = 1000000, _second = 1000 * _ms;

  static const _round = 36000000;

  /// Speed and direction first, because they tell where the kart is.
  void _drive(BitCoder coder, ByteData now) {
    final speedWas = _before.getInt32(48, _le);
    final speedGuess = speedWas + _speed.predict();
    final speed = _code(coder, 48, now.getInt32(48, _le), speedGuess);
    now.setInt32(48, speed, _le);

    final headingWas = _before.getInt32(52, _le);
    final unit = _units[52];
    final headingGuess = (headingWas + _heading.predict()) ~/ unit * unit;
    var headingOff = now.getInt32(52, _le) - headingGuess;
    // Past north it starts again at zero. A reading that is not a direction
    // at all has to come back too.
    final fits = now.getInt32(52, _le) >= 0 && now.getInt32(52, _le) < _round;
    if (fits) headingOff = _shortWay(headingOff);
    headingOff = _numbers[52].code(coder, headingOff ~/ unit) * unit;
    if (_isDirection.code(coder, fits)) {
      now.setInt32(52, (headingGuess + headingOff) % _round, _le);
    } else {
      now.setInt32(52, headingGuess + headingOff, _le);
    }
    final heading = now.getInt32(52, _le);
    final faster = speed - speedWas, turned = _shortWay(heading - headingWas);
    _speed
      ..learn(speed - speedGuess)
      ..push(0, 10, faster);
    _heading
      ..learn(headingOff)
      ..push(0, 10, turned);

    // From the average speed of both ends. A degree has 111,320 metres.
    final north = speed * _sine(heading + _round ~/ 4) >> _q;
    final east = speed * _sine(heading) >> _q;
    final latitudeWas = _before.getInt32(28, _le);
    if ((latitudeWas - _widthAt).abs() > 100000) {
      _widthAt = latitudeWas;
      final cosine = _sine(latitudeWas ~/ 100 % _round + _round ~/ 4);
      _width = cosine < 1 << _q - 8 ? 1 << _q - 8 : cosine;
    }
    final longitudeWas = _before.getInt32(24, _le);
    final up = _position(
      coder,
      now,
      28,
      _north,
      latitudeWas + _way(north + _northWas),
      [north - _northWas, east - _eastWas],
    );
    final right = _position(
      coder,
      now,
      24,
      _east,
      longitudeWas + (_way(east + _eastWas) << _q) ~/ _width,
      [east - _eastWas, north - _northWas],
    );
    _north.push(0, 8, up);
    _east.push(0, 8, right);
    _northWas = north;
    _eastWas = east;

    final sea = _before.getInt32(36, _le);
    final guess = _height.predict();
    final height = _code(coder, 36, now.getInt32(36, _le), sea + guess);
    now.setInt32(36, height, _le);
    final climbed = height - sea;
    _height
      ..learn(climbed - guess)
      ..push(0, 8, climbed);
    final ellipsoid = _before.getInt32(32, _le) + climbed;
    now.setInt32(32, _code(coder, 32, now.getInt32(32, _le), ellipsoid), _le);
    // What the sensors below should feel from this.
    _pull = (faster * 1000 ~/ _step) * 1000 ~/ 9807;
    _turn = turned ~/ _step;
    _side = (speed * _turn ~/ 5730) * 1000 ~/ 9807;
    _motionFrom = [_pull, _turn, _side, speed ~/ 32, climbed];
  }

  final _isDirection = FlagCoder();
  int _northWas = 0, _eastWas = 0, _widthAt = 1 << 40, _width = 1 << _q;
  int _pull = 0, _turn = 0, _side = 0;
  List<int> _motionFrom = const [0, 0, 0, 0, 0];

  /// Millimetres per second, twice, to a ten millionth of a degree.
  int _way(int twice) => twice * _step * 1000 ~/ (2 * 11132 * 1000);

  /// Returns how far it was from [guess], which is what the next ones are off
  /// too: the RaceBox smooths speed and place differently.
  int _position(
    BitCoder coder,
    ByteData now,
    int at,
    Predictor p,
    int guess,
    List<int> change,
  ) {
    p.inputs
      ..[8] = change[0]
      ..[9] = change[1]
      ..[10] = _step == 40 ? 0 : _step
      ..[11] = 8;
    final all = guess + p.predict();
    final place = _code(coder, at, now.getInt32(at, _le), all);
    now.setInt32(at, place, _le);
    p.learn(place - all);
    return place - guess;
  }

  /// G and turning, on three axes each. Mostly shaking, which nobody can guess.
  void _motions(BitCoder coder, ByteData now) {
    for (var k = 0; k < 6; k++) {
      final p = _motion[k], at = 68 + 2 * k;
      for (var i = 0; i < 6; i++) {
        // Those of now that are known already, and of before for the rest.
        p.inputs[_history + i] = (i < k ? now : _before).getInt16(
          68 + 2 * i,
          _le,
        );
      }
      for (var i = 0; i < 5; i++) {
        p.inputs[_history + 6 + i] = _motionFrom[i];
      }
      p.inputs[_history + 11] = 256;
      final guess = p.predict();
      final value = _code(coder, at, now.getInt16(at, _le), guess);
      now.setInt16(at, value, _le);
      p
        ..learn(value - guess)
        ..push(0, _history, value);
    }
  }

  static int _shortWay(int turn) {
    final t = turn % _round;
    return t > _round ~/ 2 ? t - _round : t;
  }

  static const _q = 28;

  /// The sine of a direction in 1/100,000 degrees, times 2^28. Worked out here
  /// because the last digit of `sin` may differ between phones.
  static int _sine(int direction) {
    var d = direction % _round;
    final minus = d >= _round ~/ 2;
    if (minus) d -= _round ~/ 2;
    if (d > _round ~/ 4) d = _round ~/ 2 - d;
    // To radians: pi / 18,000,000, times 2^28 and 2^20.
    final x = d * 49126651 >> 20;
    final xx = x * x >> _q;
    // The series 1 - x²/6 (1 - x²/20 (1 - x²/42 (1 - x²/72))).
    var s = (1 << _q) - xx ~/ 72;
    s = (1 << _q) - (xx * s >> _q) ~/ 42;
    s = (1 << _q) - (xx * s >> _q) ~/ 20;
    s = (1 << _q) - (xx * s >> _q) ~/ 6;
    final sine = x * s >> _q;
    return minus ? -sine : sine;
  }
}
