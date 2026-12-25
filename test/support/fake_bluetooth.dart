import 'package:universal_ble/universal_ble.dart';

/// A phone's Bluetooth that finds what a test tells it to, and connects to
/// everything.
class FakeBluetooth extends UniversalBlePlatform {
  void find(String id, String name, int? rssi) =>
      updateScanResult(BleDevice(deviceId: id, name: name, rssi: rssi));

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async =>
      AvailabilityState.poweredOn;
  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async {}
  @override
  Future<void> stopScan() async {}
  @override
  Future<void> connect(
    String deviceId, {
    bool autoConnect = false,
    Duration? connectionTimeout,
    ConnectionPlatformConfig? platformConfig,
  }) async => updateConnection(deviceId, true);
  @override
  Future<void> disconnect(String deviceId) async =>
      updateConnection(deviceId, false);
  @override
  Future<List<BleService>> discoverServices(
    String deviceId,
    bool withDescriptors, {
    DiscoverServicesPlatformConfig? platformConfig,
  }) async => [];
  @override
  Future<int> requestMtu(String deviceId, int expectedMtu) async => 247;
  @override
  Future<void> requestConnectionPriority(
    String deviceId,
    BleConnectionPriority priority,
  ) async {}
  @override
  Future<void> setNotifiable(
    String deviceId,
    String service,
    String characteristic,
    BleInputProperty bleInputProperty,
  ) async {}
  @override
  Future<BleConnectionState> getConnectionState(String deviceId) async =>
      BleConnectionState.disconnected;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
