import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../core/analysis.dart';
import '../core/cut.dart';
import '../core/kart.dart';
import '../core/lap_timer.dart';
import '../core/published.dart';
import '../core/racebox_protocol.dart';
import '../core/sample.dart';
import '../core/session_type.dart';
import '../core/track.dart';
import '../core/venues.dart';
import '../core/weather.dart';

class SessionInfo {
  const SessionInfo({
    required this.id,
    required this.startedAt,
    required this.deviceName,
    this.track,
    this.kart,
    this.weather,
    this.lapCount = 0,
    this.bestLapUs,
    this.simulated = false,
    this.shared = false,
    this.inCloud = true,
    this.published,
    this.from,
    this.event,
    this.type = SessionType.practice,
  });

  final String id;
  final DateTime startedAt;
  final String deviceName;

  /// A copy of the track, so later edits do not change old sessions.
  final Track? track;

  /// The kind of kart, such as "390 cc". Null when nobody said.
  final String? kart;

  /// Null when nobody said, as in sessions from before 1.40.
  final Weather? weather;

  /// Summary for the list. Laps themselves are worked out from the recording.
  final int lapCount;
  final int? bestLapUs;

  /// Made by the simulated kart, so not a real best to beat.
  final bool simulated;

  /// Friends on the same server may see and download it.
  final bool shared;

  /// False when the user keeps the recording on their phones only. Friends can
  /// then not have it either, so it is neither shared nor published.
  final bool inCloud;

  /// Its fastest laps, when they are on the leaderboard of the track.
  final PublishedLaps? published;

  /// The friend whose phone recorded it and who handed it over.
  final String? from;

  /// The team event that it was driven in.
  final String? event;

  /// Null for the race of an event in a session from before 1.51, which did not
  /// say which kind of race it was.
  final SessionType? type;

  /// Driven before the race of an event, as the driver or the team said.
  bool get qualifying => type == SessionType.qualifying;

  /// Whether it was the race of an event, and not something before it.
  bool get raced => !qualifying && type != SessionType.practice;

  /// What a saved session is that does not say so itself.
  static SessionType? _typeWithout(String? event, {required bool qualifying}) =>
      qualifying
      ? SessionType.qualifying
      : event == null
      ? SessionType.practice
      : null;

  SessionInfo withType(SessionType type) => _copy(
    track: track,
    kart: kart,
    weather: weather,
    lapCount: lapCount,
    bestLapUs: bestLapUs,
    shared: shared,
    inCloud: inCloud,
    published: published,
    type: type,
  );

  SessionInfo _copy({
    required Track? track,
    required String? kart,
    required Weather? weather,
    required int lapCount,
    required int? bestLapUs,
    required bool shared,
    required bool inCloud,
    required PublishedLaps? published,
    SessionType? type,
  }) => SessionInfo(
    id: id,
    startedAt: startedAt,
    deviceName: deviceName,
    track: track,
    kart: kart,
    weather: weather,
    lapCount: lapCount,
    bestLapUs: bestLapUs,
    simulated: simulated,
    shared: shared,
    inCloud: inCloud,
    published: published,
    from: from,
    event: event,
    type: type ?? this.type,
  );

  SessionInfo withLaps(Track? track, LapTimer? timer) => _copy(
    track: track,
    kart: kart,
    weather: weather,
    lapCount: timer?.laps.length ?? 0,
    bestLapUs: timer?.best?.durationUs,
    shared: shared,
    inCloud: inCloud,
    // Those were timed with the lines from before.
    published: null,
  );

  SessionInfo withShared(bool shared) => _copy(
    track: track,
    kart: kart,
    weather: weather,
    lapCount: lapCount,
    bestLapUs: bestLapUs,
    shared: shared,
    inCloud: inCloud || shared,
    published: published,
  );

  SessionInfo withKart(String? kart) => _copy(
    track: track,
    kart: kart,
    weather: weather,
    lapCount: lapCount,
    bestLapUs: bestLapUs,
    shared: shared,
    inCloud: inCloud,
    published: published,
  );

