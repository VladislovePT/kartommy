import 'pit_zone.dart';
import 'track.dart';

/// The companies whose timing systems the app can read. Another one also needs
/// a `BoardSource`.
enum TimingSystem {
  racefacer('Racefacer');

  const TimingSystem(this.label);

  final String label;
}

/// Where a track shows its own live timing.
class TrackTiming {
  const TrackTiming(this.system, this.address, {required this.owner});

  final TimingSystem system;

  /// What the track is called there.
  final String address;

  /// Whose leaderboard it is, for the user.
  final String owner;

  Map<String, dynamic> toJson() => {
    'system': system.name,
    'address': address,
    'owner': owner,
  };

  /// Null when this app cannot read that timing system.
  static TrackTiming? parse(Object? json) => switch (json) {
    {
      'system': final String system,
      'address': final String address,
      'owner': final String owner,
    } =>
      switch (TimingSystem.values.asNameMap()[system]) {
        final known? => TrackTiming(known, address, owner: owner),
        null => null,
      },
    _ => null,
  };
}

class Corner {
  const Corner(this.name, this.latitude, this.longitude);

  final String name;
  final double latitude, longitude;
}

/// A real kart track that KarTommy supports: it comes with the app or was
/// downloaded from the server.
class Venue {
  const Venue({
    required this.id,
    this.version = 1,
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
    this.timing,
    this.pit,
    this.layoutOf,
  });

  final String id, name, place, description, note;

  /// Goes up with every change, so that phones know which one is newer.
  final int version;

  /// Label and value, for the track page.
  final List<(String, String)> facts;

  /// The middle of the track as latitude and longitude, a closed loop that
  /// starts at the start line and goes the usual way round.
  final List<(double, double)> outline;
  final List<Corner> corners;

  /// The same tarmac in its different directions. The usual one comes first.
  final List<Track> layouts;

  /// The track's own timing system, which has the leaderboard. Null when there
  /// is none that the app can read.
  final TrackTiming? timing;

  /// The pit lane, where it is known.
  final PitZone? pit;

  /// The ID of the track that this is another layout of. Null for a track of its
  /// own. See [mainOf].
  final String? layoutOf;

  /// Karts for hire here.
  final List<String> karts;

  /// The closest zoom that has satellite photos here.
  final int imageryZoom;

  /// Whether the usual way round is clockwise.
  bool get clockwise {
    final (lat, lon) = outline.first;
    var area = 0.0;
    var from = toMetres(outline.last.$1, outline.last.$2, lat, lon);
    for (final (a, o) in outline) {
      final to = toMetres(a, o, lat, lon);
      area += from.x * to.y - to.x * from.y;
      from = to;
    }
    return area < 0;
  }

  /// The same place with other lines.
  Venue withLayouts(List<Track> layouts) => Venue(
    id: id,
    version: version,
    name: name,
    place: place,
    description: description,
    facts: facts,
    note: note,
    outline: outline,
    corners: corners,
    layouts: layouts,
    imageryZoom: imageryZoom,
    karts: karts,
    timing: timing,
    pit: pit,
    layoutOf: layoutOf,
  );

  /// The form that this app reads. Raise it when an older app would show a
  /// track wrongly: it then asks for an update instead.
  static const format = 1;

  Map<String, dynamic> toJson() => {
    'format': format,
    'id': id,
    'version': version,
    'layoutOf': ?layoutOf,
    'name': name,
    'place': place,
    'description': description,
    'facts': [
      for (final (label, value) in facts) [label, value],
    ],
    'note': note,
    'outline': [
      for (final (lat, lon) in outline) [lat, lon],
    ],
    'corners': [
      for (final c in corners) [c.name, c.latitude, c.longitude],
    ],
    'layouts': [for (final t in layouts) t.toJson()],
    'imageryZoom': imageryZoom,
    'karts': karts,
    'timing': ?timing?.toJson(),
    'pit': ?pit?.toJson(),
  };

