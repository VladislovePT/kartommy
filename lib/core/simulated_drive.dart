import 'dart:math';

import 'race_simulator.dart';
import 'sample.dart';
import 'track.dart';
import 'venues.dart';

/// What the simulated kart does at Batalha: it laps, and stops on the grid or
/// comes into the pit when it is asked to.
class SimulatedDrive {
  SimulatedDrive(this.sim, {this.pitStop, this.gridStop}) {
    final (lat, lon) = batalhaPitLane.first;
    final (endLat, endLon) = batalhaPitLane.last;
    _in = sim.metresAt(lat, lon);
    _out = sim.metresAt(endLat, endLon);
  }

  final RaceSimulator sim;

  /// How long the kart stands still in the pit, asked at the end of the first
  /// lap and then of every third. Null to stay on the track.
  final Duration? Function()? pitStop;

  /// How long the kart stands on the grid, asked at the end of every lap. Null to
  /// drive on.
  final Duration? Function()? gridStop;

  int _gridLap = 1;

  /// Since when the kart brakes for the grid, and how many seconds it stands.
  (double, double)? _grid;

  /// Seconds to brake, and to be fast again.
  static const _brake = 4.0, _launch = 5.0;

  static const _firstStop = 1, _every = 3;

  late final double _in, _out;

  /// The lap at the end of which the kart may come in next.
  int _lap = _firstStop;

  /// How much later the kart is than one that never stops.
  double _behind = 0;
  _PitVisit? _visit;

  /// The reading [t] seconds after the start. Only forwards.
  Sample sampleAt(double t) {
    final timeUs = sim.startUs + (t * 1e6).round();
    if (_visit == null && gridStop != null) {
      // In the middle of braking it has done half of the way.
      if (_grid == null &&
          t - _behind >= sim.timeAt(_gridLap + 1, 0) - 1 - _brake / 2) {
        _gridLap++;
        if (gridStop!() case final wait?) {
          _grid = (t, wait.inMilliseconds / 1000);
        }
      }
      if (_grid case (final since, final wait)?) {
        final gone = t - since, go = gone - _brake - wait;
        if (go < _launch) {
          // How fast time goes by for the kart, and how much of it did.
          final rate = gone < _brake
              ? 1 - gone / _brake
              : max(0.0, go / _launch);
          final done = gone < _brake
              ? gone * (1 + rate) / 2
              : _brake / 2 + max(0.0, go) * rate / 2;
          return _slowed(sim.sampleAt(since - _behind + done), timeUs, rate);
        }
        _behind += _brake / 2 + wait + _launch / 2;
        _grid = null;
      }
    }
    if (_visit == null && pitStop != null) {
      final turn = sim.timeAt(_lap, _in);
      if (t - _behind >= turn) {
        final wait = pitStop!();
        if (wait != null) {
          // The lane ends behind the start line, in the next lap.
          final back = sim.timeAt(_lap + 1, _out);
          _visit = _PitVisit(
            turn + _behind,
            back,
            wait.inMilliseconds / 1000,
            sim.sampleAt(turn).speed,
            sim.sampleAt(back).speed,
          );
        }
        _lap += _every;
      }
    }
    if (_visit case final visit?) {
      if (t < visit.start + visit.length) return visit.at(t, timeUs);
      _behind = visit.start + visit.length - visit.back;
      _visit = null;
    }
    return sim.sampleAt(t - _behind, timeUs: timeUs);
  }

  static Sample _slowed(Sample s, int timeUs, double rate) => Sample(
    timeUs: timeUs,
    latitude: s.latitude,
    longitude: s.longitude,
    altitude: s.altitude,
    horizontalAccuracy: s.horizontalAccuracy,
    satellites: s.satellites,
    battery: s.battery,
    speed: s.speed * rate,
    heading: s.heading,
    gZ: 1,
  );
}

/// One way through the pit lane, with a stop in the middle of it.
class _PitVisit {
  _PitVisit(this.start, this.back, double wait, double fast, double out) {
    final (lat, lon) = batalhaPitLane.first;
    final corners = [
      for (final (a, o) in batalhaPitLane) toMetres(a, o, lat, lon),
    ];
    for (var i = 1; i < corners.length; i++) {
      final from = corners[i - 1], way = corners[i] - from;
      final n = (way.magnitude / _step).ceil();
      for (var k = 0; k < n; k++) {
        _path.add(from + way * (k / n));
      }
    }
    _path.add(corners.last);
    final n = _path.length, stop = (n * 0.55).round();
    for (var i = 0; i < n; i++) {
      final gone = i * _step, left = (n - 1 - i) * _step;
      final toStop = (i - stop).abs() * _step;
      _speed.add(
        [
          sqrt(2 * (i < stop ? 3 : 2) * toStop),
          // The lane itself is taken slowly.
          max(_lane, sqrt(max(0, fast * fast - 2 * 6 * gone))),
          max(_lane, sqrt(max(0, out * out - 2 * 2.4 * left))),
        ].reduce(min),
      );
    }
    for (var i = 1; i < n; i++) {
      final v = (_speed[i] + _speed[i - 1]) / 2;
      _time.add(_time.last + _step / v + (i == stop + 1 ? wait : 0));
    }
    _standing = (_time[stop], _time[stop] + wait);
    _stop = stop;
  }

  static const _step = 0.25, _lane = 6.0;

  /// When it begins, and when a kart that never stops is where it ends.
  final double start, back;
  final _path = <Point<double>>[];
  final _speed = <double>[];
  final _time = <double>[0];
  late final (double, double) _standing;
  late final int _stop;

  double get length => _time.last;

  Sample at(double t, int timeUs) {
    t -= start;
    var i = 1, f = 0.0;
    if (t >= _standing.$1 && t < _standing.$2) {
      i = _stop + 1;
    } else {
      while (i < _time.length - 1 && _time[i] < t) {
        i++;
      }
      final from = i == _stop + 1 ? _standing.$2 : _time[i - 1];
      f = ((t - from) / (_time[i] - from)).clamp(0, 1);
    }
    final a = _path[i - 1], b = _path[i], p = a + (b - a) * f;
    final (lat0, lon0) = batalhaPitLane.first;
    final (lat, lon) = fromMetres(p.x, p.y, lat0, lon0);
    return Sample(
      timeUs: timeUs,
      latitude: lat,
      longitude: lon,
      altitude: 80,
      horizontalAccuracy: 0.4,
      satellites: 18,
      battery: 87,
      speed: _speed[i - 1] + (_speed[i] - _speed[i - 1]) * f,
      heading: (atan2(b.x - a.x, b.y - a.y) * 180 / pi + 360) % 360,
      gZ: 1,
    );
  }
}
