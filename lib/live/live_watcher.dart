import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/lap_timer.dart';
import '../sync/access_login.dart';
import '../sync/sync_server.dart';
import 'live_info.dart';
import 'live_point.dart';
import 'team_message.dart';

/// Someone who can be watched right now.
class LiveDrive {
  const LiveDrive(
    this.id,
    this.name,
    this.info,
    this.seen, {
    this.mine = false,
    this.person,
    this.event,
  });

  final String id, name;
  final LiveInfo info;

  /// How long ago the kart last sent something.
  final Duration seen;

  /// From another phone with the same login.
  final bool mine;

  /// Whose phone it is, as in the team. Null from an older server.
  final String? person;

  /// The team event that it belongs to.
  final String? event;

  String get driver => info.driver ?? name;

  static LiveDrive? fromServer(Object? json) {
    try {
      final j = json as Map<String, dynamic>;
      return LiveDrive(
        j['id'] as String,
        j['name'] as String,
        LiveInfo.fromJson(j['info'] as Map<String, dynamic>),
        Duration(milliseconds: j['ageMs'] as int),
        mine: j['mine'] == true,
        person: j['person'] as String?,
        event: j['event'] as String?,
      );
    } catch (e) {
      // From a newer version of the app, perhaps.
      debugPrint('Skipped a live drive: $e');
      return null;
    }
  }
}

/// Follows a drive on another phone. The kart sends its readings once a second;
/// they are played back a moment later, so that it moves smoothly.
class LiveWatcher extends ChangeNotifier {
  LiveWatcher(
    this.server,
    this.id, {
    LiveInfo? info,
    this.retry = const Duration(seconds: 2),
    this.wait = const Duration(seconds: 8),
  }) : info = info ?? const LiveInfo() {
    unawaited(_loop(_run));
  }

  final SyncServer? Function(HttpClient client) server;
  final String id;

  final Duration retry;

  /// How long the server waits for news before it answers without any.
  final Duration wait;

  /// A little more than the second between two parts.
  static const buffer = Duration(milliseconds: 1400);

  /// Longer than this without news is not live any more.
  static const staleAfter = Duration(seconds: 5);

  static const _keepUs = 10 * 60 * 1000000;

  LiveInfo info;
  bool ended = false;

  /// Whether this phone itself gets through to the server.
  bool reachable = true;

  /// Why it does not, when waiting does not help.
  String? problem;

  /// Oldest first, for the last ten minutes.
  final List<LivePoint> points = [];

  /// What the team said to the driver, oldest first. Null when the server is
  /// from before there were messages.
  List<SentMessage>? messages;

  /// Whether the app on the phone in the kart is new enough to show them.
  bool driverCanRead = true;

  final _by = '${Random().nextInt(1 << 32)}';
  HttpClient? _client;
  int _run = 0, _rev = 0;

  /// The age of the newest reading when the server answered, and since then.
  Duration? _age;
  Duration? _contactAge;
  final _sinceAnswer = Stopwatch();

  /// The same for everyone who is watched, so that their moments compare.
  static final _clock = Stopwatch()..start();

  /// GPS time minus [_clock], for the moment that is played back.
  int? _offsetUs;
  int? get offsetUs => _offsetUs;

  /// Plays back an earlier moment, the one that others are shown at.
  int? heldOffsetUs;

  /// How long ago the kart was where it is shown at the most. Null before the
  /// first answer.
  Duration? get seen => _age == null ? null : _age! + _sinceAnswer.elapsed;

  bool get live => !ended && reachable && (seen ?? staleAfter) < staleAfter;

  /// The phone in the kart is online, but gets nothing from the RaceBox.
  bool get quiet =>
      !live &&
      !ended &&
      reachable &&
      _contactAge != null &&
      _contactAge! + _sinceAnswer.elapsed < staleAfter;

  /// Asks for nothing until [refresh].
  void pause() {
    _run++;
    _client?.close(force: true);
    _client = null;
  }

  /// Starts over with a new connection, after the phone was asleep.
  void refresh() {
    pause();
    unawaited(_loop(_run));
  }

  Future<void> _loop(int run) async {
    while (run == _run && !ended) {
      final ok = await _ask(run);
      if (run != _run) return;
      if (!ok) await Future<void>.delayed(retry);
    }
  }