  /// Throws a [FormatException] or a [TypeError] for something that is not a
  /// track, or one for a newer app.
  factory Venue.fromJson(Map<String, dynamic> j) {
    if (j['format'] != format) throw const FormatException('Another format');
    final venue = Venue(
      id: j['id'] as String,
      version: j['version'] as int,
      name: j['name'] as String,
      place: j['place'] as String,
      description: j['description'] as String,
      facts: [
        for (final f in j['facts'] as List) (f[0] as String, f[1] as String),
      ],
      note: j['note'] as String,
      outline: [
        for (final p in j['outline'] as List)
          ((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ],
      corners: [
        for (final c in j['corners'] as List)
          Corner(
            c[0] as String,
            (c[1] as num).toDouble(),
            (c[2] as num).toDouble(),
          ),
      ],
      layouts: [
        for (final t in j['layouts'] as List)
          Track.fromJson(t as Map<String, dynamic>),
      ],
      imageryZoom: j['imageryZoom'] as int,
      karts: (j['karts'] as List).cast<String>().toList(),
      timing: TrackTiming.parse(j['timing']),
      pit: PitZone.parse(j['pit']),
      layoutOf: j['layoutOf'] as String?,
    );
    // Two layouts are the two directions. More need another format.
    if (venue.outline.length < 3 ||
        venue.layouts.isEmpty ||
        venue.layouts.length > 2) {
      throw const FormatException('Not a track that this app can show');
    }
    return venue;
  }
}

/// Tracks that come with the app, so that it works without a server.
final List<Venue> includedVenues = [batalha, leiria, alcanede, fatima];

List<Venue> _official = includedVenues, _own = const [], _venues = _official;

/// The supported tracks on this phone: those that come with the app, or the
/// newer version of them that was downloaded, and then the other downloads.
List<Venue> get officialVenues => _official;

/// Everything on this phone that is known in full: the supported tracks, or the
/// user's own version of them, and then the tracks that the user built.
List<Venue> get venues => _venues;

/// Built or changed by the user.
bool isOwnVenue(Venue venue) => _own.any((v) => v.id == venue.id);

/// Says which tracks were downloaded.
void useDownloadedVenues(Iterable<Venue> downloaded) {
  final byId = {for (final v in downloaded) v.id: v};
  _official = [
    for (final own in includedVenues)
      switch (byId.remove(own.id)) {
        final newer? when newer.version > own.version => newer,
        _ => own,
      },
    ...byId.values,
  ];
  _merge();
}

/// Says which tracks the user built or changed.
void useOwnVenues(Iterable<Venue> own) {
  _own = [...own];
  _merge();
}

void _merge() {
  final byId = {for (final v in _own) v.id: v};
  _venues = [for (final v in _official) byId.remove(v.id) ?? v, ...byId.values];
}

/// The track that [venue] is a layout of, or itself. Tracks that do not say so
/// belong together when their start lines are close.
Venue mainOf(Venue venue) {
  var main = venue;
  final seen = <String>{};
  while (seen.add(main.id)) {
    main = _mainStep(main);
  }
  return main;
}

Venue? _known(String? id) =>
    id == null ? null : _venues.where((v) => v.id == id).firstOrNull;

Venue _mainStep(Venue venue) {
  if (_known(venue.layoutOf) case final main?) return main;
  final (lat, lon) = venue.outline.first;
  for (final v in _venues) {
    if (v.id == venue.id) return v;
    if (_known(v.layoutOf) != null) continue;
    final (a, o) = v.outline.first;
    if (toMetres(a, o, lat, lon).magnitude < 300) return v;
  }
  return venue;
}

/// Every track once, without its other layouts.
List<Venue> get mainVenues => [
  for (final v in venues)
    if (mainOf(v).id == v.id) v,
];

/// The track itself and then its other layouts.
List<Venue> allLayouts(Venue venue) {
  final main = mainOf(venue);
  return [
    main,
    for (final v in venues)
      if (v.id != main.id && mainOf(v).id == main.id) v,
  ];
}

/// What a layout is called on the page of its track.
String layoutName(Venue venue) {
  final main = mainOf(venue);
  if (main.id == venue.id) return 'Main layout';
  final before = '${main.name}, ';
  if (venue.name.startsWith(before)) return venue.name.substring(before.length);
  // The track got another name since.
  return venue.layoutOf == null ? venue.name : venue.name.split(', ').last;
}

/// The venues at a place. There are several when it has several layouts.
List<Venue> venuesAt(double latitude, double longitude) => [
  for (final v in venues)
    if (toMetres(
          latitude,
          longitude,
          v.outline.first.$1,
          v.outline.first.$2,
        ).magnitude <
        600)
      v,
];

/// The venue a place is at. Use [venueOf] where the track is known.
Venue? venueAt(double latitude, double longitude) =>
    venuesAt(latitude, longitude).firstOrNull;

/// The venue of a track, also when somebody drew that track themselves.
Venue? venueOf(Track track) =>
    venues.where((v) => v.layouts.any((t) => t.id == track.id)).firstOrNull ??
    venueAt(track.finish.latitude, track.finish.longitude);

/// A track that the user made, as it is saved and synced: its lines, which every
/// version of the app reads, and the rest when there is more.
class SavedTrack {
  const SavedTrack(this.track, [this.venue]);

  SavedTrack.of(Venue venue) : this(venue.layouts.first, venue);

  final Track track;
  final Venue? venue;

  String get id => venue?.id ?? track.id;

  Map<String, dynamic> toJson() => {
    ...track.toJson(),
    'id': id,
    'venue': ?venue?.toJson(),
  };

  factory SavedTrack.fromJson(Map<String, dynamic> j) {
    final track = Track.fromJson(j);
    try {
      if (j['venue'] case final Map<String, dynamic> venue) {
        final whole = Venue.fromJson(venue);
        if (whole.id == track.id) return SavedTrack.of(whole);
      }
    } on FormatException catch (_) {
      // From a newer version of the app. The lines still work.
    } on TypeError catch (_) {}
    return SavedTrack(track);
  }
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
  timing: const TrackTiming(
    TimingSystem.racefacer,
    'euroindykartodromo',
    owner: 'Euroindy',
  ),
  pit: _batalhaPit,
);

/// The boxes under the roofs along the start straight, as Vlad drew them. The
/// entry line is at the end beside T11, and the exit line usually in the yard at
/// the other end. The long side keeps a little away from the track.
const _batalhaPit = PitZone([
  (39.663579, -8.850087),
  (39.663534, -8.850063),
  (39.663510, -8.850056),
  (39.663506, -8.850190),
  (39.663592, -8.850271),
  (39.663696, -8.850324),
  (39.663757, -8.850324),
  (39.663847, -8.850235),
  (39.663964, -8.850105),
  (39.664067, -8.850020),
  (39.664129, -8.849940),
  (39.664219, -8.849815),
  (39.664281, -8.849770),
  (39.664342, -8.849680),
  (39.664439, -8.849564),
  (39.664532, -8.849439),
  (39.664521, -8.849385),
  (39.664487, -8.849305),
  (39.664471, -8.849240),
  (39.664413, -8.849240),
  (39.664401, -8.849359),
  (39.664382, -8.849443),
  (39.664346, -8.849551),
  (39.664286, -8.849622),
  (39.664213, -8.849712),
  (39.664160, -8.849783),
  (39.664121, -8.849828),
  (39.664096, -8.849886),
  (39.664043, -8.849962),
  (39.663965, -8.850034),
  (39.663864, -8.850150),
  (39.663813, -8.850177),
  (39.663744, -8.850190),
  (39.663675, -8.850181),
  (39.663616, -8.850150),
]);

/// How the simulated kart drives through it, from the track and back to it.
const batalhaPitLane = [
  (39.663597, -8.849859),
  (39.663573, -8.849931),
  (39.663559, -8.850011),
  (39.663557, -8.850076),
  (39.663585, -8.850145),
  (39.663647, -8.850208),
  (39.663723, -8.850244),
  (39.663799, -8.850226),
  (39.663892, -8.850145),
  (39.663991, -8.850056),
  (39.664078, -8.849967),
  (39.664157, -8.849859),
  (39.664246, -8.849743),
  (39.664329, -8.849627),
  (39.664404, -8.849519),
  (39.664453, -8.849430),
  (39.664459, -8.849341),
  (39.664442, -8.849240),
  (39.664401, -8.849135),
  (39.664347, -8.849046),
];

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

const _leiriaFinish = Gate(
  latitude: 39.806513,
  longitude: -8.793126,
  heading: 350,
  width: 14,
);
const _leiriaS1 = Gate(
  latitude: 39.807381,
  longitude: -8.792507,
  heading: 43,
  width: 14,
);
const _leiriaS2 = Gate(
  latitude: 39.807167,
  longitude: -8.791407,
  heading: 150,
  width: 14,
);

/// Length, width, direction, layouts and opening year come from the track's own
/// website and race rules. The outline, corners and timing lines were traced
/// from the satellite photo.
final leiria = Venue(
  id: 'leiria',
  name: 'Kartódromo de Leiria',
  place: 'Milagres, Leiria, Portugal',
  description:
      'A wide, fast track with thirteen corners, home of the Núcleo de '
      'Desportos Motorizados de Leiria. The start line is on the west '
      'straight. T1 is a hairpin, and T2 to T4 wind through the inner section '
      'before the long run north to the T5 hairpin. T6 to T9 snake back '
      'through the middle, and T10 and T11 lead onto the long straight '
      'along the paddock. T13 brings you back to the start.',
  facts: const [
    ('Length', '1,006 m'),
    ('Width', '8 m'),
    ('Usual direction', 'Clockwise, the only one allowed'),
    ('Corners', '13'),
    ('Opened', '1994'),
    ('Rental karts', 'Sodi GT4R 270 cc'),
    ('Address', 'Lugar Triste Feia, Milagres, 2415-023 Leiria'),
    ('Phone', '+351 244 814 214'),
    ('Website', 'ndml.pt'),
  ],
  note:
      'This is the longest of the track\'s seven layouts (820 to 1,006 m). '
      'On a shorter one the lap times still work, but the outline and some '
      'corners do not match, and a sector line can be missed. Corner '
      'numbers are KarTommy\'s own. The lines were placed from the satellite '
      'photo, so check the start line on your first visit.',
  outline: _leiriaOutline,
  corners: const [
    Corner('T1', 39.806992, -8.793080),
    Corner('T2', 39.806435, -8.792775),
    Corner('T3', 39.806724, -8.792163),
    Corner('T4', 39.806735, -8.792634),
    Corner('T5', 39.807685, -8.791588),
    Corner('T6', 39.807048, -8.792480),
    Corner('T7', 39.806930, -8.792151),
    Corner('T8', 39.806811, -8.791778),
    Corner('T9', 39.807278, -8.791972),
    Corner('T10', 39.807341, -8.791604),
    Corner('T11', 39.806902, -8.791286),
    Corner('T12', 39.806244, -8.792592),
    Corner('T13', 39.805992, -8.792852),
  ],
  layouts: [
    const Track(
      id: 'leiria',
      name: 'Kartódromo de Leiria',
      finish: _leiriaFinish,
      sectors: [_leiriaS1, _leiriaS2],
    ),
  ],
  imageryZoom: 19,
  karts: const ['270 cc'],
);

const _leiriaOutline = [
  (39.806513, -8.793126),
  (39.806560, -8.793138),
  (39.806608, -8.793150),
  (39.806655, -8.793163),
  (39.806703, -8.793175),
  (39.806750, -8.793188),
  (39.806798, -8.793198),
  (39.806846, -8.793204),
  (39.806894, -8.793206),
  (39.806941, -8.793191),
  (39.806975, -8.793148),
  (39.806992, -8.793089),
  (39.806987, -8.793027),
  (39.806962, -8.792974),
  (39.806921, -8.792941),
  (39.806875, -8.792921),
  (39.806827, -8.792911),
  (39.806779, -8.792907),
  (39.806731, -8.792905),
  (39.806682, -8.792901),
  (39.806634, -8.792896),
  (39.806586, -8.792887),
  (39.806540, -8.792870),
  (39.806495, -8.792845),
  (39.806456, -8.792809),
  (39.806427, -8.792758),
  (39.806411, -8.792699),
  (39.806409, -8.792636),
  (39.806417, -8.792574),
  (39.806431, -8.792514),
  (39.806450, -8.792456),
  (39.806473, -8.792401),
  (39.806496, -8.792345),
  (39.806519, -8.792290),
  (39.806546, -8.792238),
  (39.806582, -8.792196),
  (39.806625, -8.792168),
  (39.806673, -8.792157),
  (39.806721, -8.792162),
  (39.806763, -8.792192),
  (39.806788, -8.792245),
  (39.806790, -8.792307),
  (39.806772, -8.792366),
  (39.806750, -8.792422),
  (39.806728, -8.792478),
  (39.806715, -8.792538),
  (39.806721, -8.792600),
  (39.806746, -8.792654),
  (39.806786, -8.792690),
  (39.806832, -8.792708),
  (39.806880, -8.792715),
  (39.806928, -8.792715),
  (39.806977, -8.792713),
  (39.807025, -8.792713),
  (39.807073, -8.792711),
  (39.807121, -8.792704),
  (39.807168, -8.792688),
  (39.807212, -8.792663),
  (39.807255, -8.792632),
  (39.807295, -8.792597),
  (39.807334, -8.792560),
  (39.807371, -8.792519),
  (39.807406, -8.792476),
  (39.807438, -8.792429),
  (39.807467, -8.792378),
  (39.807492, -8.792324),
  (39.807516, -8.792269),
  (39.807540, -8.792215),
  (39.807568, -8.792163),
  (39.807597, -8.792113),
  (39.807627, -8.792063),
  (39.807655, -8.792012),
  (39.807680, -8.791959),
  (39.807703, -8.791903),
  (39.807723, -8.791846),
  (39.807739, -8.791786),
  (39.807746, -8.791724),
  (39.807742, -8.791662),
  (39.807716, -8.791610),
  (39.807672, -8.791584),
  (39.807624, -8.791584),
  (39.807580, -8.791608),
  (39.807544, -8.791650),
  (39.807519, -8.791704),
  (39.807500, -8.791762),
  (39.807483, -8.791821),
  (39.807469, -8.791881),
  (39.807457, -8.791942),
  (39.807445, -8.792003),
  (39.807433, -8.792064),
  (39.807421, -8.792125),
  (39.807406, -8.792185),
  (39.807386, -8.792242),
  (39.807361, -8.792296),
  (39.807332, -8.792346),
  (39.807298, -8.792391),
  (39.807260, -8.792430),
  (39.807219, -8.792463),
  (39.807174, -8.792486),
  (39.807126, -8.792496),
  (39.807078, -8.792491),
  (39.807032, -8.792471),
  (39.806993, -8.792434),
  (39.806967, -8.792382),
  (39.806953, -8.792321),
  (39.806951, -8.792258),
  (39.806945, -8.792196),
  (39.806925, -8.792139),
  (39.806896, -8.792089),
  (39.806861, -8.792045),
  (39.806824, -8.792004),
  (39.806795, -8.791954),
  (39.806781, -8.791895),
  (39.806786, -8.791833),
  (39.806811, -8.791779),
  (39.806851, -8.791745),
  (39.806898, -8.791734),
  (39.806946, -8.791744),
  (39.806991, -8.791768),
  (39.807031, -8.791802),
  (39.807068, -8.791843),
  (39.807103, -8.791886),
  (39.807137, -8.791931),
  (39.807177, -8.791967),
  (39.807223, -8.791984),
  (39.807271, -8.791976),
  (39.807311, -8.791942),
  (39.807339, -8.791891),
  (39.807354, -8.791831),
  (39.807359, -8.791768),
  (39.807358, -8.791705),
  (39.807351, -8.791643),
  (39.807334, -8.791585),
  (39.807304, -8.791536),
  (39.807267, -8.791495),
  (39.807228, -8.791457),
  (39.807187, -8.791423),
  (39.807146, -8.791391),
  (39.807103, -8.791360),
  (39.807061, -8.791330),
  (39.807017, -8.791304),
  (39.806971, -8.791286),
  (39.806922, -8.791282),
  (39.806876, -8.791299),
  (39.806837, -8.791335),
  (39.806804, -8.791381),
  (39.806777, -8.791433),
  (39.806753, -8.791488),
  (39.806729, -8.791543),
  (39.806705, -8.791598),
  (39.806682, -8.791653),
  (39.806659, -8.791708),
  (39.806636, -8.791763),
  (39.806612, -8.791819),
  (39.806589, -8.791874),
  (39.806566, -8.791929),
  (39.806543, -8.791985),
  (39.806520, -8.792040),
  (39.806496, -8.792095),
  (39.806472, -8.792149),
  (39.806447, -8.792203),
  (39.806422, -8.792257),
  (39.806397, -8.792311),
  (39.806372, -8.792365),
  (39.806347, -8.792419),
  (39.806322, -8.792473),
  (39.806295, -8.792525),
  (39.806262, -8.792572),
  (39.806224, -8.792610),
  (39.806182, -8.792642),
  (39.806138, -8.792665),
  (39.806092, -8.792685),
  (39.806050, -8.792717),
  (39.806016, -8.792762),
  (39.805994, -8.792818),
  (39.805995, -8.792880),
  (39.806013, -8.792938),
  (39.806045, -8.792984),
  (39.806087, -8.793017),
  (39.806131, -8.793041),
  (39.806178, -8.793058),
  (39.806226, -8.793069),
  (39.806274, -8.793077),
  (39.806321, -8.793087),
  (39.806369, -8.793096),
  (39.806417, -8.793106),
  (39.806465, -8.793116),
];

const _alcanedeFinish = Gate(
  latitude: 39.422900,
  longitude: -8.804890,
  heading: 131,
  width: 18,
);
const _alcanedeS1 = Gate(
  latitude: 39.422457,
  longitude: -8.804936,
  heading: 1,
  width: 14,
);
const _alcanedeS2 = Gate(
  latitude: 39.422704,
  longitude: -8.805586,
  heading: 147,
  width: 12,
);

/// Karts, address and opening year come from the track's own website. The
/// outline, corners and timing lines were traced from the satellite photo; the
/// start line and the usual direction are assumptions.
final alcanede = Venue(
  id: 'alcanede',
  name: 'Kartódromo de Alcanede',
  place: 'Alcanede, Santarém, Portugal',
  description:
      'A short, tight track at Mundo da Picaria with seven corners. From the '
      'straight beside the building, T1 and T2 make one long, wide '
      'right-hander round the far end. The rest is hairpins: T3 left, T4 '
      'right, T5 left and T6 right, one straight after another, before T7 '
      'opens onto the start straight.',
  facts: const [
    ('Length', 'About 630 m'),
    ('Longest layout', '860 m'),
    ('Corners', '7'),
    ('Opened', '2021'),
    ('Rental karts', 'Dino 160 cc and Sodi GT4 270 cc'),
    ('Address', 'Alqueidão do Mato, 2025-140 Alcanede'),
    ('Phone', '+351 926 798 204'),
    ('Website', 'kartalcanede.com'),
  ],
  note:
      'No start line shows on the satellite photo, so it was placed at the '
      'front of the starting grid. Check it on your first visit. This is '
      'the layout without the infield; on a longer one the outline does not '
      'match. The direction is an assumption too: choose the other one if '
      'karts go round that way. Corner numbers are KarTommy\'s own.',
  outline: _alcanedeOutline,
  corners: const [
    Corner('T1', 39.422288, -8.804240),
    Corner('T2', 39.422044, -8.804784),
    Corner('T3', 39.422875, -8.805233),
    Corner('T4', 39.422432, -8.805121),
    Corner('T5', 39.422920, -8.805652),
    Corner('T6', 39.422518, -8.805481),
    Corner('T7', 39.423078, -8.805832),
  ],
  layouts: [
    const Track(
      id: 'alcanede',
      name: 'Kartódromo de Alcanede',
      finish: _alcanedeFinish,
      sectors: [_alcanedeS1, _alcanedeS2],
    ),
    Track(
      id: 'alcanede-reverse',
      name: 'Kartódromo de Alcanede, anticlockwise',
      finish: _reverse(_alcanedeFinish),
      sectors: [_reverse(_alcanedeS2), _reverse(_alcanedeS1)],
    ),
  ],
  imageryZoom: 19,
  karts: const ['160 cc', '270 cc'],
);

const _alcanedeOutline = [
  (39.422900, -8.804890),
  (39.422868, -8.804843),
  (39.422836, -8.804796),
  (39.422804, -8.804749),
  (39.422772, -8.804702),
  (39.422742, -8.804653),
  (39.422715, -8.804601),
  (39.422693, -8.804545),
  (39.422670, -8.804490),
  (39.422641, -8.804440),
  (39.422606, -8.804397),
  (39.422568, -8.804358),
  (39.422527, -8.804324),
  (39.422485, -8.804294),
  (39.422441, -8.804266),
  (39.422396, -8.804245),
  (39.422348, -8.804234),
  (39.422300, -8.804237),
  (39.422253, -8.804252),
  (39.422209, -8.804278),
  (39.422168, -8.804312),
  (39.422132, -8.804353),
  (39.422099, -8.804399),
  (39.422070, -8.804450),
  (39.422046, -8.804504),
  (39.422027, -8.804562),
  (39.422014, -8.804622),
  (39.422012, -8.804684),
  (39.422026, -8.804744),
  (39.422052, -8.804797),
  (39.422085, -8.804842),
  (39.422125, -8.804877),
  (39.422169, -8.804905),
  (39.422215, -8.804923),
  (39.422263, -8.804931),
  (39.422311, -8.804934),
  (39.422360, -8.804935),
  (39.422408, -8.804936),
  (39.422456, -8.804936),
  (39.422505, -8.804934),
  (39.422553, -8.804935),
  (39.422602, -8.804937),
  (39.422650, -8.804941),
  (39.422698, -8.804951),
  (39.422743, -8.804973),
  (39.422783, -8.805009),
  (39.422816, -8.805054),
  (39.422843, -8.805106),
  (39.422862, -8.805164),
  (39.422874, -8.805224),
  (39.422876, -8.805287),
  (39.422857, -8.805342),
  (39.422811, -8.805359),
  (39.422764, -8.805345),
  (39.422722, -8.805316),
  (39.422682, -8.805280),
  (39.422645, -8.805240),
  (39.422610, -8.805196),
  (39.422574, -8.805155),
  (39.422532, -8.805122),
  (39.422486, -8.805103),
  (39.422440, -8.805114),
  (39.422417, -8.805165),
  (39.422440, -8.805219),
  (39.422480, -8.805254),
  (39.422522, -8.805285),
  (39.422563, -8.805319),
  (39.422602, -8.805355),
  (39.422642, -8.805391),
  (39.422683, -8.805424),
  (39.422725, -8.805455),
  (39.422768, -8.805484),
  (39.422812, -8.805511),
  (39.422857, -8.805532),
  (39.422900, -8.805561),
  (39.422925, -8.805612),
  (39.422909, -8.805668),
  (39.422863, -8.805683),
  (39.422816, -8.805668),
  (39.422772, -8.805641),
  (39.422731, -8.805609),
  (39.422690, -8.805575),
  (39.422651, -8.805538),
  (39.422612, -8.805501),
  (39.422569, -8.805473),
  (39.422522, -8.805478),
  (39.422517, -8.805534),
  (39.422543, -8.805586),
  (39.422577, -8.805631),
  (39.422614, -8.805671),
  (39.422652, -8.805710),
  (39.422691, -8.805746),
  (39.422732, -8.805781),
  (39.422773, -8.805813),
  (39.422816, -8.805843),
  (39.422858, -8.805873),
  (39.422901, -8.805902),
  (39.422946, -8.805926),
  (39.422994, -8.805924),
  (39.423034, -8.805891),
  (39.423069, -8.805847),
  (39.423098, -8.805797),
  (39.423120, -8.805741),
  (39.423135, -8.805682),
  (39.423145, -8.805621),
  (39.423148, -8.805558),
  (39.423144, -8.805496),
  (39.423133, -8.805435),
  (39.423117, -8.805376),
  (39.423098, -8.805318),
  (39.423078, -8.805261),
  (39.423058, -8.805204),
  (39.423037, -8.805147),
  (39.423014, -8.805092),
  (39.422989, -8.805038),
  (39.422961, -8.804987),
  (39.422931, -8.804938),
];

const _fatimaFinish = Gate(
  latitude: 39.564780,
  longitude: -8.643322,
  heading: 6,
  width: 16,
);
const _fatimaS1 = Gate(
  latitude: 39.564649,
  longitude: -8.641907,
  heading: 129,
  width: 16,
);
const _fatimaS2 = Gate(
  latitude: 39.564132,
  longitude: -8.642913,
  heading: 87,
  width: 16,
);

/// Longest length, width, karts and address come from Portuguese listings of
/// the track. The outline, corners and timing lines were traced from the
/// satellite photo.
final fatima = Venue(
  id: 'fatima',
  name: 'Funpark Fátima',
  place: 'Fátima, Santarém, Portugal',
  description:
      'A long, flowing track with sixteen corners. The start line is on the '
      'straight beside the building. T1 to T4 fold back on themselves, then a '
      'straight leads to T5 and the fast run to T8, under the trees. '
      'After the bottom straight, T9 to T12 lead back to the long T13 left, '
      'and T14 to T16 bring you round to the start.',
  facts: const [
    ('Length', 'About 1,010 m'),
    ('Longest layout', '1,180 m'),
    ('Width', '9 to 10 m'),
    ('Usual direction', 'Clockwise'),
    ('Corners', '16'),
    ('Rental karts', '270 cc'),
    ('Address', 'Estrada de Minde, 2495-326 Fátima'),
    ('Phone', '+351 249 521 030'),
    ('Website', 'funpark.pt'),
  ],
  note:
      'The track has several layouts. This is the one karts were driving in '
      'the satellite photo; on another one the outline and some corners do '
      'not match. Corner numbers are KarTommy\'s own. Trees hide the part '
      'after T8. The lines were placed from the photo, so check the start '
      'line on your first visit.',
  outline: _fatimaOutline,
  corners: const [
    Corner('T1', 39.565246, -8.643125),
    Corner('T2', 39.564870, -8.642589),
    Corner('T3', 39.564978, -8.642999),
    Corner('T4', 39.564476, -8.643061),
    Corner('T5', 39.564759, -8.642256),
    Corner('T6', 39.564375, -8.641596),
    Corner('T7', 39.564156, -8.641619),
    Corner('T8', 39.563940, -8.641314),
    Corner('T9', 39.563652, -8.643063),
    Corner('T10', 39.564029, -8.643197),
    Corner('T11', 39.564121, -8.642753),
    Corner('T12', 39.563902, -8.642436),
    Corner('T13', 39.564129, -8.641830),
    Corner('T14', 39.564106, -8.642439),
    Corner('T15', 39.564317, -8.642636),
    Corner('T16', 39.564264, -8.643297),
  ],
  layouts: [
    const Track(
      id: 'fatima',
      name: 'Funpark Fátima',
      finish: _fatimaFinish,
      sectors: [_fatimaS1, _fatimaS2],
    ),
    Track(
      id: 'fatima-reverse',
      name: 'Funpark Fátima, anticlockwise',
      finish: _reverse(_fatimaFinish),
      sectors: [_reverse(_fatimaS2), _reverse(_fatimaS1)],
    ),
  ],
  imageryZoom: 19,
  karts: const ['270 cc'],
);

const _fatimaOutline = [
  (39.564780, -8.643322),
  (39.564828, -8.643317),
  (39.564877, -8.643313),
  (39.564925, -8.643309),
  (39.564974, -8.643306),
  (39.565022, -8.643302),
  (39.565070, -8.643294),
  (39.565117, -8.643278),
  (39.565161, -8.643252),
  (39.565200, -8.643215),
  (39.565230, -8.643166),
  (39.565251, -8.643109),
  (39.565259, -8.643047),
  (39.565254, -8.642985),
  (39.565237, -8.642926),
  (39.565212, -8.642871),
  (39.565181, -8.642823),
  (39.565147, -8.642778),
  (39.565113, -8.642734),
  (39.565078, -8.642689),
  (39.565043, -8.642646),
  (39.565005, -8.642607),
  (39.564963, -8.642576),
  (39.564916, -8.642563),
  (39.564872, -8.642587),
  (39.564848, -8.642641),
  (39.564857, -8.642701),
  (39.564883, -8.642755),
  (39.564916, -8.642801),
  (39.564951, -8.642845),
  (39.564976, -8.642899),
  (39.564984, -8.642960),
  (39.564971, -8.643021),
  (39.564941, -8.643069),
  (39.564898, -8.643097),
  (39.564850, -8.643109),
  (39.564802, -8.643115),
  (39.564753, -8.643122),
  (39.564705, -8.643127),
  (39.564656, -8.643129),
  (39.564608, -8.643130),
  (39.564559, -8.643127),
  (39.564513, -8.643109),
  (39.564478, -8.643066),
  (39.564460, -8.643008),
  (39.564461, -8.642945),
  (39.564475, -8.642886),
  (39.564495, -8.642828),
  (39.564518, -8.642773),
  (39.564544, -8.642719),
  (39.564571, -8.642667),
  (39.564599, -8.642616),
  (39.564629, -8.642566),
  (39.564661, -8.642518),
  (39.564690, -8.642468),
  (39.564717, -8.642415),
  (39.564739, -8.642359),
  (39.564754, -8.642300),
  (39.564759, -8.642237),
  (39.564753, -8.642175),
  (39.564741, -8.642114),
  (39.564723, -8.642056),
  (39.564699, -8.642000),
  (39.564673, -8.641948),
  (39.564643, -8.641898),
  (39.564611, -8.641851),
  (39.564576, -8.641806),
  (39.564541, -8.641763),
  (39.564506, -8.641719),
  (39.564472, -8.641674),
  (39.564436, -8.641632),
  (39.564394, -8.641602),
  (39.564346, -8.641592),
  (39.564298, -8.641600),
  (39.564252, -8.641620),
  (39.564204, -8.641630),
  (39.564157, -8.641619),
  (39.564117, -8.641584),
  (39.564090, -8.641532),
  (39.564069, -8.641476),
  (39.564049, -8.641418),
  (39.564027, -8.641362),
  (39.563989, -8.641323),
  (39.563942, -8.641314),
  (39.563898, -8.641338),
  (39.563862, -8.641381),
  (39.563834, -8.641432),
  (39.563814, -8.641489),
  (39.563799, -8.641549),
  (39.563787, -8.641610),
  (39.563776, -8.641672),
  (39.563767, -8.641734),
  (39.563759, -8.641796),
  (39.563752, -8.641858),
  (39.563743, -8.641920),
  (39.563735, -8.641982),
  (39.563726, -8.642044),
  (39.563717, -8.642106),
  (39.563709, -8.642168),
  (39.563700, -8.642230),
  (39.563691, -8.642292),
  (39.563682, -8.642354),
  (39.563674, -8.642416),
  (39.563666, -8.642478),
  (39.563658, -8.642540),
  (39.563650, -8.642602),
  (39.563643, -8.642664),
  (39.563637, -8.642727),
  (39.563630, -8.642789),
  (39.563624, -8.642851),
  (39.563621, -8.642914),
  (39.563628, -8.642977),
  (39.563643, -8.643037),
  (39.563666, -8.643091),
  (39.563700, -8.643136),
  (39.563742, -8.643169),
  (39.563786, -8.643195),
  (39.563832, -8.643213),
  (39.563880, -8.643224),
  (39.563928, -8.643227),
  (39.563977, -8.643220),
  (39.564023, -8.643201),
  (39.564062, -8.643165),
  (39.564091, -8.643114),
  (39.564112, -8.643057),
  (39.564125, -8.642997),
  (39.564131, -8.642934),
  (39.564133, -8.642871),
  (39.564132, -8.642809),
  (39.564119, -8.642748),
  (39.564087, -8.642701),
  (39.564048, -8.642663),
  (39.564011, -8.642623),
  (39.563976, -8.642579),
  (39.563944, -8.642532),
  (39.563917, -8.642480),
  (39.563899, -8.642421),
  (39.563895, -8.642359),
  (39.563899, -8.642296),
  (39.563908, -8.642234),
  (39.563917, -8.642172),
  (39.563925, -8.642110),
  (39.563932, -8.642048),
  (39.563941, -8.641986),
  (39.563956, -8.641926),
  (39.563981, -8.641873),
  (39.564019, -8.641833),
  (39.564065, -8.641816),
  (39.564113, -8.641823),
  (39.564157, -8.641849),
  (39.564193, -8.641890),
  (39.564216, -8.641946),
  (39.564220, -8.642008),
  (39.564209, -8.642069),
  (39.564191, -8.642127),
  (39.564168, -8.642183),
  (39.564144, -8.642238),
  (39.564121, -8.642293),
  (39.564102, -8.642351),
  (39.564100, -8.642413),
  (39.564119, -8.642470),
  (39.564157, -8.642508),
  (39.564203, -8.642531),
  (39.564248, -8.642554),
  (39.564289, -8.642586),
  (39.564317, -8.642637),
  (39.564327, -8.642698),
  (39.564325, -8.642761),
  (39.564315, -8.642823),
  (39.564300, -8.642883),
  (39.564285, -8.642942),
  (39.564269, -8.643002),
  (39.564253, -8.643061),
  (39.564241, -8.643122),
  (39.564237, -8.643185),
  (39.564244, -8.643247),
  (39.564267, -8.643302),
  (39.564303, -8.643343),
  (39.564347, -8.643369),
  (39.564395, -8.643380),
  (39.564443, -8.643381),
  (39.564492, -8.643378),
  (39.564540, -8.643370),
  (39.564588, -8.643360),
  (39.564636, -8.643349),
  (39.564684, -8.643339),
  (39.564732, -8.643330),
];
