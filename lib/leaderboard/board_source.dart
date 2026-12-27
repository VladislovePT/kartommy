import '../core/venues.dart';
import 'leaderboard.dart';
import 'racefacer.dart';

/// Where a leaderboard comes from. Every timing system has its own; the rest of
/// the app only knows the [Leaderboard] that it gives, in which anything that a
/// track does not tell stays empty.
abstract interface class BoardSource {
  /// The source for the timing system of a track.
  factory BoardSource.of(TrackTiming timing) => switch (timing.system) {
    TimingSystem.racefacer => Racefacer(timing.address),
  };

  /// The leaderboard right now. Throws an [Exception] of dart:io or a
  /// TimeoutException without a connection, and a [FormatException] when the
  /// answer cannot be read.
  Future<Leaderboard> fetch();
}
