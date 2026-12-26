import '../core/lap_timer.dart';
import '../core/track.dart';
import '../live_session.dart';

/// What those who watch know about a drive besides the kart's position.
class LiveInfo {
  const LiveInfo({
    this.track,
    this.kart,
    this.driver,
    this.simulated = false,
    this.laps = const [],
    this.lapStartUs,
  });

  /// [driver] is the friend in the kart, null for the owner of the phone.
  factory LiveInfo.of(LiveSession session, {String? driver}) => LiveInfo(
    track: session.info.track,
    kart: session.info.kart,
    driver: driver,
    simulated: session.info.simulated,
    laps: session.timer?.laps ?? const [],
    lapStartUs: session.timer?.lapStartUs,
  );

  final Track? track;
  final String? kart, driver;
  final bool simulated;
  final List<Lap> laps;

  /// When the lap in progress began.
  final int? lapStartUs;

  Map<String, dynamic> toJson() => {
    'track': track?.toJson(),
    'kart': kart,
    'driver': driver,
    'simulated': simulated,
    'laps': [
      for (final l in laps) [l.startUs, l.endUs, l.approximate],
    ],
    'lapStart': lapStartUs,
  };

  factory LiveInfo.fromJson(Map<String, dynamic> j) => LiveInfo(
    track: j['track'] == null
        ? null
        : Track.fromJson(j['track'] as Map<String, dynamic>),
    kart: j['kart'] as String?,
    driver: j['driver'] as String?,
    simulated: j['simulated'] == true,
    laps: [
      for (final (i, l as List) in (j['laps'] as List).indexed)
        Lap(
          number: i + 1,
          startUs: l[0] as int,
          endUs: l[1] as int,
          sectorsUs: const [],
          approximate: l[2] as bool,
        ),
    ],
    lapStartUs: j['lapStart'] as int?,
  );
}
