/// One 25 Hz reading. SI units: metres, metres per second, degrees, g.
class Sample {
  const Sample({
    required this.timeUs,
    required this.latitude,
    required this.longitude,
    this.timeValid = true,
    this.positionValid = true,
    this.satellites = 0,
    this.altitude = 0,
    this.horizontalAccuracy = 0,
    this.speed = 0,
    this.heading = 0,
    this.battery = 0,
    this.charging = false,
    this.gX = 0,
    this.gY = 0,
    this.gZ = 0,
    this.rotX = 0,
    this.rotY = 0,
    this.rotZ = 0,
  });

  /// UTC, microseconds since the epoch, from the GPS clock.
  final int timeUs;
  final double latitude, longitude, altitude, horizontalAccuracy;
  final double speed, heading;
  final bool timeValid, positionValid, charging;
  final int satellites, battery;
  final double gX, gY, gZ, rotX, rotY, rotZ;

  /// Good enough to time laps with.
  bool get usable => timeValid && positionValid;

  /// Metres per second. The heading comes from GPS movement, so below this it
  /// is mostly noise.
  static const minHeadingSpeed = 1.5;

  bool get headingKnown => speed >= minHeadingSpeed;

  double get speedKmh => speed * 3.6;
}
