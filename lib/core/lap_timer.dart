import 'sample.dart';
import 'track.dart';

class Lap {
  const Lap({
    required this.number,
    required this.startUs,
    required this.endUs,
    required this.sectorsUs,
    this.approximate = false,
  });

  final int number;
  final int startUs, endUs;

  /// One duration per sector. Null when a sector line was missed.
  final List<int?> sectorsUs;

  /// The GPS signal dropped out while a line of this lap was crossed, so the
  /// time is an estimate and does not count as a best.
  final bool approximate;

  int get durationUs => endUs - startUs;
}

/// Turns samples into laps. Used both live and when a saved session is opened,
/// so the two always agree.
class LapTimer {
  LapTimer(this.track);

  final Track track;
  final List<Lap> laps = [];

  static const minLapUs = 10 * 1000000;
  static const maxGapUs = 500 * 1000;

  /// Slower than this is GPS wander from a parked kart.
  static const minSpeed = 1.5;

  Sample? _previous;
  int? _lapStart;
  bool _approximate = false;
  List<int?> _splits = [];

  /// Start of the lap in progress, or null before the first crossing.
  int? get lapStartUs => _lapStart;
  bool get running => _lapStart != null;
  int get currentLapNumber => running ? laps.length + 1 : 0;

  int? get currentLapUs {
    final start = _lapStart, now = _previous?.timeUs;
    return start == null || now == null ? null : now - start;
  }

  /// Sector times completed so far in the lap in progress.
  List<int?> get currentSectorsUs => _durations(_splits, null);

  Lap? get best => bestOf(laps);

  /// The best lap before the last one, to compare the last one with.
  Lap? get previousBest =>
      laps.isEmpty ? null : bestOf(laps.take(laps.length - 1));

  static Lap? bestOf(Iterable<Lap> laps) {
    Lap? best;
    for (final lap in laps) {
      if (lap.approximate) continue;
      if (best == null || lap.durationUs < best.durationUs) best = lap;
    }
    return best;
  }

  int? bestSectorUs(int index) {
    int? best;
    for (final lap in laps) {
      final t = lap.sectorsUs[index];
      if (t == null || lap.approximate) continue;
      if (best == null || t < best) best = t;
    }
    return best;
  }

  /// Returns the lap that this sample completed, if any.
  Lap? add(Sample sample) {
    if (!sample.usable) return null;
    final prev = _previous;
    if (prev != null && sample.timeUs <= prev.timeUs) return null;
    _previous = sample;
    if (prev == null) return null;
    if (sample.speed < minSpeed && prev.speed < minSpeed) return null;

    final gap = sample.timeUs - prev.timeUs > maxGapUs;
    int? cross(Gate g) {
      final f = g.crossing(
        prev.latitude,
        prev.longitude,
        sample.latitude,
        sample.longitude,
      );
      return f == null
          ? null
          : prev.timeUs + ((sample.timeUs - prev.timeUs) * f).round();
    }

    // Sector lines only count in order. A skipped one stays null.
    if (running) {
      for (var i = _splits.length; i < track.sectors.length; i++) {
        final t = cross(track.sectors[i]);
        if (t == null) continue;
        while (_splits.length < i) {
          _splits.add(null);
        }
        _splits.add(t);
        if (gap) _approximate = true;
      }
    }

    final t = cross(track.finish);
    if (t == null) return null;
    final start = _lapStart;
    if (start != null && t - start < minLapUs) return null;
    Lap? done;
    if (start != null) {
      while (_splits.length < track.sectors.length) {
        _splits.add(null);
      }
      done = Lap(
        number: laps.length + 1,
        startUs: start,
        endUs: t,
        sectorsUs: _durations(_splits, t),
        approximate: _approximate || gap,
      );
      laps.add(done);
    }
    _lapStart = t;
    _splits = [];
    _approximate = gap;
    return done;
  }

  List<int?> _durations(List<int?> splits, int? end) {
    final marks = [_lapStart, ...splits, ?end];
    return [
      for (var i = 1; i < marks.length; i++)
        marks[i] == null || marks[i - 1] == null
            ? null
            : marks[i]! - marks[i - 1]!,
    ];
  }

  static LapTimer replay(Track track, Iterable<Sample> samples) {
    final timer = LapTimer(track);
    samples.forEach(timer.add);
    return timer;
  }
}

/// 62345678 µs → "1:02.345". Truncates, as timing screens do.
String formatLap(int? us) {
  if (us == null) return '–';
  final ms = us ~/ 1000;
  final m = ms ~/ 60000, s = ms ~/ 1000 % 60;
  final frac = (ms % 1000).toString().padLeft(3, '0');
  return m == 0 ? '$s.$frac' : '$m:${s.toString().padLeft(2, '0')}.$frac';
}

String formatDelta(int us) =>
    '${us < 0 ? '−' : '+'}${(us.abs() / 1e6).toStringAsFixed(3)}';
