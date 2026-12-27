import '../core/analysis.dart';
import '../core/lap_timer.dart';
import '../core/track.dart';
import 'live_point.dart';

/// Compares a drive that is being watched with a lap of a teammate: how far it
/// is behind right now, and where the last lap lost time.
class LapAgainst {
  LapAgainst(this.reference, this.track);

  final LapTrace reference;
  final Track track;

  /// Further than this from the reference line is the pit lane or the grass.
  static const _maxOffset = 15.0;

  /// Longer than this between two readings is a gap in the connection.
  static const _maxGapUs = 1000000;

  /// Seconds behind the reference by the time of the reading, for one lap.
  Map<int, double> _seconds = const {};

  /// The last complete lap against the reference.
  LapComparison? last;
  Lap? _lastLap;
  Lap? get lastLap => last == null ? null : _lastLap;

  /// To be called with all [points] when new ones came in. [from] and [to] are
  /// the start and end of the lap that is shown, without an end while it goes
  /// on. [laps] are the complete ones.
  void update(List<LivePoint> points, List<Lap> laps, int? from, int? to) {
    _seconds = from == null ? const {} : _follow(points, from, to);
    final lap = laps.lastOrNull;
    if (lap == null || lap.startUs == _lastLap?.startUs && last != null) return;
    final part = _part(points, lap.startUs, lap.endUs);
    // Parts that the connection lost come later, or never.
    if (part == null) return;
    final trace = LapTrace.build(
      [for (final p in part) p.toSample()],
      lap,
      track.finish,
    );
    if (trace == null) return;
    last = LapComparison(trace, reference);
    _lastLap = lap;
  }

  /// The readings from just before [from] to just after [to]. Null when some
  /// are missing.
  static List<LivePoint>? _part(List<LivePoint> points, int from, int to) {
    final part = <LivePoint>[];
    for (final p in points) {
      if (p.timeUs < from) {
        part.clear();
      }
      part.add(p);
      if (p.timeUs >= to) break;
    }
    if (part.length < 2 || part.first.timeUs > from || part.last.timeUs < to) {
      return null;
    }
    for (var i = 1; i < part.length; i++) {
      if (part[i].timeUs - part[i - 1].timeUs > _maxGapUs) return null;
    }
    return part;
  }

  Map<int, double> _follow(List<LivePoint> points, int from, int? to) {
    final matcher = LapMatcher(reference);
    final finish = track.finish;
    final result = <int, double>{};
    int? before;
    for (final p in points) {
      if (p.timeUs < from) {
        before = p.timeUs;
        continue;
      }
      // The way through a gap is not known, so neither is the place after it.
      if (before == null || p.timeUs - before > _maxGapUs) break;
      if (to != null && p.timeUs > to) break;
      before = p.timeUs;
      final m = matcher.next(
        toMetres(p.latitude, p.longitude, finish.latitude, finish.longitude),
      );
      if (m.offset.abs() > _maxOffset) continue;
      result[p.timeUs] = (p.timeUs - from) / 1e6 - m.time;
    }
    return result;
  }

  /// Seconds behind the reference at the reading of [timeUs]. Null when that is
  /// not known.
  double? secondsAt(int timeUs) => _seconds[timeUs];

  /// Where the last lap lost time, the worst first.
  List<Zone> get losses => [
    for (final z in last?.zones ?? const <Zone>[])
      if (z.lossSeconds >= LapComparison.minLoss) z,
  ]..sort((a, b) => b.lossSeconds.compareTo(a.lossSeconds));
}
