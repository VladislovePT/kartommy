import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'competition/pit_plan.dart';
import 'competition/pit_watch.dart';
import 'competition/plan_room.dart';
import 'competition/team_event.dart';
import 'core/analysis.dart';
import 'core/brake_cue.dart';
import 'core/brake_zones.dart';
import 'core/cut.dart';
import 'core/lap_timer.dart';
import 'core/kart.dart';
import 'core/live_style.dart';
import 'core/map_style.dart';
import 'core/pit_zone.dart';
import 'core/published.dart';
import 'leaderboard/board_follower.dart';
import 'leaderboard/leaderboard.dart';
import 'leaderboard/board_source.dart';
import 'live/live_info.dart';
import 'live/live_point.dart';
import 'live/live_sender.dart';
import 'live/team_message.dart';
import 'live_session.dart';
import 'core/racebox_protocol.dart';
import 'core/sample.dart';
import 'core/race_simulator.dart';
import 'core/track.dart';
import 'core/track_draft.dart';
import 'core/venues.dart';
import 'core/session_type.dart';
import 'core/weather.dart';
import 'data/backup.dart';
import 'data/racechrono.dart';
import 'data/store.dart';
import 'device/kart_device.dart';
import 'device/phone_files.dart';
import 'sync/friends.dart';
import 'sync/lap_boards.dart';
import 'sync/supported_tracks.dart';
import 'sync/sync_controller.dart';
import 'sync/sync_run.dart';
import 'sync/transfers.dart';
import 'update/updater.dart';

/// A session on this phone whose laps can be read.
typedef LapSource = ({SessionInfo info, File file});

class AppController extends ChangeNotifier implements SyncLocal {
  AppController(this.store);

  final Store store;

  /// The officially supported tracks, those on this phone and those that the
  /// server offers.
  @override
  late final supported = SupportedTracks(store)..addListener(_tracksChanged);

  /// Set when the app can sync with a server.
  SyncController? sync;

  /// Knows the version of the app and finds newer ones.
  Updater? updater;

  /// Lets others watch a drive while it goes on.
  late final sender = LiveSender((client) => sync?.serverVia(client));

  /// Tracks of the user with only their lines, and lines that they moved on a
  /// supported track.
  List<Track> _tracks = [];

  /// Tracks that the user built in full, and their own versions of supported
  /// tracks.
  List<Venue> _own = [];

  List<SavedTrack> get _savedTracks => [
    for (final t in _tracks) SavedTrack(t),
    for (final v in _own) SavedTrack.of(v),
  ];
  List<SessionInfo> sessions = [];
  KartDevice? device;
  LiveSession? live;
  Track? _selected;

  /// Changes 25 times a second, so it is kept apart from [notifyListeners].
  final latest = ValueNotifier<Sample?>(null);

  final _parser = RaceBoxParser();
  StreamSubscription<Uint8List>? _bytes;
  Timer? _watchdog;
  DateTime? _lastData;
  bool receiving = false;

  bool get simulated => device is SimulatedDevice;

  /// The supported tracks on this phone, with any lines the user moved, then
  /// the user's own.
  List<Track> get tracks => [
    for (final v in venues)
      for (final t in v.layouts) _saved(t.id) ?? t,
    ...ownTracks,
  ];

  /// The user's own ones with only their lines.
  List<Track> get ownTracks => [
    for (final t in _tracks)
      if (!isBuiltIn(t)) t,
  ];

  Track? _saved(String id) => _tracks.where((t) => t.id == id).firstOrNull;

  /// A layout of a track that is known in full.
  static bool isBuiltIn(Track track) =>
      venues.any((v) => v.layouts.any((t) => t.id == track.id));

  /// The layouts of [venue] with any lines that the user moved.
  List<Track> layoutsOf(Venue venue) => [
    for (final t in venue.layouts) _saved(t.id) ?? t,
  ];

  /// A supported track whose lines the user moved.
  bool isAdjusted(Track track) => isBuiltIn(track) && _saved(track.id) != null;

  Track? get selectedTrack => _selected;
  LinkState get link => device?.link.value ?? LinkState.disconnected;

  /// Connected, with a position and clock that laps can be timed with.
  bool get ready => receiving && (latest.value?.usable ?? false);

  Future<void> load() async {
    await supported.load();
    _splitTracks(await store.loadTracks());
    sessions = await store.loadSessions();
    final settings = await store.loadSettings();
    _selected = tracks.where((t) => t.id == settings['track']).firstOrNull;
    _target =
        DeltaTarget.values.asNameMap()[settings['target']] ??
        DeltaTarget.session;
    final map = settings['map'];
    _mapStyle = MapStyle.fromJson(
      map is Map && settings['look'] != _look
          ? MapStyle.withoutOldStandard(map)
          : map,
    );
    _fullGlass = settings['fullGlass'] == true;
    _compareStyle =
        CompareStyle.values.asNameMap()[settings['compareStyle']] ??
        CompareStyle.satellite;
    _liveStyle =
        LiveStyle.values.asNameMap()[settings['liveStyle']] ?? LiveStyle.map;
    _dashboards = Dashboards.fromJson(settings['dashboards']);
    if (!_dashboards.picked.contains(_liveStyle)) {
      _liveStyle = _dashboards.picked.first;
    }
    _karts.clear();
    if (settings['karts'] case final Map karts) {
      for (final MapEntry(:key, :value) in karts.entries) {
        if (tidyKart(value) case final kart?) _karts['$key'] = kart;
      }
    }
    _wetOn = switch (settings['wetOn']) {
      final String day => day,
      _ => null,
    };
    _boardNames.clear();
    if (settings['boardNames'] case final Map names) {
      for (final MapEntry(:key, :value) in names.entries) {
        if (value is String) _boardNames['$key'] = value;
      }
    }
    _liveBoard = settings['liveBoard'] == true;
    _boardByServerName = settings['boardByServerName'] == true;
    if (settings['ghostLead'] case final num lead) {
      _ghostLeadMs = lead.clamp(0, maxGhostLeadMs).round();
    }
    _liveUpright = settings['liveUpright'] == true;
    _watchable = settings['watchable'] != false;
    _detectPits = settings['detectPits'] == true;
    _assistance = settings['assistance'] == true;
    _brakeCues = settings['brakeCues'] != false;
    _pitZones.clear();
    if (settings['pitZones'] case final Map zones) {
      for (final MapEntry(:key, :value) in zones.entries) {
        if (PitZone.parse(value) case final zone?) _pitZones['$key'] = zone;
      }
    }
    _premade = TeamMessage.listFrom(settings['messages']);
    final id = settings['deviceId'], name = settings['deviceName'];
    // Before 1.23 only the connected RaceBox was saved.
    _lastRaceBoxId = switch (settings['lastRaceBox'] ?? id) {
      final String last => last,
      _ => null,
    };
    if (id is String && name is String) {
      connect(RaceBoxDevice(id: id, name: name));
    }
    notifyListeners();
  }

  Future<void> _saveSettings() => store.saveSettings({
    'track': _selected?.id,
    'target': _target.name,
    'map': _mapStyle.toJson(),
    'look': _look,
    'fullGlass': _fullGlass,
    'compareStyle': _compareStyle.name,
    'liveStyle': _liveStyle.name,
    'dashboards': _dashboards.toJson(),
    'karts': _karts,
    'wetOn': ?_wetOn,
    'boardNames': _boardNames,
    'liveBoard': _liveBoard,
    'boardByServerName': _boardByServerName,
    'ghostLead': _ghostLeadMs,
    'liveUpright': _liveUpright,
    'watchable': _watchable,
    'detectPits': _detectPits,
    'assistance': _assistance,
    'brakeCues': _brakeCues,
    'pitZones': {
      for (final MapEntry(:key, :value) in _pitZones.entries)
        key: value.toJson(),
    },
    'messages': [for (final m in _premade) m.toJson()],
    'lastRaceBox': _lastRaceBoxId,
    if (device case final RaceBoxDevice d) ...{
      'deviceId': d.id,
      'deviceName': d.name,
    },
  });

