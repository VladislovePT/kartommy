import 'dart:math';

import 'sample.dart';
import 'track.dart';

/// Something the simulated driver does wrong on one lap.
class Mistake {
  const Mistake({
    required this.lap,
    required this.at,
    this.grip = 1,
    this.offset = 0,
    this.length = 25,
  });

  /// 1 is the first full lap.
  final int lap;

  /// Metres after the start line.
  final double at;

  /// Below 1 slows the corner down.
  final double grip;

  /// Metres off the usual line, positive to the right.
  final double offset;
  final double length;
}

/// A rental kart lapping a real track, as fast as corner grip, engine and
/// brakes allow. The exact lap times are known.
class RaceSimulator {
  RaceSimulator(
    List<(double, double)> outline, {
    this.startUs = 0,
    this.laps = 60,
    this.noiseMetres = 0,
    List<Mistake> mistakes = const [],
    int seed = 1,
  }) : _random = Random(seed) {
    final (lat0, lon0) = outline.first;
    _lat0 = lat0;
    _lon0 = lon0;
    _buildPath([
      for (final (lat, lon) in outline) toMetres(lat, lon, lat0, lon0),
    ]);
    _drive(mistakes);
  }

  final int startUs, laps;
  final double noiseMetres;
  final Random _random;
  late final double _lat0, _lon0;

  static const _maxSpeed = 19.5;
  static const _cornering = 11.0;
  static const _acceleration = 2.4;
  static const _braking = 6.0;

  /// The kart starts this many metres before the start line.
  static const _leadIn = 60;

  /// The track once round in steps of about a metre.
  late final List<Point<double>> _path;
  late final List<double> _curvature;
  late final double _step;

  /// Speed, sideways offset and time at every step of the whole drive.
  late final List<double> _speed, _offset, _time;

  double get trackLength => _step * _path.length;
  double get duration => _time.last;

  /// The true time of lap [n], where 1 is the first full lap.
  double lapSeconds(int n) =>
      _time[_leadIn + n * _path.length] -
      _time[_leadIn + (n - 1) * _path.length];

  /// How far after the start line the track is nearest to a place, in metres.
  double metresAt(double latitude, double longitude) {
    final p = toMetres(latitude, longitude, _lat0, _lon0);
    var nearest = 0;
    for (var i = 1; i < _path.length; i++) {
      if (_path[i].distanceTo(p) < _path[nearest].distanceTo(p)) nearest = i;
    }
    return nearest * _step;
  }

  /// When the kart is [metres] after the start line in lap [n], in seconds.
  double timeAt(int n, double metres) =>
      _time[min(
        _leadIn + (n - 1) * _path.length + (metres / _step).round(),
        _time.length - 1,
      )];

  void _buildPath(List<Point<double>> corners) {
    final lengths = [0.0];
    for (var i = 0; i < corners.length; i++) {
      lengths.add(
        lengths.last + corners[i].distanceTo(corners[(i + 1) % corners.length]),
      );
    }
    final n = lengths.last.round();
    _step = lengths.last / n;
    var j = 0;
    final raw = <Point<double>>[];
    for (var i = 0; i < n; i++) {
      while (lengths[j + 1] < i * _step) {
        j++;
      }
      final f = (i * _step - lengths[j]) / (lengths[j + 1] - lengths[j]);
      final a = corners[j], b = corners[(j + 1) % corners.length];
      raw.add(a + (b - a) * f);
    }
    // Rounds the joints of the outline off, except that the start stays put.
    _path = [
      for (var i = 0; i < n; i++)
        [for (var k = -3; k <= 3; k++) raw[(i + k) % n]]
                .reduce((a, b) => a + b) *
            (1 / 7),
    ];
    _curvature = [
      for (var i = 0; i < n; i++)
        () {
          final a = _path[(i - 5) % n], b = _path[i], c = _path[(i + 5) % n];
          final u = b - a, v = c - b;
          return 2 *
              (u.x * v.y - u.y * v.x) /
              (u.magnitude * v.magnitude * (c - a).magnitude);
        }(),
    ];
  }

