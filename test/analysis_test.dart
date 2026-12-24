import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/core/analysis.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/venues.dart';

List<Sample> drive(RaceSimulator sim) => [
  for (var i = 0; i / 25 < sim.duration; i++) sim.sampleAt(i / 25),
];

LapComparison compare(List<Mistake> mistakes, {double noise = 0}) {
  final samples = drive(
    RaceSimulator(
      batalha.outline,
      laps: 2,
      mistakes: mistakes,
      noiseMetres: noise,
    ),
  );
  final track = batalha.layouts.first;
  final laps = LapTimer.replay(track, samples).laps;
  expect(laps, hasLength(2));
  return LapComparison(
    LapTrace.build(samples, laps[1], track.finish)!,
    LapTrace.build(samples, laps[0], track.finish)!,
  );
}

void main() {
  test(
    'Batalha: the traced outline fits the official length and its lines',
    () {
      final sim = RaceSimulator(batalha.outline, laps: 3);
      // A driven line cuts corners, so it is a little under the official 803 m.
      expect(sim.trackLength, inInclusiveRange(740, 803));
      final timer = LapTimer.replay(batalha.layouts.first, drive(sim));
      expect(timer.laps, hasLength(3));
      for (var n = 1; n <= 3; n++) {
        expect(
          timer.laps[n - 1].durationUs / 1e6,
          closeTo(sim.lapSeconds(n), 0.03),
        );
        expect(timer.laps[n - 1].sectorsUs, everyElement(greaterThan(8000000)));
      }
    },
  );

  test('Batalha anticlockwise: times laps driven the other way only', () {
    final reversed = [
      batalha.outline.first,
      ...batalha.outline.skip(1).toList().reversed,
    ];
    final samples = drive(RaceSimulator(reversed, laps: 2));
    final right = LapTimer.replay(batalha.layouts[1], samples).laps;
    expect(right, hasLength(2));
    expect(right.first.sectorsUs, everyElement(isNotNull));
    expect(LapTimer.replay(batalha.layouts[0], samples).laps, isEmpty);
  });

  // Official or GPS-measured length of the layout that was traced.
  for (final (venue, metres) in [
    (leiria, 1006),
    (alcanede, 632),
    (fatima, 1024),
  ]) {
    test('${venue.name}: the outline fits its length, lines and corners', () {
      final outline = venue.outline;
      expect(
        RaceSimulator(outline, laps: 1).trackLength,
        inInclusiveRange(metres * 0.95, metres),
      );
      for (final (i, layout) in venue.layouts.indexed) {
        final way = i == 0
            ? outline
            : [outline.first, ...outline.skip(1).toList().reversed];
        final sim = RaceSimulator(way, laps: 3);
        final samples = drive(sim);
        final laps = LapTimer.replay(layout, samples).laps;
        expect(laps, hasLength(3));
        for (var n = 1; n <= 3; n++) {
          expect(
            laps[n - 1].durationUs / 1e6,
            closeTo(sim.lapSeconds(n), 0.03),
          );
          expect(laps[n - 1].sectorsUs, hasLength(3));
          expect(laps[n - 1].sectorsUs, everyElement(greaterThan(8000000)));
        }
        for (final other in venue.layouts) {
          if (other == layout) continue;
          expect(LapTimer.replay(other, samples).laps, isEmpty);
        }
      }
      for (final c in venue.corners) {
        final nearest = outline
            .map((p) => toMetres(p.$1, p.$2, c.latitude, c.longitude).magnitude)
            .reduce(min);
        expect(nearest, lessThan(4), reason: c.name);
      }
      expect(venueAt(outline.first.$1, outline.first.$2), same(venue));
    });
  }

  test('two equal laps show no difference', () {
    final c = compare(const [], noise: 0.03);
    expect(
      c.delta.map((d) => d.abs()).reduce((a, b) => a > b ? a : b),
      lessThan(0.03),
    );
    expect(
      c.zones.where((z) => z.lossSeconds > LapComparison.minLoss),
      isEmpty,
    );
    expect(c.zones.expand((z) => z.slips), isEmpty);
  });

  test('finds the corner that was taken too slowly', () {
    final c = compare(const [Mistake(lap: 2, at: 390, grip: 0.8)], noise: 0.03);
    final worst = c.zones.reduce(
      (a, b) => a.lossSeconds > b.lossSeconds ? a : b,
    );
    expect(worst.name, 'T6');
    expect(worst.slips.map((s) => s.kind), contains(SlipKind.cornerSpeed));
    expect(c.delta.last, greaterThan(0.1));
    expect(
      c.delta.last,
      closeTo(c.lap.time.last - c.reference.time.last, 1e-9),
    );
    expect(
      c.zones.fold<double>(0, (sum, z) => sum + z.lossSeconds),
      closeTo(c.delta.last, 0.01),
    );
  });

  test('tells a wide line from a tight one', () {
    // T6 is a right-hander, so left of the line is wide.
    String? line(double offset) =>
        compare([Mistake(lap: 2, at: 390, offset: offset, length: 40)]).zones
            .firstWhere((z) => z.name == 'T6')
            .slips
            .where((s) => s.kind == SlipKind.line)
            .firstOrNull
            ?.text;
    expect(line(-2.5), contains('wider'));
    expect(line(2.5), contains('tighter'));
    expect(line(0.5), isNull);
  });

  test('delta never jumps to a stretch of track running close by', () {
    final c = compare(
      exampleMistakes.where((m) => m.lap == 2).toList(growable: false),
      noise: 0.2,
    );
    for (var i = 1; i < c.delta.length; i++) {
      // Position noise moves it a sample or two; a wrong stretch, by seconds.
      expect((c.delta[i] - c.delta[i - 1]).abs(), lessThan(0.15));
    }
  });

  test('replay: position, time and gap agree', () {
    final c = compare(const [Mistake(lap: 2, at: 390, grip: 0.8)]);
    expect(c.lap.positionAt(-1), c.lap.position(0));
    expect(c.lap.positionAt(999), c.lap.position(c.lap.length - 1));
    expect(c.gapMetres(0, 0), closeTo(0, 0.5));
    // Between two readings the kart is between their positions.
    final t = (c.lap.time[100] + c.lap.time[101]) / 2;
    final (lat, lon) = c.lap.positionAt(t);
    final (a, _) = c.lap.position(100);
    final (b, _) = c.lap.position(101);
    expect(lat, closeTo((a + b) / 2, 1e-9));
    expect(lon, isNot(0));
    // After the mistake the gap is about the delta times the speed.
    final i = c.lap.time.indexWhere((t) => t > c.lap.time.last - 5);
    expect(
      c.gapMetres(c.lap.time[i], c.lap.time[i]),
      closeTo(c.delta[i] * c.lap.speed[i], 1.5),
    );
  });

  test('the direction follows the driven line, also through north', () {
    final lap = compare(const []).lap;
    for (var i = 5; i < lap.length - 5; i += 7) {
      final step = lap.points[i + 1] - lap.points[i - 1];
      final driven = atan2(step.x, step.y) * 180 / pi;
      final off = (lap.heading[i] - driven + 180) % 360 - 180;
      expect(off.abs(), lessThan(15), reason: 'point $i');
      // No jump of a whole turn, which would spin the arrow round.
      expect((lap.heading[i + 1] - lap.heading[i]).abs(), lessThan(30));
    }
  });

  test('a point off the known tracks has no venue', () {
    expect(venueAt(39.6641, -8.8497), same(batalha));
    expect(venueAt(38.75, -9.2), isNull);
  });

  test('corner names are not repeated within a lap', () {
    final names = compare(const []).zones.map((z) => z.name).toList();
    expect(names.toSet(), hasLength(names.length));
    expect(names, containsAll(<String>['T3', 'T6', 'T9', 'T11']));
  });
}
