import 'data/store.dart';
import 'core/live_delta.dart';
import 'core/lap_timer.dart';
import 'core/sample.dart';

export 'core/live_delta.dart' show DeltaTarget, LiveDelta;

/// A session being recorded.
class LiveSession {
  LiveSession(
    this.info,
    this.recorder, {
    DeltaTarget target = DeltaTarget.session,
  }) : timer = info.track == null ? null : LapTimer(info.track!) {
    if (timer case final t?) delta = LiveDelta(t, target: target);
  }

  SessionInfo info;
  final SessionRecorder recorder;

  /// Both null when recording without a track.
  final LapTimer? timer;
  LiveDelta? delta;

  /// Done when the best earlier lap has been looked for.
  Future<void> prepared = Future.value();

  /// Returns the lap that this sample completed, if any.
  Lap? add(Sample sample) {
    final lap = timer?.add(sample);
    delta?.add(sample, lap);
    return lap;
  }
}
