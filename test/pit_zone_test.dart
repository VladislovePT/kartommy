import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/core/pit_zone.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/simulated_drive.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/venues.dart';

const _lat = 39.664, _lon = -8.85;

/// A lane that goes 60 m north and is 6 m wide.
final _zone = PitZone.box(_lat, _lon, 0, length: 60);

/// Drives a RaceBox about at 25 readings a second.
class _Ride {
  final detector = PitDetector(_zone);
  final events = <PitEvent>[];
  double x = 0, y = -100;
  double t = 1000;

  /// What GPS says it is off by, in metres.
  double accuracy = 0.5;

  void _send(double speed) {
    final (lat, lon) = fromMetres(x, y, _lat, _lon);
    final e = detector.add(
      Sample(
        timeUs: (t * 1e6).round(),
        latitude: lat,
        longitude: lon,
        speed: speed,
        horizontalAccuracy: accuracy,
      ),
    );
    if (e != null) events.add(e);
  }

  /// In a straight line, in metres and km/h.
  void go(double toX, double toY, double kmh) {
    final from = (x, y), v = kmh / 3.6, begin = t;
    final way = (toX - x) * (toX - x) + (toY - y) * (toY - y);
    final takes = way == 0 ? 0 : sqrt(way) / v;
    while (t - begin < takes) {
      final f = (t - begin) / takes;
      x = from.$1 + (toX - from.$1) * f;
      y = from.$2 + (toY - from.$2) * f;
      _send(v);
      t += 0.04;
    }
    x = toX;
    y = toY;
  }

  void stand(double seconds) {
    for (final end = t + seconds; t < end; t += 0.04) {
      _send(0.1);
    }
  }
}

