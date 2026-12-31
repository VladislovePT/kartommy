/// One driver on the leaderboard of a track's own timing system.
class BoardRow {
  const BoardRow({
    required this.id,
    required this.name,
    this.position,
    this.kart = '',
    this.laps,
    this.lastUs,
    this.bestUs,
    this.interval = '',
    this.gone = false,
  });

  /// Belongs to one driver in one race.
  final String id;
  final String name, kart;

  /// To the driver in front, as the track shows it.
  final String interval;
  final int? position, laps, lastUs, bestUs;

  /// No longer listed by the track, which drops drivers when they finish.
  final bool gone;

  BoardRow _at(int position, {bool gone = false}) => BoardRow(
    id: id,
    name: name,
    kart: kart,
    interval: interval,
    position: position,
    laps: laps,
    lastUs: lastUs,
    bestUs: bestUs,
    gone: gone,
  );
}

class Leaderboard {
  const Leaderboard({
    this.title = '',
    this.secondsLeft,
    this.rows = const [],
    this.byTime = true,
    this.over = false,
  });

  final String title;
  final int? secondsLeft;

  /// Empty when nobody is on the track.
  final List<BoardRow> rows;

  /// The best lap decides, and not who is in front on the track.
  final bool byTime;

  /// The heat is no longer on. These are its last known rows.
  final bool over;
}

/// [next] with the drivers of the same heat that it no longer lists. Without
/// them the others would move up, and the user could vanish just after
/// finishing.
Leaderboard keepFinished(Leaderboard old, Leaderboard next) {
  if (next.rows.isEmpty) {
    return Leaderboard(
      title: old.title,
      rows: old.rows,
      byTime: old.byTime,
      over: old.rows.isNotEmpty,
    );
  }
  final listed = {for (final r in next.rows) r.id};
  final missing = [
    for (final r in old.rows)
      if (!listed.contains(r.id)) r,
  ];
  final sameHeat = missing.length < old.rows.length;
  // Someone who leaves a race early loses the place. A best lap stays.
  final finished = next.byTime || (next.secondsLeft ?? 0) <= 0;
  if (!sameHeat || missing.isEmpty || !finished) return next;
  const none = 1 << 52;
  final rows = [...next.rows];
  if (next.byTime) {
    rows.addAll(missing);
    rows.sort(
      (a, b) => switch ((a.bestUs ?? none).compareTo(b.bestUs ?? none)) {
        0 => (a.position ?? none).compareTo(b.position ?? none),
        final order => order,
      },
    );
  } else {
    for (final r in missing) {
      rows.insert(((r.position ?? none) - 1).clamp(0, rows.length), r);
    }
  }
  return Leaderboard(
    title: next.title,
    secondsLeft: next.secondsLeft,
    byTime: next.byTime,
    rows: [
      for (final (i, r) in rows.indexed)
        r._at(i + 1, gone: !listed.contains(r.id)),
    ],
  );
}

/// Where [row] is, and the driver to watch: the one in front, or for the leader
/// the one behind. In a race the gap is as the track shows it, otherwise it is
/// between the best laps.
({int position, BoardRow? rival, String? gap}) placeOf(
  Leaderboard board,
  BoardRow row,
) {
  final rows = board.rows, i = rows.indexWhere((r) => r.id == row.id);
  final position = row.position ?? i + 1;
  if (i < 0 || rows.length < 2) {
    return (position: position, rival: null, gap: null);
  }
  final leading = i == 0;
  final front = rows[leading ? 0 : i - 1], back = rows[leading ? 1 : i];
  final String? gap;
  if (board.byTime) {
    gap = switch ((front.bestUs, back.bestUs)) {
      (final a?, final b?) => ((b - a) / 1e6).toStringAsFixed(3),
      _ => null,
    };
  } else {
    final shown = back.interval.replaceFirst('+', '').trim();
    gap = shown.isEmpty || shown == '-' ? null : shown;
  }
  return (
    position: position,
    rival: leading ? back : front,
    gap: gap == null ? null : '${leading ? '−' : '+'}$gap',
  );
}

/// How the user was found.
enum BoardMatch { chosen, lapTime, name, serverName }

/// The track times a lap with a transponder and the app with GPS, so the same
/// lap differs a little.
const lapTimeTolerance = Duration(milliseconds: 100);

/// Looks for the user on the leaderboard. A lap time says more than a name,
/// because hire karts are often listed under a name that is not the driver's.
/// Finds nobody when more than one driver fits.
(BoardRow, BoardMatch)? findMe(
  List<BoardRow> rows, {
  String? chosenId,
  int? bestUs,
  String? name,
  String? serverName,
  Set<String> others = const {},
}) {
  (BoardRow, BoardMatch)? only(BoardMatch how, bool Function(BoardRow) fits) {
    // Counted before leaving anyone out: of two that fit, neither is certain.
    final found = rows.where(fits).take(2).toList();
    if (found.any((r) => others.contains(r.id))) return null;
    return found.length == 1 ? (found.single, how) : null;
  }

  return (chosenId == null
          ? null
          : only(BoardMatch.chosen, (r) => r.id == chosenId)) ??
      (bestUs == null
          ? null
          : only(
              BoardMatch.lapTime,
              (r) =>
                  r.bestUs != null &&
                  (r.bestUs! - bestUs).abs() <= lapTimeTolerance.inMicroseconds,
            )) ??
      (name == null
          ? null
          : only(
              BoardMatch.name,
              (r) => plainWords(r.name).join(' ') == plainWords(name).join(' '),
            )) ??
      (serverName == null
          ? null
          : only(BoardMatch.serverName, (r) => sameDriver(serverName, r.name)));
}

/// The words of a name in lower case, without the accents that people leave out.
List<String> plainWords(String name) {
  const accents = {
    'a': 'áàâãäå',
    'c': 'ç',
    'e': 'éèêë',
    'i': 'íìîï',
    'n': 'ñ',
    'o': 'óòôõöø',
    'u': 'úùûü',
    'y': 'ýÿ',
  };
  var plain = name.toLowerCase();
  for (final MapEntry(key: letter, value: marked) in accents.entries) {
    plain = plain.replaceAll(RegExp('[$marked]'), letter);
  }
  return plain.split(RegExp(r'[\s.,_-]+')).where((w) => w.isNotEmpty).toList();
}

/// Whether the name on the server and the one on the leaderboard can be the
/// same person: "Vlad" fits "Vladislav A." and "VLAD ADAM".
bool sameDriver(String server, String listed) {
  final words = plainWords(server), on = plainWords(listed);
  return words.isNotEmpty &&
      words.every(
        (w) => on.any((o) => o == w || w.length >= 3 && o.startsWith(w)),
      );
}

/// Whether a name can be the driver's own. "Kart 12" is somebody else next time.
bool isPersonal(String name) =>
    name.trim().isNotEmpty &&
    !RegExp(
      r'^(kart|driver|piloto|pilot)?\s*#?\d*$',
      caseSensitive: false,
    ).hasMatch(name.trim());
