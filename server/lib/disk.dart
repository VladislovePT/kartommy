import 'dart:io';

/// How much room everything in the folder of the server takes, and how much it
/// may take. Measured now and then, and in between what comes in is added.
class Disk {
  Disk(this.folder, this.limit, {this.again = const Duration(seconds: 30)});

  final Directory folder;

  /// In bytes. Null is without a limit.
  final int? limit;

  /// Not measured more often than this, because it looks at every file.
  final Duration again;

  int _used = 0;
  DateTime? _measured;
  Future<void>? _measuring;

  /// As far as it is known now.
  int get used => _used;

  /// For small changes, such as a new name, when nothing big fits any more.
  int get _spare => limit! ~/ 20;

  /// How much still fits. Null is without a limit.
  Future<int?> left() async {
    if (limit == null) return null;
    await _measure(const Duration(minutes: 10));
    return (limit! - _used).clamp(0, limit!);
  }

  /// Makes room in the count for [bytes] that are about to come in. Returns
  /// false when they do not fit. [small] changes may use what is kept apart.
  Future<bool> take(int bytes, {bool small = false}) async {
    if (limit == null) return true;
    final most = limit! + (small ? _spare : 0);
    await _measure(const Duration(minutes: 10));
    if (_used + bytes > most) {
      // Somebody may have deleted something since.
      await _measure(again);
      if (_used + bytes > most) return false;
    }
    _used += bytes;
    return true;
  }

  /// What [take] counted did not come in after all.
  void back(int bytes) {
    if (limit != null) _used -= bytes;
  }

  Future<void> _measure(Duration age) async {
    final last = _measured;
    if (last != null && DateTime.now().difference(last) < age) return;
    await (_measuring ??= _count().whenComplete(() => _measuring = null));
  }

  Future<void> _count() async {
    final before = _used;
    var total = 0;
    if (await folder.exists()) {
      await for (final file in folder.list(recursive: true).handleError((_) {
        // A folder that was deleted just now.
      })) {
        if (file is! File) continue;
        final size = (await file.stat()).size;
        if (size > 0) total += size;
      }
    }
    // What came in meanwhile may or may not have been seen.
    _used = total + (_used - before);
    _measured = DateTime.now();
  }
}

/// Keeps one account or address from asking without end. Everyone has a number
/// of requests in hand, which fills up again with time.
class Pace {
  Pace({this.most = 1500, this.perSecond = 25});

  /// Following a whole team live takes about one request a second for each
  /// driver, so both are far above what the app does.
  final int most, perSecond;
  final _all = <String, (double, DateTime)>{};

  bool allows(String who) {
    final now = DateTime.now();
    if (_all.length > 20000) {
      final full = Duration(seconds: most ~/ perSecond + 1);
      _all.removeWhere((_, v) => now.difference(v.$2) > full);
    }
    final (had, since) = _all[who] ?? (most.toDouble(), now);
    final has = (had + now.difference(since).inMilliseconds / 1000 * perSecond)
        .clamp(0.0, most.toDouble());
    _all[who] = (has < 1 ? has : has - 1, now);
    return has >= 1;
  }
}
