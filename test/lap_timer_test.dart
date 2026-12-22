import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/simulator.dart';
import 'package:kartommy/core/track.dart';

const laps = [48.2, 46.9, 46.137, 45.871];

Iterable<Sample> drive(
  KartSimulator sim,
  double seconds, {
  double offset = 0,
}) sync* {
  for (var i = 0; i / 25 < seconds; i++) {
    yield sim.sampleAt(i / 25 + offset);
  }
}

void main() {
  test('times laps to within 2 ms with a clean signal', () {
    for (final offset in [0.0, 0.007, 0.019, 0.033]) {
      final t = LapTimer.replay(
        KartSimulator.track,
        drive(KartSimulator(lapSeconds: laps), 195, offset: offset),
      );
      expect(t.laps, hasLength(4));
      for (var i = 0; i < 4; i++) {
        expect(t.laps[i].durationUs / 1e6, closeTo(laps[i], 0.002));
        expect(
          t.laps[i].sectorsUs.fold<int>(0, (a, b) => a + b!),
          t.laps[i].durationUs,
        );
      }
      expect(t.best!.number, 4);
      expect(t.currentLapNumber, 5);
    }
  });

  test('5 cm of random GPS noise costs at most 20 ms', () {
    for (var seed = 0; seed < 20; seed++) {
      final t = LapTimer.replay(
        KartSimulator.track,
        drive(
          KartSimulator(lapSeconds: laps, noiseMetres: 0.05, seed: seed),
          195,
        ),
      );
      expect(t.laps, hasLength(4));
      for (var i = 0; i < 4; i++) {
        expect(t.laps[i].durationUs / 1e6, closeTo(laps[i], 0.02));
      }
    }
  });

  test('ignores the line when crossed the wrong way', () {
    final reversed = Track(
      id: 'r',
      name: 'r',
      finish: KartSimulator.track.finish.copyWith(
        heading: (KartSimulator.track.finish.heading + 180) % 360,
      ),
    );
    final t = LapTimer.replay(
      reversed,
      drive(KartSimulator(lapSeconds: laps), 195),
    );
    expect(t.running, isFalse);
    expect(t.laps, isEmpty);
  });

  test('a parked kart on the line does not make laps', () {
    final f = KartSimulator.track.finish;
    final t = LapTimer(KartSimulator.track);
    for (var i = 0; i < 5000; i++) {
      final (lat, lon) = fromMetres(
        i.isEven ? 0.5 : -0.5,
        i.isEven ? 0.5 : -0.5,
        f.latitude,
        f.longitude,
      );
      t.add(
        Sample(timeUs: i * 40000, latitude: lat, longitude: lon, speed: 0.3),
      );
    }
    expect(t.running, isFalse);
  });

  test('a dropout over the line marks both laps approximate, not best', () {
    // Lap 1 ends 53.02 s in; lose the signal around that moment.
    final samples = drive(
      KartSimulator(lapSeconds: laps),
      195,
    ).where((s) => s.timeUs < 52000000 || s.timeUs > 54000000);
    final t = LapTimer.replay(KartSimulator.track, samples);
    expect([for (final l in t.laps) l.approximate], [true, true, false, false]);
    expect(t.best!.approximate, isFalse);
  });

  test('a missed sector line leaves a gap but keeps the lap time', () {
    final s = KartSimulator.track.sectors;
    final track = Track(
      id: 'm',
      name: 'm',
      finish: KartSimulator.track.finish,
      sectors: [
        Gate(
          latitude: s[0].latitude + 1,
          longitude: s[0].longitude,
          heading: 0,
        ),
        s[1],
      ],
    );
    final t = LapTimer.replay(
      track,
      drive(KartSimulator(lapSeconds: laps), 100),
    );
    expect(t.laps.first.sectorsUs[0], isNull);
    expect(t.laps.first.sectorsUs[1], isNull);
    expect(t.laps.first.sectorsUs[2], isNotNull);
    expect(t.laps.first.durationUs / 1e6, closeTo(48.2, 0.002));
  });

  test('samples without a fix are ignored', () {
    final t = LapTimer(KartSimulator.track);
    t.add(
      const Sample(timeUs: 1, latitude: 0, longitude: 0, positionValid: false),
    );
    expect(t.currentLapUs, isNull);
  });

  test('formats times', () {
    expect(formatLap(62345678), '1:02.345');
    expect(formatLap(9007000), '9.007');
    expect(formatLap(null), '–');
    expect(formatDelta(-123400), '−0.123');
  });
}
