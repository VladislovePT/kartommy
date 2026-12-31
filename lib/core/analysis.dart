import 'dart:math';

import 'lap_timer.dart';
import 'sample.dart';
import 'track.dart';
import 'venues.dart';

/// One lap as a path in metres, starting and ending exactly on the start line.
class LapTrace {
  LapTrace._(this.lap, this.originLat, this.originLon);

  final Lap lap;
  final double originLat, originLon;
  final List<Point<double>> points = [];

  /// Seconds since the lap began, metres driven, metres per second.
  final List<double> time = [], distance = [], speed = [];

  /// Direction of travel in degrees, clockwise from north. Runs on past 360
  /// instead of jumping back to 0, so that values in between make sense.
  final List<double> heading = [];

  int get length => points.length;

  static LapTrace? build(List<Sample> samples, Lap lap, Gate finish) {
    final trace = LapTrace._(lap, finish.latitude, finish.longitude);
    Sample? prev;
    for (final s in samples) {
      if (!s.usable) continue;
      final p = prev;
      prev = s;
      if (p == null || s.timeUs <= p.timeUs) {
        continue;
      }
      if (p.timeUs < lap.startUs && s.timeUs > lap.startUs) {
        trace._addBetween(p, s, lap.startUs);
      }
      if (p.timeUs < lap.endUs && s.timeUs >= lap.endUs) {
        trace._addBetween(p, s, lap.endUs);
        break;
      }
      if (s.timeUs >= lap.startUs) {
        trace._add(s.timeUs, s.latitude, s.longitude, s.speed, s.heading);
      }
    }
    return trace.length < 20 ? null : trace;
  }

  void _addBetween(Sample a, Sample b, int us) {
    final f = (us - a.timeUs) / (b.timeUs - a.timeUs);
    double mix(double x, double y) => x + (y - x) * f;
    _add(
      us,
      mix(a.latitude, b.latitude),
      mix(a.longitude, b.longitude),
      mix(a.speed, b.speed),
      a.heading + _turn(a.heading, b.heading) * f,
    );
  }

  /// The shortest turn between two directions, -180 to 180 degrees.
  static double _turn(double from, double to) => (to - from + 180) % 360 - 180;

  void _add(int us, double lat, double lon, double v, double course) {
    final p = toMetres(lat, lon, originLat, originLon);
    distance.add(
      points.isEmpty ? 0 : distance.last + p.distanceTo(points.last),
    );
    points.add(p);
    time.add((us - lap.startUs) / 1e6);
    speed.add(v);
    if (heading.isEmpty) {
      heading.add(course);
    } else {
      // GPS cannot tell the direction of a kart that hardly moves.
      final turn = v < Sample.minHeadingSpeed
          ? 0.0
          : _turn(heading.last, course);
      heading.add(heading.last + turn);
    }
  }

  /// The last point driven by [seconds] into the lap, and how far on towards
  /// the next one the kart was (0 to 1).
  (int, double) at(double seconds) {
    if (seconds <= 0) return (0, 0);
    if (seconds >= time.last) return (length - 2, 1);
    var low = 0, high = length - 1;
    while (high - low > 1) {
      final mid = (low + high) ~/ 2;
      time[mid] <= seconds ? low = mid : high = mid;
    }
    return (low, (seconds - time[low]) / (time[high] - time[low]));
  }

  static double _mix(List<double> v, (int, double) at) =>
      v[at.$1] + (v[at.$1 + 1] - v[at.$1]) * at.$2;

  /// Where the kart was [seconds] into the lap.
  (double, double) positionAt(double seconds) {
    final (i, f) = at(seconds);
    final p = points[i] + (points[i + 1] - points[i]) * f;
    return fromMetres(p.x, p.y, originLat, originLon);
  }

  /// Seconds into the lap at which the kart had driven [metres].
  double timeAt(double metres) {
    final i = distance.indexWhere((d) => d >= metres);
    return i < 0 ? time.last : time[i];
  }

  /// The direction the kart was moving in [seconds] into the lap.
  double headingAt(double seconds) => _mix(heading, at(seconds));

  (double, double) position(int i) =>
      fromMetres(points[i].x, points[i].y, originLat, originLon);
}

/// The place on a reference lap that is beside a kart.
class LapMatch {
  const LapMatch(this.time, this.distance, this.speed, this.offset);

  /// The reference lap's own seconds, metres and speed at this place.
  final double time, distance, speed;

  /// Metres from the reference line, positive to the right.
  final double offset;
}

/// Follows a kart round a reference lap, one position at a time, so that it
/// works live as well as on recorded laps.
class LapMatcher {
  LapMatcher(this.reference);

  final LapTrace reference;
  int _from = 0;
  double _furthest = 0;
  Point<double>? _previous;

