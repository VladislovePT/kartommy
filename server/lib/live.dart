import 'dart:async';
import 'dart:math';

/// Something that the team tells the driver.
class LiveMessage {
  LiveMessage._(this.id, this.by, this.title, this.text, this.urgent);

  final String id, title, text;

  /// The name of who sent it.
  final String by;
  final bool urgent;

  /// The phone in the kart had it on the screen.
  bool shown = false;

  final _since = Stopwatch()..start();
  Duration get age => _since.elapsed;

  static const maxTitle = 20, maxText = 80;

  /// What a phone sends. Null when it is not right.
  static LiveMessage? parse(String id, String by, Map<dynamic, dynamic> j) {
    String? clean(Object? value, int most) {
      if (value is! String) return null;
      final text = value.replaceAll(RegExp(r'[\x00-\x1f\x7f\s]+'), ' ').trim();
      return text.length > most ? null : text;
    }

    final title = clean(j['title'], maxTitle);
    final text = clean(j['text'] ?? '', maxText);
    if (title == null || title.isEmpty || text == null) return null;
    return LiveMessage._(id, by, title, text, j['urgent'] == true);
  }

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'text': text,
    'urgent': urgent,
    'ageMs': age.inMilliseconds,
  };
}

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

  final List<LiveMessage> _messages = [];
  int _messagesRev = 0;
  static const _maxMessages = 30;

  /// An old "Box" would be wrong, so a message that the phone in the kart did
  /// not get by then never appears.
  static const messageLife = Duration(seconds: 15);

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
    if (json['shown'] case final List ids) {
      for (final m in _messages) {
        if (m.shown || !ids.contains(m.id)) continue;
        m.shown = true;
        _messagesRev = rev;
      }
    }
    ended = json['ended'] == true;
    _sinceNews.reset();
    _tell();
  }

  /// Takes a message for the driver. The same one again changes nothing, so
  /// that a phone can repeat it when the answer got lost.
  void say(LiveMessage message) {
    if (_messages.any((m) => m.id == message.id)) return;
    _messages.add(message);
    if (_messages.length > _maxMessages) _messages.removeAt(0);
    _messagesRev = ++rev;
    _tell();
  }

  /// What the phone in the kart still has to show.
  List<Object> get waiting => [
    for (final m in _messages)
      if (!m.shown && m.age < messageLife) m.toJson(),
  ];

  void end() {
    ended = true;
    _tell();
  }

  void _tell() {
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
      if (fresh || _messagesRev > after)
        'messages': [
          for (final m in _messages)
            {...m.toJson(), 'by': m.by, 'shown': m.shown},
        ],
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

  /// Ends and forgets the drives of somebody who leaves.
  void forget(String email) {
    _streams.removeWhere((_, s) {
      if (s.email != email) return false;
      s.end();
      return true;
    });
  }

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
