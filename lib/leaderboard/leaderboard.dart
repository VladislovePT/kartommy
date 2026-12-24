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
    this.gap = '',
  });

  /// Belongs to one driver in one race.
  final String id;
  final String name, kart, gap;
  final int? position, laps, lastUs, bestUs;
}

class Leaderboard {
  const Leaderboard({this.title = '', this.secondsLeft, this.rows = const []});

  final String title;
  final int? secondsLeft;

  /// Empty when nobody is on the track.
  final List<BoardRow> rows;
}

/// How the user was found.
enum BoardMatch { chosen, lapTime, name }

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
}) {
  (BoardRow, BoardMatch)? only(BoardMatch how, bool Function(BoardRow) fits) {
    final found = rows.where(fits).take(2).toList();
    return found.length == 1 ? (found.single, how) : null;
  }

  String plain(String s) => s.trim().toLowerCase();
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
          : only(BoardMatch.name, (r) => plain(r.name) == plain(name)));
}

/// Whether a name can be the driver's own. "Kart 12" is somebody else next time.
bool isPersonal(String name) =>
    name.trim().isNotEmpty &&
    !RegExp(
      r'^(kart|driver|piloto|pilot)?\s*#?\d*$',
      caseSensitive: false,
    ).hasMatch(name.trim());