  LapMatch next(Point<double> p) {
    final r = reference;
    final moved = _previous?.distanceTo(p) ?? 0;
    _previous = p;
    // Only looks a little ahead of the last match, so that a stretch of
    // track running close by is never taken for this one.
    final limit = r.distance[_from] + moved * 2 + 10;
    var best = double.infinity, bestIndex = _from, bestF = 0.0;
    for (var j = _from; j < r.length - 1 && r.distance[j] <= limit; j++) {
      final a = r.points[j], step = r.points[j + 1] - a;
      final len2 = step.x * step.x + step.y * step.y;
      final f = len2 == 0
          ? 0.0
          : (((p.x - a.x) * step.x + (p.y - a.y) * step.y) / len2).clamp(
              0.0,
              1.0,
            );
      final d = p.distanceTo(a + step * f);
      if (d < best) {
        best = d;
        bestIndex = j;
        bestF = f;
      }
    }
    _from = bestIndex;
    final a = r.points[_from], step = r.points[_from + 1] - a;
    double mix(List<double> v) => v[_from] + (v[_from + 1] - v[_from]) * bestF;
    _furthest = max(_furthest, mix(r.distance));
    return LapMatch(
      mix(r.time),
      _furthest,
      mix(r.speed),
      step.magnitude == 0
          ? 0
          : ((p.x - a.x) * step.y - (p.y - a.y) * step.x) / step.magnitude,
    );
  }
}

enum SlipKind { stopped, braking, cornerSpeed, line, exit }

class Slip {
  const Slip(this.kind, this.text);

  final SlipKind kind;
  final String text;
}

/// One corner and the road around it.
class Zone {
  const Zone({
    required this.name,
    required this.lossSeconds,
    required this.first,
    required this.last,
    required this.apex,
    required this.refFirst,
    required this.slips,
  });

  final String name;

  /// Time lost to the reference lap here. Negative when gained.
  final double lossSeconds;

  /// Points of the compared lap.
  final int first, last, apex;

  /// The point of the reference lap where this zone begins. The same for every
  /// lap compared with that reference.
  final int refFirst;

  /// What was different, the most telling first.
  final List<Slip> slips;
}

/// Compares two laps at the same places on the track.
class LapComparison {
  LapComparison(this.lap, this.reference) {
    _match();
    _findZones();
  }

  final LapTrace lap, reference;

  /// For every point of [lap]: how far along the reference it is in metres,
  /// seconds behind the reference there, the reference's speed there, and
  /// metres beside its line, positive to the right.
  final List<double> refDistance = [], delta = [], refSpeed = [], offset = [];

  final List<Zone> zones = [];

  /// Differences smaller than these are within what GPS can show.
  static const minLoss = 0.03;
  static const _minMetres = 5.0;
  static const _minOffset = 1.5;
  static const _minSpeed = 0.55;

  /// Metres that the reference kart is ahead when the lap is [seconds] old and
  /// the reference lap [refSeconds]. Negative when it is behind.
  double gapMetres(double seconds, double refSeconds) =>
      LapTrace._mix(reference.distance, reference.at(refSeconds)) -
      distanceAt(seconds);

  /// Metres along the reference lap that the kart has reached [seconds] into
  /// its lap.
  double distanceAt(double seconds) =>
      LapTrace._mix(refDistance, lap.at(seconds));

  /// Time lost per metre around point [i], for colouring the driven line.
  double lossRate(int i) {
    final a = max(0, i - 10), b = min(lap.length - 1, i + 10);
    final metres = refDistance[b] - refDistance[a];
    return metres < 1 ? 0 : (delta[b] - delta[a]) / metres;
  }

  void _match() {
    final matcher = LapMatcher(reference);
    for (var i = 0; i < lap.length; i++) {
      final m = matcher.next(lap.points[i]);
      refDistance.add(m.distance);
      delta.add(lap.time[i] - m.time);
      refSpeed.add(m.speed);
      offset.add(m.offset);
    }
    // Both laps start and end on the line, wherever they crossed it.
    delta.first = 0;
    delta.last = lap.time.last - reference.time.last;
  }

  /// Corners are where the reference lap is slowest. Zones meet where it is
  /// fastest in between.
  void _findZones() {
    final v = _smooth(reference.speed);
    final slow = <int>[], cuts = <int>[0];
    var top = 0, bottom = 0;
    var falling = false;
    const swing = 0.9;
    for (var i = 1; i < v.length; i++) {
      if (falling) {
        if (v[i] < v[bottom]) bottom = i;
        if (v[i] > v[bottom] + swing) {
          slow.add(bottom);
          falling = false;
          top = i;
        }
      } else {
        if (v[i] > v[top]) top = i;
        if (v[i] < v[top] - swing) {
          if (slow.isNotEmpty) cuts.add(top);
          falling = true;
          bottom = i;
        }
      }
    }
    if (falling && slow.length < cuts.length) slow.add(bottom);
    if (slow.isEmpty) return;
    cuts
      ..length = slow.length
      ..add(v.length - 1);

    final names = _names(slow);
    // One long corner can have two slow points.
    for (var z = names.length - 1; z > 0; z--) {
      if (names[z] != names[z - 1]) continue;
      if (v[slow[z]] < v[slow[z - 1]]) slow[z - 1] = slow[z];
      slow.removeAt(z);
      names.removeAt(z);
      cuts.removeAt(z);
    }
    for (var z = 0; z < slow.length; z++) {
      final a = _pointAt(reference.distance[cuts[z]]);
      final b = _pointAt(reference.distance[cuts[z + 1]]);
      if (b <= a) continue;
      final apex = _pointAt(reference.distance[slow[z]]).clamp(a, b).toInt();
      zones.add(
        Zone(
          name: names[z],
          lossSeconds: delta[b] - delta[a],
          first: a,
          last: b,
          apex: apex,
          refFirst: cuts[z],
          slips: _slips(a, b, apex, cuts[z], cuts[z + 1], slow[z]),
        ),
      );
    }
  }