void main() {
  test('the zone knows what is in it and where its edge is', () {
    bool has(double x, double y) {
      final (lat, lon) = fromMetres(x, y, _lat, _lon);
      return _zone.contains(lat, lon);
    }

    expect(has(0, 0), isTrue);
    expect(has(2.9, 29.9), isTrue);
    expect(has(3.1, 0), isFalse);
    expect(has(0, 30.1), isFalse);
    expect(_zone.edgeDistance(_lat, _lon), closeTo(3, 1e-3));
    final (a, b) = fromMetres(0, -40, _lat, _lon);
    expect(_zone.crossing(a, b, _lat, _lon), closeTo(0.25, 1e-6));
    expect(_zone.crossing(_lat, _lon, a, b), closeTo(0.75, 1e-6));
    expect(PitZone.parse(_zone.toJson())!.corners, _zone.corners);
    expect(
      PitZone.parse([
        [1, 2],
      ]),
      isNull,
    );
    expect(PitZone.parse('x'), isNull);
  });

  test('a stop counts from edge to edge, in both directions', () {
    for (final way in [1.0, -1.0]) {
      final r = _Ride()..y = -100 * way;
      final start = r.t;
      r.go(0, 0, 20);
      expect(r.events.single.move, PitMove.entered);
      expect(
        r.events.single.atUs / 1e6,
        closeTo(start + 70 / (20 / 3.6), 0.01),
      );
      r.stand(120);
      final leaves = r.t;
      r.go(0, 100 * way, 25);
      expect(r.events, hasLength(2));
      expect(r.events.last.move, PitMove.left);
      expect(r.events.last.atUs / 1e6, closeTo(leaves + 30 / (25 / 3.6), 0.05));
      expect(r.events.any((e) => e.approximate), isFalse);
    }
  });

  test('racing past, even where GPS puts it in the zone, is no stop', () {
    final r = _Ride()
      ..go(2, -30, 50)
      ..go(2, 100, 45)
      // Slowly beside it, half a metre in: a yellow flag.
      ..go(2.6, -30, 60)
      ..go(2.6, 100, 18)
      // And a spin on the track.
      ..go(8, 0, 50)
      ..stand(20);
    expect(r.events, isEmpty);
  });

  test('walking out with the RaceBox does not end the stop', () {
    final r = _Ride()..go(0, 0, 20);
    r
      ..stand(5)
      ..go(-12, 0, 5)
      ..stand(30)
      ..go(0, 0, 9)
      ..stand(5);
    expect(r.events, hasLength(1));
    final leaves = r.t;
    r.go(0, 100, 20);
    expect(r.events, hasLength(2));
    expect(r.events.last.atUs / 1e6, closeTo(leaves + 30 / (20 / 3.6), 0.05));
  });

  test('GPS that wanders off below a roof does not end the stop', () {
    final r = _Ride()..go(0, 0, 20);
    r
      ..accuracy = 8
      ..go(15, 0, 30)
      ..go(-10, 5, 25)
      ..go(0, 10, 20)
      ..accuracy = 0.5;
    expect(r.events, hasLength(1));
    r.go(0, 100, 25);
    expect(r.events.last.move, PitMove.left);
  });

  test('starting from the pit is no stop, coming back is', () {
    final r = _Ride()
      ..y = 0
      ..stand(60)
      ..go(10, 0, 4)
      ..go(0, 0, 4)
      ..stand(5);
    expect(r.events, isEmpty);
    r
      ..go(0, 200, 40)
      ..go(0, 0, 20);
    expect(r.events.single.move, PitMove.entered);
  });

  test('after an undo it waits for the next time in', () {
    final r = _Ride()..go(0, 0, 20);
    r.detector.follow(inPit: false);
    r.stand(30);
    expect(r.events, hasLength(1));
    r
      ..go(0, 200, 40)
      ..go(0, 0, 20);
    expect(r.events, hasLength(2));
    expect(r.events.last.move, PitMove.entered);
  });

  test('the team pressed the button before the kart was in', () {
    final r = _Ride()..go(0, -60, 50);
    r.detector.follow(inPit: true);
    r
      ..go(0, 0, 40)
      ..stand(10);
    expect(r.events, isEmpty);
    r.go(0, 100, 40);
    expect(r.events.single.move, PitMove.left);
  });

  test('without GPS under a roof the moment is a guess', () {
    final r = _Ride()..go(0, 0, 20);
    r
      ..stand(10)
      ..t += 60
      ..y = 60
      ..go(0, 160, 40);
    expect(r.events.last.move, PitMove.left);
    expect(r.events.last.approximate, isTrue);
  });

  group('the simulated kart at Batalha', () {
    RaceSimulator sim({double noise = 0.03}) => RaceSimulator(
      batalha.outline,
      startUs: 1766000000000000,
      mistakes: exampleMistakes,
      noiseMetres: noise,
    );

    test('comes in only when asked, without a jump', () {
      final drive = SimulatedDrive(
        sim(),
        pitStop: () => const Duration(seconds: 30),
      );
      final detector = PitDetector(batalha.pit!);
      final events = <PitEvent>[];
      Sample? before;
      for (var i = 0; i < 25 * 420; i++) {
        final s = drive.sampleAt(i / 25);
        if (before != null) {
          expect(s.timeUs - before.timeUs, closeTo(40000, 1));
          final moved = toMetres(
            s.latitude,
            s.longitude,
            before.latitude,
            before.longitude,
          ).magnitude;
          expect(moved, lessThan(3), reason: 'at ${i / 25} s');
        }
        before = s;
        if (detector.add(s) case final e?) events.add(e);
      }
      expect(events.length, greaterThanOrEqualTo(4));
      for (var i = 0; i + 1 < events.length; i += 2) {
        expect(events[i].move, PitMove.entered);
        expect(events[i + 1].move, PitMove.left);
        expect(
          (events[i + 1].atUs - events[i].atUs) / 1e6,
          inInclusiveRange(55, 62),
        );
      }
    });

    test('is never in the pit while it races, also with poor GPS', () {
      for (final noise in [0.03, 2.5]) {
        final drive = SimulatedDrive(sim(noise: noise), pitStop: () => null);
        final detector = PitDetector(batalha.pit!);
        for (var i = 0; i < 25 * 900; i++) {
          expect(detector.add(drive.sampleAt(i / 25)), isNull);
        }
      }
    });
  });
}
