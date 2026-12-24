import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'leaderboard.dart';

/// Reads a leaderboard again and again, but only while somebody listens and
/// the app is on the screen. Remembers the heat in between.
class BoardFollower extends ChangeNotifier {
  BoardFollower(this._fetch);

  final Future<Leaderboard> Function() _fetch;

  static const _every = Duration(seconds: 5);

  /// How long a heat that ended is still worth showing.
  static const _keep = Duration(minutes: 30);

  Leaderboard? _board;
  Leaderboard? get board => _board;

  /// Why the last attempt failed.
  String? problem;

  /// The row that the user said is theirs, in this heat.
  String? _chosenId;
  String? get chosenId => _chosenId;

  /// Rows that the user said are somebody else.
  final Set<String> _others = {};
  Set<String> get others => _others;

  AppLifecycleListener? _lifecycle;
  Timer? _next;
  bool _busy = false, _visible = true;
  DateTime? _seen;

  void choose(BoardRow row) {
    _chosenId = row.id;
    _others.remove(row.id);
    notifyListeners();
  }

  void notMe(BoardRow row) {
    if (_chosenId == row.id) _chosenId = null;
    _others.add(row.id);
    notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (!first) return;
    _visible = true;
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _visible = false;
        _next?.cancel();
      },
      onShow: () {
        _visible = true;
        load();
      },
    );
    // Not at once: the listener may be in the middle of building.
    _next = Timer(Duration.zero, load);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _stop();
  }

  void _stop() {
    _next?.cancel();
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  Future<void> load() async {
    if (_busy) return;
    _busy = true;
    _next?.cancel();
    try {
      final next = await _fetch(), now = DateTime.now();
      final old = _seen != null && now.difference(_seen!) < _keep
          ? _board
          : null;
      _board = old == null ? next : keepFinished(old, next);
      if (next.rows.isNotEmpty) _seen = now;
      problem = null;
    } on FormatException {
      problem = 'The track\'s live timing sent something unexpected.';
    } on Object catch (e) {
      if (e is! IOException && e is! TimeoutException) rethrow;
      problem = 'No connection to the track\'s live timing.';
    } finally {
      _busy = false;
    }
    if (!hasListeners) return;
    notifyListeners();
    if (_visible) _next = Timer(_every, load);
  }
}