  /// The layout that was driven, where a place has several.
  Venue? _venue() {
    final here = venuesAt(reference.originLat, reference.originLon);
    if (here.length < 2) return here.firstOrNull;
    double away(Venue v) {
      final outline = [
        for (final (lat, lon) in v.outline)
          toMetres(lat, lon, reference.originLat, reference.originLon),
      ];
      var total = 0.0;
      for (var i = 0; i < reference.length; i += 20) {
        total += outline.map(reference.points[i].distanceTo).reduce(min);
      }
      return total;
    }

    final distance = {for (final v in here) v: away(v)};
    return here.reduce((a, b) => distance[b]! < distance[a]! ? b : a);
  }

  List<String> _names(List<int> slow) {
    final venue = _venue();
    final result = <String>[];
    for (var z = 0; z < slow.length; z++) {
      final p = reference.points[slow[z]];
      String? name;
      var best = 30.0;
      for (final c in venue?.corners ?? const <Corner>[]) {
        final d = toMetres(
          c.latitude,
          c.longitude,
          reference.originLat,
          reference.originLon,
        ).distanceTo(p);
        if (d < best) {
          best = d;
          name = c.name;
        }
      }
      result.add(name ?? 'Corner ${z + 1}');
    }
    return result;
  }

  int _pointAt(double metres) {
    var low = 0, high = refDistance.length - 1;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      refDistance[mid] < metres ? low = mid + 1 : high = mid;
    }
    return low;
  }

  List<Slip> _slips(int a, int b, int apex, int ra, int rb, int rApex) {
    final slips = <Slip>[];
    final slowest = lap.speed.sublist(a, b + 1).reduce(min);
    final refSlowest = reference.speed.sublist(ra, rb + 1).reduce(min);
    if (slowest < 2.5 && refSlowest > 5) {
      return [const Slip(SlipKind.stopped, 'Spun or nearly stopped')];
    }

    final brake = _brakePoint(lap.speed, a, b);
    final refBrake = _brakePoint(reference.speed, ra, rb);
    if (brake != null && refBrake != null) {
      final earlier = reference.distance[refBrake] - refDistance[brake];
      if (earlier > _minMetres) {
        slips.add(
          Slip(SlipKind.braking, 'Slowed down ${earlier.round()} m earlier'),
        );
      } else if (earlier < -_minMetres) {
        slips.add(
          Slip(SlipKind.braking, 'Slowed down ${(-earlier).round()} m later'),
        );
      }
    }

    final slower = refSlowest - slowest;
    if (slower > _minSpeed) {
      slips.add(
        Slip(SlipKind.cornerSpeed, '${_kmh(slower)} km/h slower in the corner'),
      );
    }

    // Wide is away from the inside of the corner.
    final turn = _turn(rApex);
    final side = offset[apex];
    if (side.abs() > _minOffset && turn != 0) {
      final wide = side * turn < 0;
      slips.add(
        Slip(
          SlipKind.line,
          '${side.abs().toStringAsFixed(1)} m ${wide ? 'wider' : 'tighter'} line',
        ),
      );
    }

    final exit = refSpeed[b] - lap.speed[b];
    if (exit > _minSpeed) {
      slips.add(
        Slip(SlipKind.exit, '${_kmh(exit)} km/h slower on the way out'),
      );
    }
    return slips;
  }

  static String _kmh(double metresPerSecond) =>
      (metresPerSecond * 3.6).round().toString();

  /// Where speed first drops clearly below its peak on the way in.
  static int? _brakePoint(List<double> v, int a, int b) {
    var slowest = a;
    for (var i = a; i <= b; i++) {
      if (v[i] < v[slowest]) slowest = i;
    }
    var peak = a;
    for (var i = a; i <= slowest; i++) {
      if (v[i] >= v[peak]) peak = i;
    }
    for (var i = peak; i <= slowest; i++) {
      if (v[i] < v[peak] - 0.8) return i;
    }
    return null;
  }

  /// 1 for a right-hand corner, -1 for a left-hand one.
  double _turn(int i) {
    final p = reference.points;
    final a = p[max(0, i - 8)], b = p[i], c = p[min(p.length - 1, i + 8)];
    final u = b - a, w = c - b;
    return -(u.x * w.y - u.y * w.x).sign;
  }

  static List<double> _smooth(List<double> v) => [
    for (var i = 0; i < v.length; i++)
      () {
        final part = v.sublist(max(0, i - 3), min(v.length, i + 4));
        return part.reduce((a, b) => a + b) / part.length;
      }(),
  ];
}