  Future<bool> _ask(int run) async {
    final client = _client ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final from = server(client);
      if (from == null) throw const SignInNeeded();
      final answer = await from
          .watchLive(id, after: _rev, wait: wait, by: _by)
          .timeout(wait + const Duration(seconds: 6));
      if (run != _run) return false;
      _take(answer);
      reachable = true;
      problem = null;
      notifyListeners();
      return true;
    } catch (e) {
      if (run != _run) return false;
      debugPrint('Not watching: $e');
      _client?.close(force: true);
      _client = null;
      // The server is there, but was perhaps started again and waits for the
      // kart itself.
      final gone = e is ItemRefused && e.status == 404;
      reachable = gone;
      problem = e is SyncProblem
          ? e.message
          : gone
          ? 'This drive is not on the server any more.'
          : null;
      notifyListeners();
      return false;
    }
  }

  void _take(Map<String, dynamic> answer) {
    _rev = answer['rev'] as int;
    if (answer['info'] case final Map<String, dynamic> i) {
      info = LiveInfo.fromJson(i);
    }
    if (answer['messages'] case final List all) {
      final now = _clock.elapsed;
      messages = [
        for (final m in all)
          SentMessage.fromJson(m as Map<String, dynamic>, now),
      ];
    }
    driverCanRead = (answer['now'] as Map)['messages'] == true;
    ended = answer['ended'] == true;
    final age = Duration(milliseconds: answer['ageMs'] as int);
    final quiet = (answer['now'] as Map)['quietMs'];
    _contactAge = age;
    _age = quiet is int ? age + Duration(milliseconds: quiet) : _age;
    _sinceAnswer
      ..reset()
      ..start();
    final before = points.lastOrNull?.timeUs;
    for (final part in answer['points'] as List) {
      _merge(LivePoint.decode(part as String));
    }
    final last = points.lastOrNull;
    if (last == null || last.timeUs == before) return;
    points.removeRange(
      0,
      points.indexWhere((p) => p.timeUs >= last.timeUs - _keepUs),
    );
    final offset =
        last.timeUs - buffer.inMicroseconds - _clock.elapsedMicroseconds;
    final now = _offsetUs;
    // Evens out parts that come early or late, and jumps after a gap.
    _offsetUs = now == null || (offset - now).abs() > 3000000
        ? offset
        : now + ((offset - now) * 0.15).round();
  }

  MessageState stateOf(SentMessage message) =>
      message.stateAt(_clock.elapsed, over: ended);

  /// Sends the driver a message. Returns what went wrong, for the user.
  Future<String?> say(TeamMessage message) async {
    final id = [
      '${DateTime.now().millisecondsSinceEpoch}-',
      for (var i = 0; i < 8; i++) Random().nextInt(16).toRadixString(16),
    ].join();
    // Not the one that waits for news, which may be closed at any moment.
    for (var again = false; ; again = true) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5);
      try {
        final to = server(client);
        if (to == null) return 'Sign in to your server first.';
        await to
            .message(this.id, id, message.toJson())
            .timeout(const Duration(seconds: 5));
        return null;
      } on ItemRefused catch (e) {
        return e.status == 404
            ? 'Not sent. This drive is over, or you are no longer in its team.'
            : 'Your server did not take this message.';
      } on SignInNeeded {
        return 'Not sent. Sign in to your server again.';
      } on SyncProblem catch (e) {
        return 'Not sent. ${e.message}';
      } catch (e) {
        debugPrint('Message not sent: $e');
        // Once more, in case only the connection had gone stale.
        if (again) return 'Not sent. Does this phone have internet?';
      } finally {
        client.close(force: true);
      }
    }
  }

  /// Parts from a gap come later than what was driven after it.
  void _merge(List<LivePoint> part) {
    if (part.isEmpty) return;
    if (points.isEmpty || part.first.timeUs > points.last.timeUs) {
      points.addAll(part);
      return;
    }
    final all = {
      for (final p in points) p.timeUs: p,
      for (final p in part) p.timeUs: p,
    };
    points
      ..clear()
      ..addAll(all.values)
      ..sort((a, b) => a.timeUs.compareTo(b.timeUs));
  }

  /// The moment that is played back, on the GPS clock. Stops at the newest
  /// reading.
  int? get playedUs {
    final own = _offsetUs;
    if (own == null || points.isEmpty) return null;
    final offset = min(own, heldOffsetUs ?? own);
    return min(offset + _clock.elapsedMicroseconds, points.last.timeUs);
  }

  /// How many points were driven by [timeUs].
  int countUntil(int timeUs) {
    var low = 0, high = points.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      points[middle].timeUs <= timeUs ? low = middle + 1 : high = middle;
    }
    return low;
  }

  /// The kart at the moment that is played back.
  LivePoint? get kart {
    final now = playedUs;
    if (now == null) return null;
    final i = countUntil(now);
    if (i == 0) return points.first;
    final a = points[i - 1];
    if (i == points.length) return a;
    final b = points[i];
    // Nothing is known about the way through a gap.
    if (b.timeUs - a.timeUs > 1000000) return a;
    final f = (now - a.timeUs) / (b.timeUs - a.timeUs);
    double mix(double x, double y) => x + (y - x) * f;
    return LivePoint(
      timeUs: now,
      latitude: mix(a.latitude, b.latitude),
      longitude: mix(a.longitude, b.longitude),
      speed: mix(a.speed, b.speed),
      heading: a.heading + ((b.heading - a.heading + 180) % 360 - 180) * f,
      delta: a.delta,
    );
  }

  /// The laps that were complete at the moment that is played back.
  List<Lap> get laps {
    final now = playedUs;
    if (ended || now == null) return info.laps;
    return [
      for (final l in info.laps)
        if (l.endUs <= now) l,
    ];
  }

  /// The number of the lap in progress and the time in it.
  ({int number, int us})? get currentLap {
    final now = playedUs, start = info.lapStartUs;
    if (now == null || start == null) return null;
    if (now >= start) return (number: info.laps.length + 1, us: now - start);
    for (final l in info.laps.reversed) {
      if (now >= l.startUs) return (number: l.number, us: now - l.startUs);
    }
    return null;
  }

  /// How far the picture is behind the kart, as far as the clock of this phone
  /// can tell.
  Duration? get behind {
    final now = playedUs;
    if (now == null || !live) return null;
    final us = DateTime.now().microsecondsSinceEpoch - now;
    return us < 0 || us > 30 * 1000000 ? null : Duration(microseconds: us);
  }

  @override
  void dispose() {
    _run++;
    _client?.close(force: true);
    super.dispose();
  }
}
