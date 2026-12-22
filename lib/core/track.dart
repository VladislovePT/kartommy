import 'dart:math';

const _metresPerDegree = 111319.49;

/// Position of a point in metres east and north of an origin. Accurate to well
/// under a millimetre per metre over the size of a kart track.
Point<double> toMetres(
        double lat, double lon, double originLat, double originLon) =>
    Point(
      (lon - originLon) * _metresPerDegree * cos(originLat * pi / 180),
      (lat - originLat) * _metresPerDegree,
    );

(double lat, double lon) fromMetres(
        double east, double north, double originLat, double originLon) =>
    (
      originLat + north / _metresPerDegree,
      originLon + east / (_metresPerDegree * cos(originLat * pi / 180)),
    );

/// A timing line across the track that counts only when crossed in the
/// direction of [heading].
class Gate {
  const Gate({
    required this.latitude,
    required this.longitude,
    required this.heading,
    this.width = 16,
  });

  final double latitude, longitude;

  /// Driving direction in degrees clockwise from north.
  final double heading;

  /// Full length of the line in metres.
  final double width;

  /// The left and right ends of the line, seen in the driving direction.
  List<(double, double)> get ends {
    final h = heading * pi / 180;
    final e = cos(h) * width / 2, n = -sin(h) * width / 2;
    return [
      fromMetres(-e, -n, latitude, longitude),
      fromMetres(e, n, latitude, longitude),
    ];
  }

  /// How far along the move from A to B (0 to 1) the line is crossed, or null.
  double? crossing(double latA, double lonA, double latB, double lonB) {
    final a = toMetres(latA, lonA, latitude, longitude);
    final b = toMetres(latB, lonB, latitude, longitude);
    final h = heading * pi / 180;
    // Distance past the line, and distance sideways along it.
    double past(Point<double> p) => p.x * sin(h) + p.y * cos(h);
    double side(Point<double> p) => p.x * cos(h) - p.y * sin(h);
    final pa = past(a), pb = past(b);
    // A point exactly on the line belongs to the next move, so that one pass
    // is never counted twice.
    if (!(pa < 0 && pb >= 0)) return null;
    final f = -pa / (pb - pa);
    final s = side(a) + (side(b) - side(a)) * f;
    return s.abs() <= width / 2 ? f : null;
  }

  Gate copyWith({double? heading, double? width}) => Gate(
        latitude: latitude,
        longitude: longitude,
        heading: heading ?? this.heading,
        width: width ?? this.width,
      );

  Map<String, dynamic> toJson() => {
        'lat': latitude,
        'lon': longitude,
        'heading': heading,
        'width': width,
      };

  factory Gate.fromJson(Map<String, dynamic> j) => Gate(
        latitude: (j['lat'] as num).toDouble(),
        longitude: (j['lon'] as num).toDouble(),
        heading: (j['heading'] as num).toDouble(),
        width: (j['width'] as num).toDouble(),
      );
}

class Track {
  const Track({
    required this.id,
    required this.name,
    required this.finish,
    this.sectors = const [],
  });

  final String id;
  final String name;
  final Gate finish;

  /// Intermediate lines in driving order. Two lines make three sectors.
  final List<Gate> sectors;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'finish': finish.toJson(),
        'sectors': [for (final s in sectors) s.toJson()],
      };

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        id: j['id'] as String,
        name: j['name'] as String,
        finish: Gate.fromJson(j['finish'] as Map<String, dynamic>),
        sectors: [
          for (final s in j['sectors'] as List)
            Gate.fromJson(s as Map<String, dynamic>),
        ],
      );
}
