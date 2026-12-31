import 'dart:typed_data';

import 'lap_timer.dart';
import 'racebox_protocol.dart';
import 'sample.dart';
import 'cut.dart';
import 'track.dart';

/// Where a lap is in a recording, so that the server can give out that lap and
/// nothing else of the session.
class LapSlice {
  const LapSlice(this.number, this.us, this.from, this.to);

  final int number, us;

  /// The first byte, and the one after the last.
  final int from, to;

  List<int> toJson() => [number, us, from, to];

  static LapSlice? parse(Object? json) => switch (json) {
    [final int number, final int us, final int from, final int to] => LapSlice(
      number,
      us,
      from,
      to,
    ),
    _ => null,
  };
}

/// What a session adds to the leaderboard of its track.
class PublishedLaps {
  const PublishedLaps(this.laps, {this.driver});

  /// As many as a leaderboard has places.
  static const most = 20;

  /// Fastest first.
  final List<LapSlice> laps;

  /// Who drove, when that was not the user.
  final String? driver;

  Map<String, Object> toJson() => {
    'driver': ?driver,
    'laps': [for (final l in laps) l.toJson()],
  };

  static PublishedLaps? parse(Object? json) {
    if (json is! Map || json['laps'] is! List) return null;
    final driver = json['driver'];
    return PublishedLaps([
      for (final l in json['laps'] as List) ?LapSlice.parse(l),
    ], driver: driver is String ? driver : null);
  }

  /// The fastest laps in [recording] that were timed well.
  static List<LapSlice> find(Uint8List recording, Track track) {
    // Where each reading with a time starts, and where the last one ends.
    final times = <int>[], starts = <int>[];
    final samples = <Sample>[];
    var at = 0;
    for (final m in RaceBoxParser().add(recording)) {
      if (m.isLiveData) {
        final s = decodeLiveData(m.payload);
        samples.add(s);
        if (s.timeValid) {
          times.add(s.timeUs);
          starts.add(at);
        }
      }
      at += m.toFrame().length;
    }
    final timed = [
      for (final l in LapTimer.replay(track, samples).laps)
        if (!l.approximate) l,
    ]..sort((a, b) => a.durationUs.compareTo(b.durationUs));
    final found = <LapSlice>[];
    for (final lap in timed) {
      final from = times.indexWhere((t) => t >= lap.startUs - cutMarginUs);
      final after = times.indexWhere((t) => t > lap.endUs + cutMarginUs);
      final slice = LapSlice(
        lap.number,
        lap.durationUs,
        starts[from],
        after < 0 ? at : starts[after],
      );
      // A damaged recording has other bytes in between.
      if (_has(recording, slice, track)) found.add(slice);
      if (found.length == most) break;
    }
    return found;
  }

  static bool _has(Uint8List recording, LapSlice slice, Track track) {
    if (slice.to > recording.length || slice.from >= slice.to) return false;
    final samples = [
      for (final m in RaceBoxParser().add(
        Uint8List.sublistView(recording, slice.from, slice.to),
      ))
        if (m.isLiveData) decodeLiveData(m.payload),
    ];
    return LapTimer.replay(track, samples).best?.durationUs == slice.us;
  }
}
