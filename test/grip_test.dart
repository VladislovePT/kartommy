import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/core/grip.dart';
import 'package:kartommy/core/sample.dart';

void main() {
  /// Two seconds of 25 readings each.
  Grip drive({
    double speed = 15,
    double along = 0,
    double turning = 0,
    double heading = 0,
  }) {
    final grip = Grip();
    for (var i = 0; i < 50; i++) {
      final t = i / 25;
      grip.add(
        Sample(
          timeUs: 1000000 + i * 40000,
          latitude: 0,
          longitude: 0,
          speed: speed + along * t,
          heading: (heading + turning * t) % 360,
        ),
      );
    }
    return grip;
  }

  test('braking, speeding up and corners, whichever way it faces', () {
    final braking = drive(along: -4.905);
    expect(braking.forward, closeTo(-0.5, 0.01));
    expect(braking.right, closeTo(0, 0.01));
    expect(braking.reach[Grip.directions ~/ 2], closeTo(0.5, 0.01));

    // Through north, where the heading starts again at 0.
    final perSecond = 9.81 / 15 * 180 / pi;
    final right = drive(turning: perSecond, heading: 340);
    expect(right.right, closeTo(1, 0.01));
    expect(right.reach[Grip.directions ~/ 4], closeTo(1, 0.01));
    expect(right.peak, closeTo(1, 0.01));
    expect(drive(turning: -perSecond, heading: 20).right, closeTo(-1, 0.01));
    expect(drive(along: 2.4525).forward, closeTo(0.25, 0.01));
  });

  test('a jump of the GPS or a gap is not grip', () {
    final grip = drive();
    Sample at(int us, double speed) =>
        Sample(timeUs: us, latitude: 0, longitude: 0, speed: speed);
    grip.add(at(3000000, 15));
    grip.add(at(3040000, 40));
    grip.add(at(9000000, 0));
    expect(grip.peak, closeTo(0, 0.01));
    expect(grip.trail, isEmpty);
  });
}
