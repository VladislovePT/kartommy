import 'dart:async';

import 'package:flutter/foundation.dart';

import 'core/lap_timer.dart';
import 'core/racebox_protocol.dart';
import 'core/sample.dart';
import 'core/simulator.dart';
import 'core/track.dart';
import 'data/store.dart';
import 'device/kart_device.dart';

/// A session being recorded.
class LiveSession {
  LiveSession(this.info, this.recorder)
    : timer = info.track == null ? null : LapTimer(info.track!);

  SessionInfo info;
  final SessionRecorder recorder;

  /// Null when recording without a track.
  final LapTimer? timer;
}

class AppController extends ChangeNotifier {
  AppController(this.store);

  final Store store;

  List<Track> _tracks = [];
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
  List<Track> get tracks => [..._tracks, if (simulated) KartSimulator.track];
  Track? get selectedTrack => _selected;
  LinkState get link => device?.link.value ?? LinkState.disconnected;

  /// Connected, with a position and clock that laps can be timed with.
  bool get ready => receiving && (latest.value?.usable ?? false);

  Future<void> load() async {
    _tracks = await store.loadTracks();
    sessions = await store.loadSessions();
    final settings = await store.loadSettings();
    _selected = _tracks.where((t) => t.id == settings['track']).firstOrNull;
    final id = settings['deviceId'], name = settings['deviceName'];
    if (id is String && name is String) {
      connect(RaceBoxDevice(id: id, name: name));
    }
    notifyListeners();
  }

  Future<void> _saveSettings() => store.saveSettings({
    'track': _selected?.id,
    if (device case final RaceBoxDevice d) ...{
      'deviceId': d.id,
      'deviceName': d.name,
    },
  });

  Future<void> connect(KartDevice next) async {
    await _closeDevice();
    device = next;
    if (simulated) {
      _selected = KartSimulator.track;
    } else {
      if (_selected?.id == KartSimulator.track.id) _selected = null;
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
    if (_selected?.id == KartSimulator.track.id) _selected = null;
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

  void _onLink() {
    if (link != LinkState.connected) receiving = false;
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
        final lap = session.timer?.add(sample);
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

  Future<void> saveTrack(Track track) async {
    final i = _tracks.indexWhere((t) => t.id == track.id);
    i < 0 ? _tracks.add(track) : _tracks[i] = track;
    await store.saveTracks(_tracks);
    await selectTrack(track);
  }

  Future<void> deleteTrack(Track track) async {
    _tracks.removeWhere((t) => t.id == track.id);
    if (_selected?.id == track.id) _selected = null;
    notifyListeners();
    await store.saveTracks(_tracks);
    await _saveSettings();
  }

  Future<void> startSession() async {
    if (live != null) return;
    final now = DateTime.now();
    final info = SessionInfo(
      id: '${now.millisecondsSinceEpoch}',
      startedAt: now,
      deviceName: device?.name ?? '',
      track: _selected,
    );
    live = LiveSession(info, await store.record(info));
    notifyListeners();
  }

  Future<SessionInfo?> stopSession() async {
    final session = live;
    if (session == null) return null;
    live = null;
    await session.recorder.close();
    final info = session.info;
    await store.saveSession(info);
    sessions = [info, ...sessions];
    notifyListeners();
    return info;
  }

  /// Works a saved session's laps out again with another track.
  Future<SessionInfo> retime(
    SessionInfo session,
    Track? track,
    List<Sample> samples,
  ) async {
    final timer = track == null ? null : LapTimer.replay(track, samples);
    final updated = session.withLaps(track, timer);
    await store.saveSession(updated);
    sessions = [for (final s in sessions) s.id == updated.id ? updated : s];
    notifyListeners();
    return updated;
  }

  Future<void> deleteSession(SessionInfo session) async {
    await store.deleteSession(session.id);
    sessions = [
      for (final s in sessions)
        if (s.id != session.id) s,
    ];
    notifyListeners();
  }
}
