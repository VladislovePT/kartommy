import 'dart:math';

import 'sample.dart';
import 'track.dart';

/// The pit lane as an area on the map. It works in both driving directions:
/// where a kart goes in is the entry, and where it comes out is the exit.
class PitZone {
  const PitZone(this.corners);

  /// Latitude and longitude, in order round the edge. At least three.
  final List<(double, double)> corners;

  /// A box of [length] by [width] metres, to start drawing with.
  factory PitZone.box(
    double latitude,
    double longitude,
    double heading, {
    double length = 40,
    double width = 6,
  }) {
    final h = heading * pi / 180;
    (double, double) corner(double ahead, double right) => fromMetres(
      ahead * sin(h) + right * cos(h),
      ahead * cos(h) - right * sin(h),
      latitude,
      longitude,
    );
    return PitZone([
      corner(length / 2, -width / 2),
      corner(length / 2, width / 2),
      corner(-length / 2, width / 2),
      corner(-length / 2, -width / 2),
    ]);
  }

  /// The edges as seen from a position, in metres.
  Iterable<(Point<double>, Point<double>)> _edges(
    double lat,
    double lon,
  ) sync* {
    var (a, o) = corners.last;
    var from = toMetres(a, o, lat, lon);
    for (final (a, o) in corners) {
      final to = toMetres(a, o, lat, lon);
      yield (from, to);
      from = to;
    }
  }

  bool contains(double lat, double lon) {
    var inside = false;
    for (final (a, b) in _edges(lat, lon)) {
      if ((a.y > 0) != (b.y > 0) && a.x - a.y * (b.x - a.x) / (b.y - a.y) > 0) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Metres to the nearest edge.
  double edgeDistance(double lat, double lon) {
    var nearest = double.infinity;
    for (final (a, b) in _edges(lat, lon)) {
      final d = b - a, length = d.x * d.x + d.y * d.y;
      final f = length == 0
          ? 0.0
          : (-(a.x * d.x + a.y * d.y) / length).clamp(0.0, 1.0);
      nearest = min(nearest, (a + d * f).magnitude);
    }
    return nearest;
  }

  /// How far along the move from A to B (0 to 1) the edge is crossed. The last
  /// place when there are several, null when there is none.
  double? crossing(double latA, double lonA, double latB, double lonB) {
    final move = toMetres(latB, lonB, latA, lonA);
    double? last;
    for (final (a, b) in _edges(latA, lonA)) {
      final d = b - a, cross = move.x * d.y - move.y * d.x;
      if (cross == 0) continue;
      final along = (a.x * d.y - a.y * d.x) / cross;
      final side = (a.x * move.y - a.y * move.x) / cross;
      if (along < 0 || along > 1 || side < 0 || side > 1) continue;
      if (last == null || along > last) last = along;
    }
    return last;
  }

  List<List<double>> toJson() => [
    for (final (lat, lon) in corners) [lat, lon],
  ];

  static PitZone? parse(Object? json) {
    if (json is! List || json.length < 3) return null;
    final corners = <(double, double)>[];
    for (final c in json) {
      if (c case [final num lat, final num lon]) {
        corners.add((lat.toDouble(), lon.toDouble()));
      } else {
        return null;
      }
    }
    return PitZone(corners);
  }
}

enum PitMove { entered, left }

/// The kart went into the pit or out of it.
class PitEvent {
  const PitEvent(this.move, this.atUs, {this.approximate = false});

  final PitMove move;

  /// When it crossed the edge of the zone, on the GPS clock.
  final int atUs;

  /// There was no GPS at that moment.
  final bool approximate;
}

/// Notices pit stops in the readings of the RaceBox.
///
/// Being in the zone is not enough, because a pit lane is often so close to the
/// track that GPS mixes them up. And the RaceBox is in the driver's pocket, so
/// it also walks about. So a stop begins only with a kart that was driving and
/// goes slowly inside the zone, and ends only when it drives outside. Both are
/// known a moment later, but count from when the edge was crossed.
class PitDetector {
  PitDetector(this.zone);

  final PitZone zone;

  /// Racing karts are faster than this next to the pit.
  static const slow = 25 / 3.6;

  /// Nobody carries a RaceBox faster than this.
  static const driving = 15 / 3.6;

  static const _slowUs = 1000000, _drivingUs = 2000000, _gapUs = 1000000;

  /// Pit boxes often have a roof, and below it GPS wanders off. The RaceBox says
  /// how sure it is, in metres.
  static const _sure = 3.0;

  /// How far into the zone a kart has to be, because GPS is not exact.
  static const _depth = 1.0;

  Sample? _last;
  bool _inside = false;

  /// Whether the latest reading is in the zone.
  bool get inside => _inside;

  bool _inPit = false;

  /// A stop goes on.
  bool get inPit => _inPit;

  /// It drove outside the zone since the last stop, so that a next one can
  /// begin. Also keeps a kart that starts from the pit from counting as a stop.
  bool _drove = false;

  /// It was in the zone since the stop began, so that it can come out.
  bool _reached = false;

  int _crossedUs = 0;
  bool _approximate = false;
  bool _deep = false;
  int? _since;

  PitEvent? add(Sample s) {
    if (!s.usable) return null;
    final last = _last, was = _inside;
    // The clock was put right, or an old reading came late.
    if (last != null && s.timeUs <= last.timeUs) return null;
    _last = s;
    _inside = zone.contains(s.latitude, s.longitude);
    if (last == null) {
      _crossedUs = s.timeUs;
    } else if (_inside != was) {
      final f =
          zone.crossing(
            last.latitude,
            last.longitude,
            s.latitude,
            s.longitude,
          ) ??
          1;
      final took = s.timeUs - last.timeUs;
      _crossedUs = last.timeUs + (took * f).round();
      _approximate = took > _gapUs;
      _since = null;
      _deep = false;
    }
    return _inPit ? _wait(s) : _look(s);
  }

  PitEvent? _look(Sample s) {
    if (!_inside) {
      if (s.speed >= driving) _drove = true;
      return null;
    }
    if (!_drove) return null;
    _deep = _deep || zone.edgeDistance(s.latitude, s.longitude) >= _depth;
    if (!_lasts(s, s.speed < slow, _slowUs) || !_deep) return null;
    _inPit = _reached = true;
    _drove = false;
    _since = null;
    return PitEvent(PitMove.entered, _crossedUs, approximate: _approximate);
  }

  PitEvent? _wait(Sample s) {
    if (_inside) {
      _reached = true;
      return null;
    }
    final drives = s.speed >= driving && s.horizontalAccuracy <= _sure;
    if (!_reached || !_lasts(s, drives, _drivingUs)) return null;
    _inPit = false;
    _drove = true;
    _since = null;
    return PitEvent(PitMove.left, _crossedUs, approximate: _approximate);
  }

  bool _lasts(Sample s, bool now, int us) {
    if (!now) {
      _since = null;
      return false;
    }
    return s.timeUs - (_since ??= s.timeUs) >= us;
  }

  /// Somebody says that the kart is in the pit, or is not. Then it has to drive
  /// into the zone or out of it again before anything is noticed.
  void follow({required bool inPit}) {
    if (inPit == _inPit) return;
    _inPit = inPit;
    _since = null;
    _drove = false;
    _reached = inPit && _inside;
  }
}
