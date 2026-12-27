import 'analysis.dart';
import 'lap_timer.dart';
import 'sample.dart';
import 'track.dart';

/// The lap that the live delta compares with.
enum DeltaTarget { session, ever, team }

/// How far ahead of or behind a reference lap the kart is, at the same place on
/// the track, while the lap is being driven.
class LiveDelta {
  LiveDelta(this.timer, {this.target = DeltaTarget.session});

  final LapTimer timer;

  /// Can change at any time. The lap in progress keeps its reference, so that
  /// the delta does not jump halfway round.
  DeltaTarget target;

  /// The best lap of earlier sessions here, once it has been read.
  LapTrace? earlierBest;
  LapTrace? _sessionBest;

  /// The lap that a team compares with, once it has been read.
  LapTrace? teamLap;

  LapTrace? _reference;
  LapMatcher? _matcher;
  int? _lapStart;

  /// This lap's samples, from the last one before the line.
  List<Sample> _samples = [];

  /// Further than this from the reference line is the pit lane or the grass.
  static const _maxOffset = 15.0;

  /// Seconds behind the reference, negative when ahead. Null when there is
  /// nothing to compare with.
  double? seconds;

  LapTrace? get reference => _reference;
  bool get againstEarlier =>
      _reference != null && identical(_reference, earlierBest);
  bool get againstTeam => _reference != null && identical(_reference, teamLap);

  /// The lap time if the rest is driven like the reference.
  int? get predictedUs {
    final d = seconds, r = _reference;
    return d == null || r == null ? null : r.lap.durationUs + (d * 1e6).round();
  }

  /// The second of the [reference] lap at which a ghost is that began it
  /// [lead] seconds before this lap. It drives on into its next lap when it
  /// gets to the line first.
  double? ghostAt(int timeUs, double lead) {
    final start = _lapStart, r = _reference;
    if (start == null || r == null) return null;
    return ((timeUs - start) / 1e6 + lead) % r.time.last;
  }

  LapTrace? _choose() {
    // Whoever is faster by now: this is the lap that was chosen.
    if (target == DeltaTarget.team && teamLap != null) return teamLap;
    final session = _sessionBest, earlier = earlierBest;
    if (session == null || earlier == null) return session ?? earlier;
    if (target == DeltaTarget.session) return session;
    return earlier.lap.durationUs < session.lap.durationUs ? earlier : session;
  }

  /// Call after the sample went through [timer]; [completed] is what the timer
  /// returned for it.
  void add(Sample sample, Lap? completed) {
    if (!sample.usable) return;
    _samples.add(sample);
    final start = timer.lapStartUs;
    if (start == null) {
      // Not on a lap yet: only the sample before the line will matter.
      if (_samples.length > 1) _samples = [sample];
      return;
    }
    if (completed != null && identical(completed, timer.best)) {
      _sessionBest =
          LapTrace.build(_samples, completed, timer.track.finish) ??
          _sessionBest;
    }
    if (start != _lapStart) {
      _lapStart = start;
      if (_samples.length > 2) {
        _samples = _samples.sublist(_samples.length - 2);
      }
      _reference = _choose();
      _matcher = _reference == null ? null : LapMatcher(_reference!);
    } else if (_reference == null && (earlierBest ?? teamLap) != null) {
      // The lap to compare with was read after this lap began. Catch up.
      _reference = _choose() ?? teamLap;
      _matcher = LapMatcher(_reference!);
      _samples.skip(1).forEach(_update);
      return;
    }
    _update(sample);
  }

  void _update(Sample sample) {
    final matcher = _matcher;
    if (matcher == null) {
      seconds = null;
      return;
    }
    final finish = timer.track.finish;
    final m = matcher.next(
      toMetres(
        sample.latitude,
        sample.longitude,
        finish.latitude,
        finish.longitude,
      ),
    );
    seconds = m.offset.abs() > _maxOffset
        ? null
        : (sample.timeUs - _lapStart!) / 1e6 - m.time;
  }
}
