import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/core/consistency.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/venues.dart';

SessionLaps session(int laps, List<Mistake> mistakes, {double noise = 0}) {
  final sim = RaceSimulator(
    batalha.outline,
    laps: laps,
    mistakes: mistakes,
    noiseMetres: noise,
  );
  final List<Sample> samples = [
    for (var i = 0; i / 25 < sim.duration; i++) sim.sampleAt(i / 25),
  ];
  return SessionLaps(LapTimer.replay(batalha.layouts.first, samples), samples);
}

void main() {
  test('finds the corner that is driven differently', () {
    // T6 goes wrong on two of the five laps.
    final s = session(5, const [
      Mistake(lap: 2, at: 385, grip: 0.8, offset: -2.2, length: 30),
      Mistake(lap: 4, at: 385, grip: 0.9),
    ]);
    expect(s.laps, hasLength(5));
    final corners = SessionLaps.corners(s.laps);
    final worst = corners.first;
    expect(worst.name, 'T6');
    expect(worst.worst.number, 2);
    expect(worst.seconds, hasLength(5));
    expect(worst.range, greaterThan(0.3));
    expect(worst.lineMetres, closeTo(2.2, 0.6));
    expect(worst.fastest - worst.slowest, greaterThan(0.5));
    expect(corners[1].deviation, lessThan(worst.deviation / 2));

    // Without the two bad laps there is nothing left to report.
    final good = s.laps.where((c) => !{2, 4}.contains(c.lap.lap.number));
    for (final c in SessionLaps.corners(good)) {
      expect(c.deviation, lessThan(0.03), reason: c.name);
    }
    expect(SessionLaps.lapDeviation(good), lessThan(0.03));
  });

  test('the corners of a lap add up to its gap', () {
    final s = session(6, exampleMistakes, noise: 0.05);
    final corners = SessionLaps.corners(s.laps);
    for (final c in s.laps) {
      final sum = [for (final z in corners) z.seconds[c.lap.lap]!]
          .reduce((a, b) => a + b);
      expect(sum, closeTo(c.delta.last, 0.05));
    }
  });

  test('a spin does not count as being on pace', () {
    final s = session(3, const [Mistake(lap: 2, at: 385, grip: 0.05)]);
    expect([for (final c in s.laps) s.isOnPace(c)], [true, false, true]);
  });

  test('one lap or none: nothing to measure, and no errors', () {
    expect(session(1, const []).laps, hasLength(1));
    expect(SessionLaps.corners(session(1, const []).laps), isEmpty);
    expect(SessionLaps.lapDeviation(const []), 0);
  });
}
