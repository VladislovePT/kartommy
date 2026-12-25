import 'dart:typed_data';

import 'lap_timer.dart';
import 'racebox_protocol.dart';
import 'sample.dart';

/// A part of a recording, with the first and last GPS time in it.
class RecordingPart {
  const RecordingPart(this.bytes, this.firstUs, this.lastUs);

  final Uint8List bytes;
  final int? firstUs, lastUs;

  int get lengthUs =>
      firstUs == null || lastUs == null ? 0 : lastUs! - firstUs!;
}

/// Both sides of a cut keep this much of the other. A lap that starts or ends
/// at the cut then still crosses the line in its own part.
const cutMarginUs = 1000000;

/// What is left over beside a cut is only kept when it is longer than this.
const minPartUs = 5000000;

List<(int?, RaceBoxMessage)> _timed(Uint8List recording) {
  int? time;
  return [
    for (final m in RaceBoxParser().add(recording))
      (time = _timeOf(m) ?? time, m),
  ];
}

int? _timeOf(RaceBoxMessage m) {
  if (!m.isLiveData) return null;
  final s = decodeLiveData(m.payload);
  return s.timeValid ? s.timeUs : null;
}

/// The recording from [fromUs] to [toUs], where null means its start or end.
/// What came before the GPS knew the time belongs to the start.
RecordingPart cutPart(Uint8List recording, int? fromUs, int? toUs) {
  final out = BytesBuilder(copy: false);
  int? first, last;
  for (final (time, m) in _timed(recording)) {
    if (fromUs != null && (time == null || time < fromUs - cutMarginUs)) {
      continue;
    }
    if (toUs != null && time != null && time > toUs + cutMarginUs) continue;
    out.add(m.toFrame());
    first ??= time;
    last = time ?? last;
  }
  return RecordingPart(out.takeBytes(), first, last);
}

/// What remains of a recording once the part from [fromUs] to [toUs] is taken
/// out: nothing, one or two parts. Null when that part is not in it.
List<RecordingPart>? cutOut(Uint8List recording, int? fromUs, int? toUs) {
  // Parts overlap a little, so a part next to this one has some of it too.
  const inside = 3 * cutMarginUs;
  final touched = _timed(recording).any(
    (e) => switch (e.$1) {
      null => fromUs == null,
      final time =>
        (fromUs == null || time > fromUs + inside) &&
            (toUs == null || time < toUs - inside),
    },
  );
  if (!touched) return null;
  return [
    if (fromUs != null) cutPart(recording, null, fromUs),
    if (toUs != null) cutPart(recording, toUs, null),
  ].where((p) => p.lengthUs > minPartUs).toList();
}

/// A moment at which one driver may have taken over from another.
class CutPoint {
  const CutPoint(this.timeUs, {this.lap, this.stopUs});

  final int timeUs;

  /// The lap that starts here, or in which the kart stood still.
  final int? lap;

  /// How long the kart stood still. Null when it did not.
  final int? stopUs;
}

const minStopUs = 15 * 1000000;

/// Faster than a kart that is pushed, or GPS wander.
const _drivingSpeed = 2.5;

/// Where a recording can be cut: at the start of every lap and in the middle of
/// every stop, or every ten seconds when there are no laps.
List<CutPoint> cutPoints(List<Sample> samples, LapTimer? timer) {
  final laps = timer?.laps ?? const <Lap>[];
  final points = <CutPoint>[
    for (final l in laps) CutPoint(l.startUs, lap: l.number),
    if (laps.lastOrNull case final last?)
      CutPoint(last.endUs, lap: last.number + 1),
  ];
  int? driving, step;
  for (final s in samples) {
    if (!s.usable) continue;
    if (laps.isEmpty) {
      step ??= s.timeUs;
      if (s.timeUs - step >= 10 * 1000000) {
        step = s.timeUs;
        points.add(CutPoint(s.timeUs));
      }
    }
    if (s.speed < _drivingSpeed) continue;
    // Also when nothing was recorded for a while.
    if (driving != null && s.timeUs - driving >= minStopUs) {
      final middle = (driving + s.timeUs) ~/ 2;
      points.add(
        CutPoint(
          middle,
          lap: laps
              .where((l) => l.startUs <= middle && middle < l.endUs)
              .firstOrNull
              ?.number,
          stopUs: s.timeUs - driving,
        ),
      );
    }
    driving = s.timeUs;
  }
  return points..sort((a, b) => a.timeUs.compareTo(b.timeUs));
}
