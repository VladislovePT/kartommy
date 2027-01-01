import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/competition/pit_plan.dart';
import 'package:kartommy/competition/pit_watch.dart';
import 'package:kartommy/competition/team_event.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/race_start.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/simulated_drive.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/venues.dart';

/// The qualifying, and noticing when the race starts.
void main() {
  final track = batalha.layouts.first;
  GridWatch watch() => GridWatch(track.finish, batalha.pit!);

  Sample still(int second, {double speed = 0, (double, double)? at}) => Sample(
    timeUs: second * 1000000,
    latitude: at?.$1 ?? track.finish.latitude,
    longitude: at?.$2 ?? track.finish.longitude,
    speed: speed,
  );

  test('the start counts from when the kart last stood still', () {
    final drive = SimulatedDrive(
      RaceSimulator(batalha.outline),
      gridStop: () => const Duration(seconds: 8),
    );
    final grid = watch();
    Sample? last;
    final starts = <(int, int)>[];
    double? jump;
    for (var i = 0; i < 25 * 200; i++) {
      final s = drive.sampleAt(i / 25);
      if (last != null) {
        final way = (s.speed + last.speed) / 2 / 25;
        final d = toMetres(
          s.latitude,
          s.longitude,
          last.latitude,
          last.longitude,
        ).magnitude;
        if ((d - way).abs() > (jump ?? 0)) jump = (d - way).abs();
      }
      last = s;
      if (grid.add(s) == GridMove.launched) {
        starts.add((grid.lastStillUs, s.timeUs));
      }
    }
    expect(starts.length, greaterThanOrEqualTo(2));
    for (final (still, known) in starts) {
      expect(known - still, inInclusiveRange(2000000, 5000000));
    }
    // The simulated kart does not jump about.
    expect(jump, lessThan(0.15));
  });

  test('not a launch: laps, a walk, the pit, a short stand', () {
    final grid = watch();
    final drive = SimulatedDrive(
      RaceSimulator(batalha.outline),
      pitStop: () => const Duration(seconds: 30),
    );
    for (var i = 0; i < 25 * 300; i++) {
      expect(grid.add(drive.sampleAt(i / 25)), isNull);
    }
    final other = watch();
    for (var s = 0; s < 4; s++) {
      expect(other.add(still(s)), isNull);
    }
    expect(other.add(still(4, speed: 12)), isNull);
    expect(other.add(still(8, speed: 12)), isNull);
    for (var s = 10; s < 20; s++) {
      other.add(still(s));
    }
    expect(other.standing, isTrue);
    for (var s = 20; s < 60; s++) {
      expect(other.add(still(s, speed: 2)), isNull);
    }
    // In the pit lane, where GPS is a little off.
    final pit = batalha.pit!;
    final near =
        [
          for (var i = -200; i < 200; i++)
            for (var k = -200; k < 200; k++)
              (
                track.finish.latitude + i * 1e-5,
                track.finish.longitude + k * 1e-5,
              ),
        ].firstWhere((p) {
          final d = pit.edgeDistance(p.$1, p.$2);
          return !pit.contains(p.$1, p.$2) && d > 1 && d < 2;
        });
    final lane = watch();
    for (var s = 0; s < 20; s++) {
      expect(lane.add(still(s, at: near)), isNull);
    }
    // Far away from the start line.
    other.add(still(61, at: (track.finish.latitude + 0.01, 0)));
    expect(other.standing, isFalse);
  });

  final at = DateTime(2027, 1, 23, 10);
  TeamEvent event({Qualifying? qualifying, PitPlan? plan}) => TeamEvent(
    id: 'e1',
    code: 'ABCDEF',
    name: 'Race',
    track: track,
    at: at,
    captain: 'a',
    members: const [],
    kind: plan == null ? EventKind.race : EventKind.endurance,
    qualifying: qualifying,
    pit: SharedPlan(plan: plan),
  );

  test('the times of the qualifying', () {
    const minute = 60000;
    final e = event(
      qualifying: const Qualifying(ms: 15 * minute, breakMs: 5 * minute),
    );
    expect(e.qualifyingTimes, (
      DateTime(2027, 1, 23, 9, 40),
      DateTime(2027, 1, 23, 9, 55),
    ));
    expect(e.begins, DateTime(2027, 1, 23, 9, 40));
    expect(PitWatch.earliestStart(e), DateTime(2027, 1, 23, 9, 55));
    expect(PitWatch.earliestStart(event()), DateTime(2027, 1, 23, 9, 50));
    expect(TeamEvent.parse(e.toJson())!.qualifying, e.qualifying);
    expect(TeamEvent.parse(event().toJson())!.qualifying, isNull);

    EventResult drive(DateTime at, int laps) => EventResult(
      session: 's',
      driver: 'Ana',
      laps: laps,
      bestUs: 60000000,
      at: at,
    );
    final early = DateTime(2027, 1, 23, 9, 41);
    expect(e.isQualifying(drive(early, 10)), isTrue);
    // It went on into the race.
    expect(e.isQualifying(drive(early, 30)), isFalse);
    expect(e.isQualifying(drive(at, 5)), isFalse);
    expect(event().isQualifying(drive(early, 10)), isFalse);
  });

  test('what goes by itself survives being saved', () {
    final plan = PitPlan.fresh(const [PitDriver('a', 'Ana')]);
    expect(PitPlan.parse(plan.toJson())!.auto, isNull);
    final auto = PitPlan.parse(
      plan.copyWith(auto: const Automation(start: true)).toJson(),
    )!.auto!;
    expect((auto.start, auto.stops, auto.swaps), (true, false, false));
  });

  test('the start moves only while nothing else happened', () {
    final plan = PitPlan.fresh(const [PitDriver('a', 'Ana')]).startRace(1000);
    expect(plan.moveStart(1000, 5000).clock.start, 5000);
    expect(plan.moveStart(1000, null).clock.started, isFalse);
    expect(plan.moveStart(999, 5000).clock.start, 1000);
    final later = plan.pitIn(0, 9000);
    expect(later.moveStart(1000, 5000), same(later));
  });
}