  SessionInfo withWeather(Weather? weather) => _copy(
    track: track,
    kart: kart,
    weather: weather,
    lapCount: lapCount,
    bestLapUs: bestLapUs,
    shared: shared,
    inCloud: inCloud,
    published: published,
  );

  SessionInfo withPublished(PublishedLaps? published) => _copy(
    track: track,
    kart: kart,
    weather: weather,
    lapCount: lapCount,
    bestLapUs: bestLapUs,
    shared: shared,
    inCloud: inCloud || published != null,
    published: published,
  );

  SessionInfo withCloud(bool inCloud) => _copy(
    track: track,
    kart: kart,
    weather: weather,
    lapCount: lapCount,
    bestLapUs: bestLapUs,
    shared: shared && inCloud,
    inCloud: inCloud,
    published: inCloud ? published : null,
  );

  /// A part of this session, or what remains of it, as a session of its own.
  /// The event has the whole one already. Its laps are not published, because
  /// they are somewhere else in the recording.
  SessionInfo part(
    String id, {
    required DateTime startedAt,
    required LapTimer? timer,
  }) => SessionInfo(
    id: id,
    startedAt: startedAt,
    deviceName: deviceName,
    track: track,
    kart: kart,
    weather: weather,
    lapCount: timer?.laps.length ?? 0,
    bestLapUs: timer?.best?.durationUs,
    simulated: simulated,
    shared: shared,
    from: from,
    type: type,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'device': deviceName,
    'track': track?.toJson(),
    'laps': lapCount,
    'bestUs': bestLapUs,
    'simulated': simulated,
    // Left out otherwise, so that sessions from before these existed stay the
    // same and are not all sent to the server again.
    'kart': ?kart,
    'weather': ?weather?.name,
    if (shared) 'shared': true,
    if (!inCloud) 'cloud': false,
    'published': ?published?.toJson(),
    'from': ?from,
    'event': ?event,
    // Apps from before there were types read this one.
    if (qualifying) 'qualifying': true,
    if (type != _typeWithout(event, qualifying: qualifying))
      'type': ?type?.name,
  };

  factory SessionInfo.fromJson(Map<String, dynamic> j) => SessionInfo(
    id: j['id'] as String,
    startedAt: DateTime.parse(j['startedAt'] as String),
    deviceName: j['device'] as String,
    track: j['track'] == null
        ? null
        : Track.fromJson(j['track'] as Map<String, dynamic>),
    kart: tidyKart(j['kart']),
    weather: Weather.parse(j['weather']),
    lapCount: j['laps'] as int,
    inCloud: j['cloud'] != false,
    bestLapUs: j['bestUs'] as int?,
    // Sessions from before version 1.2 only have the device name to go by.
    simulated:
        j['simulated'] as bool? ??
        const {
          'Simulated kart',
          'Example with simulated laps',
        }.contains(j['device']),
    shared: j['shared'] == true,
    published: PublishedLaps.parse(j['published']),
    from: j['from'] as String?,
    event: j['event'] as String?,
    type:
        SessionType.parse(j['type']) ??
        _typeWithout(
          j['event'] as String?,
          qualifying: j['qualifying'] == true,
        ),
  );
}

/// Files under one folder:
///   settings.json, tracks.json
///   sync.json                  what the sync server last had
///   friends.json               friends on the server and their sessions
///   supported.json             downloaded tracks, and the server's list
///   transfers.json             sessions handed from one driver to another
///   events.json                events of the user's teams
///   events/EVENT/PERSON.rbx    the best laps of teammates
///   events/EVENT/PHOTO-REV.jpg pictures of the pit plan
///   boards.json                leaderboards of published laps
///   boards/LAP.rbx             laps downloaded from them
///   friends/PERSON/ID.rbx      recordings downloaded from them
///   faces/PERSON-REV.jpg       pictures of friends and of the user
///   sessions/ID/session.json   summary and track
///   sessions/ID/data.rbx       the messages from the RaceBox, unchanged
class Store {
  Store(this.root);

  final Directory root;

