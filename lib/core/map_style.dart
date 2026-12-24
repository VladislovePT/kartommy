/// How two laps are shown in the comparison: on the satellite photo, on a street
/// map, or as glowing lines with a magnifying lens.
enum CompareStyle { satellite, street, lights }

/// How tracks, laps and karts are drawn on the map. Chosen in the settings.
class MapStyle {
  const MapStyle({
    this.trackWidth = 20,
    this.trackOpacity = 0.2,
    this.lapWidth = 2.25,
    this.lapOpacity = 0.65,
    this.kartSize = 12,
    this.lensSize = 0.95,
  });

  /// The drawn layout of a track, in screen pixels.
  final double trackWidth, trackOpacity;

  /// Driven laps. This is the width of the lap being looked at; the lap it is
  /// compared with is drawn thinner.
  final double lapWidth, lapOpacity;

  /// The triangle that shows a kart.
  final double kartSize;

  /// The magnifying lens, as a share of the room it has.
  final double lensSize;

  static const trackWidths = (1.0, 20.0);
  static const lapWidths = (1.0, 10.0);
  static const kartSizes = (12.0, 60.0);
  static const lensSizes = (0.4, 1.0);
  static const opacities = (0.1, 1.0);

  double get referenceWidth => lapWidth * 5 / 9;

  MapStyle copyWith({
    double? trackWidth,
    double? trackOpacity,
    double? lapWidth,
    double? lapOpacity,
    double? kartSize,
    double? lensSize,
  }) => MapStyle(
    trackWidth: trackWidth ?? this.trackWidth,
    trackOpacity: trackOpacity ?? this.trackOpacity,
    lapWidth: lapWidth ?? this.lapWidth,
    lapOpacity: lapOpacity ?? this.lapOpacity,
    kartSize: kartSize ?? this.kartSize,
    lensSize: lensSize ?? this.lensSize,
  );

  Map<String, dynamic> toJson() => {
    'trackWidth': trackWidth,
    'trackOpacity': trackOpacity,
    'lapWidth': lapWidth,
    'lapOpacity': lapOpacity,
    'kartSize': kartSize,
    'lensSize': lensSize,
  };

  /// Settings from before version 1.14 hold every value, also the ones that
  /// the user never touched. Those that are still the old standard follow the
  /// new one.
  static Map<Object?, Object?> withoutOldStandard(Map<Object?, Object?> json) =>
      {
        for (final MapEntry(:key, :value) in json.entries)
          if (const {
                'trackWidth': 6.0,
                'trackOpacity': 0.43,
                'kartSize': 20.0,
              }[key] !=
              value)
            key: value,
      };

  /// Anything missing or out of range falls back to something that can be drawn.
  factory MapStyle.fromJson(Object? json) {
    final j = json is Map ? json : const {};
    const standard = MapStyle();
    double read(String key, double fallback, (double, double) range) {
      final v = j[key];
      return v is num ? v.toDouble().clamp(range.$1, range.$2) : fallback;
    }

    return MapStyle(
      trackWidth: read('trackWidth', standard.trackWidth, trackWidths),
      trackOpacity: read('trackOpacity', standard.trackOpacity, opacities),
      lapWidth: read('lapWidth', standard.lapWidth, lapWidths),
      lapOpacity: read('lapOpacity', standard.lapOpacity, opacities),
      kartSize: read('kartSize', standard.kartSize, kartSizes),
      lensSize: read('lensSize', standard.lensSize, lensSizes),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MapStyle &&
      other.trackWidth == trackWidth &&
      other.trackOpacity == trackOpacity &&
      other.lapWidth == lapWidth &&
      other.lapOpacity == lapOpacity &&
      other.kartSize == kartSize &&
      other.lensSize == lensSize;

  @override
  int get hashCode => Object.hash(
    trackWidth,
    trackOpacity,
    lapWidth,
    lapOpacity,
    kartSize,
    lensSize,
  );
}
