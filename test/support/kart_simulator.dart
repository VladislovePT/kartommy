import 'dart:math';

import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/track.dart';

/// A kart driving a made-up 900 m circuit. The exact lap times are known, which
/// is what lets the tests check the timing.
class KartSimulator {
  KartSimulator({
    this.startUs = 0,
    this.lapSeconds = const [48.2, 46.9, 46.1, 46.45, 45.87, 46.3],
    this.noiseMetres = 0,
    int seed = 1,
  }) : _random = Random(seed);

  final int startUs;

  /// Lap times, repeated for as long as the kart drives.
  final List<double> lapSeconds;
  final double noiseMetres;
  final Random _random;

  static const originLat = 38.75, originLon = -9.2;

  /// The kart starts this share of a lap before the finish line.
  static const _leadIn = 0.1;

  static final Track track = Track(
    id: 'demo',
    name: 'Demo circuit',
    finish: _gate(0),
    sectors: [_gate(0.35), _gate(0.7)],
  );

  static Point<double> _path(double phase) {
    final a = 2 * pi * phase;
    final r = 120 + 38 * cos(2 * a) + 16 * sin(3 * a);
    return Point(r * cos(a) * 1.15, r * sin(a) * 0.85);
  }

  static double _heading(double phase) {
    final p = _path(phase - 1e-5), q = _path(phase + 1e-5);
    return (atan2(q.x - p.x, q.y - p.y) * 180 / pi + 360) % 360;
  }

  static Gate _gate(double phase) {
    final p = _path(phase);
    final (lat, lon) = fromMetres(p.x, p.y, originLat, originLon);
    return Gate(latitude: lat, longitude: lon, heading: _heading(phase));
  }

  /// Laps driven after [t] seconds. Crosses a whole number exactly when the
  /// scheduled lap times say so.
  double _progress(double t) {
    final leadIn = _leadIn * lapSeconds.first;
    if (t < leadIn) return t / lapSeconds.first - _leadIn;
    var rest = t - leadIn;
    for (var lap = 0; ; lap++) {
      final d = lapSeconds[lap % lapSeconds.length];
      if (rest < d) return lap + rest / d;
      rest -= d;
    }
  }

  Point<double> _positionAt(double t) => _path(_progress(t));

  Sample sampleAt(double t) {
    const h = 0.02;
    final p = _positionAt(t), a = _positionAt(t - h), b = _positionAt(t + h);
    final v = Point((b.x - a.x) / (2 * h), (b.y - a.y) / (2 * h));
    final acc = Point(
      (b.x - 2 * p.x + a.x) / (h * h),
      (b.y - 2 * p.y + a.y) / (h * h),
    );
    final speed = v.magnitude;
    double noise() => noiseMetres == 0
        ? 0
        : noiseMetres *
              sqrt(-2 * log(1 - _random.nextDouble())) *
              cos(2 * pi * _random.nextDouble());
    final (lat, lon) = fromMetres(
      p.x + noise(),
      p.y + noise(),
      originLat,
      originLon,
    );
    double g(double x) => (x / 9.81).clamp(-3.0, 3.0);
    return Sample(
      timeUs: startUs + (t * 1e6).round(),
      latitude: lat,
      longitude: lon,
      altitude: 100,
      horizontalAccuracy: 0.4,
      satellites: 18,
      battery: 87,
      speed: speed,
      heading: (atan2(v.x, v.y) * 180 / pi + 360) % 360,
      gX: g((acc.x * v.x + acc.y * v.y) / speed),
      gY: g((acc.x * v.y - acc.y * v.x) / speed),
      gZ: 1,
    );
  }
}