  /// IDs become file names, so one from outside is checked first.
  static final safeId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$');

  File get _tracks => File('${root.path}/tracks.json');
  File get _sync => File('${root.path}/sync.json');
  File get _settings => File('${root.path}/settings.json');
  Directory get _sessions => Directory('${root.path}/sessions');
  Directory _session(String id) => Directory('${_sessions.path}/$id');

  Future<void> _lastWrite = Future.value();

  /// Writes to a second file first, so a crash cannot leave half a file. One
  /// write at a time, in order, so that two saves cannot get in each other's way.
  Future<void> _write(File file, Object json) {
    final text = jsonEncode(json);
    final write = _lastWrite.then((_) async {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(file.path);
    });
    // A failed write is reported to its caller and must not block later ones.
    _lastWrite = write.catchError((Object _) {});
    return write;
  }

  Future<List<SavedTrack>> loadTracks() async {
    if (!await _tracks.exists()) return [];
    return [
      for (final t in jsonDecode(await _tracks.readAsString()) as List)
        SavedTrack.fromJson(t as Map<String, dynamic>),
    ];
  }

  Future<void> saveTracks(List<SavedTrack> tracks) =>
      _write(_tracks, [for (final t in tracks) t.toJson()]);

  Future<Map<String, dynamic>> loadSettings() async => await _settings.exists()
      ? jsonDecode(await _settings.readAsString()) as Map<String, dynamic>
      : {};

  Future<void> saveSettings(Map<String, dynamic> s) => _write(_settings, s);

