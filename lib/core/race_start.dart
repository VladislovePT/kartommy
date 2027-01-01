import 'pit_zone.dart';
import 'sample.dart';
import 'track.dart';

enum GridMove {
  /// It stands on the grid.
  standing,

  /// It drove off from there.
  launched,
}

/// Notices when the kart stands on the grid and when it drives off, in the
/// readings of the RaceBox.
///
/// The grid is not drawn on the map. It is taken to be anywhere outside the pit
/// zone that is not far from the start line.
class GridWatch {
  GridWatch(this.finish, this.pit);

  final Gate finish;
  final PitZone pit;

  /// Metres from the start line. Even the last of 40 karts is not further back.
  static const reach = 150.0;

  /// A kart that waits in the pit lane wanders up to two metres out of the zone,
  /// as a real recording shows.
  static const _margin = 3.0;

  /// GPS says that a kart moves a little when it stands.
  static const _still = 1.0;

  /// Nobody runs or pushes a kart at this speed for long.
  static const _driving = 15 / 3.6;

  static const _standUs = 5000000, _drivingUs = 2000000;

  bool _standing = false;

  /// It stood on the grid and has not driven off since.
  bool get standing => _standing;

  int? _since, _drivesSince;
  int _lastStillUs = 0;
  (double, double) _spot = (0, 0);

  /// When it last stood still, on the GPS clock. After [GridMove.launched] that
  /// is when it drove off.
  int get lastStillUs => _lastStillUs;

  /// Where that was.
  (double, double) get spot => _spot;

  GridMove? add(Sample s) {
    if (!s.usable) return null;
    if (s.speed < _still) {
      _drivesSince = null;
      if (!_onGrid(s)) {
        _standing = false;
        _since = null;
        return null;
      }
      _lastStillUs = s.timeUs;
      _spot = (s.latitude, s.longitude);
      if (_standing || s.timeUs - (_since ??= s.timeUs) < _standUs) return null;
      _standing = true;
      return GridMove.standing;
    }
    _since = null;
    if (!_standing || s.speed < _driving) {
      _drivesSince = null;
      return null;
    }
    if (s.timeUs - (_drivesSince ??= s.timeUs) < _drivingUs) return null;
    _standing = false;
    _drivesSince = null;
    return GridMove.launched;
  }

  bool _onGrid(Sample s) =>
      toMetres(
            s.latitude,
            s.longitude,
            finish.latitude,
            finish.longitude,
          ).magnitude <=
          reach &&
      !pit.contains(s.latitude, s.longitude) &&
      pit.edgeDistance(s.latitude, s.longitude) > _margin;
}
