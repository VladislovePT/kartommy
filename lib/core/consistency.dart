import 'dart:math';

import 'analysis.dart';
import 'lap_timer.dart';
import 'sample.dart';

/// How much one corner differs from lap to lap.
class CornerSpread {
  const CornerSpread({
    required this.name,
    required this.refFirst,
    required this.seconds,
    required this.deviation,
    required this.lineMetres,
    required this.slowest,
    required this.fastest,
  });

  final String name;

  /// Identifies the corner: [Zone.refFirst] of the zones it was made from.
  final int refFirst;

  /// Time behind the reference lap through this corner, per lap.
  final Map<Lap, double> seconds;

  /// Standard deviation of those times.
  final double deviation;

  /// Metres between the outermost and innermost line in mid-corner.
  final double lineMetres;

  /// Lowest and highest speed at the slowest point, metres per second.
  final double slowest, fastest;

  Lap get best => _extreme((a, b) => a < b);
  Lap get worst => _extreme((a, b) => a > b);
  double get range => seconds[worst]! - seconds[best]!;

  Lap _extreme(bool Function(double, double) wins) =>
      seconds.entries.reduce((a, b) => wins(b.value, a.value) ? b : a).key;
}

/// Every lap of a session measured against its best one.
class SessionLaps {
  SessionLaps(LapTimer timer, List<Sample> samples) {
    final best = timer.best;
    if (best == null) return;
    final reference = LapTrace.build(samples, best, timer.track.finish);
    if (reference == null) return;
    for (final lap in timer.laps) {
      final trace = identical(lap, best)
          ? reference
          : LapTrace.build(samples, lap, timer.track.finish);
      if (trace != null) laps.add(LapComparison(trace, reference));
    }
  }

  /// In the order they were driven. The best lap is compared with itself.
  final List<LapComparison> laps = [];

  LapTrace get reference => laps.first.reference;

  /// Laps slower than this many times the best were not driven for a time:
  /// traffic, a spin, or cooling down.
  static const paceLimit = 1.07;

  bool isOnPace(LapComparison c) =>
      c.lap.time.last <= reference.time.last * paceLimit;

  /// Standard deviation of the lap times in seconds.
  static double lapDeviation(Iterable<LapComparison> laps) =>
      _deviation([for (final c in laps) c.lap.time.last]);

  /// The corners, those that vary most first.
  static List<CornerSpread> corners(Iterable<LapComparison> laps) {
    final zones = <int, List<(LapComparison, Zone)>>{};
    for (final c in laps) {
      for (final z in c.zones) {
        zones.putIfAbsent(z.refFirst, () => []).add((c, z));
      }
    }
    final result = <CornerSpread>[];
    for (final MapEntry(key: refFirst, value: found) in zones.entries) {
      if (found.length < 2) continue;
      final sides = [for (final (c, z) in found) c.offset[z.apex]];
      final speeds = [
        for (final (c, z) in found)
          c.lap.speed.sublist(z.first, z.last + 1).reduce(min),
      ];
      final seconds = {for (final (c, z) in found) c.lap.lap: z.lossSeconds};
      result.add(
        CornerSpread(
          name: found.first.$2.name,
          refFirst: refFirst,
          seconds: seconds,
          deviation: _deviation(seconds.values.toList()),
          lineMetres: sides.reduce(max) - sides.reduce(min),
          slowest: speeds.reduce(min),
          fastest: speeds.reduce(max),
        ),
      );
    }
    return result..sort((a, b) => b.deviation.compareTo(a.deviation));
  }

  static double _deviation(List<double> v) {
    if (v.length < 2) return 0;
    final mean = v.reduce((a, b) => a + b) / v.length;
    var sum = 0.0;
    for (final x in v) {
      sum += (x - mean) * (x - mean);
    }
    return sqrt(sum / (v.length - 1));
  }
}