  /// Empty when there is none, or it cannot be read: then everything is compared
  /// with the server again.
  Future<Map<String, dynamic>> loadSync() async {
    try {
      return jsonDecode(await _sync.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveSync(Map<String, dynamic> state) => _write(_sync, state);

  File get _friends => File('${root.path}/friends.json');

  Future<Map<String, dynamic>> loadFriends() async => await _friends.exists()
      ? jsonDecode(await _friends.readAsString()) as Map<String, dynamic>
      : {};

  Future<void> saveFriends(Map<String, dynamic> f) => _write(_friends, f);

  File get _transfers => File('${root.path}/transfers.json');

  Future<Map<String, dynamic>> loadTransfers() async =>
      await _transfers.exists()
      ? jsonDecode(await _transfers.readAsString()) as Map<String, dynamic>
      : {};

  Future<void> saveTransfers(Map<String, dynamic> t) => _write(_transfers, t);

  File get _supported => File('${root.path}/supported.json');

  Future<Map<String, dynamic>> loadSupported() async =>
      await _supported.exists()
      ? jsonDecode(await _supported.readAsString()) as Map<String, dynamic>
      : {};

  Future<void> saveSupported(Map<String, dynamic> t) => _write(_supported, t);

  File get _events => File('${root.path}/events.json');

  Future<Map<String, dynamic>> loadEvents() async => await _events.exists()
      ? jsonDecode(await _events.readAsString()) as Map<String, dynamic>
      : {};

  Future<void> saveEvents(Map<String, dynamic> e) => _write(_events, e);

  Directory _eventLaps(String event) => Directory('${root.path}/events/$event');
  File _eventLap(String event, String person) =>
      File('${_eventLaps(event).path}/$person.rbx');

  Future<void> saveEventLap(
    String event,
    String person,
    Stream<List<int>> bytes,
  ) => _receive(_eventLap(event, person), bytes);

  Future<void> deleteEventLaps(String event) async {
    final folder = _eventLaps(event);
    if (await folder.exists()) await folder.delete(recursive: true);
  }

  /// The lap of a teammate, or null when it is not on this phone.
  Future<LapTrace?> loadEventLap(String event, String person, Track track) =>
      _bestLap(_eventLap(event, person).path, track);

  /// A picture of a driver or a team, in that revision.
  File eventPhoto(String event, String photo, int rev) =>
      File('${_eventLaps(event).path}/$photo-$rev.jpg');

  Future<void> saveEventPhoto(
    String event,
    String photo,
    int rev,
    Stream<List<int>> bytes,
  ) => _receive(eventPhoto(event, photo, rev), bytes);

  File get _boards => File('${root.path}/boards.json');

  Future<Map<String, dynamic>> loadBoards() async => await _boards.exists()
      ? jsonDecode(await _boards.readAsString()) as Map<String, dynamic>
      : {};

  Future<void> saveBoards(Map<String, dynamic> b) => _write(_boards, b);

  File boardLap(String key) => File('${root.path}/boards/$key.rbx');

  Future<void> saveBoardLap(String key, Stream<List<int>> bytes) =>
      _receive(boardLap(key), bytes);

  Future<List<Sample>> loadBoardLap(String key) => _read(boardLap(key));

  Directory get _faces => Directory('${root.path}/faces');

  /// The picture of a person, in that revision.
  File face(String person, int rev) => File('${_faces.path}/$person-$rev.jpg');

  Future<void> saveFace(String person, int rev, Stream<List<int>> bytes) =>
      _receive(face(person, rev), bytes);

  /// The names of the pictures that are on this phone.
  Future<Set<String>> loadFaces() async => {
    if (await _faces.exists())
      await for (final file in _faces.list())
        if (file is File && file.path.endsWith('.jpg'))
          file.uri.pathSegments.last,
  };

  Future<void> deleteFace(String name) async {
    final file = File('${_faces.path}/$name');
    if (await file.exists()) await file.delete();
  }

  File friendFile(String person, String session) =>
      File('${root.path}/friends/$person/$session.rbx');

  Future<void> saveFriendData(
    String person,
    String session,
    Stream<List<int>> bytes,
  ) => _receive(friendFile(person, session), bytes);

  Future<List<Sample>> loadFriendSamples(String person, String session) =>
      _read(friendFile(person, session));

  /// Newest first. A session that cannot be read is skipped, not deleted.
  Future<List<SessionInfo>> loadSessions() async {
    if (!await _sessions.exists()) return [];
    final result = <SessionInfo>[];
    await for (final dir in _sessions.list()) {
      final file = File('${dir.path}/session.json');
      try {
        result.add(
          SessionInfo.fromJson(
            jsonDecode(await file.readAsString()) as Map<String, dynamic>,
          ),
        );
      } catch (_) {
        continue;
      }
    }
    return result..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  Future<void> saveSession(SessionInfo s) =>
      _write(File('${_session(s.id).path}/session.json'), s.toJson());

  Future<void> deleteSession(String id) => _session(id).delete(recursive: true);

  Future<SessionRecorder> record(SessionInfo info) async {
    await saveSession(info);
    return SessionRecorder._(
      await File('${_session(info.id).path}/data.rbx')
          .open(mode: FileMode.append),
    );
  }

  File _data(String id) => File('${_session(id).path}/data.rbx');
  File dataFile(String id) => _data(id);

  /// Leaves only what the list shows.
  Future<void> deleteData(String id) async {
    if (await _data(id).exists()) await _data(id).delete();
  }

  /// In bytes. Null when there is no recording.
  int? dataSize(String id) {
    final file = _data(id).statSync();
    return file.type == FileSystemEntityType.notFound ? null : file.size;
  }

  /// Saves a recording made on another phone, whole or not at all.
  Future<void> saveData(String id, Stream<List<int>> bytes) =>
      _receive(_data(id), bytes);

  static int _received = 0;

  static Future<void> _receive(File file, Stream<List<int>> bytes) async {
    // Two may come in at once, such as a picture that is sent and fetched.
    final tmp = File('${file.path}.${_received++}.tmp');
    await file.parent.create(recursive: true);
    final sink = tmp.openWrite();
    try {
      await sink.addStream(bytes);
      await sink.flush();
    } finally {
      await sink.close();
    }
    await tmp.rename(file.path);
  }

  /// The best lap of a saved session, worked out with [track]. Runs beside the
  /// app, because reading a long session takes a moment.
  Future<LapTrace?> loadBestLap(String id, Track track) =>
      _bestLap(_data(id).path, track);

  static Future<LapTrace?> _bestLap(String path, Track track) => Isolate.run(
    () async {
      final samples = await _read(File(path));
      final best = LapTimer.replay(track, samples).best;
      return best == null ? null : LapTrace.build(samples, best, track.finish);
    },
  );

  /// Where the fastest laps of a session are in its recording.
  Future<List<LapSlice>> findLaps(String id, Track track) {
    final path = _data(id).path;
    return Isolate.run(
      () async => PublishedLaps.find(await File(path).readAsBytes(), track),
    );
  }

  /// The [most] fastest laps of a recording, worked out with [track]. Runs
  /// beside the app, like [loadBestLap].
  Future<List<LapTrace>> loadFastLaps(File recording, Track track, int most) {
    final path = recording.path;
    return Isolate.run(() async {
      final samples = await _read(File(path));
      final laps = [
        for (final lap in LapTimer.replay(track, samples).laps)
          if (!lap.approximate) lap,
      ]..sort((a, b) => a.durationUs.compareTo(b.durationUs));
      return [
        for (final lap in laps.take(most))
          ?LapTrace.build(samples, lap, track.finish),
      ];
    });
  }

  /// Only the recording of the best lap of a session, with its time.
  Future<({Uint8List recording, Lap lap})?> cutBestLap(String id, Track track) {
    final path = _data(id).path;
    return Isolate.run(() async {
      final file = File(path);
      if (!await file.exists()) return null;
      final all = await file.readAsBytes();
      final best = LapTimer.replay(track, _decode(all)).best;
      if (best == null) return null;
      final part = cutPart(all, best.startUs, best.endUs).bytes;
      return (recording: part, lap: best);
    });
  }

  /// A part of a saved session with its laps. Runs beside the app, like
  /// [loadBestLap].
  Future<(RecordingPart, LapTimer?)> loadPart(
    String id,
    Track? track,
    int? fromUs,
    int? toUs,
  ) {
    final path = _data(id).path;
    return Isolate.run(() async {
      final all = await File(path).readAsBytes();
      final part = fromUs == null && toUs == null
          ? RecordingPart(all, null, null)
          : cutPart(all, fromUs, toUs);
      return (part, _time(track, part.bytes));
    });
  }

  /// What remains of a saved session without a part. Null when that part is
  /// not in it.
  Future<List<(RecordingPart, LapTimer?)>?> loadRest(
    String id,
    Track? track,
    int? fromUs,
    int? toUs,
  ) {
    final path = _data(id).path;
    return Isolate.run(() async {
      final file = File(path);
      if (!await file.exists()) return null;
      final rest = cutOut(await file.readAsBytes(), fromUs, toUs);
      return rest == null
          ? null
          : [for (final part in rest) (part, _time(track, part.bytes))];
    });
  }

  static LapTimer? _time(Track? track, Uint8List recording) =>
      track == null ? null : LapTimer.replay(track, _decode(recording));

  Future<List<Sample>> loadSamples(String id) => _read(_data(id));

  static Future<List<Sample>> _read(File file) async {
    if (!await file.exists()) return [];
    return _decode(await file.readAsBytes());
  }

  static List<Sample> _decode(Uint8List recording) => [
    for (final m in RaceBoxParser().add(recording))
      if (m.isLiveData) decodeLiveData(m.payload),
  ];
}

/// Saves about once a second, so a flat phone battery costs a second of data.
class SessionRecorder {
  SessionRecorder._(this._file);

  final RandomAccessFile _file;
  final _pending = BytesBuilder();
  Future<void> _writes = Future.value();

  /// Set when the phone could not save, for example because it is full.
  Object? error;

  void add(Uint8List frame) {
    _pending.add(frame);
    if (_pending.length >= 25 * 88) _flush();
  }

  void _flush() {
    final bytes = _pending.takeBytes();
    _writes = _writes.then((_) async {
      try {
        await _file.writeFrom(bytes);
        await _file.flush();
      } catch (e) {
        error = e;
      }
    });
  }

  Future<void> close() async {
    _flush();
    await _writes;
    await _file.close();
  }
}
