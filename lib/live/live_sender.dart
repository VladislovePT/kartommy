import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../sync/access_login.dart';
import '../sync/sync_server.dart';
import 'live_point.dart';
import 'team_message.dart';

enum SenderState { off, connecting, live, offline, signIn, serverTooOld }

/// How the connection held up during a drive.
class DriveReport {
  Duration length = Duration.zero, longest = Duration.zero;

  /// How often there was no connection for a while.
  int gaps = 0;
}

/// Sends the drive to the server while it goes on, for others to watch. Never
/// in the way: the recording does not know about it, and without a connection
/// it only keeps trying.
class LiveSender extends ChangeNotifier {
  LiveSender(
    this.server, {
    this.every = const Duration(seconds: 1),
    this.retry = const Duration(seconds: 2),
    this.patience = const Duration(seconds: 8),
    this.offlineAfter = const Duration(seconds: 5),
  });

  /// What the team says to the driver.
  final inbox = TeamInbox();

  /// The server to send to, over the given connection. Null when signed out.
  final SyncServer? Function(HttpClient client) server;

  final Duration every, retry;

  /// A hotspot that disappears does not say so. After this long without an
  /// answer a new connection is made.
  final Duration patience;

  /// Longer than this without an answer counts as offline.
  final Duration offlineAfter;

  /// Two hours of readings.
  static const _mostWaiting = 2 * 3600 * 25;

  /// While catching up, 25 seconds of readings at a time.
  static const _batch = 625, _firstBatch = 125;

  HttpClient? _client;
  int _run = 0;
  String? _id;
  String? _event;
  Map<String, dynamic> Function()? _info;

  /// Readings that the server does not have yet, oldest first. The newest are
  /// always sent first, so that the kart is live again at once.
  final List<LivePoint> _waiting = [];
  String? _sentInfo;
  String? _lastInfo;
  bool _ending = false;

  /// The server knows that the drive is over, and has everything.
  bool _endSent = false;
  final _sinceSample = Stopwatch();
  final _sinceContact = Stopwatch();
  final _sinceEnd = Stopwatch();
  final _driving = Stopwatch();

  SenderState _state = SenderState.off;
  SenderState get state => _state;
  bool get active => _id != null && !_ending;

  /// How many are watching.
  int watching = 0;

  /// The drive that is going on, or else the last one.
  DriveReport? report;

  void _become(SenderState state, [int? watchers]) {
    final count = watchers ?? 0;
    if (state == _state && count == watching) return;
    _state = state;
    watching = count;
    notifyListeners();
  }

  /// Begins a drive. [info] is asked for again and again. With an [event] only
  /// its team can watch.
  void start(Map<String, dynamic> Function() info, {String? event}) {
    _stopNow();
    inbox.open();
    _event = event;
    final random = Random.secure();
    _id = [
      '${DateTime.now().millisecondsSinceEpoch}-',
      for (var i = 0; i < 8; i++) random.nextInt(16).toRadixString(16),
    ].join();
    _info = info;
    report = DriveReport();
    _sinceContact
      ..reset()
      ..start();
    _driving
      ..reset()
      ..start();
    _become(SenderState.connecting);
    unawaited(_loop(_run));
  }

  void add(LivePoint point) {
    if (!active) return;
    _sinceSample
      ..reset()
      ..start();
    _waiting.add(point);
  }

  /// The drive is over. What is left is still sent, if that works soon.
  void end() {
    if (!active) return;
    _readInfo();
    inbox.close();
    _ending = true;
    _sinceEnd
      ..reset()
      ..start();
    _driving.stop();
    _noteGap();
    report!.length = _driving.elapsed;
    _become(SenderState.off);
  }

  void _stopNow() {
    _run++;
    _client?.close(force: true);
    _client = null;
    _id = null;
    _info = null;
    _waiting.clear();
    _sentInfo = _lastInfo = null;
    _ending = _endSent = false;
    _sinceSample
      ..stop()
      ..reset();
  }

  void _noteGap() {
    final gap = _sinceContact.elapsed;
    if (gap < offlineAfter) return;
    final r = report!;
    r.gaps++;
    if (gap > r.longest) r.longest = gap;
  }

  void _readInfo() => _lastInfo = jsonEncode(_info!());

  Future<void> _loop(int run) async {
    while (run == _run) {
      final took = Stopwatch()..start();
      final ok = await _send(run);
      if (run != _run) return;
      if (_ending &&
          (_endSent || _sinceEnd.elapsed > const Duration(minutes: 5))) {
        return _stopNow();
      }
      final pause = ok
          ? every - took.elapsed
          : _state == SenderState.signIn || _state == SenderState.serverTooOld
          ? retry * 15
          : retry;
      await Future<void>.delayed(pause.isNegative ? Duration.zero : pause);
    }
  }

  Future<bool> _send(int run) async {
    final client = _client ??= HttpClient()..connectionTimeout = patience;
    final to = server(client);
    if (to == null) {
      _fail(SenderState.signIn);
      return false;
    }
    if (_waiting.length > _mostWaiting) {
      _waiting.removeRange(0, _waiting.length - _mostWaiting);
    }
    // After a gap a small first part, which gets through soonest.
    final most = _state == SenderState.live || _ending ? _batch : _firstBatch;
    final from = max(0, _waiting.length - most);
    final points = _waiting.sublist(from);
    if (!_ending) _readInfo();
    final last = _ending && from == 0;
    final info = _lastInfo!;
    final shown = inbox.unconfirmed;
    void sent() {
      // New readings only came in behind these.
      _waiting.removeRange(from, from + points.length);
    }

    try {
      final answer = await to
          .sendLive(_id!, {
            if (info != _sentInfo) 'info': jsonDecode(info),
            'event': ?_event,
            'now': {
              // Null before the first reading.
              'quietMs': _sinceSample.isRunning
                  ? _sinceSample.elapsedMilliseconds
                  : null,
              // Older versions of the app cannot show any.
              'messages': true,
            },
            if (shown.isNotEmpty) 'shown': shown,
            if (points.isNotEmpty) 'points': LivePoint.encode(points),
            if (last) 'ended': true,
          })
          .timeout(patience);
      if (run != _run) return false;
      sent();
      _endSent = last;
      inbox.confirmed(shown);
      if (!_ending) inbox.receive(answer['messages']);
      _sentInfo = answer['needInfo'] == true ? null : info;
      if (!_ending) {
        _noteGap();
        _sinceContact.reset();
        _become(SenderState.live, answer['watching'] as int? ?? 0);
      }
      return true;
    } on ItemRefused catch (e) {
      if (run != _run) return false;
      // Sending the same again would not help.
      if (e.status != 404) sent();
      _fail(e.status == 404 ? SenderState.serverTooOld : SenderState.offline);
    } on SignInNeeded {
      if (run == _run) _fail(SenderState.signIn);
    } catch (e) {
      if (run != _run) return false;
      debugPrint('Not sent live: $e');
      _client?.close(force: true);
      _client = null;
      if (_state != SenderState.live || _sinceContact.elapsed > offlineAfter) {
        _fail(SenderState.offline);
      }
    }
    return false;
  }

  void _fail(SenderState why) {
    if (!_ending) _become(why);
  }

  @override
  void dispose() {
    _stopNow();
    inbox.dispose();
    super.dispose();
  }
}