  void _drive(List<Mistake> mistakes) {
    final n = _path.length, total = _leadIn + laps * n + 30;
    final grip = List.filled(total, 1.0);
    _offset = List.filled(total, 0.0);
    for (final m in mistakes) {
      final centre = _leadIn + (m.lap - 1) * n + m.at / _step;
      for (var i = 0; i < total; i++) {
        final d = (i - centre).abs() * _step / m.length;
        if (d >= 1) continue;
        final weight = 0.5 + 0.5 * cos(pi * d);
        grip[i] *= 1 - (1 - m.grip) * weight;
        _offset[i] += m.offset * weight;
      }
    }
    _speed = [
      for (var i = 0; i < total; i++)
        min(
          _maxSpeed,
          sqrt(_cornering / max(_curvature[_at(i)].abs(), 1e-4)) * grip[i],
        ),
    ];
    for (var i = 1; i < total; i++) {
      // A small engine pulls less the faster the kart already goes.
      final v = _speed[i - 1];
      final pull = _acceleration * (1 - 0.75 * pow(v / _maxSpeed, 2));
      _speed[i] = min(_speed[i], sqrt(v * v + 2 * pull * _step));
    }
    for (var i = total - 2; i >= 0; i--) {
      final v = _speed[i + 1];
      _speed[i] = min(_speed[i], sqrt(v * v + 2 * _braking * _step));
    }
    _time = List.filled(total, 0);
    for (var i = 1; i < total; i++) {
      _time[i] = _time[i - 1] + 2 * _step / (_speed[i] + _speed[i - 1]);
    }
  }

  int _at(int i) => (i - _leadIn) % _path.length;

  Point<double> _position(int i) {
    final k = _at(i), n = _path.length;
    final ahead = _path[(k + 1) % n] - _path[(k - 1) % n];
    final right = Point(ahead.y, -ahead.x) * (1 / ahead.magnitude);
    return _path[k] + right * _offset[i];
  }

  /// [timeUs] is for a kart that was held up.
  Sample sampleAt(double t, {int? timeUs}) {
    t = t.clamp(0, duration - 0.001);
    var low = 0, high = _time.length - 1;
    while (high - low > 1) {
      final mid = (low + high) ~/ 2;
      _time[mid] <= t ? low = mid : high = mid;
    }
    final f = (t - _time[low]) / (_time[high] - _time[low]);
    final a = _position(low), b = _position(high);
    final p = a + (b - a) * f;
    final v = _speed[low] + (_speed[high] - _speed[low]) * f;
    final along = (_speed[high] - _speed[low]) / (_time[high] - _time[low]);
    double noise() => noiseMetres * (_random.nextDouble() * 2 - 1);
    final (lat, lon) = fromMetres(p.x + noise(), p.y + noise(), _lat0, _lon0);
    return Sample(
      timeUs: timeUs ?? startUs + (t * 1e6).round(),
      latitude: lat,
      longitude: lon,
      altitude: 80,
      horizontalAccuracy: 0.4,
      satellites: 18,
      battery: 87,
      speed: v,
      heading: (atan2(b.x - a.x, b.y - a.y) * 180 / pi + 360) % 360,
      gX: along / 9.81,
      gY: v * v * _curvature[_at(low)] / 9.81,
      gZ: 1,
    );
  }
}

/// The drive used for the simulated kart and the example session: a different
/// slip on each lap, the way real laps go.
const exampleMistakes = [
  Mistake(lap: 1, at: 160, grip: 0.86),
  Mistake(lap: 1, at: 390, grip: 0.88, offset: -1.8),
  Mistake(lap: 1, at: 590, grip: 0.9),
  Mistake(lap: 2, at: 385, grip: 0.8, offset: -2.2, length: 30),
  Mistake(lap: 2, at: 690, grip: 0.92),
  Mistake(lap: 3, at: 585, grip: 0.75),
  Mistake(lap: 4, at: 150, grip: 0.97),
  Mistake(lap: 5, at: 700, grip: 0.82, offset: 1.9, length: 30),
  Mistake(lap: 5, at: 215, grip: 0.93),
  Mistake(lap: 6, at: 450, grip: 0.85),
];
