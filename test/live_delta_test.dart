import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/analysis.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/live_delta.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/store.dart';

import 'support/fake_device.dart';
import 'support/kart_simulator.dart';

final track = batalha.layouts.first;

List<Sample> drive(int laps) {
  final sim = RaceSimulator(
    batalha.outline,
    laps: laps,
    mistakes: exampleMistakes,
    noiseMetres: 0.05,
  );
  return [for (var i = 0; i / 25 < sim.duration; i++) sim.sampleAt(i / 25)];
}

void main() {
  test('the live delta is the one the finished lap shows', () {
    final samples = drive(4);
    final timer = LapTimer(track);
    final live = LiveDelta(timer);
    final seen = <int, double?>{};
    final references = <int, int>{};
    for (final s in samples) {
      live.add(s, timer.add(s));
      seen[s.timeUs] = live.seconds;
      if (live.reference case final r?) {
        references[timer.currentLapNumber] = r.lap.number;
      }
    }
    // Every lap against the best one before it. Laps 2 and 4 are new bests.
    expect(references, {2: 1, 3: 2, 4: 2, 5: 4});

    for (final (number, ref) in [(2, 1), (3, 2), (4, 2)]) {
      final done = LapComparison(
        LapTrace.build(samples, timer.laps[number - 1], track.finish)!,
        LapTrace.build(samples, timer.laps[ref - 1], track.finish)!,
      );
      for (var i = 2; i < done.lap.length - 2; i++) {
        final us = done.lap.lap.startUs + (done.lap.time[i] * 1e6).round();
        final at = seen[us] ?? seen[us + 1] ?? seen[us - 1];
        expect(at, isNotNull);
        expect(at!, closeTo(done.delta[i], 0.03));
      }
    }
  });

  test('the prediction meets the real lap time at the line', () {
    final timer = LapTimer(track);
    final live = LiveDelta(timer);
    int? before;
    var checked = 0;
    for (final s in drive(5)) {
      final lap = timer.add(s);
      if (lap != null && before != null) {
        expect(before / 1e6, closeTo(lap.durationUs / 1e6, 0.03));
        checked++;
      }
      live.add(s, lap);
      before = live.predictedUs;
    }
    expect(checked, 4);
  });

  test('no delta before there is a lap to compare with', () {
    final timer = LapTimer(track);
    final live = LiveDelta(timer);
    for (final s in drive(1)) {
      live.add(s, timer.add(s));
      if (timer.laps.isEmpty) expect(live.seconds, isNull);
    }
    expect(live.reference!.lap.number, 1);
  });

  test('no delta in the pit lane, and it returns on the next lap', () {
    final timer = LapTimer(track);
    final live = LiveDelta(timer);
    var wentAway = false;
    for (final s in drive(3)) {
      // Lap 2 leaves the track for a while.
      final away =
          timer.currentLapNumber == 2 &&
          timer.currentLapUs! > 20e6 &&
          timer.currentLapUs! < 25e6;
      final moved = away
          ? Sample(
              timeUs: s.timeUs,
              latitude: s.latitude - 0.0006,
              longitude: s.longitude,
              speed: s.speed,
            )
          : s;
      live.add(moved, timer.add(moved));
      if (away && timer.currentLapUs! > 21e6) {
        wentAway = true;
        expect(live.seconds, isNull);
      }
    }
    expect(wentAway, isTrue);
    expect(live.seconds, isNotNull);
  });

  group('best ever', () {
    late Directory dir;
    late AppController app;
    late FakeDevice kart;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('kartommy');
      app = AppController(Store(dir));
      kart = FakeDevice();
      await app.connect(kart);
      await app.saveTrack(KartSimulator.track);
      await app.startSession();
      kart.drive(0, 245);
      await app.stopSession();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('is used from lap one of the next session', () async {
      expect(app.sessions.single.bestLapUs! / 1e6, closeTo(45.87, 0.002));
      await app.startSession();
      await app.live!.prepared;
      kart.drive(0, 30);
      final delta = app.live!.delta!;
      expect(delta.againstEarlier, isTrue);
      expect(delta.seconds, greaterThan(0.5));
      // This session's own lap takes over, unless best ever was asked for.
      kart.drive(30, 60);
      expect(delta.againstEarlier, isFalse);
      await app.setTarget(DeltaTarget.ever);
      kart.drive(60, 110);
      expect(delta.againstEarlier, isTrue);
      await app.stopSession();

      final again = AppController(Store(dir));
      await again.load();
      expect(again.target, DeltaTarget.ever);
    });

    test('read late, it still gives the right delta', () async {
      await app.startSession();
      kart.drive(0, 20);
      expect(app.live!.delta!.seconds, isNull);
      await app.live!.prepared;
      kart.drive(20, 21);
      final late = app.live!.delta!.seconds!;
      await app.stopSession();
      await app.startSession();
      await app.live!.prepared;
      kart.drive(0, 21);
      expect(late, closeTo(app.live!.delta!.seconds!, 1e-9));
      await app.stopSession();
    });

    test('never comes from simulated laps', () async {
      await app.addExampleSession();
      await app.selectTrack(batalha.layouts.first);
      await app.startSession();
      await app.live!.prepared;
      expect(app.live!.delta!.earlierBest, isNull);
      await app.stopSession();
    });

    test('old session files still open', () {
      final json = app.sessions.single.toJson()..remove('simulated');
      expect(SessionInfo.fromJson(json).simulated, isFalse);
      json['device'] = 'Simulated kart';
      expect(SessionInfo.fromJson(json).simulated, isTrue);
    });
  });
}
