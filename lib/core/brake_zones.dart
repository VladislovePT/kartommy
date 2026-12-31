import 'dart:math';

import 'analysis.dart';
import 'track.dart';

/// [brake] is slowing so hard that only the brake can do it, and [release] the
/// way from there to the slowest point. In [slow] the kart loses speed gently:
/// GPS cannot tell lifting off from braking lightly.
enum ZoneKind { brake, release, slow }

/// A stretch of track where fast laps slow down.
class PaceZone {
  const PaceZone(
    this.kind,
    this.line, {
    required this.from,
    required this.to,
    required this.fromSpeed,
    required this.toSpeed,
    this.starts = const [],
  });

  final ZoneKind kind;

  /// Latitudes and longitudes along the line that was driven.
  final List<(double, double)> line;

  /// Metres after the start line. [to] is the smaller one in a zone that goes
  /// across it.
  final double from, to;

  /// Metres per second at both ends, the median of the laps.
  final double fromSpeed, toSpeed;

  /// Where each of the laps began to brake, as a short line across the track.
  final List<((double, double), (double, double))> starts;
}

/// Where the fastest laps brake, release the brake and slow down, worked out
/// from their speed and place. Works on any laps of one layout.
class BrakeZones {
  const BrakeZones._(this.laps, this.line, this.zones);

  /// The laps that count, fastest first.
  final List<LapTrace> laps;

  /// Their average line, once round.
  final List<(double, double)> line;
  final List<PaceZone> zones;

  /// A place beside the track for the name of the corner at a place: on the
  /// outside, [metres] away, where it covers no zone of that corner.
  (double, double) beside(double latitude, double longitude, double metres) {
    final (lat0, lon0) = line.first;
    final points = [for (final (a, b) in line) toMetres(a, b, lat0, lon0)];
    final here = toMetres(latitude, longitude, lat0, lon0);
    var near = 0;
    for (var i = 1; i < points.length; i++) {
      if (points[i].squaredDistanceTo(here) <
          points[near].squaredDistanceTo(here)) {
        near = i;
      }
    }
    final n = points.length, p = points[near];
    final a = points[(near - 12) % n], b = points[(near + 12) % n];
    final out = p - (a + b) * 0.5, long = out.magnitude;
    if (long < 0.01) return (latitude, longitude);
    final place = p + out * (metres / long);
    return fromMetres(place.x, place.y, lat0, lon0);
  }

  static const mostLaps = 5, fewestLaps = 3;

  /// Laps this much slower than the fastest have mistakes in them.
  static const _pace = 1.05;

  /// In g. A kart that only rolls through a corner loses less than [_soft].
  static const _hard = 0.4, _soft = 0.12;

  /// Metres per second that have to be lost.
  static const _loss = 4 / 3.6;

  /// Metres of the track that are drawn as one step.
  static const _drawn = 1.0;

  /// Null with fewer than [fewestLaps] good laps.
  static BrakeZones? of(Iterable<LapTrace> all) {
    final sorted = all.toList()
      ..sort((a, b) => a.time.last.compareTo(b.time.last));
    if (sorted.isEmpty) return null;
    final laps = [
      for (final lap in sorted.take(mostLaps))
        if (lap.time.last <= sorted.first.time.last * _pace) lap,
    ];
    if (laps.length < fewestLaps) return null;
    final reference = laps.first;
    final n = (reference.distance.last / _drawn).floor();
    if (n < 50) return null;
    final profiles = [for (final lap in laps) _Profile(lap, reference, n)];

    // Counted from a place where every lap speeds up, so that no zone goes
    // across the end.
    final together = _smooth([
      for (var i = 0; i < n; i++)
        profiles.fold(0.0, (sum, p) => sum + p.force[i]),
    ], 5);
    var base = 0;
    for (var i = 1; i < n; i++) {
      if (together[i] > together[base]) base = i;
    }
    final slowing = [for (final p in profiles) _slowing(p.from(base))];

    // A zone is where more than half of the laps slow down.
    final cover = List.filled(n, 0);
    for (final lap in slowing) {
      for (final s in lap) {
        for (var i = s.on.ceil(); i <= min(n - 1, s.off.floor()); i++) {
          cover[i]++;
        }
      }
    }
    final path = _Path(profiles, reference, n);
    double metres(double i) => (i + base) % n * reference.distance.last / n;
    double speed(double i) =>
        _median(profiles.map((p) => p.speed[(i.round() + base) % n]));
    PaceZone zone(
      ZoneKind kind,
      double from,
      double to, [
      List<double> starts = const [],
    ]) => PaceZone(
      kind,
      [
        path.at(from + base),
        for (var i = from.floor() + 1; i < to; i++) path.at(i + base + 0.0),
        path.at(to + base),
      ],
      from: metres(from),
      to: metres(to),
      fromSpeed: speed(from),
      toSpeed: speed(to),
      starts: [for (final s in starts) path.across(s + base)],
    );

    final zones = <PaceZone>[];
    for (var i = 0; i < n; i++) {
      if (cover[i] * 2 <= laps.length) continue;
      final first = i;
      while (i < n - 1 && cover[i + 1] * 2 > laps.length) {
        i++;
      }
      final here = [
        for (final lap in slowing)
          ?lap.where((s) => s.on <= i && s.off >= first).firstOrNull,
      ];
      final hard = here.where((s) => s.hard).toList();
      final brake = hard.length * 2 > here.length;
      final same = brake ? hard : here.where((s) => !s.hard).toList();
      final on = _median(same.map((s) => s.on));
      final off = _median(same.map((s) => s.off));
      if (!brake) {
        zones.add(zone(ZoneKind.slow, on, off));
        continue;
      }
      zones.add(zone(ZoneKind.brake, on, off, [for (final s in same) s.on]));
      final slowest = _median(same.map((s) => s.slowest));
      if (slowest - off > 2) zones.add(zone(ZoneKind.release, off, slowest));
    }
    return BrakeZones._(laps, [
      for (var i = 0; i <= n; i++) path.at(i + 0.0),
    ], zones);
  }

