import 'dart:math';

import 'sample.dart';

/// How hard the kart brakes, speeds up and corners. Worked out from speed and
/// direction, so that it does not matter how the RaceBox is mounted.
class Grip {
  /// In g. [forward] is positive when speeding up, [right] in a right turn.
  double forward = 0, right = 0;

  double get total => sqrt(forward * forward + right * right);

  /// The hardest so far.
  double peak = 0;

  /// The hardest so far in each direction, clockwise from straight ahead.
  final List<double> reach = List.filled(directions, 0);
  static const directions = 36;

  /// The last two seconds, the newest last.
  final List<({double forward, double right})> trail = [];

  static const _gravity = 9.81;

  /// Seconds over which bumps and GPS noise are evened out.
  static const _calm = 0.15;

  /// More than a kart can do, so it is a jump of the GPS.
  static const _most = 4.0;

  Sample? _last;

  void add(Sample s) {
    if (!s.usable) return;
    final last = _last;
    if (last != null && s.timeUs <= last.timeUs) return;
    _last = s;
    if (last == null) return;
    final seconds = (s.timeUs - last.timeUs) / 1e6;
    if (seconds > 0.5) {
      forward = right = 0;
      trail.clear();
      return;
    }
    final along = (s.speed - last.speed) / seconds / _gravity;
    final turn = s.headingKnown && last.headingKnown
        ? ((s.heading - last.heading + 180) % 360 - 180) * pi / 180 / seconds
        : 0.0;
    final across = turn * (s.speed + last.speed) / 2 / _gravity;
    if (along.abs() > _most || across.abs() > _most) return;
    final part = 1 - exp(-seconds / _calm);
    forward += (along - forward) * part;
    right += (across - right) * part;
    trail.add((forward: forward, right: right));
    if (trail.length > 50) trail.removeAt(0);
    peak = max(peak, total);
    final direction =
        (atan2(right, forward) / (2 * pi) * directions).round() % directions;
    reach[direction] = max(reach[direction], total);
  }
}
