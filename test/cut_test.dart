import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/core/cut.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/racebox_protocol.dart';
import 'package:kartommy/core/sample.dart';

import 'support/kart_simulator.dart';

/// Drives [before] seconds, stands still for [pause], and drives on.
List<Sample> stint(int before, int pause, int after, {bool recorded = true}) {
  final sim = KartSimulator(startUs: 1766000000000000);
  Sample moved(Sample s, int us, {double? speed}) => Sample(
    timeUs: s.timeUs + us,
    latitude: s.latitude,
    longitude: s.longitude,
    speed: speed ?? s.speed,
  );
  final stop = sim.sampleAt(before.toDouble());
  return [
    for (var i = 0; i < before * 25; i++) sim.sampleAt(i / 25),
    if (recorded)
      for (var i = 0; i < pause * 25; i++) moved(stop, i * 40000, speed: 0.3),
    for (var i = before * 25; i < (before + after) * 25; i++)
      moved(sim.sampleAt(i / 25), pause * 1000000),
  ];
}

Uint8List recording(Iterable<Sample> samples) {
  final out = BytesBuilder();
  for (final s in samples) {
    out.add(RaceBoxProtocol.frame(0xFF, 0x01, encodeLiveData(s)));
  }
  return out.takeBytes();
}

void main() {
  for (final recorded in [true, false]) {
    test('finds the stop, ${recorded ? 'recorded' : 'as a hole'}', () {
      final samples = stint(120, 90, 150, recorded: recorded);
      final timer = LapTimer.replay(KartSimulator.track, samples);
      final points = cutPoints(samples, timer);
      final stop = points.singleWhere((p) => p.stopUs != null);
      expect(stop.stopUs, closeTo(90e6, 1e5));
      expect(stop.timeUs - samples.first.timeUs, closeTo(165e6, 1e5));
      expect(stop.lap, 3);
      // The start of every lap, and the end of the last one.
      expect(points.length, timer.laps.length + 2);
    });
  }

  test('without laps there is a place to cut every ten seconds', () {
    final points = cutPoints(stint(60, 0, 0), null);
    expect(points, hasLength(5));
  });

  test('cutting at a line keeps every lap on one side', () {
    // As they come out of a recording, which rounds a little.
    final all = recording(stint(300, 0, 0));
    final samples = [
      for (final m in RaceBoxParser().add(all)) decodeLiveData(m.payload),
    ];
    final laps = LapTimer.replay(KartSimulator.track, samples).laps;
    List<int> times(RecordingPart p) => [
      for (final l in LapTimer.replay(KartSimulator.track, [
        for (final m in RaceBoxParser().add(p.bytes)) decodeLiveData(m.payload),
      ]).laps)
        l.durationUs,
    ];
    final from = laps[1].startUs, to = laps[3].endUs;
    final part = cutPart(all, from, to);
    final rest = cutOut(all, from, to)!;
    expect(
      [...times(rest[0]), ...times(part), ...times(rest[1])],
      [for (final l in laps) l.durationUs],
    );
    expect(times(part), hasLength(3));
    // Its neighbours are left alone, and doing it again changes nothing.
    for (final p in rest) {
      expect(cutOut(p.bytes, from, to), isNull);
    }
    // Next to nothing is not kept.
    expect(cutOut(all, samples.first.timeUs + 2000000, null), isEmpty);
    expect(cutOut(all, null, null), isEmpty);
  });

  test('samples from before the GPS knew the time belong to the start', () {
    final samples = stint(60, 0, 0);
    final early = [
      for (final s in samples.take(50))
        Sample(
          timeUs: 0,
          latitude: s.latitude,
          longitude: s.longitude,
          timeValid: false,
        ),
    ];
    final all = recording([...early, ...samples]);
    final middle = samples[750].timeUs;
    final a = cutPart(all, null, middle), b = cutPart(all, middle, null);
    expect(a.firstUs, samples.first.timeUs);
    expect(b.bytes.length ~/ 88, 750 + 25);
    expect(a.bytes.length ~/ 88, 50 + 750 + 26);
  });
}
