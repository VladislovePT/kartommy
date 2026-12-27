import 'dart:async';
import 'dart:math';

/// One drive that others can follow while it goes on. Only kept in memory: the
/// phone in the kart has the complete recording and syncs it afterwards.
class LiveStream {
  LiveStream(this.id, this.email);

  final String id, email;

  /// The event that this drive belongs to. Then only its team can watch.
  String? event;

  /// Track, laps and so on, which change now and then. The server only passes
  /// them on.
  Map<dynamic, dynamic>? info;
  int _infoRev = 0;

  /// The state of the phone when it last sent something.
  Map<dynamic, dynamic> now = const {};
  bool ended = false;

  /// Counts what came in. Begins at the time, so that after a restart of the
  /// server nobody mistakes the new count for the old one.
  final int _first = DateTime.now().millisecondsSinceEpoch;
  late int rev = _first;
  final List<({int rev, String points})> _parts = [];
  int _size = 0;

  final _sinceNews = Stopwatch()..start();
  Duration get age => _sinceNews.elapsed;

  Completer<void> _news = Completer();
  final Map<String, Stopwatch> _watchers = {};

  /// About ten hours of driving.
  static const _maxSize = 30 * 1000 * 1000;

  /// Who starts to watch gets this many parts, about two minutes. Lap times are
  /// in [info].
  static const _firstParts = 120;

  int get watching {
    _watchers.removeWhere((_, w) => w.elapsed > const Duration(seconds: 30));
    return _watchers.length;
  }

  void add(Map<dynamic, dynamic> json) {
    rev++;
    if (json['info'] case final Map i) {
      info = i;
      _infoRev = rev;
    }
    if (json['event'] case final String e) event = e;
    if (json['now'] case final Map n) now = n;
    if (json['points'] case final String points when points.isNotEmpty) {
      _parts.add((rev: rev, points: points));
      _size += points.length;
      while (_size > _maxSize) {
        _size -= _parts.removeAt(0).points.length;
      }
    }
    ended = json['ended'] == true;
    _sinceNews.reset();
    final told = _news;
    _news = Completer();
    told.complete();
  }

  /// What came in after revision [after], waiting for up to [wait] if there is
  /// nothing yet. Any other [after] than a known one starts from the beginning.
  Future<Map<String, Object?>> read(
    int after,
    Duration wait,
    String watcher,
  ) async {
    void seen() {
      if (_watchers.length < 100 || _watchers.containsKey(watcher)) {
        _watchers[watcher] = Stopwatch()..start();
      }
    }

    seen();
    if (after == rev && !ended) {
      await _news.future.timeout(wait, onTimeout: () {});
      seen();
    }
    final fresh = after <= _first || after > rev;
    return {
      'rev': rev,
      if (fresh || _infoRev > after) 'info': info,
      'now': now,
      'ageMs': age.inMilliseconds,
      'ended': ended,
      'points': [
        for (final p
            in fresh
                ? _parts.skip(max(0, _parts.length - _firstParts))
                : _parts.reversed
                      .takeWhile((p) => p.rev > after)
                      .toList()
                      .reversed)
          p.points,
      ],
    };
  }
}

class LiveStreams {
  final Map<String, LiveStream> _streams = {};

  /// For the last look at a drive that ended.
  static const _keepEnded = Duration(minutes: 10);

  /// The hotspot may be gone for a long time.
  static const _keepSilent = Duration(hours: 3);
  static const _maxPerPerson = 4;

  /// A phone that was silent for longer does not hold up an update.
  static const _keepBusy = Duration(minutes: 15);

  /// Newest first.
  List<LiveStream> get all {
    _streams.removeWhere(
      (_, s) => s.age > (s.ended ? _keepEnded : _keepSilent),
    );
    return _streams.values.toList().reversed.toList();
  }

  /// Whether someone is driving live, so that a restart would be noticed.
  bool get busy => all.any((s) => !s.ended && s.age < _keepBusy);

  LiveStream? operator [](String id) =>
      all.where((s) => s.id == id).firstOrNull;

  /// The stream of [email] with this [id], a new one if need be. Null when it
  /// is somebody else's.
  LiveStream? of(String email, String id) {
    final known = this[id];
    if (known != null) return known.email == email ? known : null;
    final own = all.where((s) => s.email == email).skip(_maxPerPerson - 1);
    for (final s in own.toList()) {
      _streams.remove(s.id);
    }
    return _streams[id] = LiveStream(id, email);
  }
}