  Future<void> connect(KartDevice next) async {
    await _closeDevice();
    device = next;
    if (simulated) {
      _selected = tracks.first;
    } else {
      unawaited(_saveSettings());
    }
    next.link.addListener(_onLink);
    _bytes = next.bytes.listen(_onBytes);
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) {
      final last = _lastData;
      if (receiving &&
          last != null &&
          DateTime.now().difference(last) > const Duration(seconds: 2)) {
        receiving = false;
        notifyListeners();
      }
    });
    next.open();
    notifyListeners();
  }

  Future<void> disconnect() async {
    await _closeDevice();
    await _saveSettings();
    notifyListeners();
  }

  Future<void> _closeDevice() async {
    final old = device;
    device = null;
    receiving = false;
    latest.value = null;
    _watchdog?.cancel();
    _parser.reset();
    old?.link.removeListener(_onLink);
    await _bytes?.cancel();
    await old?.close();
  }

  String? _lastRaceBoxId;

  /// The RaceBox that this phone was connected to last. It stays known after
  /// disconnecting.
  String? get lastRaceBoxId => _lastRaceBoxId;

  void _onLink() {
    if (link != LinkState.connected) receiving = false;
    if (device case RaceBoxDevice(:final id)
        when link == LinkState.connected && id != _lastRaceBoxId) {
      _lastRaceBoxId = id;
      unawaited(_saveSettings());
    }
    _parser.reset();
    notifyListeners();
  }

  void _onBytes(Uint8List bytes) {
    for (final message in _parser.add(bytes)) {
      if (!message.isLiveData) continue;
      _lastData = DateTime.now();
      final sample = decodeLiveData(message.payload);
      final session = live;
      var changed = !receiving || latest.value?.usable != sample.usable;
      receiving = true;
      if (session != null) {
        session.recorder.add(message.toFrame());
        final wasRunning = session.timer?.running ?? false;
        final lap = session.add(sample);
        if (sample.usable) {
          sender.add(LivePoint.of(sample, session.delta?.seconds));
        }
        pit?.add(sample);
        if (lap != null) {
          session.info = session.info.withLaps(
            session.info.track,
            session.timer,
          );
          unawaited(store.saveSession(session.info));
        }
        changed |=
            lap != null || wasRunning != (session.timer?.running ?? false);
      }
      latest.value = sample;
      if (changed) notifyListeners();
    }
  }

  Future<void> selectTrack(Track? track) async {
    _selected = track;
    notifyListeners();
    await _saveSettings();
  }

  /// The kart last chosen at each place.
  final Map<String, String> _karts = {};

  /// Both directions of a track have the same karts, and so does a track that
  /// somebody drew there.
  static String _place(Track track) => venueOf(track)?.id ?? track.id;

  /// The same for all layouts of a track, which share their karts.
  static String _site(Track track) => switch (venueOf(track)) {
    final venue? => mainOf(venue).id,
    null => track.id,
  };

  /// The kart for the next session. Without a track there is no choice to
  /// remember; it can be set afterwards.
  String? get selectedKart => switch (_selected) {
    final track? => _karts[_site(track)],
    null => null,
  };

  /// The kart last chosen at the place of [track].
  String? kartAt(Track track) => _karts[_site(track)];

  Future<void> selectKart(String? kart) async {
    final track = _selected;
    if (track == null) return;
    kart == null ? _karts.remove(_site(track)) : _karts[_site(track)] = kart;
    notifyListeners();
    await _saveSettings();
  }

  /// The day on which the user said that it is wet.
  String? _wetOn;

  static String _today() {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  /// The weather for the next session. Clear again the day after, because a
  /// forgotten "wet" is worse than choosing it twice.
  Weather get weather => _wetOn == _today() ? Weather.wet : Weather.clear;

  Future<void> selectWeather(Weather weather) async {
    _wetOn = weather == Weather.wet ? _today() : null;
    notifyListeners();
    await _saveSettings();
  }

  /// The user's name on the leaderboard of each venue.
  final Map<String, String> _boardNames = {};

  String? boardName(Venue venue) => _boardNames[venue.id];

  @override
  String? boardNameAt(Track track) => switch (boardVenue(track)) {
    final venue? => boardName(venue),
    null => null,
  };

  Future<void> setBoardName(Venue venue, String? name) async {
    name == null ? _boardNames.remove(venue.id) : _boardNames[venue.id] = name;
    notifyListeners();
    await _saveSettings();
  }

  final Map<String, BoardFollower> _boards = {};

  /// Replaced in tests.
  Future<Leaderboard> Function(Venue venue) fetchBoard = (venue) =>
      BoardSource.of(venue.timing!).fetch();

  /// The leaderboard of [venue], which has to have one.
  BoardFollower boardAt(Venue venue) =>
      _boards[venue.id] ??= BoardFollower(() => fetchBoard(venue));

  /// Where [track] is, if that place has a leaderboard.
  static Venue? boardVenue(Track? track) {
    if (track == null) return null;
    final venue = venueOf(track);
    if (venue == null) return null;
    final main = mainOf(venue);
    return main.timing != null
        ? main
        : venue.timing != null
        ? venue
        : null;
  }

  /// The user's row on the leaderboard of [venue].
  (BoardRow, BoardMatch)? meAt(Venue venue) {
    final follower = boardAt(venue);
    return findMe(
      follower.board?.rows ?? const [],
      chosenId: follower.chosenId,
      bestUs: recentBestAt(venue, DateTime.now()),
      name: boardName(venue),
      serverName: _boardByServerName ? sync?.friends.myName : null,
      others: follower.others,
    );
  }

  bool _liveUpright = false;

  /// Live timing starts in portrait instead of landscape.
  bool get liveUpright => _liveUpright;

  Future<void> setLiveUpright(bool upright) async {
    _liveUpright = upright;
    notifyListeners();
    await _saveSettings();
  }

  bool _watchable = true;

  /// Friends may watch while this phone records.
  bool get watchable => _watchable;

  Future<void> setWatchable(bool on) async {
    _watchable = on;
    notifyListeners();
    await _saveSettings();
  }

  bool _detectPits = false;

  /// This phone rides in the kart and notices pit stops by itself. Counts from
  /// the next session on.
  bool get detectPits => _detectPits;

  Future<void> setDetectPits(bool on) async {
    _detectPits = on;
    notifyListeners();
    await _saveSettings();
  }

  bool _assistance = false;

  /// Shows where the fastest laps brake.
  bool get assistance => _assistance;

  Future<void> setAssistance(bool on) async {
    _assistance = on;
    notifyListeners();
    await _saveSettings();
  }

  bool _brakeCues = true;

  /// With [assistance] live timing also shows when to brake.
  bool get brakeCues => _brakeCues;

  Future<void> setBrakeCues(bool on) async {
    _brakeCues = on;
    notifyListeners();
    await _saveSettings();
  }

  /// The brake zones of [track] for one kind of kart: from the leaderboard, and
  /// without it from the laps on this phone.
  Future<({BrakeZones? zones, bool published})> bestZones(
    Track track,
    String? kart, {
    bool simulated = true,
  }) async {
    final board = zoneBoards(track)
        .where((b) => sameKart(b.kart, kart))
        .firstOrNull;
    final best = board == null ? null : await findBoardZones(track, board);
    if (best != null) return (zones: best, published: true);
    final sources = lapSources(track).where(
      (s) => sameKart(s.info.kart, kart) && (simulated || !s.info.simulated),
    );
    return (zones: await findZones(track, sources.toList()), published: false);
  }

  /// Gets the cues for the driver ready, while the session already runs.
  Future<void> _loadCue(LiveSession session) async {
    final SessionInfo(:track, :kart, :weather, :simulated) = session.info;
    // In the wet everyone brakes elsewhere.
    if (!_assistance ||
        !_brakeCues ||
        track == null ||
        weather == Weather.wet) {
      return;
    }
    try {
      final sync = this.sync;
      if (sync != null && sync.signedIn && sync.boards.of(track.id) == null) {
        await sync.refreshBoards(track.id);
      }
      final found = await bestZones(track, kart, simulated: simulated);
      if (found.zones case final zones?) session.cue = BrakeCue(zones);
    } catch (e) {
      debugPrint('Could not find the brake zones: $e');
    }
  }

  /// The sessions with laps on [track], the user's and those downloaded from
  /// friends, with the fastest first. Wet ones brake elsewhere, so they are left
  /// out. Simulated ones only count when there is nothing else.
  List<LapSource> lapSources(Track track) {
    final friends = sync?.friends;
    final all = <String, LapSource>{
      for (final f in friends?.people ?? const <Friend>[])
        for (final s in f.sessions)
          if (friends!.isDownloaded(f, s.info))
            s.info.id: (info: s.info, file: store.friendFile(f.id, s.info.id)),
      // Not the drive that is still going on.
      for (final s in sessions)
        if (s.id != live?.info.id && isHere(s))
          s.id: (info: s, file: store.dataFile(s.id)),
    };
    final here = [
      for (final s in all.values)
        if (s.info.track?.id == track.id &&
            s.info.bestLapUs != null &&
            s.info.weather != Weather.wet)
          s,
    ]..sort((a, b) => a.info.bestLapUs!.compareTo(b.info.bestLapUs!));
    final real = here.where((s) => !s.info.simulated).toList();
    return real.isEmpty ? here : real;
  }

  /// The leaderboards of [track] with enough laps for the brake zones, without
  /// the wet ones.
  List<LapBoard> zoneBoards(Track track) => [
    for (final b in sync?.boards.of(track.id) ?? const <LapBoard>[])
      if (b.weather != Weather.wet && b.laps.length >= BrakeZones.fewestLaps) b,
  ];

  /// Where the fastest laps on [board] brake. Null when too few of them can be
  /// fetched or compared.
  Future<BrakeZones?> findBoardZones(Track track, LapBoard board) async {
    final laps = <LapTrace>[];
    var failed = 0;
    for (final lap in board.laps) {
      // Without a connection there is no use in asking for every lap.
      if (laps.length == BrakeZones.mostLaps || failed == 2) break;
      try {
        if (await sync!.downloadLap(track.id, lap) != null) {
          failed++;
          continue;
        }
        final read = await sync!.boards.read(lap, track);
        if (read == null) continue;
        final (timer, samples) = read;
        final trace = LapTrace.build(samples, timer.best!, track.finish);
        if (trace != null) laps.add(trace);
      } catch (e) {
        debugPrint('Could not read the published lap ${lap.key}: $e');
      }
    }
    return BrakeZones.of(laps);
  }

  /// Where the fastest laps in [sources] brake, or null without enough laps.
  /// They have to be of one kart, fastest first.
  Future<BrakeZones?> findZones(Track track, List<LapSource> sources) async {
    const most = BrakeZones.mostLaps;
    var laps = <LapTrace>[];
    for (final s in sources) {
      // The rest is slower than what was found.
      if (laps.length == most &&
          laps.last.lap.durationUs <= s.info.bestLapUs!) {
        break;
      }
      try {
        laps.addAll(await store.loadFastLaps(s.file, track, most));
      } catch (e) {
        debugPrint('Could not read the laps of ${s.info.id}: $e');
      }
      laps.sort((a, b) => a.lap.durationUs.compareTo(b.lap.durationUs));
      laps = laps.take(most).toList();
    }
    return BrakeZones.of(laps);
  }

  /// Pit zones that the user drew, by place like the karts.
  final Map<String, PitZone> _pitZones = {};

  static PitZone? _knownPitZone(Track track) => venueOf(track)?.pit;

  PitZone? pitZone(Track track) =>
      _pitZones[_place(track)] ?? _knownPitZone(track);

  bool ownPitZone(Track track) => _pitZones.containsKey(_place(track));

  /// Null goes back to the one that comes with the app, if there is one.
  Future<void> setPitZone(Track track, PitZone? zone) async {
    zone == null
        ? _pitZones.remove(_place(track))
        : _pitZones[_place(track)] = zone;
    notifyListeners();
    await _saveSettings();
  }

  /// Ties the drive that is going on to the plan of an endurance race. In other
  /// drives it shows the pit stops, and is null when that is off or nobody knows
  /// where the pit is.
  PitWatch? pit;

  void _watchPits(Track? track, TeamEvent? event) {
    final zone = track == null ? null : pitZone(track), sync = this.sync;
    final race =
        sync != null &&
        sync.signedIn &&
        event?.kind == EventKind.endurance &&
        sync.events[event!.id] != null;
    final qualifies =
        !race && event?.qualifying != null && (live?.info.qualifying ?? false);
    if (!race && !qualifies && (!_detectPits || zone == null)) return;
    pit = PitWatch(
      zone,
      finish: track?.finish,
      room: race ? PlanRoom.of(sync, event.id) : null,
      qualifies: qualifies,
      notices: _detectPits,
      onDriver: _pitDriver,
      onRace: _onRace,
      onBack: () => _markType(
        event?.qualifying != null ? SessionType.qualifying : _raceType(event),
      ),
    );
  }

  /// The race gets a session of its own, apart from the qualifying.
  void _onRace(PitDriver? first) {
    final laps = (live?.info.lapCount ?? 0) > 0;
    if (!laps) _markType(_raceType(liveEvent));
    _want(
      first == null || !canTransfer ? liveDriver : _personOf(first),
      fresh: laps,
    );
  }

  void _markType(SessionType type) {
    final session = live;
    if (session == null || session.info.type == type) return;
    session.info = session.info.withType(type);
    unawaited(store.saveSession(session.info));
  }

  /// Whether a drive in [event] that begins now is from before the race. In a
  /// normal race that is so until the user said otherwise once.
  bool _beginsQualifying(TeamEvent? event) {
    if (event?.qualifying == null) return false;
    if (event!.kind == EventKind.race) {
      return !sessions.any((s) => s.event == event.id && s.raced);
    }
    final plan = sync?.events.drafts[event.id]?.plan ?? event.pit.plan;
    return plan == null || !plan.ready && !plan.clock.started;
  }

  static SessionType _raceType(TeamEvent? event) => switch (event?.kind) {
    null => SessionType.practice,
    EventKind.race => SessionType.sprint,
    EventKind.endurance => SessionType.stint,
  };

  /// What [session] was driven for. Older sessions do not say which kind of race
  /// it was, so then the event does, if this phone knows it.
  SessionType? typeOf(SessionInfo session) =>
      session.type ??
      switch (sync?.events[session.event]) {
        final event? => _raceType(event),
        null => null,
      };

  Person? _personOf(PitDriver driver) =>
      takers(live?.info.event).where((p) => p.id == driver.member).firstOrNull;

  /// The laps from here on are for whoever got in. Someone without the app
  /// cannot have them, so they stay with the user.
  void _pitDriver(PitDriver driver) {
    if (canTransfer) _want(_personOf(driver));
  }

  void _want(Person? to, {bool fresh = false}) {
    final waiting = _wanted;
    _wanted = (to: to, fresh: fresh || (waiting?.fresh ?? false));
    if (waiting == null) unawaited(_changeToWanted());
  }

  /// Who should get in once the change that goes on is done. The last one counts
  /// when the driver changes their mind. With `fresh` a new session begins even
  /// for the same driver.
  ({Person? to, bool fresh})? _wanted;

  Future<void> _changeToWanted() async {
    while (_changing != null) {
      await _changing;
      // Lets the change clear itself.
      await Future<void>.delayed(Duration.zero);
    }
    final wanted = _wanted;
    _wanted = null;
    if (wanted != null) await changeDriver(wanted.to, fresh: wanted.fresh);
  }

  /// How long the simulated kart stands in the pit, so that the whole stop takes
  /// a little longer than the plan asks for. Null to keep it on the track.
  Duration? get simulatedStop {
    final pit = this.pit;
    if (pit == null || !pit.auto.stops || pit.stage != null) return null;
    final asked = pit.race?.plan.rules.pitMs ?? 0;
    // It is in the zone for half a minute more, to drive in and out.
    return Duration(milliseconds: max(20000, asked - 25000));
  }

  /// How long the simulated kart stands on the grid. Null while there is no race
  /// to start.
  Duration? get simulatedGrid =>
      pit?.stage == null ? null : const Duration(seconds: 10);

  List<TeamMessage> _premade = TeamMessage.standard;

  /// Messages to send to a driver with one tap, normal and urgent ones.
  List<TeamMessage> premade({required bool urgent}) => [
    for (final m in _premade)
      if (m.urgent == urgent) m,
  ];

  /// Puts [message] in the place of [old]. Without [old] it is added, and
  /// without [message] the old one is deleted.
  Future<void> setPremade(TeamMessage? old, TeamMessage? message) async {
    final all = [..._premade];
    final i = old == null ? -1 : all.indexOf(old);
    if (i >= 0) all.removeAt(i);
    if (message != null && !all.contains(message)) {
      all.insert(i >= 0 ? i : all.length, message);
    }
    _premade = all;
    notifyListeners();
    await _saveSettings();
  }

  bool _liveBoard = false;

  /// Shows the user's place on the leaderboard in live timing.
  bool get liveBoard => _liveBoard;

  Future<void> setLiveBoard(bool on) async {
    _liveBoard = on;
    notifyListeners();
    await _saveSettings();
  }

  bool _boardByServerName = false;

  /// Also looks for the name that friends see on the server.
  bool get boardByServerName => _boardByServerName;

  Future<void> setBoardByServerName(bool on) async {
    _boardByServerName = on;
    notifyListeners();
    await _saveSettings();
  }

  /// The best lap that the RaceBox timed at [venue] in the last few hours, to
  /// find the user on the leaderboard with.
  int? recentBestAt(Venue venue, DateTime now) {
    bool here(Track? t) => venue.layouts.any((l) => l.id == t?.id);
    final running = live;
    if (running != null && here(running.info.track)) {
      final best = running.timer?.best?.durationUs;
      if (best != null && !running.info.simulated) return best;
    }
    // Newest first.
    return sessions
        .where(
          (s) =>
              !s.simulated &&
              here(s.track) &&
              s.bestLapUs != null &&
              now.difference(s.startedAt).abs() < const Duration(hours: 3),
        )
        .firstOrNull
        ?.bestLapUs;
  }

  /// Karts to choose from: those for hire at [track], and those that the user
  /// or a friend drove there. [also] is always in the list.
  List<String> kartsAt(Track? track, {String? also}) {
    final place = track == null ? null : _site(track);
    final names = <String?, String>{};
    void add(String? name) {
      if (name != null) names.putIfAbsent(kartKey(name), () => name);
    }

    if (track != null) {
      venueOf(track)?.karts.forEach(add);
    }
    for (final s in [
      ...sessions,
      for (final f in sync?.friends.people ?? const <Friend>[])
        for (final s in f.sessions) s.info,
    ]) {
      if (place == null || s.track != null && _site(s.track!) == place) {
        add(s.kart);
      }
    }
    if (place != null) add(_karts[place]);
    add(also);
    return names.values.toList();
  }

  /// The user's best lap with the kart and on the track of the next session.
  int? get bestHere =>
      _fastestHere(_selected, selectedKart, cloudToo: true)?.bestLapUs;

  /// The friend who drove a session and has not accepted it yet. Its laps are
  /// not the user's.
  Person? driverOf(SessionInfo session) => sync?.transfers.driverOf(session.id);

  bool isMine(SessionInfo session) => driverOf(session) == null;

  SessionInfo? _fastestHere(
    Track? track,
    String? kart, {
    bool simulated = false,
    Person? driver,
    // Without a recording there is only the time to go by.
    bool cloudToo = false,
  }) {
    SessionInfo? best;
    for (final s in sessions) {
      if (track == null ||
          s.track?.id != track.id ||
          !sameKart(s.kart, kart) ||
          s.simulated != simulated ||
          driverOf(s)?.id != driver?.id ||
          s.bestLapUs == null ||
          !cloudToo && !isHere(s)) {
        continue;
      }
      if (best == null || s.bestLapUs! < best.bestLapUs!) best = s;
    }
    return best;
  }

  /// Corrects the kart of saved sessions.
  Future<void> setKart(Iterable<SessionInfo> which, String? kart) =>
      _correct(which, (s) => s.kart == kart ? s : s.withKart(kart));

  /// Corrects the weather of a saved session.
  Future<void> setWeather(SessionInfo session, Weather weather) => _correct([
    session,
  ], (s) => s.weather == weather ? s : s.withWeather(weather));

  /// Corrects what a saved session was driven for.
  Future<void> setType(SessionInfo session, SessionType type) =>
      _correct([session], (s) => s.type == type ? s : s.withType(type));

  /// [change] gives the same session back when there is nothing to change.
  Future<void> _correct(
    Iterable<SessionInfo> which,
    SessionInfo Function(SessionInfo session) change,
  ) async {
    final ids = {for (final s in which) s.id};
    final changed = <SessionInfo>[];
    sessions = [
      for (final s in sessions)
        if (!ids.contains(s.id))
          s
        else if (change(s) case final next)
          if (identical(next, s)) s else (changed..add(next)).last,
    ];
    notifyListeners();
    for (final s in changed) {
      await store.saveSession(s);
    }
    sync?.changed();
  }

  void _splitTracks(List<SavedTrack> saved) {
    _tracks = [
      for (final s in saved)
        if (s.venue == null) s.track,
    ];
    _own = [for (final s in saved) ?s.venue];
    useOwnVenues(_own);
  }

  /// Replaces the user's version of [venue], or adds it.
  void _putOwn(Venue venue) {
    final i = _own.indexWhere((v) => v.id == venue.id);
    i < 0 ? _own.add(venue) : _own[i] = venue;
    _tracks.removeWhere(
      (t) => t.id == venue.id || venue.layouts.any((l) => l.id == t.id),
    );
    useOwnVenues(_own);
  }

  /// Saves a whole track: a new one, or the user's version of a supported one.
  Future<void> saveVenue(Venue venue) async {
    for (final t in venue.layouts) {
      // Moved lines of the other direction were saved apart.
      if (t.id != venue.id && _saved(t.id) != null) {
        sync?.markDeleted('track/${t.id}');
      }
    }
    _putOwn(venue);
    _pitZones.remove(venue.id);
    final same = venue.layouts.where((t) => t.id == _selected?.id).firstOrNull;
    await store.saveTracks(_savedTracks);
    sync?.changed();
    await selectTrack(same ?? venue.layouts.first);
  }

  /// Whether the user changed a supported track in any way.
  bool isEdited(Venue venue) =>
      isOwnVenue(venue) ||
      venue.layouts.any(isAdjusted) ||
      _pitZones.containsKey(venue.id);

  /// The user's version of [venue] with everything they changed, for sending it
  /// in. The other half is what is wrong with it.
  (Venue?, String?) wholeVersion(Venue venue) {
    final draft = TrackDraft.ofVenue(
      venue,
      layouts: layoutsOf(venue),
      pit: pitZone(venue.layouts.first),
    );
    final problem = draft.problem;
    if (problem != null) return (null, problem);
    if (draft.place.trim().isEmpty) {
      return (null, 'Add the town and country first, under Details.');
    }
    return (draft.venue, null);
  }

  @override
  bool isUnchangedSince(Venue sent) {
    final here = venues.where((v) => v.id == sent.id).firstOrNull;
    if (here == null || !isEdited(here)) return false;
    // The server sets the timing, and trims the texts.
    String plain(Venue v) => jsonEncode(
      v.toJson()
        ..remove('timing')
        ..remove('version'),
    );
    final mine = wholeVersion(here).$1;
    return mine != null && plain(mine) == plain(sent);
  }

  @override
  Future<void> useOfficial(Venue venue) => resetVenue(venue);

  /// Brings the official version of a supported track back, or deletes a track
  /// that the user built.
  Future<void> resetVenue(Venue venue) async {
    for (final id in {venue.id, for (final t in venue.layouts) t.id}) {
      if (_saved(id) != null || _own.any((v) => v.id == id)) {
        sync?.markDeleted('track/$id');
      }
      _forget(id);
    }
    _pitZones.remove(venue.id);
    _tracksChanged();
    await store.saveTracks(_savedTracks);
    await _saveSettings();
    sync?.changed();
  }

  void _forget(String id) {
    _tracks.removeWhere((t) => t.id == id);
    _own.removeWhere((v) => v.id == id);
    useOwnVenues(_own);
  }

  Future<void> saveTrack(Track track) async {
    if (_own.where((v) => v.layouts.any((t) => t.id == track.id)).firstOrNull
        case final venue?) {
      await saveVenue(
        venue.withLayouts([
          for (final t in venue.layouts) t.id == track.id ? track : t,
        ]),
      );
      return selectTrack(track);
    }
    final i = _tracks.indexWhere((t) => t.id == track.id);
    i < 0 ? _tracks.add(track) : _tracks[i] = track;
    await store.saveTracks(_savedTracks);
    sync?.changed();
    await selectTrack(track);
  }

  Future<void> deleteTrack(Track track) async {
    sync?.markDeleted('track/${track.id}');
    await _removeTrack(track.id);
    sync?.changed();
  }

  /// A supported track was downloaded, updated or removed.
  void _tracksChanged() {
    final id = _selected?.id;
    if (id != null) {
      _selected = tracks.where((t) => t.id == id).firstOrNull;
    }
    notifyListeners();
  }

  /// Takes a downloaded track off the list, with any lines the user moved. The
  /// other layouts of a track go with it.
  Future<void> removeDownload(Venue venue) async {
    final all = mainOf(venue).id == venue.id ? allLayouts(venue) : [venue];
    for (final v in all) {
      if (!supported.canRemove(v)) continue;
      await resetVenue(v);
      await supported.remove(v);
    }
    await _saveSettings();
  }

  /// The tracks of the sessions on this phone.
  @override
  Set<String> get drivenTracks => {for (final s in sessions) ?s.track?.id};

  Future<void> _removeTrack(String id) async {
    _forget(id);
    // A supported track goes back to its own lines instead of away.
    _tracksChanged();
    await store.saveTracks(_savedTracks);
    await _saveSettings();
  }

  /// With an [event] its track and kart count, and its team can watch.
  Future<void> startSession({TeamEvent? event}) async {
    if (live != null) return;
    final now = DateTime.now();
    if (event?.id != _lastEvent) _eventTarget = DeltaTarget.team;
    _lastEvent = event?.id;
    await _record(
      SessionInfo(
        id: '${now.millisecondsSinceEpoch}',
        startedAt: now,
        deviceName: device?.name ?? '',
        track: event?.track ?? _selected,
        kart: event == null ? selectedKart : event.kart,
        weather: weather,
        simulated: simulated,
        event: event?.id,
        type: _beginsQualifying(event)
            ? SessionType.qualifying
            : _raceType(event),
      ),
    );
    _watchPits(live?.info.track, event);
    if ((sync?.signedIn ?? false) && (event != null || _watchable && _seen)) {
      sender.start(_liveInfo, event: event?.id);
    }
  }

  /// Whether a friend could watch. A server from before there were requests
  /// would show the drive to everyone, and nobody agreed to that.
  bool get _seen => switch (sync?.friends) {
    final friends? => friends.code != null && friends.current.isNotEmpty,
    null => false,
  };

  /// The event that is being driven.
  TeamEvent? get liveEvent => sync?.events[live?.info.event];

  /// Whose lap the live delta compares with in an event. The event can change
  /// meanwhile, the lap that was read cannot.
  String? teamLapOf;

  /// Goes on across a change of driver.
  Map<String, dynamic> _liveInfo() =>
      LiveInfo.of(live!, driver: liveDriver?.name).toJson();

  Future<void> _record(SessionInfo info) async {
    final session = LiveSession(
      info,
      await store.record(info),
      target: info.event == null ? _target : _eventTarget,
    );
    live = session;
    // Not waited for: recording must start at once.
    session.prepared = Future.wait([_loadBestEver(session), _loadCue(session)]);
    notifyListeners();
  }

  /// The friend who is driving now. Null for the user.
  Person? get liveDriver => switch (live) {
    final session? => driverOf(session.info),
    null => null,
  };

  /// Who can get a session of [event]: friends, and the rest of its team.
  List<Person> takers(String? event) {
    final sync = this.sync;
    if (sync == null || !sync.signedIn || sync.transfers.serverTooOld) {
      return const [];
    }
    return [
      ...{
        for (final f in sync.friends.current) f.id: f.name,
        for (final m in sync.events[event]?.members ?? const <TeamMember>[])
          if (!m.me) m.id: m.name,
      }.entries.map((e) => (id: e.key, name: e.value)),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Whether there is anyone to hand the session to that goes on.
  bool get canTransfer => takers(live?.info.event).isNotEmpty;

  Future<void>? _changing;

  /// Someone else gets into the kart: a friend, or the user when [to] is null.
  /// The recording goes on as a new session, without a gap. A friend gets it
  /// afterwards, if they accept.
  /// With [fresh] also when the driver stays the same.
  Future<void> changeDriver(Person? to, {bool fresh = false}) async {
    final session = live;
    if (session == null ||
        _changing != null ||
        !fresh && liveDriver?.id == to?.id) {
      return;
    }
    final change = _changing = _changeDriver(session, to, fresh: fresh);
    try {
      await change;
    } finally {
      _changing = null;
    }
  }

  Future<void> _changeDriver(
    LiveSession old,
    Person? to, {
    bool fresh = false,
  }) async {
    final transfers = sync!.transfers;
    if (old.timer case final timer? when !timer.running && !fresh) {
      // No lap was begun, so the whole session is for the new driver.
      for (final t in transfers.of(old.info.id).toList()) {
        await transfers.remove(t.id);
      }
      if (to != null) await transfers.add(_transfer(old.info.id, to));
      old.delta?.earlierBest = null;
      old.prepared = _loadBestEver(old);
      return notifyListeners();
    }
    final now = DateTime.now();
    final info = SessionInfo(
      id: '${now.millisecondsSinceEpoch}',
      startedAt: now,
      deviceName: old.info.deviceName,
      track: old.info.track,
      kart: old.info.kart,
      weather: old.info.weather,
      simulated: old.info.simulated,
      event: old.info.event,
      type: fresh ? _raceType(liveEvent) : old.info.type,
    );
    // Before recording, so that it is still known after a crash.
    if (to != null) await transfers.add(_transfer(info.id, to));
    // The old session goes on until the new one takes over.
    await _record(info);
    await _finish(old);
  }

  static Transfer _transfer(
    String sessionId,
    Person to, [
    int? fromUs,
    int? toUs,
  ]) {
    final random = Random.secure();
    final mark = [
      for (var i = 0; i < 8; i++) random.nextInt(16).toRadixString(16),
    ].join();
    return Transfer(
      id: '${DateTime.now().millisecondsSinceEpoch}-$mark',
      to: to,
      session: Transfer.rootOf(sessionId),
      fromUs: fromUs,
      toUs: toUs,
    );
  }

  /// The ends of a part of [session] as an offer needs them. Null stays null for
  /// a complete session. What is left of one after an earlier transfer has to be
  /// told apart from its other parts.
  static (int?, int?) _bounds(
    SessionInfo session,
    List<Sample> samples,
    int? fromUs,
    int? toUs,
  ) {
    if (Transfer.rootOf(session.id) == session.id) return (fromUs, toUs);
    final timed = samples.where((s) => s.timeValid);
    return (fromUs ?? timed.first.timeUs, toUs ?? timed.last.timeUs);
  }

  /// An offer that has some of the same part of [session] in it.
  Transfer? offered(
    SessionInfo session,
    List<Sample> samples,
    int? fromUs,
    int? toUs,
  ) {
    final (from, to) = _bounds(session, samples, fromUs, toUs);
    return sync?.transfers
        .of(session.id)
        .where((t) => t.overlaps(from, to))
        .firstOrNull;
  }

  /// Offers a session, or the part between two GPS times, to the friend who
  /// drove it. It stays with the user until the friend accepts.
  Future<void> offer(
    SessionInfo session,
    List<Sample> samples,
    Person to, {
    int? fromUs,
    int? toUs,
  }) async {
    if (offered(session, samples, fromUs, toUs) != null) return;
    final (from, until) = _bounds(session, samples, fromUs, toUs);
    await sync!.transfers.add(_transfer(session.id, to, from, until));
    sync!.changed();
  }

  /// A part of a session is no longer tied to the event, so it has to say
  /// itself what it was.
  SessionInfo _typed(SessionInfo session) => switch (typeOf(session)) {
    final type? => session.withType(type),
    null => session,
  };

  @override
  Future<({SessionInfo info, Uint8List recording})?> partFor(
    Transfer transfer,
  ) async {
    for (final s in sessions) {
      if (Transfer.rootOf(s.id) != transfer.session) continue;
      if (!await store.dataFile(s.id).exists()) continue;
      final (part, timer) = await store.loadPart(
        s.id,
        s.track,
        transfer.fromUs,
        transfer.toUs,
      );
      // Another part of the same session.
      if (!transfer.whole && part.lengthUs < minPartUs) continue;
      final first = part.firstUs;
      return (
        info: _typed(s).part(
          transfer.id,
          startedAt: transfer.fromUs == null || first == null
              ? s.startedAt
              : DateTime.fromMicrosecondsSinceEpoch(first, isUtc: true),
          timer: timer,
        ),
        recording: part.bytes,
      );
    }
    return null;
  }

  @override
  Future<void> handOver(Transfer transfer) async {
    for (final s in [...sessions]) {
      if (Transfer.rootOf(s.id) != transfer.session) continue;
      if (transfer.whole) {
        if (s.id == transfer.session) await deleteSession(s);
        continue;
      }
      final rest = await store.loadRest(
        s.id,
        s.track,
        transfer.fromUs,
        transfer.toUs,
      );
      if (rest == null) continue;
      final parts = <SessionInfo>[];
      for (final (part, timer) in rest) {
        final first = part.firstUs!;
        final info = _typed(s)
            .part(
              Transfer.partId(transfer.session, first, part.lastUs!),
              startedAt: DateTime.fromMicrosecondsSinceEpoch(
                first,
                isUtc: true,
              ),
              timer: timer,
            )
            .withCloud(s.inCloud);
        await store.saveData(info.id, Stream.value(part.bytes));
        await store.saveSession(info);
        parts.add(info);
      }
      final ids = {for (final p in parts) p.id};
      sessions = [
        ...parts,
        for (final other in sessions)
          if (!ids.contains(other.id)) other,
      ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
      await deleteSession(s);
    }
  }

  DeltaTarget _target = DeltaTarget.session;
  DeltaTarget get target => live?.info.event == null ? _target : _eventTarget;

  /// In an event the lap of the team comes first, until the driver chooses
  /// something else for that event.
  DeltaTarget _eventTarget = DeltaTarget.team;
  String? _lastEvent;

  /// Which lap the live delta compares with. Remembered for next time.
  Future<void> setTarget(DeltaTarget target) async {
    live?.delta?.target = target;
    if (live?.info.event != null) {
      _eventTarget = target;
      return notifyListeners();
    }
    _target = target;
    notifyListeners();
    await _saveSettings();
  }

  CompareStyle _compareStyle = CompareStyle.satellite;
  CompareStyle get compareStyle => _compareStyle;

  /// Remembered for next time.
  Future<void> setCompareStyle(CompareStyle style) async {
    _compareStyle = style;
    notifyListeners();
    await _saveSettings();
  }

  LiveStyle _liveStyle = LiveStyle.map;
  LiveStyle get liveStyle => _liveStyle;

  /// Remembered for next time.
  Future<void> setLiveStyle(LiveStyle style) async {
    _liveStyle = style;
    notifyListeners();
    await _saveSettings();
  }

  Dashboards _dashboards = const Dashboards();

  /// The dashboards that live timing offers.
  Dashboards get dashboards => _dashboards;

  Future<void> setDashboards(Dashboards dashboards) async {
    _dashboards = dashboards;
    if (!dashboards.picked.contains(_liveStyle)) {
      _liveStyle = dashboards.picked.first;
    }
    notifyListeners();
    await _saveSettings();
  }

  static const maxGhostLeadMs = 2000;
  int _ghostLeadMs = 300;

  /// The head start of the ghost kart in live timing, in milliseconds.
  int get ghostLeadMs => _ghostLeadMs;

  /// [save] is off while a slider is still moving.
  Future<void> setGhostLead(int ms, {bool save = true}) async {
    _ghostLeadMs = ms;
    notifyListeners();
    if (save) await _saveSettings();
  }

  bool _fullGlass = false;

  /// Panes blur and bend what is behind them, which is a lot of work.
  bool get fullGlass => _fullGlass;

  Future<void> setFullGlass(bool on) async {
    _fullGlass = on;
    notifyListeners();
    await _saveSettings();
  }

  /// Counts the changes of the standard map look.
  static const _look = 2;
  MapStyle _mapStyle = const MapStyle();
  MapStyle get mapStyle => _mapStyle;

  /// [save] is off while a slider is still moving.
  Future<void> setMapStyle(MapStyle style, {bool save = true}) async {
    _mapStyle = style;
    notifyListeners();
    if (save) await _saveSettings();
  }

  /// Finds the best earlier lap with this kart at this track, to compare with
  /// from lap one. A real drive never compares with simulated laps. A simulated
  /// one does only without real laps, so that it shows what a real one would.
  Future<void> _loadBestEver(LiveSession session) async {
    final track = session.info.track;
    if (track == null) return;
    await _loadTeamLap(session, track);
    SessionInfo? fastest({required bool simulated}) => _fastestHere(
      track,
      session.info.kart,
      simulated: simulated,
      driver: driverOf(session.info),
    );
    final earlier =
        fastest(simulated: false) ??
        (session.info.simulated ? fastest(simulated: true) : null);
    if (earlier == null) return;
    try {
      session.delta!.earlierBest = await store.loadBestLap(earlier.id, track);
      notifyListeners();
    } catch (e) {
      // The delta then starts after the first lap, as without old sessions.
      debugPrint('Could not read the best earlier lap: $e');
    }
  }

  Future<void> _loadTeamLap(LiveSession session, Track track) async {
    final event = sync?.events[session.info.event], beat = event?.beat;
    teamLapOf = null;
    if (event == null || beat == null) return;
    try {
      final lap = await loadEventLap(event, beat, track);
      if (lap == null) return;
      teamLapOf = beat.me ? 'your best' : beat.name;
      session.delta!.teamLap = lap;
      notifyListeners();
    } catch (e) {
      debugPrint('Could not read the lap to beat: $e');
    }
  }

  Future<LapTrace?> loadEventLap(
    TeamEvent event,
    TeamMember member,
    Track track,
  ) => store.loadEventLap(event.id, member.id, track);

  /// The user's fastest session for an event, the simulated ones last.
  SessionInfo? _bestSessionFor(Track track, String? kart) {
    int rank(SessionInfo a, SessionInfo b) => a.simulated != b.simulated
        ? (a.simulated ? 1 : -1)
        : a.bestLapUs!.compareTo(b.bestLapUs!);
    SessionInfo? best;
    for (final s in sessions) {
      if (s.track == null ||
          s.bestLapUs == null ||
          !_samePlace(track, s.track!) ||
          !sameKart(s.kart, kart) ||
          !isMine(s) ||
          !isHere(s)) {
        continue;
      }
      if (best == null || rank(s, best) < 0) best = s;
    }
    return best;
  }

  /// The time that the team would get to see.
  int? bestFor(Track track, String? kart) =>
      _bestSessionFor(track, kart)?.bestLapUs;

  @override
  Future<OwnLap?> bestLapFor(
    Track track,
    String? kart, {
    SharedLap? has,
    String? sent,
  }) async {
    final session = _bestSessionFor(track, kart);
    if (session == null || session.id == sent) return null;
    if (has != null) {
      if (session.simulated && !has.simulated) return null;
      if (session.simulated == has.simulated && session.bestLapUs! >= has.us) {
        return null;
      }
    }
    final best = await store.cutBestLap(session.id, track);
    if (best == null) return null;
    return OwnLap(
      session: session.id,
      us: best.lap.durationUs,
      at: session.startedAt,
      simulated: session.simulated,
      recording: best.recording,
    );
  }

  @override
  Iterable<EventDrive> get eventDrives => [
    for (final s in sessions)
      if (s.event != null && s.from == null && s.lapCount > 0)
        (session: s, driver: driverOf(s)?.name),
  ];

  Future<SessionInfo?> stopSession() async {
    await _changing;
    final session = live;
    if (session == null) return null;
    sender.end();
    live = null;
    // Listeners of the screen are gone only after it closes.
    final watch = pit;
    pit = null;
    watch?.dispose();
    final info = await _finish(session);
    sync?.changed();
    return info;
  }

  Future<SessionInfo> _finish(LiveSession session) async {
    await session.recorder.close();
    final info = session.info;
    await store.saveSession(info);
    sessions = [info, ...sessions];
    notifyListeners();
    return info;
  }

  /// Saves six simulated laps of Batalha, to try the lap analysis with.
  Future<SessionInfo> addExampleSession() async {
    final now = DateTime.now();
    final sim = RaceSimulator(
      batalha.outline,
      startUs: now.toUtc().microsecondsSinceEpoch,
      laps: 6,
      mistakes: exampleMistakes,
      noiseMetres: 0.05,
    );
    final samples = [
      for (var i = 0; i / 25 < sim.duration; i++) sim.sampleAt(i / 25),
    ];
    final info = SessionInfo(
      id: '${now.millisecondsSinceEpoch}',
      startedAt: now,
      deviceName: 'Example with simulated laps',
      track: batalha.layouts.first,
      kart: batalha.karts.last,
      weather: Weather.clear,
      simulated: true,
    );
    final recorder = await store.record(info);
    for (final s in samples) {
      recorder.add(RaceBoxProtocol.frame(0xFF, 0x01, encodeLiveData(s)));
    }
    await recorder.close();
    sessions = [info, ...sessions];
    return retime(info, info.track, samples);
  }

  /// Replaced in tests.
  PhoneFiles files = const PhoneFiles();

  /// Writes one session, or without [only] all of them, to a file in [folder].
  Future<File> exportSessions(Directory folder, {SessionInfo? only}) async {
    // What was exported before has been saved or sent by now.
    if (await folder.exists()) await folder.delete(recursive: true);
    String two(int n) => '$n'.padLeft(2, '0');
    final at = (only?.startedAt ?? DateTime.now()).toLocal();
    final name = [
      'KarTommy',
      if (only != null)
        // Without what a file name cannot have.
        ?only.track?.name.replaceAll(RegExp(r'[\x00-\x1f/\\:*?"<>|]'), ''),
      '${at.year}-${two(at.month)}-${two(at.day)}',
      if (only != null) '${two(at.hour)}.${two(at.minute)}',
    ].join(' ');
    final file = File('${folder.path}/$name.zip');
    final place = switch (only?.track) {
      final track? => _place(track),
      null => null,
    };
    await Backup.write(
      file,
      store: store,
      sessions: only == null ? sessions.where(isHere).toList() : [only],
      complete: only == null,
      tracks: only == null ? _savedTracks : const [],
      pitZones: {
        for (final MapEntry(:key, :value) in _pitZones.entries)
          if (only == null || key == place) key: value,
      },
      version: updater?.installed,
    );
    return file;
  }

  /// What [backup] has that is not on this phone. After a part of a session
  /// was given to the friend who drove it, the whole one does not come back.
  List<SessionInfo> missingFrom(Backup backup) => _missing(backup.sessions);

  List<SessionInfo> _missing(List<SessionInfo> from) {
    final here = {
      for (final s in sessions) ...[s.id, Transfer.rootOf(s.id)],
      ?live?.info.id,
    };
    return [
      for (final s in from)
        if (!here.contains(s.id)) s,
    ];
  }

  /// Adds what is missing on this phone and leaves everything else as it is.
  /// Gives the number of sessions that came back.
  Future<int> restore(Backup backup) async {
    final missing = missingFrom(backup);
    final unpacked = await backup.unpack(store, missing.map((s) => s.id));
    var added = 0;
    // Another way in, such as a sync, may have been faster.
    for (final s in missing) {
      if (!unpacked.contains(s.id) || sessions.any((o) => o.id == s.id)) {
        continue;
      }
      var session = s.shared && !canShare(s) ? s.withShared(false) : s;
      // A session from a friend's file is theirs to publish.
      if (!backup.complete) {
        session = session.withPublished(null).withCloud(true);
      }
      await store.saveSession(session);
      sessions = [...sessions, session]
        ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
      added++;
    }
    // One session from a friend must not change the user's own tracks.
    if (backup.complete) {
      final tracks = [
        for (final t in backup.tracks)
          if (!_savedTracks.any((s) => s.id == t.id)) t,
      ];
      if (tracks.isNotEmpty) {
        for (final SavedTrack(:track, :venue) in tracks) {
          venue == null ? _tracks.add(track) : _putOwn(venue);
        }
        await store.saveTracks(_savedTracks);
        _tracksChanged();
      }
      for (final MapEntry(:key, :value) in backup.pitZones.entries) {
        _pitZones.putIfAbsent(key, () => value);
      }
      await _saveSettings();
    }
    notifyListeners();
    sync?.changed();
    return added;
  }

  /// Reads a file from RaceChrono. Tracks at the same place are told apart by
  /// the laps on them; when that says nothing, the chosen one is used.
  Future<List<RaceChronoDrive>> readRaceChrono(File file) =>
      RaceChronoDrive.read(file, [
        ?_selected,
        for (final t in tracks)
          if (t.id != _selected?.id) t,
      ]);

  /// The drives that are not on this phone yet.
  List<RaceChronoDrive> newDrives(List<RaceChronoDrive> drives) {
    final missing = _missing([for (final d in drives) d.info]);
    return [
      for (final d in drives)
        if (missing.contains(d.info)) d,
    ];
  }

  /// Saves drives from RaceChrono as sessions, and leaves out those that are on
  /// this phone. Gives the new sessions.
  Future<List<SessionInfo>> addDrives(List<RaceChronoDrive> drives) async {
    final added = <SessionInfo>[];
    for (final d in newDrives(drives)) {
      await store.saveData(d.info.id, Stream.value(d.recording));
      await store.saveSession(d.info);
      if (sessions.any((s) => s.id == d.info.id)) continue;
      sessions = [...sessions, d.info]
        ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
      added.add(d.info);
    }
    notifyListeners();
    sync?.changed();
    return added;
  }

  /// Works a saved session's laps out again with another track.
  Future<SessionInfo> retime(
    SessionInfo session,
    Track? track,
    List<Sample> samples,
  ) async {
    final timer = track == null ? null : LapTimer.replay(track, samples);
    var updated = session.withLaps(track, timer);
    if (session.published case final old? when track != null) {
      final laps = await store.findLaps(session.id, track);
      if (laps.isNotEmpty) {
        updated = updated.withPublished(
          PublishedLaps(laps, driver: old.driver),
        );
      }
    }
    await store.saveSession(updated);
    sessions = [for (final s in sessions) s.id == updated.id ? updated : s];
    notifyListeners();
    sync?.changed();
    return updated;
  }

  /// Whether the user can choose if [session] is on the server. Simulated laps
  /// are there only while they are shared.
  bool canChooseCloud(SessionInfo session) =>
      (sync?.cloud?.canRemove ?? false) &&
      _synced(session) &&
      (!session.simulated || session.from != null) &&
      // Never the last copy.
      (sizeHere(session) ?? 0) > 0 &&
      driverOf(session) == null;

  /// Takes the recording off the server while it stays on the phones that have
  /// it, or puts it back there.
  Future<SessionInfo> keepInCloud(SessionInfo session, bool on) async {
    await _correct([session], (s) => s.withCloud(on));
    return sessions.where((s) => s.id == session.id).firstOrNull ??
        session.withCloud(on);
  }

  static const maxSharedSimulated = 2;

  /// Simulated laps are for trying things out, so only a few can be shared.
  bool canShare(SessionInfo session) =>
      !session.simulated ||
      sessions
              .where((s) => s.simulated && s.shared && s.id != session.id)
              .length <
          maxSharedSimulated;

  /// Lets friends on the same server see and download a session, or stops that.
  Future<SessionInfo> share(SessionInfo session, bool shared) async {
    if (shared && !canShare(session)) return session;
    final updated = session.withShared(shared);
    if (!sessions.any((s) => s.id == session.id)) return updated;
    // Simulated laps are only on the server while they are shared.
    if (session.simulated && !shared && session.from == null) {
      sync?.markDeleted('session/${session.id}');
    }
    sessions = [for (final s in sessions) s.id == updated.id ? updated : s];
    notifyListeners();
    await store.saveSession(updated);
    sync?.changed();
    return updated;
  }

  /// Why the laps of [session] cannot be on a leaderboard, for the user. Null
  /// when they can.
  String? whyNotPublish(SessionInfo session) => session.simulated
      ? 'Simulated laps do not count.'
      : session.track == null || session.bestLapUs == null
      ? 'Only sessions with laps can be on it.'
      : driverOf(session) != null
      ? 'These laps are for the friend who drove them.'
      : session.kart == null && session.weather == null
      ? 'Choose the kart and the weather first.'
      : session.kart == null
      ? 'Choose the kart first.'
      : session.weather == null
      ? 'Choose the weather first.'
      : null;

  /// Puts the fastest laps of a session on the leaderboard of its track.
  /// [driver] is who drove, when that was not the user.
  Future<SessionInfo> publish(SessionInfo session, {String? driver}) async {
    final track = session.track;
    if (track == null || whyNotPublish(session) != null) return session;
    final laps = await store.findLaps(session.id, track);
    if (laps.isEmpty) return session;
    return _publish(session, PublishedLaps(laps, driver: driver));
  }

  Future<SessionInfo> unpublish(SessionInfo session) => _publish(session, null);

  Future<SessionInfo> _publish(SessionInfo session, PublishedLaps? laps) async {
    await _correct([session], (s) => s.withPublished(laps));
    return sessions.where((s) => s.id == session.id).firstOrNull ??
        session.withPublished(laps);
  }

  /// The user's fastest real session on [track] with [kart], to compare a
  /// published lap with.
  SessionInfo? myBestSession(Track track, String? kart) =>
      _fastestHere(track, kart);

  /// Sessions to compare [session] with: those of friends and, when it is a
  /// friend's itself, the user's own. The same kart comes first, then the
  /// fastest.
  List<SessionRef> rivals(SessionInfo session, Friend? owner) {
    final track = session.track;
    if (track == null) return [];
    bool fits(SessionInfo s) =>
        s.bestLapUs != null && s.track != null && _samePlace(track, s.track!);
    return [
      if (owner != null)
        for (final s in sessions)
          if ((!s.simulated || session.simulated) && fits(s) && isHere(s))
            SessionRef(s),
      for (final f in sync?.friends.people ?? const <Friend>[])
        if (f.id != owner?.id)
          for (final s in f.sessions)
            if (fits(s.info)) SessionRef(s.info, f),
    ]..sort((a, b) {
      final kart = session.kart;
      final same = sameKart(a.info.kart, kart);
      if (same != sameKart(b.info.kart, kart)) return same ? -1 : 1;
      return a.info.bestLapUs!.compareTo(b.info.bestLapUs!);
    });
  }

  /// Friends may have drawn the same track themselves, under another ID. Laps
  /// are timed again with one start line, so near each other is enough.
  static bool _samePlace(Track a, Track b) {
    if (a.id == b.id) return true;
    // The two directions of one track.
    if (isBuiltIn(a) && isBuiltIn(b)) return false;
    final p = toMetres(
      a.finish.latitude,
      a.finish.longitude,
      b.finish.latitude,
      b.finish.longitude,
    );
    return p.magnitude < 1500;
  }

  Future<void> deleteSession(SessionInfo session) async {
    sync?.markDeleted('session/${session.id}');
    if (sync?.transfers case final transfers?) {
      // Those on the server have their own copy. Other parts of the same
      // session can still be on offer.
      final root = Transfer.rootOf(session.id);
      final last = !sessions.any(
        (s) => s.id != session.id && Transfer.rootOf(s.id) == root,
      );
      for (final t in transfers.queued.toList()) {
        if (last && t.session == root) await transfers.remove(t.id);
      }
    }
    await _removeSession(session);
    sync?.changed();
  }

  final _sizes = <String, int?>{};

  /// How much room the recording takes on this phone, in bytes. Asked once,
  /// because a recording never changes.
  int? sizeHere(SessionInfo session) =>
      _sizes[session.id] ??= store.dataSize(session.id);

  /// Whether the recording is on this phone, and not only in the cloud.
  bool isHere(SessionInfo session) => sizeHere(session) != null;

  /// Whether a copy in the cloud can stay when this phone deletes its own.
  bool canLeaveInCloud(SessionInfo session) =>
      canChooseCloud(session) &&
      (sync!.cloud?.sizes.containsKey(session.id) ?? false) &&
      // Its part still has to be cut out for the friend.
      sync!.transfers.of(session.id).isEmpty;

  /// Deletes the recording from this phone only. The session stays in the list
  /// and can be fetched again. Returns what went wrong, for the user.
  Future<String?> leaveInCloud(SessionInfo session) async {
    final problem = await sync!.leaveInCloud(session);
    if (problem != null) return problem;
    await store.deleteData(session.id);
    _sizes.remove(session.id);
    notifyListeners();
    return null;
  }

  Future<void> _removeSession(SessionInfo session) async {
    await store.deleteSession(session.id);
    _sizes.remove(session.id);
    sessions = [
      for (final s in sessions)
        if (s.id != session.id) s,
    ];
    notifyListeners();
  }

  // What the sync server gets to see. Simulated laps stay on the phone, unless
  // they are shared or came from a friend.

  static bool _synced(SessionInfo s) =>
      !s.simulated || s.shared || s.from != null;

  @override
  Iterable<String> get syncKeys => [
    for (final t in _savedTracks) 'track/${t.id}',
    for (final s in sessions)
      if (_synced(s)) 'session/${s.id}',
  ];

  @override
  String? syncItem(String key) {
    final (kind, id) = _split(key);
    final item = kind == 'track'
        ? _savedTracks.where((t) => t.id == id).firstOrNull?.toJson()
        : _syncedSession(id)?.toJson();
    return item == null ? null : jsonEncode(item);
  }

  SessionInfo? _syncedSession(String id) =>
      sessions.where((s) => s.id == id && _synced(s)).firstOrNull;

  static (String, String) _split(String key) {
    final slash = key.indexOf('/');
    return (key.substring(0, slash), key.substring(slash + 1));
  }

  @override
  Future<void> applyItem(String key, Map<String, dynamic> value) async {
    final (kind, id) = _split(key);
    if (value['id'] != id || !Store.safeId.hasMatch(id)) {
      throw FormatException('Not the item that was asked for', key);
    }
    if (kind == 'track') {
      final SavedTrack(:track, :venue) = SavedTrack.fromJson(value);
      if (venue != null) {
        _putOwn(venue);
      } else {
        _forget(id);
        _tracks.add(track);
      }
      _tracksChanged();
      await store.saveTracks(_savedTracks);
    } else {
      final info = SessionInfo.fromJson(value);
      await store.saveSession(info);
      sessions = [
        info,
        for (final s in sessions)
          if (s.id != id) s,
      ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
      notifyListeners();
    }
  }

  @override
  Future<void> applyDeletion(String key) async {
    final (kind, id) = _split(key);
    if (kind == 'track') {
      if (_savedTracks.any((t) => t.id == id)) await _removeTrack(id);
    } else if (_syncedSession(id) case final session?) {
      if (!session.simulated || session.from != null) {
        return _removeSession(session);
      }
      // No longer shared, or deleted on another phone. This copy can stay.
      final kept = session.withShared(false);
      sessions = [for (final s in sessions) s.id == id ? kept : s];
      notifyListeners();
      await store.saveSession(kept);
    }
  }

  @override
  List<SessionInfo> get onlyInCloud => [
    for (final s in sessions)
      if (_synced(s) && !isHere(s)) s,
  ];

  @override
  Future<void> accountDeleted() async {
    for (final s in onlyInCloud) {
      await _removeSession(s);
    }
    // Otherwise a new account would show them to others at once.
    for (final s in sessions) {
      if (!s.shared && s.published == null) continue;
      final kept = s.withShared(false).withPublished(null);
      sessions = [for (final o in sessions) o.id == s.id ? kept : o];
      await store.saveSession(kept);
    }
    notifyListeners();
  }

  @override
  File dataFile(String sessionId) => store.dataFile(sessionId);

  @override
  Future<void> saveData(String sessionId, Stream<List<int>> bytes) async {
    if (!Store.safeId.hasMatch(sessionId)) {
      throw FormatException('Not a session', sessionId);
    }
    await store.saveData(sessionId, bytes);
    _sizes.remove(sessionId);
    notifyListeners();
  }
}

/// A session and whose it is: a friend's, or the user's own.
class SessionRef {
  const SessionRef(this.info, [this.friend]);

  final SessionInfo info;
  final Friend? friend;

  String get who => friend?.name ?? 'You';
}
