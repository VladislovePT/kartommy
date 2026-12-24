import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/leaderboard/leaderboard.dart';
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
  'gap': pos == 1 ? '' : '0.250',
};

void main() {
  Leaderboard parse(List<Object?> runs) => Racefacer.parse(
    jsonEncode({
      'data': {
        'event_name': 'Heat 12',
        'time_left_in_seconds': 245,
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

  test('a kart number is nobody\'s name', () {
    for (final n in ['Kart 12', 'kart12', '#7', '12', ' ', 'Piloto 3']) {
      expect(isPersonal(n), isFalse, reason: n);
    }
    for (final n in ['Vlad', 'Kartal', 'Ana 2']) {
      expect(isPersonal(n), isTrue, reason: n);
    }
  });
}
