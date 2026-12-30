import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/analysis.dart';
import 'package:kartommy/core/kart.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/live_delta.dart';
import 'package:kartommy/core/motion.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/device/kart_device.dart';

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

  test('the parts of a lap add up to what the whole lap lost', () {
    final timer = LapTimer(track);
    final live = LiveDelta(timer);
    var checked = 0;
    for (final s in drive(4)) {
      final reference = live.reference;
      final lap = timer.add(s);
      live.add(s, lap);
      if (live.reference == null) {
        expect(live.partLosses, isEmpty);
        expect(live.referenceSpeed, isNull);
        continue;
      }
      // As many as the lap to beat had finished at this place.
      final at = live.referenceTime!, whole = live.reference!.time.last;
      final done = (at / whole * LiveDelta.parts).floor();
      expect(live.partLosses, hasLength(min(done, LiveDelta.parts - 1)));
      // The same driver at the same place, even in the mistakes.
      expect(live.referenceSpeed, closeTo(s.speed, 7));
      if (lap == null || reference == null) continue;
      final losses = live.lastPartLosses;
      expect(losses, hasLength(LiveDelta.parts));
      expect(losses, everyElement(isNotNull));
      expect(
        losses.fold(0.0, (sum, loss) => sum + loss!),
        closeTo((lap.durationUs - reference.lap.durationUs) / 1e6, 1e-6),
      );
      checked++;
    }
    expect(checked, 3);
  });

  test('the ghost drives the best lap with a head start', () {
    final timer = LapTimer(track);
    final live = LiveDelta(timer);
    for (final s in drive(3)) {
      live.add(s, timer.add(s));
      final now = live.ghostAt(s.timeUs, 0.3), delta = live.seconds;
      if (live.reference == null) {
        expect(now, isNull);
        continue;
      }
      final lap = live.reference!;
      final into = timer.currentLapUs! / 1e6;
      expect(now, closeTo((into + 0.3) % lap.time.last, 1e-6));
      // Where the kart is as fast as the best lap, the ghost is 300 ms away.
      if (delta != null && into + 0.3 < lap.time.last) {
        expect(now! - (into - delta), closeTo(delta + 0.3, 1e-6));
      }
    }
    expect(live.reference, isNotNull);
    // It gets to the line first and drives on.
    final end = timer.lapStartUs! + live.reference!.lap.durationUs;
    expect(live.ghostAt(end, 0.3), closeTo(0.3, 0.001));
  });

  test('the kart moves evenly between uneven readings', () {
    final finish = track.finish;
    final motion = KartMotion(finish.latitude, finish.longitude);
    final samples = drive(1);
    // Bluetooth brings two readings at once every 80 ms.
    int arrives(int i) => (i ~/ 2) * 80000 + 80000;
    var worst = 0.0;
    KartPlace? before;
    for (var ms = 0; ms < 40000; ms += 16) {
      for (var i = 0; i < samples.length; i++) {
        final at = arrives(i) ~/ 1000;
        if (at > ms - 16 && at <= ms) motion.add(samples[i], ms * 1000);
      }
      final now = motion.at(ms * 1000);
      if (now == null) continue;
      if (before != null && ms > 7000) {
        final speed = now.at.distanceTo(before.at) / 0.016;
        final real = samples[ms ~/ 40].speed;
        worst = max(worst, (speed - real).abs());
      }
      before = now;
    }
    // Without the filling in it would stand still and then jump 80 ms.
    expect(worst, lessThan(12));
    // And stops when no more readings come.
    expect(motion.at(50000000)!.at, motion.at(60000000)!.at);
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

    test('is kept apart for each kart', () async {
      // The first session has no kart yet.
      await app.selectKart('390 cc');
      expect(app.bestHere, isNull);
      await app.startSession();
      await app.live!.prepared;
      expect(app.live!.info.kart, '390 cc');
      expect(app.live!.delta!.earlierBest, isNull);
      await app.stopSession();

      final first = app.sessions.last;
      await app.setKart([first], '390 cc');
      expect(app.bestHere, first.bestLapUs);
      await app.startSession();
      await app.live!.prepared;
      expect(app.live!.delta!.earlierBest, isNotNull);
      await app.stopSession();
      await app.selectKart('270 cc');
      expect(app.bestHere, isNull);

      // Remembered per place, and saved with the sessions.
      await app.selectTrack(batalha.layouts.first);
      expect(app.selectedKart, isNull);
      expect(app.kartsAt(app.selectedTrack), ['270 cc', '390 cc']);
      await app.selectKart('390 cc');
      await app.selectTrack(batalha.layouts.last);
      expect(app.selectedKart, '390 cc');
      final again = AppController(Store(dir));
      await again.load();
      expect(again.selectedKart, '390 cc');
      expect(again.sessions.last.kart, '390 cc');
      await again.selectTrack(KartSimulator.track);
      expect(again.selectedKart, '270 cc');
    });

    test('kart names are tidied and compared loosely', () {
      expect(tidyKart(' 390CC '), '390 cc');
      expect(tidyKart('270'), '270 cc');
      expect(tidyKart('Sodi  RT8'), 'Sodi RT8');
      expect(tidyKart(' - '), isNull);
      expect(tidyKart(7), isNull);
      expect(tidyKart('x' * 99), hasLength(maxKartName));
      expect(sameKart('Sodi RT8', 'sodi-rt8'), isTrue);
      expect(sameKart('270 cc', '390 cc'), isFalse);
      expect(sameKart(null, '390 cc'), isFalse);
      // Old sessions stay as they were, so they are not all sent again.
      expect(app.sessions.single.toJson().containsKey('kart'), isFalse);
    });

    test('never comes from simulated laps', () async {
      await app.addExampleSession();
      await app.selectTrack(batalha.layouts.first);
      await app.startSession();
      await app.live!.prepared;
      expect(app.live!.delta!.earlierBest, isNull);
      await app.stopSession();
    });

    test('of a simulated drive is a real lap when there is one', () async {
      final example = await app.addExampleSession();
      await app.selectTrack(track);
      await app.selectKart(example.kart);
      Future<int?> compared() async {
        final simulator = SimulatedDevice();
        await app.connect(simulator);
        await app.startSession();
        await app.live!.prepared;
        final best = app.live!.delta!.earlierBest?.lap.durationUs;
        await app.stopSession();
        return best;
      }

      // Its time was taken before the readings were rounded for the file.
      expect(await compared(), closeTo(example.bestLapUs!, 1000));

      await app.connect(kart);
      await app.startSession();
      kart.send(drive(2));
      await app.stopSession();
      final real = app.bestHere!;
      // Also when the simulated kart was faster.
      expect(real, greaterThan(example.bestLapUs!));
      expect(await compared(), real);
      await app.connect(kart);
    });

    test('old session files still open', () {
      final json = app.sessions.single.toJson()..remove('simulated');
      expect(SessionInfo.fromJson(json).simulated, isFalse);
      json['device'] = 'Simulated kart';
      expect(SessionInfo.fromJson(json).simulated, isTrue);
    });
  });
}
