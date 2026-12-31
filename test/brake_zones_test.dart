import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/analysis.dart';
import 'package:kartommy/core/brake_zones.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/racebox_protocol.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/core/weather.dart';
import 'package:kartommy/data/store.dart';

final track = batalha.layouts.first;

List<Sample> drive({
  int laps = 5,
  double noise = 0.05,
  List<Mistake> mistakes = const [],
  int startUs = 0,
}) {
  final sim = RaceSimulator(
    batalha.outline,
    laps: laps,
    noiseMetres: noise,
    mistakes: mistakes,
    startUs: startUs,
  );
  return [for (var i = 0; i / 25 < sim.duration; i++) sim.sampleAt(i / 25)];
}

List<LapTrace> traces(List<Sample> samples, [Track? on]) => [
  for (final lap in LapTimer.replay(on ?? track, samples).laps)
    LapTrace.build(samples, lap, (on ?? track).finish)!,
];

void main() {
  test('finds where a simulated kart begins and stops braking', () {
    final samples = drive(noise: 0);
    final laps = traces(samples);
    final found = BrakeZones.of(laps)!;
    final brakes = found.zones.where((z) => z.kind == ZoneKind.brake).toList();
    expect(brakes, isNotEmpty);
    // The simulator brakes with 0.6 g and nothing in between, so the speed
    // itself tells where that begins and ends.
    final lap = found.laps.first;
    double forceAt(double metres) {
      final t = lap.timeAt(metres), a = lap.at(t - 0.1), b = lap.at(t + 0.1);
      return (lap.speed[b.$1] - lap.speed[a.$1]) /
          (lap.time[b.$1] - lap.time[a.$1]);
    }

    for (final z in brakes) {
      expect(z.starts, hasLength(5));
      expect(forceAt(z.from + 3), lessThan(-3), reason: '${z.from}');
      expect(forceAt(z.from - 4), greaterThan(-2), reason: '${z.from}');
      expect(forceAt(z.to + 4), greaterThan(-3), reason: '${z.to}');
    }
  });

  test('the zones hardly move with GPS noise', () {
    // Places instead of metres driven, because noise makes a lap look longer.
    List<(double, double)> starts(double noise) => [
      for (final z in BrakeZones.of(traces(drive(noise: noise)))!.zones)
        if (z.kind == ZoneKind.brake) z.line.first,
    ];
    final clean = starts(0), noisy = starts(0.1);
    expect(noisy, hasLength(clean.length));
    for (final (lat, lon) in clean) {
      final away = [
        for (final (a, b) in noisy) toMetres(a, b, lat, lon).magnitude,
      ].reduce(min);
      expect(away, lessThan(1.5));
    }
  });

  test('a zone may go across the start line', () {
    final there = BrakeZones.of(traces(drive()))!.zones
        .firstWhere((z) => z.kind == ZoneKind.brake);
    // The start line in the middle of that zone.
    final (lat, lon) = there.line[there.line.length ~/ 2];
    final (nextLat, nextLon) = there.line[there.line.length ~/ 2 + 1];
    final way = toMetres(nextLat, nextLon, lat, lon);
    final heading = atan2(way.x, way.y) * 180 / pi;
    final moved = track.copyWithFinish(
      Gate(latitude: lat, longitude: lon, heading: heading % 360),
    );
    final found = BrakeZones.of(traces(drive(laps: 6), moved))!;
    final across = found.zones.where(
      (z) => z.kind == ZoneKind.brake && z.from > z.to,
    );
    expect(across, hasLength(1));
    expect(across.single.line.length, closeTo(there.line.length, 3));
  });

  test('slow laps do not count, and a few laps are not enough', () {
    final samples = drive(
      mistakes: const [Mistake(lap: 2, at: 300, grip: 0.05, length: 60)],
    );
    final all = traces(samples);
    final found = BrakeZones.of(all)!;
    expect([for (final l in found.laps) l.lap.number], isNot(contains(2)));
    expect(BrakeZones.of(all.take(2)), isNull);
    expect(BrakeZones.of(const []), isNull);
  });

  group('laps on the phone', () {
    late Directory dir;
    late AppController app;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('kartommy');
      app = AppController(Store(dir));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> add(
      String id,
      List<Sample> samples, {
      Weather? weather,
      bool simulated = false,
    }) async {
      var info = SessionInfo(
        id: id,
        startedAt: DateTime(2026),
        deviceName: '',
        track: track,
        weather: weather,
        simulated: simulated,
      );
      final recorder = await app.store.record(info);
      for (final s in samples) {
        recorder.add(RaceBoxProtocol.frame(0xFF, 0x01, encodeLiveData(s)));
      }
      await recorder.close();
      info = info.withLaps(track, LapTimer.replay(track, samples));
      app.sessions = [...app.sessions, info];
    }

    test('come from the fastest sessions, without wet ones', () async {
      final slow = [
        for (var lap = 1; lap <= 5; lap++)
          Mistake(lap: lap, at: 300, grip: 0.8, length: 40),
      ];
      await add('slow', drive(mistakes: slow));
      await add('wet', drive(laps: 3), weather: Weather.wet);
      await add('simulated', drive(laps: 3), simulated: true);
      await add('fast', drive(laps: 3), weather: Weather.clear);
      final sources = app.lapSources(track);
      expect([for (final s in sources) s.info.id], ['fast', 'slow']);
      final found = (await app.findZones(track, sources))!;
      expect(found.laps, hasLength(5));
      expect(found.laps[2].time.last, lessThan(found.laps[3].time.last));
    });

    test('are simulated ones when there is nothing else', () async {
      await add('simulated', drive(laps: 3), simulated: true);
      expect(app.lapSources(track), hasLength(1));
      expect(app.lapSources(batalha.layouts.last), isEmpty);
    });

    test('a recording that is gone is skipped', () async {
      await add('gone', drive(laps: 3));
      app.store.dataFile('gone').deleteSync();
      expect(await app.findZones(track, app.lapSources(track)), isNull);
    });

    test('the switch is remembered', () async {
      expect(app.assistance, isFalse);
      await app.setAssistance(true);
      final again = AppController(app.store);
      await again.load();
      expect(again.assistance, isTrue);
    });
  });
}
