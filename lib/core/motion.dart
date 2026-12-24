import 'dart:math';

import 'sample.dart';
import 'track.dart';

/// Where the kart is at one moment: metres from the origin, degrees clockwise
/// from north, and the time on the GPS clock.
typedef KartPlace = ({Point<double> at, double heading, int timeUs});

/// Fills in the movement between the readings, which come 25 times a second
/// and not evenly, so that a picture can follow the kart smoothly.
class KartMotion {
  KartMotion(this.originLat, this.originLon);

  final double originLat, originLon;

  /// Without news for longer than this the kart stays where it is.
  static const _mostAhead = 0.25;

  Sample? _last;
  Point<double> _at = const Point(0, 0);

  /// Runs on past 360, and stays the same while the kart hardly moves.
  double _heading = 0;

  /// Degrees per second.
  double _turning = 0;

  /// GPS time minus the phone's time, evened out over a few readings.
  double _offset = 0;

  /// [phoneUs] is any clock on the phone that runs evenly.
  void add(Sample s, int phoneUs) {
    if (!s.usable) return;
    final last = _last;
    if (last != null && s.timeUs <= last.timeUs) return;
    final offset = (s.timeUs - phoneUs).toDouble();
    final seconds = last == null ? 0.0 : (s.timeUs - last.timeUs) / 1e6;
    if (last == null || seconds > 1 || (offset - _offset).abs() > 300000) {
      _offset = offset;
      _turning = 0;
      if (s.headingKnown || last == null) _heading = s.heading;
    } else {
      _offset += (offset - _offset) * 0.1;
      if (s.headingKnown) {
        final turn = (s.heading - _heading + 180) % 360 - 180;
        _turning += (turn / seconds - _turning) * 0.4;
        _heading += turn;
      } else {
        _turning = 0;
      }
    }
    _last = s;
    _at = toMetres(s.latitude, s.longitude, originLat, originLon);
  }

  KartPlace? at(int phoneUs) {
    final last = _last;
    if (last == null) return null;
    final ahead = ((phoneUs + _offset - last.timeUs) / 1e6).clamp(
      -0.1,
      _mostAhead,
    );
    final heading = _heading + _turning * ahead;
    // Halfway through the turn is the direction of the move as a whole.
    final course = (_heading + _turning * ahead / 2) * pi / 180;
    final metres = last.speed * ahead;
    return (
      at: _at + Point(sin(course) * metres, cos(course) * metres),
      heading: heading,
      timeUs: last.timeUs + (ahead * 1e6).round(),
    );
  }
}
