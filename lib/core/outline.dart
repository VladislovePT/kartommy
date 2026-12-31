import 'dart:math';

import 'lap_timer.dart';
import 'sample.dart';
import 'track.dart';

/// The middle of a track: latitude and longitude, a closed loop in driving
/// direction.
typedef Outline = List<(double, double)>;

/// Metres between two points of an outline.
const outlineStep = 5.0;

List<Point<double>> _metres(Outline outline) {
  final (lat, lon) = outline.first;
  return [for (final (a, o) in outline) toMetres(a, o, lat, lon)];
}

Outline _degrees(List<Point<double>> points, (double, double) origin) => [
  for (final p in points) fromMetres(p.x, p.y, origin.$1, origin.$2),
];

double outlineLength(Outline outline) {
  if (outline.length < 2) return 0;
  final points = _metres(outline);
  var length = 0.0;
  for (var i = 0; i < points.length; i++) {
    length += points[i].distanceTo(points[(i + 1) % points.length]);
  }
  return length;
}

/// The same loop with points at even distances, beginning at its first one.
List<Point<double>> _evenly(List<Point<double>> loop, double step) {
  final closed = [...loop, loop.first];
  var length = 0.0;
  for (var i = 1; i < closed.length; i++) {
    length += closed[i].distanceTo(closed[i - 1]);
  }
  final count = max(3, (length / step).round()), each = length / count;
  final result = [closed.first];
  var done = 0.0;
  for (var i = 1; i < closed.length && result.length < count; i++) {
    final a = closed[i - 1], d = closed[i] - a, long = d.magnitude;
    while (result.length < count && result.length * each <= done + long) {
      if (long == 0) break;
      result.add(a + d * ((result.length * each - done) / long));
    }
    done += long;
  }
  return result;
}

/// The way driven in [lap]. Null when too little of it was recorded.
Outline? outlineOfLap(List<Sample> samples, Lap lap) {
  final driven = [
    for (final s in samples)
      if (s.usable && s.timeUs >= lap.startUs && s.timeUs <= lap.endUs)
        (s.latitude, s.longitude),
  ];
  if (driven.length < 20) return null;
  final even = _evenly(_metres(driven), outlineStep);
  // A little calmer than GPS.
  final n = even.length;
  return _degrees([
    for (var i = 0; i < n; i++)
      (even[(i + n - 1) % n] + even[i] * 2 + even[(i + 1) % n]) * 0.25,
  ], driven.first);
}

/// A round loop through a few [corners] that somebody put on the map.
Outline drawnOutline(Outline corners) {
  final p = _metres(corners), n = p.length;
  final round = <Point<double>>[];
  for (var i = 0; i < n; i++) {
    final a = p[(i + n - 1) % n], b = p[i];
    final c = p[(i + 1) % n], d = p[(i + 2) % n];
    // Centripetal, so that it makes no loops where points are close together.
    final ab = sqrt(max(a.distanceTo(b), 0.01));
    final bc = sqrt(max(b.distanceTo(c), 0.01));
    final cd = sqrt(max(c.distanceTo(d), 0.01));
    final m1 =
        ((b - a) * (1 / ab) - (c - a) * (1 / (ab + bc)) + (c - b) * (1 / bc)) *
        bc;
    final m2 =
        ((c - b) * (1 / bc) - (d - b) * (1 / (bc + cd)) + (d - c) * (1 / cd)) *
        bc;
    for (var k = 0; k < 16; k++) {
      final t = k / 16, t2 = t * t, t3 = t2 * t;
      round.add(
        b * (2 * t3 - 3 * t2 + 1) +
            m1 * (t3 - 2 * t2 + t) +
            c * (3 * t2 - 2 * t3) +
            m2 * (t3 - t2),
      );
    }
  }
  return _degrees(_evenly(round, outlineStep), corners.first);
}

/// The point of [outline] nearest to a place, and how far away it is.
(int, double) nearestOn(Outline outline, (double, double) place) {
  var best = 0;
  var distance = double.infinity;
  for (final (i, (lat, lon)) in outline.indexed) {
    final d = toMetres(lat, lon, place.$1, place.$2).magnitude;
    if (d < distance) (best, distance) = (i, d);
  }
  return (best, distance);
}