  static double _median(Iterable<double> values) {
    final v = values.toList()..sort();
    final m = v.length ~/ 2;
    return v.length.isOdd ? v[m] : (v[m - 1] + v[m]) / 2;
  }

  /// The places where one lap loses speed, in order.
  static List<_Slowing> _slowing(({List<double> speed, List<double> force}) p) {
    final (speed: v, force: a) = p;
    final n = v.length, result = <_Slowing>[];
    for (var i = 0; i < n; i++) {
      if (a[i] > -_soft / 2) continue;
      final first = i;
      // Goes on across a short bump in the readings.
      bool goesOn() {
        for (var j = i + 1; j <= min(n - 1, i + 5); j++) {
          if (a[j] < -_soft / 2) return true;
        }
        return false;
      }

      while (goesOn()) {
        i++;
      }
      var peak = first;
      for (var j = first; j <= i; j++) {
        if (a[j] < a[peak]) peak = j;
      }
      var top = v[peak], slowest = peak;
      for (var j = max(0, first - 15); j <= peak; j++) {
        top = max(top, v[j]);
      }
      for (var j = peak; j <= min(n - 1, i + 15); j++) {
        if (v[j] < v[slowest]) slowest = j;
      }
      if (-a[peak] < _soft || top - v[slowest] < _loss) continue;
      final hard = [
        for (var j = first; j <= i; j++)
          if (a[j] < -_hard) j,
      ];
      // The readings are smoothed, which spreads a sudden change over some
      // metres. Half way through it is where it really was.
      final level = hard.isEmpty
          ? -_soft / 2
          : _median([for (final j in hard) a[j]]) / 2;
      final on = _crossing(a, hard.firstOrNull ?? peak, -1, level);
      final off = _crossing(a, hard.lastOrNull ?? peak, 1, level);
      result.add(
        _Slowing(on, off, max(off, slowest + 0.0), hard: hard.isNotEmpty),
      );
    }
    return result;
  }

  /// Where [a] rises above [level], going from [i] in steps of [step].
  static double _crossing(List<double> a, int i, int step, double level) {
    while (i + step >= 0 && i + step < a.length) {
      final next = a[i + step];
      if (next >= level) {
        return i + step * ((level - a[i]) / (next - a[i])).clamp(0.0, 1.0);
      }
      i += step;
    }
    return i + 0.0;
  }

  /// The average over [reach] places to both sides, on a track that is round.
  static List<double> _smooth(List<double> v, int reach) => [
    for (var i = 0; i < v.length; i++)
      () {
        var sum = 0.0;
        for (var j = i - reach; j <= i + reach; j++) {
          sum += v[j % v.length];
        }
        return sum / (2 * reach + 1);
      }(),
  ];
}

class _Slowing {
  const _Slowing(this.on, this.off, this.slowest, {required this.hard});

  final double on, off, slowest;

  /// So hard that only the brake can do it.
  final bool hard;
}

