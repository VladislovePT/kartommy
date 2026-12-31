import 'dart:io';

import 'archive.dart';

/// A lap that somebody published. Its time and its place in the recording come
/// from the phone, see lib/core/published.dart in the app.
class PublishedLap {
  const PublishedLap({
    required this.email,
    required this.session,
    required this.driver,
    required this.track,
    required this.kart,
    required this.weather,
    required this.at,
    required this.number,
    required this.us,
    required this.from,
    required this.to,
  });

  /// Whose session it is.
  final String email;
  final String session, track, kart, weather, at;

  /// Who drove, when that was somebody else.
  final String? driver;

  final int number, us;

  /// The bytes of the recording that have this lap.
  final int from, to;

  static const maxPerSession = 20;
  static const _minUs = 10 * 1000000;
  static const _maxUs = 20 * 60 * 1000000;

  /// More than five minutes of driving.
  static const _maxBytes = 700 * 1000;

  /// The laps of everything that [archive] publishes. A session holds what a
  /// phone sent, so what does not fit is left out.
  static Iterable<PublishedLap> of(String email, Archive archive) sync* {
    for (final (id, value) in archive.sessions) {
      final published = value['published'], track = value['track'];
      if (published is! Map || track is! Map) continue;
      // Simulated laps are not driven by anyone.
      if (value['simulated'] != false) continue;
      final trackId = track['id'],
          kart = value['kart'],
          at = value['startedAt'];
      final weather = value['weather'], laps = published['laps'];
      if (trackId is! String || kart is! String || at is! String) continue;
      if (!const ['clear', 'wet'].contains(weather) || laps is! List) continue;
      if (kartKey(kart).isEmpty || kart.length > 60 || at.length > 40) continue;
      final file = archive.data(id);
      if (!file.existsSync()) continue;
      final size = file.lengthSync();
      final driver = published['driver'];
      for (final lap in laps.take(maxPerSession)) {
        if (lap case [
          final int number,
          final int us,
          final int from,
          final int to,
        ] when us >= _minUs && us <= _maxUs) {
          if (from < 0 || to <= from || to > size || to - from > _maxBytes) {
            continue;
          }
          yield PublishedLap(
            email: email,
            session: id,
            driver: driver is String && driver.isNotEmpty && driver.length <= 40
                ? driver
                : null,
            track: trackId,
            kart: kart,
            weather: weather as String,
            at: at,
            number: number,
            us: us,
            from: from,
            to: to,
          );
        }
      }
    }
  }

  Stream<List<int>> read(File recording) => recording.openRead(from, to);
}

/// Like the app: "390 CC" and "390cc" are the same kart.
String kartKey(String kart) =>
    kart.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');

/// The fastest laps with one kind of kart in one kind of weather. One driver
/// can have several.
class LapBoard {
  LapBoard(this.kart, this.weather, this.laps);

  static const size = 20;

  final String kart, weather;

  /// Fastest first.
  final List<PublishedLap> laps;

  static List<LapBoard> build(Iterable<PublishedLap> all) {
    // Two people can have the same recording, for example from a file. It
    // belongs to the one who says to have driven it.
    final once = <(String, int), PublishedLap>{};
    for (final lap in all) {
      final key = (lap.session, lap.from), other = once[key];
      if (other == null || other.driver != null && lap.driver == null) {
        once[key] = lap;
      }
    }
    final boards = <(String, String), LapBoard>{};
    for (final lap in once.values.toList()..sort(_faster)) {
      final board = boards[(kartKey(lap.kart), lap.weather)] ??= LapBoard(
        lap.kart,
        lap.weather,
        [],
      );
      if (board.laps.length < size) board.laps.add(lap);
    }
    return boards.values.toList();
  }

  /// Who drove a time first stays ahead.
  static int _faster(PublishedLap a, PublishedLap b) =>
      a.us != b.us ? a.us.compareTo(b.us) : a.at.compareTo(b.at);
}