/// The driving direction at a point of [outline].
double headingOn(Outline outline, int i) {
  final n = outline.length, a = outline[(i + n - 1) % n];
  final (lat, lon) = outline[(i + 1) % n];
  final d = toMetres(lat, lon, a.$1, a.$2);
  return (atan2(d.x, d.y) * 180 / pi + 360) % 360;
}

/// Farther than this from the outline, [pulled] would tear it apart.
const maxPull = 40.0;

/// Moves the nearest part of [outline] to a place, and what is next to it a
/// little less. Null when the place is too far away.
Outline? pulled(Outline outline, (double, double) to) {
  final (at, distance) = nearestOn(outline, to);
  if (distance > maxPull) return null;
  final points = _metres(outline), n = points.length;
  final origin = outline.first;
  final move = toMetres(to.$1, to.$2, origin.$1, origin.$2) - points[at];
  final reach = max(15.0, distance * 2.5);
  final result = [...points];
  for (final way in const [1, -1]) {
    var along = 0.0;
    for (var k = way == 1 ? 0 : 1; k <= n ~/ 2; k++) {
      final i = (at + way * k) % n;
      if (k > 0) along += points[i].distanceTo(points[(i - way) % n]);
      if (along >= reach) break;
      result[i] = points[i] + move * ((1 + cos(pi * along / reach)) / 2);
    }
  }
  return _degrees([
    for (var i = 0; i < n; i++) ...[
      result[i],
      // Points that moved apart get one in between. The rest of the loop is not
      // touched, so that many small corrections do not wear it down.
      if (result[i].distanceTo(result[(i + 1) % n]) > outlineStep * 1.6)
        (result[i] + result[(i + 1) % n]) * 0.5,
    ],
  ], origin);
}

/// Turns [outline] so that it begins at the start line and goes its way. Null
/// when the line is not on it.
Outline? startingAt(Outline outline, Gate finish) {
  for (final way in [outline, outline.reversed.toList()]) {
    for (var i = 0; i < way.length; i++) {
      final (a, b) = way[i];
      final (c, d) = way[(i + 1) % way.length];
      final f = finish.crossing(a, b, c, d);
      if (f == null) continue;
      return [
        (a + (c - a) * f, b + (d - b) * f),
        for (var k = 1; k <= way.length; k++)
          // Not twice nearly the same.
          if (!(k == 1 && f > 0.8) && !(k == way.length && f < 0.2))
            way[(i + k) % way.length],
      ];
    }
  }
  return null;
}

/// Whether [gate] is somewhere on [outline], in its direction.
bool crosses(Outline outline, Gate gate) {
  for (var i = 0; i < outline.length; i++) {
    final (a, b) = outline[i];
    final (c, d) = outline[(i + 1) % outline.length];
    if (gate.crossing(a, b, c, d) != null) return true;
  }
  return false;
}

/// Where the track turns, as a first guess for the user to correct: a place on
/// the outline in the middle of each turn, in driving order.
Outline findCorners(Outline outline) {
  const step = 3.0, bend = 1 / 45, least = 35 * pi / 180, join = 3;
  final origin = outline.first;
  final p = _evenly(_metres(outline), step), n = p.length;
  if (n < 12) return const [];
  // How much it turns per metre, over about twelve metres.
  final turn = [
    for (var i = 0; i < n; i++)
      () {
        final a = p[i] - p[(i + n - 2) % n], b = p[(i + 2) % n] - p[i];
        return atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y) / (2 * step);
      }(),
  ];
  // Begins on a straight, so that no turn is cut in two.
  final first = turn.indexWhere((t) => t.abs() < bend);
  if (first < 0) return const [];
  final found = <(int, double)>[];
  int? from;
  var last = 0;
  void close() {
    if (from == null) return;
    var total = 0.0;
    for (var k = from!; k <= last; k++) {
      total += turn[k % n] * step;
    }
    if (total.abs() >= least) {
      var half = 0.0, k = from!;
      while (half.abs() < total.abs() / 2 && k < last) {
        half += turn[k++ % n] * step;
      }
      found.add((k % n, total));
    }
    from = null;
  }

  for (var k = first; k < first + n; k++) {
    final t = turn[k % n];
    if (t.abs() < bend) {
      if (from != null && k - last > join) close();
      continue;
    }
    if (from != null && turn[last % n].sign != t.sign) close();
    from ??= k;
    last = k;
  }
  close();
  final order = [for (final (i, _) in found) i]..sort();
  return _degrees([for (final i in order) p[i]], origin);
}
