import 'dart:math';

import 'analysis.dart';
import 'brake_zones.dart';
import 'sample.dart';
import 'track.dart';

/// What to show the driver now. While a zone comes closer [fill] grows to 1,
/// which is the moment to brake or slow down. It then stays full to the end of
/// the zone. In a release zone it runs back to 0 at the slowest point.
typedef Cue = ({ZoneKind kind, double fill});

/// Tells a driver when to brake, from the zones of fast laps and the driver's
/// own speed: whoever arrives slower can brake later.
class BrakeCue {
  BrakeCue(this.zones, {this.ahead = usualDelay});

  final BrakeZones zones;

  /// Seconds between a moment on the track and the picture of it on the
  /// screen. The cue is that much early. An estimate, nobody measured it.
  final double ahead;
  static const usualDelay = 0.2;

  /// Seconds that a cue takes to fill up.
  static const lead = 1.5;

  /// Further than this from the line is the pit lane or the grass.
  static const _maxOffset = 15.0;

  /// Metres that a faster kart may be told to brake earlier than the fast laps.
  static const _mostEarly = 15.0;

  LapMatcher? _matcher;
  int? _lapStart;

  /// The zone whose moment has come. It counts to its end, although the kart
  /// is slower by then.
  PaceZone? _begun;

  /// The zone that the driver brakes for already, too early for the cue. A bar
  /// that stops halfway, or fills up at the end of the braking, would only
  /// confuse.
  PaceZone? _early;

  /// Speed and time of the last readings.
  final _recent = <(int, double)>[];

  /// Slows down so hard that the driver must be braking: 0.3 g over a fifth of
  /// a second.
  bool _braking(Sample s) {
    _recent.add((s.timeUs, s.speed));
    while (s.timeUs - _recent.first.$1 > 200000) {
      _recent.removeAt(0);
    }
    final (us, speed) = _recent.first;
    return speed - s.speed > 3 * (s.timeUs - us) / 1e6 &&
        s.timeUs - us > 100000;
  }

  /// This close to its moment, in seconds, braking is not early.
  static const _close = 0.3;

  /// Null when there is nothing to do soon.
  Cue? get now => _now;
  Cue? _now;

  double get _length => zones.laps.first.distance.last;

  /// Metres from [a] on to [b], negative when [b] is behind.
  double _way(double a, double b) =>
      (b - a + _length / 2) % _length - _length / 2;

  /// [lapStartUs] is when the lap in progress began, null before the first.
  void add(Sample s, int? lapStartUs) {
    if (!s.usable) return;
    final braking = _braking(s);
    if (lapStartUs == null) {
      _now = _begun = null;
      return;
    }
    final reference = zones.laps.first;
    if (lapStartUs != _lapStart) {
      _lapStart = lapStartUs;
      _matcher = LapMatcher(reference);
    }
    final m = _matcher!.next(
      toMetres(
        s.latitude,
        s.longitude,
        reference.originLat,
        reference.originLon,
      ),
    );
    if (m.offset.abs() > _maxOffset || !s.headingKnown) {
      _now = _begun = null;
      return;
    }
    _now = _at(m.distance + s.speed * ahead, s.speed, braking);
  }

  Cue? _at(double metres, double speed, bool braking) {
    if (!braking) _early = null;
    if (_begun case final zone?) {
      if (_way(metres, zone.to) > 0) return (kind: zone.kind, fill: 1);
      _begun = null;
    }
    PaceZone? next;
    var soonest = lead;
    for (final z in zones.zones) {
      final left = _way(metres, z.to);
      if (z.kind == ZoneKind.release) {
        final long = _way(z.from, z.to);
        if (left > 0 && left <= long) {
          return (kind: z.kind, fill: left / long);
        }
        continue;
      }
      // Slow enough for the corner already.
      if (left <= 0 || speed <= z.toSpeed || identical(z, _early)) continue;
      final seconds = (left - _needed(z, speed)) / speed;
      if (seconds <= (braking ? _close : 0)) {
        _begun = z;
        return (kind: z.kind, fill: 1);
      }
      if (seconds < soonest) {
        soonest = seconds;
        next = z;
      }
    }
    if (next == null) return null;
    if (braking) {
      _early = next;
      return null;
    }
    return (kind: next.kind, fill: 1 - soonest / lead);
  }

  /// Metres before the end of [zone] at which a kart with [speed] has to begin,
  /// if it slows down as hard as the fast laps do.
  double _needed(PaceZone zone, double speed) {
    double energy(double v) => v * v - zone.toSpeed * zone.toSpeed;
    final long = _way(zone.from, zone.to);
    final usual = energy(zone.fromSpeed);
    if (usual <= 0) return long;
    return min(long * energy(speed) / usual, long + _mostEarly);
  }
}
