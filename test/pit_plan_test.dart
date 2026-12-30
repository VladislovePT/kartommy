import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/competition/pit_plan.dart';

const _min = PitRules.minute;

void main() {
  final six = [for (var i = 1; i <= 6; i++) PitDriver('d$i', 'Driver $i')];
  PitPlan plan([PitRules rules = const PitRules()]) =>
      PitPlan(rules: rules, drivers: six, stints: const []).replanned(0);

  int minutes(PitPlan p, int i) => (p.planned[i].ms / _min).round();

  group('sharing out the stints', () {
    // What the web version of the pit planner gives for the same races.
    test('with 14 stops in 7 hours everyone drives the same or the most', () {
      final p = plan(), view = p.at(0);
      expect(p.stints, hasLength(15));
      expect(view.warnings.expand((w) => w), isEmpty);
      expect(view.problems, isEmpty);
      // 378 minutes: three drive three times 22, three twice 30.
      expect(
        [for (var i = 0; i < 6; i++) minutes(p, i)],
        [
          22, 22, 22, 30, 30, 30, //
        ],
      );
      expect(p.planned.last.endMs, p.rules.raceMs);
    });

    test('fewest stops', () {
      final p = plan(const PitRules(rotation: Rotation.fewest));
      // 423 / 33 = 12.8.
      expect(p.stints, hasLength(13));
      expect(p.planned.first.ms, closeTo(384 * _min / 13, 2));
      expect(p.planned.first.ms, lessThanOrEqualTo(30 * _min));
    });

    test('equal time', () {
      final p = plan(const PitRules(rotation: Rotation.equal));
      final all = p.at(0).totals.values.map((t) => t.ms).toList();
      for (final ms in all) {
        expect(ms, closeTo(all.first, 100));
      }
      expect(p.at(0).warnings.expand((w) => w), isEmpty);
      final preview = PitView.preview(plan(), Rotation.equal, 0);
      expect(preview.stops, p.stints.length - 1);
    });

    test('too few stops give a warning instead of a wrong plan', () {
      final p = plan(const PitRules(stops: 4)), view = p.at(0);
      expect(p.planned.last.endMs, p.rules.raceMs);
      expect(view.warnings.first.single.text, 'Over 30 min');
      expect(view.problems, ['Driver 6 has no stint.']);
    });

    test('more stops than the race has time for', () {
      final view = plan(const PitRules(raceMs: 30 * _min, stops: 14)).at(0);
      expect(view.warnings.last.map((w) => w.text), contains('No time left'));
    });

    test('one driver alone', () {
      final p = PitPlan.fresh([six.first]);
      expect(p.at(0).warnings[1].single, (
        level: WarningLevel.bad,
        text: 'Same driver again',
      ));
    });
  });

  test('changes to the schedule', () {
    var p = plan().setLength(0, 28 * _min).setDriver(1, 'd4');
    expect(minutes(p, 0), 28);
    expect(p.planned[1].startMs, 31 * _min);
    expect(p.planned[1].driver, 'd4');
    final before = p.planned.last.ms;
    p = p.addStint(0);
    expect(p.stints, hasLength(16));
    expect(p.planned.last.ms, closeTo((before - 3 * _min) / 2, 2));
    p = p.removeStint(15, 0);
    expect(p.planned.last.endMs, p.rules.raceMs);
    p = p.withRules(p.rules.copyWith(minDriveMs: 70 * _min), 0);
    // Only a warning, the own changes stay.
    expect(minutes(p, 0), 28);
    expect(p.at(0).problems, isNotEmpty);
    p = p.withRules(p.rules.copyWith(stops: 13), 0);
    expect(p.stints, hasLength(14));
    expect(minutes(p, 0), isNot(28));
  });

  group('the race', () {
    const start = 1800000000000;
    int at(num minutes) => start + (minutes * _min).round();
    final running = plan().startRace(start);

    test('calls the driver in', () {
      var v = running.at(at(10));
      expect(v.call, BoxCall.none);
      expect(v.boxInMs, closeTo(12 * _min, 5));
      expect(v.limitInMs, 20 * _min);
      expect(running.at(at(20)).call, BoxCall.soon);
      expect(running.at(at(23)).call, BoxCall.now);
      v = running.at(at(31));
      expect(v.call, BoxCall.overLimit);
      // The stops after it shift.
      expect(v.offsetMs, closeTo(9 * _min, 5));
      expect(v.rows[1].startMs, 34 * _min);
    });

    test('a stop, and what is taken back', () {
      var p = running.pitIn(0, at(24));
      // Two people pressed at once.
      expect(p.pitIn(0, at(24.1)), same(p));
      var v = p.at(at(25));
      expect(v.inPit, isTrue);
      expect(v.inPitMs, _min);
      expect(v.index, 0);
      expect(v.next!.driver, 'd2');
      expect(v.offsetMs, closeTo(2 * _min, 5));
      p = p.pitOut(0, at(26));
      v = p.at(at(30));
      expect(v.index, 1);
      expect(v.current.startMs, 26 * _min);
      expect(v.offsetMs, closeTo(_min, 5));
      expect(v.rows.last.endMs, p.rules.raceMs);
      // Seen before somebody else let the kart out.
      expect(p.undoLast(1, inPit: true), same(p));
      p = p.undoLast(1, inPit: false);
      expect(p.clock.inPit, isTrue);
      p = p.undoLast(1, inPit: true);
      expect(p.clock.stops, isEmpty);
    });

    test('a pause stops the clock, also for earlier stops', () {
      var p = running.pitIn(0, at(20)).pitOut(0, at(23)).pause(at(30));
      expect(p.at(at(45)).now, 30 * _min);
      p = p.resume(at(50));
      final v = p.at(at(55));
      expect(v.now, 35 * _min);
      expect(v.current.startMs, 23 * _min);
      expect(p.clock.wallAt(23 * _min, at(55)), at(23));
      expect(p.clock.wallAt(40 * _min, at(55)), at(60));
    });

    test('times in the log can be put right', () {
      var p = running.pitIn(0, at(24)).pitOut(0, at(27));
      final now = at(60);
      expect(p.problemWithStart(at(25), now), LogProblem.order);
      p = p.setStart(at(-5), now);
      expect(p.at(now).now, 65 * _min);
      expect(p.at(now).rows[0].ms, 29 * _min);
      expect(
        p.problemWithStop(0, (from: at(28), to: at(27)), now),
        LogProblem.order,
      );
      p = p.setStop(0, (from: at(22), to: at(27)), now);
      expect(p.at(now).rows[0].ms, 27 * _min);

      // One was forgotten.
      expect(
        p.problemWithMissed((from: at(26), to: at(29)), now),
        LogProblem.overlap,
      );
      expect(
        p.problemWithMissed((from: at(58), to: at(61)), now),
        LogProblem.future,
      );
      p = p.addMissed((from: at(50), to: at(53)), now);
      expect(p.at(now).index, 2);
      expect(p.at(now).current.driver, 'd3');
      p = p.removeStop(1, (from: at(50), to: at(53)));
      expect(p.at(now).index, 1);
    });

    test('more stops than planned', () {
      var p = plan(const PitRules(raceMs: 60 * _min, stops: 1))
          .startRace(start);
      p = p.pitIn(0, at(20)).pitOut(0, at(23)).pitIn(1, at(40));
      expect(p.stints, hasLength(3));
      expect(p.at(at(41)).next!.driver, 'd3');
      // A mistake.
      expect(p.undoLast(2, inPit: true).stints, hasLength(2));
      p = p.pitOut(1, at(43));
      final v = p.at(at(50));
      expect(v.rows.last.endMs, 60 * _min);
      expect(v.toFlag, isTrue);
      expect(p.at(at(61)).over, isTrue);
    });

    test('planning the rest again keeps what was driven', () {
      var p = running;
      for (var i = 0; i < 5; i++) {
        p = p.pitIn(i, at(30 * i + 27)).pitOut(i, at(30 * i + 30));
      }
      final now = at(155);
      final v = p.at(now);
      // Late, so there is less time at the end.
      p = p.withRules(p.rules.copyWith(stops: 13), now);
      final after = p.at(now);
      expect(after.rows, hasLength(14));
      for (var i = 0; i < 5; i++) {
        expect(after.rows[i].ms, v.rows[i].ms);
        expect(after.rows[i].driver, v.rows[i].driver);
      }
      expect(after.rows.last.endMs, p.rules.raceMs);
      expect(after.warnings.expand((w) => w), isEmpty);
      final all = after.totals.values.map((t) => t.ms / _min);
      expect(all.reduce((a, b) => a + b), closeTo(420 - 13 * 3, 0.01));

      // Someone goes home, someone comes.
      expect(p.removeDriver('d2', now), same(p));
      p = p.addDriver(const PitDriver('d7', 'Driver 7'), now);
      expect(p.at(now).totals['d7']!.stints, greaterThan(0));
      // No more stops.
      p = p.withRules(p.rules.copyWith(stops: 5), now);
      expect(p.stints, hasLength(6));
    });

    test('the strip covers the whole race', () {
      final p = running.pitIn(0, at(24)).pitOut(0, at(28));
      final parts = p.at(at(40)).strip(real: true);
      var x = 0;
      for (final s in parts) {
        expect(s.from, x);
        x = s.to;
      }
      expect(x, p.rules.raceMs);
      expect(parts.where((s) => !s.coming), hasLength(3));
      expect(p.at(at(40)).strip(real: false).first.to, closeTo(22 * _min, 5));
    });

    test('survives being saved', () {
      final p = running
          .pitIn(0, at(24))
          .pitOut(0, at(28))
          .pitIn(1, at(50))
          .pause(at(51));
      final again = PitPlan.parse(p.toJson())!;
      expect(again.toJson(), p.toJson());
      expect(PitPlan.parse({...p.toJson(), 'drivers': <Object>[]}), isNull);
      expect(PitPlan.parse({'new': 'format'}), isNull);
    });
  });

  test('times as people type them', () {
    expect(parseSpan('28'), 28 * _min);
    expect(parseSpan('28:30'), 28 * _min + 30000);
    expect(parseSpan('2,5'), 150000);
    expect(parseSpan('1:05:00'), 65 * _min);
    expect(parseSpan('x'), isNull);
    expect(parseSpan('-3'), isNull);
    expect(formatSpan(65 * _min), '1:05:00');
    expect(formatSpan(-90000), '−1:30');
    expect(formatMinutes(150000), '2.5');
  });
}
