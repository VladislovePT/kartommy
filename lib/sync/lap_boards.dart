import 'package:flutter/foundation.dart';

import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../core/track.dart';
import '../core/weather.dart';
import '../data/store.dart';

/// A lap on a leaderboard.
class BoardLap {
  const BoardLap({
    required this.person,
    required this.name,
    required this.mine,
    required this.session,
    required this.from,
    required this.us,
    required this.at,
    this.profile = false,
    this.photo,
  });

  /// Whose session it is. [name] is the driver.
  final String person, name;
  final bool mine;
  final String session;

  /// Tells the laps of a session apart.
  final int from;
  final int us;
  final DateTime at;

  /// Whether the user can open the profile of the driver, and which picture is
  /// in it.
  final bool profile;
  final int? photo;

  String get key => '$person-$session-$from';

  Map<String, Object> toJson() => {
    'person': person,
    'name': name,
    'mine': mine,
    'session': session,
    'from': from,
    'us': us,
    'at': at.toUtc().toIso8601String(),
    'profile': profile,
    'photo': ?photo,
  };

  static BoardLap? parse(Object? j) {
    if (j
        case {
          'person': final String person,
          'name': final String name,
          'session': final String session,
          'from': final int from,
          'us': final int us,
          'at': final String at,
        }
        when Store.safeId.hasMatch(person) && Store.safeId.hasMatch(session)) {
      final day = DateTime.tryParse(at);
      if (day == null || from < 0) return null;
      return BoardLap(
        person: person,
        name: name,
        mine: j['mine'] == true,
        session: session,
        from: from,
        us: us,
        at: day,
        profile: j['profile'] == true,
        photo: j['photo'] is int ? j['photo'] as int : null,
      );
    }
    return null;
  }
}

/// The fastest published laps of one track with one kind of kart in one kind of
/// weather.
class LapBoard {
  const LapBoard(this.kart, this.weather, this.laps);

  final String kart;
  final Weather weather;

  /// Fastest first. One driver can have several.
  final List<BoardLap> laps;

  Map<String, Object> toJson() => {
    'kart': kart,
    'weather': weather.name,
    'laps': [for (final l in laps) l.toJson()],
  };

  static LapBoard? parse(Object? j) {
    if (j case {
      'kart': final String kart,
      'weather': final String weather,
      'laps': final List<dynamic> laps,
    }) {
      final kind = Weather.parse(weather);
      if (kind == null) return null;
      return LapBoard(kart, kind, [for (final l in laps) ?BoardLap.parse(l)]);
    }
    return null;
  }
}

/// The leaderboards that were looked at, also without a connection.
class LapBoards extends ChangeNotifier {
  LapBoards(this.store);

  final Store store;
  final Map<String, List<LapBoard>> _tracks = {};

  /// Null when this phone never fetched them.
  List<LapBoard>? of(String track) => _tracks[track];

  static List<LapBoard> _parse(Object? boards) => [
    for (final b in boards as List) ?LapBoard.parse(b),
  ];

  Future<void> load() async {
    try {
      for (final MapEntry(:key, :value) in (await store.loadBoards()).entries) {
        _tracks[key] = _parse(value);
      }
    } catch (e) {
      debugPrint('Could not read the leaderboards: $e');
    }
    notifyListeners();
  }

  Future<void> update(String track, Map<String, dynamic> answer) {
    _tracks[track] = _parse(answer['boards']);
    return _save();
  }

  /// Signed out.
  Future<void> forget() {
    _tracks.clear();
    return _save();
  }

  Future<void> _save() {
    notifyListeners();
    return store.saveBoards({
      for (final MapEntry(:key, :value) in _tracks.entries)
        key: [for (final b in value) b.toJson()],
    });
  }

  /// The recording of [lap], timed with [track]. Null when it is not on this
  /// phone or has no full lap on that track.
  Future<(LapTimer, List<Sample>)?> read(BoardLap lap, Track track) async {
    final samples = await store.loadBoardLap(lap.key);
    final timer = LapTimer.replay(track, samples);
    return timer.best == null ? null : (timer, samples);
  }
}
