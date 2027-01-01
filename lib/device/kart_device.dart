import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import '../core/racebox_protocol.dart';
import '../core/race_simulator.dart';
import '../core/simulated_drive.dart';
import '../core/venues.dart';

enum LinkState { disconnected, connecting, connected }

/// Something that delivers RaceBox messages as raw bytes.
abstract class KartDevice {
  String get id;
  String get name;
  ValueListenable<LinkState> get link;
  Stream<Uint8List> get bytes;

  /// Connects, and keeps reconnecting until [close].
  void open();
  Future<void> close();
}

class RaceBoxDevice implements KartDevice {
  RaceBoxDevice({required this.id, required this.name});

  @override
  final String id;
  @override
  final String name;
  @override
  final ValueNotifier<LinkState> link = ValueNotifier(LinkState.disconnected);

  final _bytes = StreamController<Uint8List>.broadcast();
  StreamSubscription<bool>? _connection;
  StreamSubscription<Uint8List>? _values;
  bool _open = false;
  bool _attempting = false;
  Timer? _retry;

  static const namePrefixes = ['RaceBox Mini', 'RaceBox Micro'];

  @override
  Stream<Uint8List> get bytes => _bytes.stream;

  @override
  void open() {
    if (_open) return;
    _open = true;
    _connection = UniversalBle.connectionStream(id).listen((connected) {
      if (connected || _attempting) return;
      link.value = LinkState.disconnected;
      _scheduleRetry();
    });
    _values = UniversalBle.characteristicValueStream(
      id,
      RaceBoxProtocol.txUuid,
    ).listen(_bytes.add);
    _attempt();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    if (_open) _retry = Timer(const Duration(seconds: 2), _attempt);
  }

  Future<void> _attempt() async {
    if (!_open || _attempting) return;
    _attempting = true;
    link.value = LinkState.connecting;
    try {
      await UniversalBle.requestPermissions();
      await UniversalBle.connect(
        id,
        timeout: const Duration(seconds: 15),
        platformConfig: ConnectionPlatformConfig(
          android: AndroidConnectionOptions(closeGattOnDetach: true),
        ),
      );
      await UniversalBle.discoverServices(id);
      // Both only speed the link up, and not every phone supports them.
      try {
        await UniversalBle.requestMtu(id, 247);
      } catch (e) {
        debugPrint('MTU request failed: $e');
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          await UniversalBle.requestConnectionPriority(
            id,
            BleConnectionPriority.highPerformance,
          );
        } catch (e) {
          debugPrint('Connection priority failed: $e');
        }
      }
      await UniversalBle.subscribeNotifications(
        id,
        RaceBoxProtocol.serviceUuid,
        RaceBoxProtocol.txUuid,
      );
      if (_open) link.value = LinkState.connected;
    } catch (e) {
      debugPrint('Connecting to $name failed: $e');
      if (_open) link.value = LinkState.disconnected;
      try {
        await UniversalBle.disconnect(id);
      } catch (_) {
        // Was never connected.
      }
      _scheduleRetry();
    } finally {
      _attempting = false;
    }
    // Closed while the attempt was running.
    if (!_open) await _disconnect();
  }

  Future<void> _disconnect() async {
    try {
      await UniversalBle.disconnect(id);
    } catch (e) {
      debugPrint('Disconnect failed: $e');
    }
  }

  @override
  Future<void> close() async {
    _open = false;
    _retry?.cancel();
    await _connection?.cancel();
    await _values?.cancel();
    link.value = LinkState.disconnected;
    await _disconnect();
  }
}

/// Laps Batalha in real time, through the same byte format as a
/// real RaceBox.
class SimulatedDevice implements KartDevice {
  SimulatedDevice({this.pitStop, this.gridStop});

  /// See [SimulatedDrive.pitStop] and [SimulatedDrive.gridStop].
  final Duration? Function()? pitStop, gridStop;

  static const deviceId = 'simulator';

  @override
  String get id => deviceId;
  @override
  String get name => 'Simulated kart';
  @override
  final ValueNotifier<LinkState> link = ValueNotifier(LinkState.disconnected);

  final _bytes = StreamController<Uint8List>.broadcast();
  final _clock = Stopwatch();
  Timer? _timer;
  int _sent = 0;

  @override
  Stream<Uint8List> get bytes => _bytes.stream;

  @override
  void open() {
    if (_timer != null) return;
    final drive = SimulatedDrive(
      RaceSimulator(
        batalha.outline,
        startUs: DateTime.now().toUtc().microsecondsSinceEpoch,
        mistakes: exampleMistakes,
        noiseMetres: 0.03,
      ),
      pitStop: pitStop,
      gridStop: gridStop,
    );
    link.value = LinkState.connected;
    _clock.start();
    _timer = Timer.periodic(const Duration(milliseconds: 20), (_) {
      while (_sent * 40 <= _clock.elapsedMilliseconds) {
        _bytes.add(
          RaceBoxProtocol.frame(
            0xFF,
            0x01,
            encodeLiveData(drive.sampleAt(_sent * 0.04)),
          ),
        );
        _sent++;
      }
    });
  }

  @override
  Future<void> close() async {
    _timer?.cancel();
    link.value = LinkState.disconnected;
  }
}
