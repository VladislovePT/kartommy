import 'dart:math';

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

  /// The [reference] lap's own seconds and speed at the place where the kart is.
  /// Null when [seconds] is.
  double? referenceTime, referenceSpeed;

  /// The reference lap in this many parts that take equally long.
  static const parts = 20;

  /// Seconds lost in each part finished in this lap, negative when gained. Null
  /// where the kart was too far from the line to tell.
  List<double?> get partLosses => _partLosses;
  List<double?> _partLosses = [];

  /// The same for the lap before, all the way round. Empty when that lap had
  /// nothing to compare with.
  List<double?> get lastPartLosses => _lastPartLosses;
  List<double?> _lastPartLosses = const [];

  /// The delta where the current part began.
  double? _partStart = 0;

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
      _finishParts(completed);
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
      seconds = referenceTime = referenceSpeed = null;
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
    final near = m.offset.abs() <= _maxOffset;
    seconds = near ? (sample.timeUs - _lapStart!) / 1e6 - m.time : null;
    referenceTime = near ? m.time : null;
    referenceSpeed = near ? m.speed : null;
    final part = m.time * parts ~/ _reference!.time.last;
    _endParts(min(part, parts - 1), seconds);
  }

  /// The first [count] parts are finished, and the kart is [delta] seconds
  /// behind there.
  void _endParts(int count, double? delta) {
    final ended = count - _partLosses.length;
    if (ended <= 0) return;
    final start = _partStart;
    // A jump over several parts does not tell which of them lost the time.
    final loss = ended > 1 || start == null || delta == null
        ? null
        : delta - start;
    _partLosses.addAll(List.filled(ended, loss));
    _partStart = delta;
  }

  void _finishParts(Lap? completed) {
    final r = _reference;
    if (r != null && completed != null) {
      _endParts(parts, (completed.durationUs - r.lap.durationUs) / 1e6);
    }
    _lastPartLosses = _partLosses;
    _partLosses = [];
    _partStart = 0;
  }
}
