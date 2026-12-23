import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Plays recorded laps on a map. Tells its listeners when it starts, stops or
/// changes speed; the time itself is in [clock], so that playing redraws only
/// what moves.
class Replay extends ChangeNotifier {
  Replay({
    required TickerProvider vsync,
    required this.map,
    required this.start,
    required this.end,
    required this.kart,
  }) {
    _ticker = vsync.createTicker(_tick);
    _gestures = map.mapEventStream.listen((e) {
      // Moving the map by hand takes over from following the kart.
      if (_follow && e is MapEventMoveStart) stopFollowing();
    });
  }

  final MapController map;

  /// Seconds at which playing begins and ends.
  final double Function() start, end;

  /// Where the kart to follow is at the time on the clock.
  final (double, double) Function() kart;

  final clock = ValueNotifier<double>(0);
  late final Ticker _ticker;
  late final StreamSubscription<MapEvent> _gestures;
  Duration _ticked = Duration.zero;

  static const _speeds = [0.25, 0.5, 1.0, 2.0];
  double _speed = 1;
  double get speed => _speed;

  bool _follow = false;
  bool get following => _follow;

  bool get playing => _ticker.isActive;

  void _tick(Duration elapsed) {
    final step = (elapsed - _ticked).inMicroseconds / 1e6 * _speed;
    _ticked = elapsed;
    final next = clock.value + step;
    _set(min(next, end()));
    if (next >= end()) {
      _ticker.stop();
      notifyListeners();
    }
  }

  void _set(double seconds) {
    clock.value = seconds;
    if (_follow) _centre(map.camera.zoom);
  }

  void _centre(double zoom) {
    final (lat, lon) = kart();
    map.move(LatLng(lat, lon), zoom);
  }

  void togglePlay() {
    if (_ticker.isActive) {
      _ticker.stop();
    } else {
      if (clock.value >= end()) _set(start());
      _ticked = Duration.zero;
      _ticker.start();
    }
    notifyListeners();
  }

  /// Stops at the beginning.
  void reset() {
    _ticker.stop();
    clock.value = start();
    notifyListeners();
  }

  void seek(double seconds) => _set(seconds);

  void nextSpeed() {
    _speed = _speeds[(_speeds.indexOf(_speed) + 1) % _speeds.length];
    notifyListeners();
  }

  void toggleFollow() {
    if (_follow) return stopFollowing();
    _follow = true;
    _centre(max(map.camera.zoom, 19));
    notifyListeners();
  }

  void stopFollowing() {
    _follow = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _gestures.cancel();
    clock.dispose();
    super.dispose();
  }
}

/// Keeps the map on the kart.
class FollowButton extends StatelessWidget {
  const FollowButton(this.replay, {super.key});

  final Replay replay;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: replay,
    builder: (context, _) => IconButton(
      tooltip: replay.following ? 'Stop following the kart' : 'Follow the kart',
      style: _round(replay.following),
      onPressed: replay.toggleFollow,
      icon: const Icon(Icons.my_location),
    ),
  );
}

ButtonStyle _round(bool selected) => IconButton.styleFrom(
  fixedSize: const Size.square(48),
  backgroundColor: selected ? Kt.slow : const Color(0x1FFFFFFF),
  foregroundColor: selected ? Colors.black : Kt.text,
  side: const BorderSide(color: Kt.cardLine),
);

/// The speed and play buttons.
class ReplayControls extends StatelessWidget {
  const ReplayControls(this.replay, {super.key, required this.playLabel});

  final Replay replay;
  final String playLabel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: replay,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Playing speed',
          style: _round(false),
          onPressed: replay.nextSpeed,
          icon: Text(
            switch (replay.speed) {
              0.25 => '¼×',
              0.5 => '½×',
              final s => '${s.round()}×',
            },
            semanticsLabel: 'Speed ${replay.speed}',
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: replay.playing ? 'Pause' : playLabel,
          iconSize: 32,
          style: IconButton.styleFrom(fixedSize: const Size.square(54)),
          onPressed: replay.togglePlay,
          icon: Icon(
            replay.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          ),
        ),
      ],
    ),
  );
}
