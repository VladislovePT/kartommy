import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/leaderboard/leaderboard.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/leaderboard/board_source.dart';
import 'package:kartommy/leaderboard/racefacer.dart';

/// Made up from the fields that Racefacer's own page reads.
Map<String, Object?> run(
  int pos,
  String name,
  Object? best, {
  Object? raw,
  String kart = '7',
}) => {
  'id': 100 + pos,
  'uuid': 'run-$pos',
  'pos': pos,
  'name': name,
  'kart': kart,
  'total_laps': '${10 - pos}',
  'last_time': best,
  'last_time_raw': raw,
  'best_time': best,
  'best_time_raw': raw,
  'int': pos == 1 ? '-' : '+0.250',
};

void main() {
  test('a track gets the source of its timing system', () {
    final timing = batalha.timing!;
    expect(timing.system, TimingSystem.racefacer);
    expect(
      BoardSource.of(timing),
      isA<Racefacer>().having((s) => s.track, 'track', 'euroindykartodromo'),
    );
  });

  Leaderboard parse(List<Object?> runs) => Racefacer.parse(
    jsonEncode({
      'data': {
        'event_name': 'Heat 12',
        'time_left_in_seconds': 245,
        'ranking_key': 'by_time',
        'runs': runs,
      },
      'race_predictor_data': <Object>[],
    }),
  );

  test('nobody on the track: the real answer of 24 December 2026', () async {
    final asked = <Uri>[];
    final board = await Racefacer(
      'euroindykartodromo',
      get: (address) async {
        asked.add(address);
        return '{"data":{"timestamp_socket":1798120810,'
            '"time_left_in_seconds":0},"race_predictor_data":[]}';
      },
    ).fetch();
    expect(board.rows, isEmpty);
    expect(
      '${asked.single}',
      'https://live.racefacer.com/ajax/live-data?slug=euroindykartodromo',
    );
  });

  test('reads drivers and lap times, however they are written', () {
    final board = parse([
      run(1, 'Ana', '55.458', raw: 55458),
      run(2, 'Rui', '1:02.3'),
      run(3, 'Eva', '00:55.458'),
      run(4, 'Zé', null, raw: '55458'),
      run(5, '', '0.000', raw: 0),
      'nonsense',
    ]);
    expect(board.title, 'Heat 12');
    expect(board.secondsLeft, 245);
    expect(board.rows, hasLength(5));
    expect(
      [for (final r in board.rows) r.bestUs],
      [55458000, 62300000, 55458000, 55458000, null],
    );
    expect(board.byTime, isTrue);
    expect(board.rows[1].interval, '+0.250');
    final ana = board.rows.first;
    expect((ana.id, ana.position, ana.laps, ana.kart), ('run-1', 1, 9, '7'));
    for (final bad in ['[]', '{"data":[]}', '<html>', '7']) {
      expect(() => Racefacer.parse(bad), throwsFormatException, reason: bad);
    }
  });

  test('finds the user by choice, lap time or name, never by a guess', () {
    final rows = parse([
      run(1, 'Ana', '55.458'),
      run(2, 'Vlad', '56.100'),
      run(3, 'Kart 9', '56.700'),
      run(4, 'Rui', '56.750'),
    ]).rows;
    (String, BoardMatch)? found({String? id, int? best, String? name}) =>
        switch (findMe(rows, chosenId: id, bestUs: best, name: name)) {
          (final row, final how) => (row.name, how),
          null => null,
        };
    expect(found(), isNull);
    expect(found(name: ' vlad '), ('Vlad', BoardMatch.name));
    // The measured time counts for more than the name.
    expect(found(name: 'Vlad', best: 55480000), ('Ana', BoardMatch.lapTime));
    expect(found(id: 'run-3', best: 55480000), ('Kart 9', BoardMatch.chosen));
    // Two drivers fit, or none.
    expect(found(best: 56720000), isNull);
    expect(found(best: 50000000), isNull);
    // The choice was in an earlier race.
    expect(found(id: 'gone', name: 'Rui'), ('Rui', BoardMatch.name));
  });

  test('finds the name from the server, unless the user says no', () {
    for (final listed in ['Vladislav A.', 'VLAD', 'Ádam Vlad']) {
      expect(sameDriver('Vlad', listed), isTrue, reason: listed);
    }
    expect(sameDriver('Zé Costa', 'ze costa'), isTrue);
    expect(sameDriver('Jo', 'Joana'), isFalse);
    expect(sameDriver('Vlad', 'Slavlad'), isFalse);
    expect(sameDriver(' ', 'Ana'), isFalse);
    final rows = parse([
      run(1, 'Ana', '55.458'),
      run(2, 'Vladislav A.', '56.100'),
    ]).rows;
    final (row, how) = findMe(rows, serverName: 'Vlad')!;
    expect((row.id, how), ('run-2', BoardMatch.serverName));
    expect(findMe(rows, serverName: 'Vlad', others: {'run-2'}), isNull);
    final two = [
      ...rows,
      ...parse([run(3, 'Vlad', '57.000')]).rows,
    ];
    expect(findMe(two, serverName: 'Vlad'), isNull);
    // Saying no to one of them does not make the other one certain.
    expect(findMe(two, serverName: 'Vlad', others: {'run-2'}), isNull);
  });

  group('drivers who finished stay on the board', () {
    BoardRow row(String id, int position, int best) => BoardRow(
      id: id,
      name: id,
      position: position,
      bestUs: best * 1000,
      interval: '+$position',
    );
    List<(String, int?, bool)> list(Leaderboard b) => [
      for (final r in b.rows) (r.id, r.position, r.gone),
    ];
    final old = Leaderboard(
      title: 'Heat 1',
      secondsLeft: 5,
      rows: [row('a', 1, 51000), row('b', 2, 52000), row('c', 3, 53000)],
    );

    test('ranked by best lap', () {
      var now = keepFinished(
        old,
        Leaderboard(rows: [row('a', 1, 51000), row('c', 2, 51500)]),
      );
      // The best lap of c counts, though b is gone.
      expect(list(now), [('a', 1, false), ('c', 2, false), ('b', 3, true)]);
      now = keepFinished(now, Leaderboard(rows: [row('c', 1, 51500)]));
      expect(list(now), [('a', 1, true), ('c', 2, false), ('b', 3, true)]);
      now = keepFinished(now, const Leaderboard());
      expect((now.over, now.title, now.rows.length), (true, '', 3));
      // The next heat has other rows.
      now = keepFinished(now, Leaderboard(rows: [row('x', 1, 60000)]));
      expect(list(now), [('x', 1, false)]);
    });

    test('ranked by order in a race', () {
      Leaderboard race(int left) => Leaderboard(
        byTime: false,
        secondsLeft: left,
        rows: [row('a', 1, 51000), row('c', 2, 50000)],
      );
      expect(list(keepFinished(old, race(0))), [
        ('a', 1, false),
        ('b', 2, true),
        ('c', 3, false),
      ]);
      expect(list(keepFinished(old, race(60))), hasLength(2));
    });

    test('nobody before, nobody now', () {
      final now = keepFinished(const Leaderboard(), const Leaderboard());
      expect((now.rows.length, now.over), (0, false));
    });

    test('the driver in front, or behind the leader', () {
      (int, String?, String?) place(Leaderboard board, int i) {
        final p = placeOf(board, board.rows[i]);
        return (p.position, p.rival?.name, p.gap);
      }

      expect(place(old, 2), (3, 'b', '+1.000'));
      expect(place(old, 0), (1, 'b', '−1.000'));
      final race = Leaderboard(byTime: false, rows: old.rows);
      expect(place(race, 2), (3, 'b', '+3'));
      expect(place(race, 0), (1, 'b', '−2'));
      expect(place(Leaderboard(rows: [row('a', 1, 51000)]), 0), (
        1,
        null,
        null,
      ));
    });
  });

  test('a kart number is nobody\'s name', () {
    for (final n in ['Kart 12', 'kart12', '#7', '12', ' ', 'Piloto 3']) {
      expect(isPersonal(n), isFalse, reason: n);
    }
    for (final n in ['Vlad', 'Kartal', 'Ana 2']) {
      expect(isPersonal(n), isTrue, reason: n);
    }
  });
}