/// Speed, force and place of a lap at [n] places along the reference lap.
class _Profile {
  _Profile(LapTrace lap, LapTrace reference, int n) {
    final matcher = LapMatcher(reference);
    final matches = [for (final p in lap.points) matcher.next(p)];
    final along = [for (final m in matches) m.distance];
    final places = [
      for (var i = 0; i < n; i++) i * reference.distance.last / n,
    ];
    speed = _read(along, lap.speed, places);
    offset = _read(along, [for (final m in matches) m.offset], places);

    // The same number of readings for every lap, also if it has fewer.
    final ticks = [for (var i = 0; i * _tick <= lap.time.last; i++) i * _tick];
    final v = _read(lap.time, lap.speed, ticks);
    final slopes = [for (var i = 0; i < v.length; i++) _slope(v, i)];
    force = BrakeZones._smooth(
      _read(ticks, slopes, _read(along, lap.time, places)),
      2,
    );
  }

  static const _tick = 0.04, _reach = 4;

  late final List<double> speed, offset;

  /// In g, positive when speeding up.
  late final List<double> force;

  ({List<double> speed, List<double> force}) from(int base) => (
    speed: [...speed.skip(base), ...speed.take(base)],
    force: [...force.skip(base), ...force.take(base)],
  );

  /// How fast [v] changes around [i], in g. The best straight line through the
  /// readings nearby.
  static double _slope(List<double> v, int i) {
    final a = max(0, i - _reach), b = min(v.length - 1, i + _reach);
    final middle = (a + b) / 2;
    var up = 0.0, down = 0.0;
    for (var j = a; j <= b; j++) {
      up += (j - middle) * v[j];
      down += (j - middle) * (j - middle);
    }
    return down == 0 ? 0 : up / down / _tick / 9.81;
  }

  /// The values [y] at [x], read at the places [at]. Both only go up.
  static List<double> _read(List<double> x, List<double> y, List<double> at) {
    var i = 0;
    return [
      for (final p in at)
        () {
          while (i < x.length - 2 && x[i + 1] < p) {
            i++;
          }
          final width = x[i + 1] - x[i];
          final f = width <= 0 ? 1.0 : ((p - x[i]) / width).clamp(0.0, 1.0);
          return y[i] + (y[i + 1] - y[i]) * f;
        }(),
    ];
  }
}

/// The average line of some laps, closed to a ring.
class _Path {
  _Path(List<_Profile> laps, this._reference, int n) {
    final r = _reference;
    List<double> read(double Function(Point<double>) part) => _Profile._read(
      r.distance,
      [for (final p in r.points) part(p)],
      [for (var i = 0; i < n; i++) i * r.distance.last / n],
    );
    final x = read((p) => p.x), y = read((p) => p.y);
    final line = <Point<double>>[];
    for (var i = 0; i < n; i++) {
      final a = max(0, i - 2), b = min(n - 1, i + 2);
      final way = Point(x[b] - x[a], y[b] - y[a]), long = way.magnitude;
      final aside = laps.fold(0.0, (sum, p) => sum + p.offset[i]) / laps.length;
      line.add(
        Point(x[i], y[i]) +
            (long == 0
                ? const Point(0.0, 0.0)
                : Point(way.y, -way.x) * (aside / long)),
      );
    }
    // A lap ends a little beside where it began. That is shared out over the
    // metres around the start line.
    final gap = line.last * 2 - line[n - 2] - line.first;
    final reach = min(60, n ~/ 2);
    for (var i = 0; i < reach; i++) {
      final part = gap * ((1 - i / reach) / 2);
      line[i] += part;
      line[n - 1 - i] -= part;
    }
    final east = BrakeZones._smooth([for (final p in line) p.x], 4);
    final north = BrakeZones._smooth([for (final p in line) p.y], 4);
    _line = [for (var i = 0; i < n; i++) Point(east[i], north[i])];
  }

  final LapTrace _reference;
  late final List<Point<double>> _line;

  /// Half of the short lines across the track, in metres.
  static const _half = 3.4;

  Point<double> _point(double i) {
    final a = i.floor();
    final p = _line[a % _line.length], q = _line[(a + 1) % _line.length];
    return p + (q - p) * (i - a);
  }

  (double, double) _place(Point<double> p) =>
      fromMetres(p.x, p.y, _reference.originLat, _reference.originLon);

  (double, double) at(double i) => _place(_point(i));

  ((double, double), (double, double)) across(double i) {
    final p = _point(i), way = _point(i + 2) - _point(i - 2);
    final long = way.magnitude;
    final side = long == 0
        ? const Point(0.0, 0.0)
        : Point(way.y, -way.x) * (_half / long);
    return (_place(p - side), _place(p + side));
  }
}
