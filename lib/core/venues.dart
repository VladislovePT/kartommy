import 'track.dart';

class Corner {
  const Corner(this.name, this.latitude, this.longitude);

  final String name;
  final double latitude, longitude;
}

/// A real kart track that comes with the app.
class Venue {
  const Venue({
    required this.id,
    required this.name,
    required this.place,
    required this.description,
    required this.facts,
    required this.note,
    required this.outline,
    required this.corners,
    required this.layouts,
    required this.imageryZoom,
    this.karts = const [],
    this.racefacer,
  });

  final String id, name, place, description, note;

  /// Label and value, for the track page.
  final List<(String, String)> facts;

  /// The middle of the track as latitude and longitude, a closed loop that
  /// starts at the start line and goes the usual way round.
  final List<(double, double)> outline;
  final List<Corner> corners;

  /// The same tarmac in its different directions. The usual one comes first.
  final List<Track> layouts;

  /// The track's name at live.racefacer.com, where its own timing system shows
  /// the leaderboard. Null when it is not there.
  final String? racefacer;

  /// Karts for hire here.
  final List<String> karts;

  /// The closest zoom that has satellite photos here.
  final int imageryZoom;
}

/// Tracks that come with the app.
final List<Venue> venues = [batalha];

/// The venue a track is at, also when somebody drew that track themselves.
Venue? venueAt(double latitude, double longitude) {
  for (final v in venues) {
    final (lat, lon) = v.outline.first;
    if (toMetres(latitude, longitude, lat, lon).magnitude < 600) return v;
  }
  return null;
}

const _batalhaFinish = Gate(
  latitude: 39.664127,
  longitude: -8.849707,
  heading: 40,
  width: 14,
);
const _batalhaS1 = Gate(
  latitude: 39.663596,
  longitude: -8.848715,
  heading: 267,
  width: 14,
);
const _batalhaS2 = Gate(
  latitude: 39.664088,
  longitude: -8.849498,
  heading: 165,
  width: 14,
);

Gate _reverse(Gate g) => g.copyWith(heading: (g.heading + 180) % 360);

/// Length, width, direction and opening year come from Euroindy's own race
/// rules and website. The outline, corners and timing lines were traced from
/// the satellite photo.
final batalha = Venue(
  id: 'batalha',
  name: 'Euroindy Batalha',
  place: 'Batalha, Leiria, Portugal',
  description:
      'A short, twisty outdoor track with eleven corners. The start line is on '
      'the straight beside the building. A long right-hander leads to the T3 '
      'hairpin, then the track loops round the far end and runs back along the '
      'trees to the T6 hairpin. In the inner section T8 is one very long left, '
      'followed by the tight T9. T11, the last hairpin, sets your speed for '
      'the whole start straight.',
  facts: const [
    ('Length', '803 m'),
    ('Width', '7 m'),
    ('Usual direction', 'Clockwise'),
    ('Corners', '11'),
    ('Opened', '1993'),
    ('Rental karts', 'Sodi 270 cc and 390 cc'),
    ('Address', 'Estrada D. Maria I 783, 2440-474 Batalha'),
    ('Phone', '+351 244 769 450'),
    ('Website', 'euroindy.pt'),
  ],
  note:
      'Corner numbers are KarTommy\'s own, counted clockwise. The lines were '
      'placed from the satellite photo, so check the start line on your first '
      'visit.',
  outline: _batalhaOutline,
  corners: const [
    Corner('T1', 39.664369, -8.849305),
    Corner('T2', 39.664195, -8.848758),
    Corner('T3', 39.663737, -8.848591),
    Corner('T4', 39.664121, -8.848388),
    Corner('T5', 39.663675, -8.848350),
    Corner('T6', 39.663658, -8.849546),
    Corner('T7', 39.663848, -8.848870),
    Corner('T8', 39.664228, -8.849337),
    Corner('T9', 39.663989, -8.849047),
    Corner('T10', 39.663873, -8.849616),
    Corner('T11', 39.663601, -8.850002),
  ],
  layouts: [
    const Track(
      id: 'batalha',
      name: 'Euroindy Batalha',
      finish: _batalhaFinish,
      sectors: [_batalhaS1, _batalhaS2],
    ),
    Track(
      id: 'batalha-reverse',
      name: 'Euroindy Batalha, anticlockwise',
      finish: _reverse(_batalhaFinish),
      sectors: [_reverse(_batalhaS2), _reverse(_batalhaS1)],
    ),
  ],
  imageryZoom: 19,
  karts: const ['270 cc', '390 cc'],
  racefacer: 'euroindykartodromo',
);

const _batalhaOutline = [
  (39.664127, -8.849707),
  (39.664166, -8.849670),
  (39.664203, -8.849632),
  (39.664242, -8.849589),
  (39.664278, -8.849541),
  (39.664312, -8.849490),
  (39.664340, -8.849434),
  (39.664358, -8.849371),
  (39.664369, -8.849305),
  (39.664372, -8.849241),
  (39.664369, -8.849176),
  (39.664361, -8.849111),
  (39.664348, -8.849047),
  (39.664330, -8.848987),
  (39.664307, -8.848929),
  (39.664279, -8.848872),
  (39.664249, -8.848822),
  (39.664223, -8.848785),
  (39.664195, -8.848758),
  (39.664165, -8.848743),
  (39.664129, -8.848736),
  (39.664082, -8.848733),
  (39.664030, -8.848731),
  (39.663981, -8.848729),
  (39.663931, -8.848726),
  (39.663875, -8.848720),
  (39.663824, -8.848709),
  (39.663787, -8.848692),
  (39.663762, -8.848667),
  (39.663744, -8.848631),
  (39.663737, -8.848591),
  (39.663741, -8.848550),
  (39.663753, -8.848511),
  (39.663773, -8.848478),
  (39.663799, -8.848452),
  (39.663830, -8.848435),
  (39.663865, -8.848428),
  (39.663902, -8.848432),
  (39.663939, -8.848444),
  (39.663973, -8.848464),
  (39.664005, -8.848484),
  (39.664035, -8.848496),
  (39.664063, -8.848498),
  (39.664091, -8.848486),
  (39.664113, -8.848463),
  (39.664122, -8.848428),
  (39.664121, -8.848388),
  (39.664109, -8.848346),
  (39.664088, -8.848307),
  (39.664058, -8.848277),
  (39.664022, -8.848253),
  (39.663983, -8.848236),
  (39.663939, -8.848227),
  (39.663890, -8.848231),
  (39.663840, -8.848243),
  (39.663793, -8.848258),
  (39.663749, -8.848280),
  (39.663709, -8.848311),
  (39.663675, -8.848350),
  (39.663649, -8.848395),
  (39.663629, -8.848447),
  (39.663615, -8.848508),
  (39.663605, -8.848575),
  (39.663599, -8.848643),
  (39.663596, -8.848715),
  (39.663594, -8.848794),
  (39.663592, -8.848876),
  (39.663588, -8.848956),
  (39.663584, -8.849037),
  (39.663580, -8.849118),
  (39.663576, -8.849198),
  (39.663571, -8.849276),
  (39.663568, -8.849348),
  (39.663569, -8.849406),
  (39.663576, -8.849455),
  (39.663590, -8.849498),
  (39.663609, -8.849530),
  (39.663633, -8.849545),
  (39.663658, -8.849546),
  (39.663682, -8.849534),
  (39.663704, -8.849509),
  (39.663721, -8.849472),
  (39.663733, -8.849423),
  (39.663737, -8.849358),
  (39.663737, -8.849283),
  (39.663736, -8.849202),
  (39.663737, -8.849123),
  (39.663747, -8.849054),
  (39.663762, -8.848994),
  (39.663774, -8.848939),
  (39.663791, -8.848897),
  (39.663816, -8.848877),
  (39.663848, -8.848870),
  (39.663887, -8.848870),
  (39.663931, -8.848876),
  (39.663980, -8.848881),
  (39.664030, -8.848892),
  (39.664073, -8.848910),
  (39.664113, -8.848935),
  (39.664148, -8.848966),
  (39.664179, -8.849005),
  (39.664202, -8.849050),
  (39.664220, -8.849101),
  (39.664231, -8.849159),
  (39.664236, -8.849219),
  (39.664235, -8.849279),
  (39.664228, -8.849337),
  (39.664214, -8.849389),
  (39.664195, -8.849434),
  (39.664172, -8.849469),
  (39.664146, -8.849493),
  (39.664116, -8.849502),
  (39.664088, -8.849498),
  (39.664062, -8.849483),
  (39.664042, -8.849455),
  (39.664036, -8.849411),
  (39.664038, -8.849359),
  (39.664048, -8.849305),
  (39.664059, -8.849251),
  (39.664066, -8.849201),
  (39.664067, -8.849155),
  (39.664056, -8.849113),
  (39.664038, -8.849080),
  (39.664015, -8.849057),
  (39.663989, -8.849047),
  (39.663960, -8.849051),
  (39.663935, -8.849069),
  (39.663923, -8.849099),
  (39.663919, -8.849144),
  (39.663922, -8.849210),
  (39.663927, -8.849283),
  (39.663929, -8.849349),
  (39.663927, -8.849412),
  (39.663919, -8.849474),
  (39.663906, -8.849530),
  (39.663892, -8.849576),
  (39.663873, -8.849616),
  (39.663847, -8.849651),
  (39.663815, -8.849680),
  (39.663779, -8.849701),
  (39.663741, -8.849718),
  (39.663702, -8.849735),
  (39.663667, -8.849756),
  (39.663637, -8.849785),
  (39.663613, -8.849820),
  (39.663596, -8.849861),
  (39.663588, -8.849906),
  (39.663590, -8.849955),
  (39.663601, -8.850002),
  (39.663618, -8.850044),
  (39.663642, -8.850077),
  (39.663673, -8.850099),
  (39.663708, -8.850110),
  (39.663745, -8.850110),
  (39.663782, -8.850099),
  (39.663816, -8.850076),
  (39.663848, -8.850045),
  (39.663881, -8.850010),
  (39.663914, -8.849970),
  (39.663949, -8.849928),
  (39.663985, -8.849884),
  (39.664017, -8.849842),
  (39.664051, -8.849798),
  (39.664088, -8.849752),
];
