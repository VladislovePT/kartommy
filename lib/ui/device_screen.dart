import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:universal_ble/universal_ble.dart';

import '../app_controller.dart';
import '../device/kart_device.dart';
import 'pages.dart';
import 'session_screen.dart';
import 'theme.dart';

class DeviceScreen extends StatefulWidget {
  const DeviceScreen(this.app, {super.key});

  final AppController app;

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  final Map<String, BleDevice> _found = {};
  StreamSubscription<BleDevice>? _scan;
  StreamSubscription<AvailabilityState>? _availability;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _scan = UniversalBle.scanStream.listen((d) {
      final name = d.name ?? '';
      if (!RaceBoxDevice.namePrefixes.any(name.startsWith)) return;
      setState(() => _found[d.deviceId] = d);
    });
    _availability = UniversalBle.availabilityStream.listen((s) {
      if (s == AvailabilityState.poweredOn) _start();
    });
    _start();
  }

  Future<void> _start() async {
    try {
      await UniversalBle.requestPermissions();
      final state = await UniversalBle.getBluetoothAvailabilityState();
      if (!mounted) return;
      if (state != AvailabilityState.poweredOn) {
        setState(
          () => _problem = switch (state) {
            AvailabilityState.unauthorized => 'Allow Bluetooth for KarTommy in your phone\'s settings, then come back.',
            AvailabilityState.unsupported =>
              'This phone has no Bluetooth Low Energy.',
            _ => 'Turn Bluetooth on to find your RaceBox.',
          },
        );
        return;
      }
      setState(() => _problem = null);
      await UniversalBle.startScan();
    } catch (e) {
      if (mounted) {
        setState(() => _problem = 'Could not search for devices: $e');
      }
    }
  }

  @override
  void dispose() {
    _scan?.cancel();
    _availability?.cancel();
    UniversalBle.stopScan().catchError((Object _) {});
    super.dispose();
  }

  Future<void> _connect(KartDevice device) async {
    Navigator.pop(context);
    await widget.app.connect(device);
  }

  Future<void> _example() async {
    final info = await widget.app.addExampleSession();
    if (!mounted) return;
    await Navigator.pushReplacement<void, void>(
      context,
      MaterialPageRoute(builder: (_) => SessionScreen(widget.app, info)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.app.device;
    return ListPage(
      app: widget.app,
      title: 'Connect',
      body: (context, padding) => ListView(
        padding: padding,
        children: [
          if (current != null) ...[
            Card(
              child: ListTile(
                title: Text(current.name),
                subtitle: const Text('Current device'),
                trailing: TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.app.disconnect();
                  },
                  child: const Text('Disconnect'),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
          if (_problem != null)
            Text(_problem!, style: const TextStyle(color: Kt.slow))
          else if (_found.isEmpty)
            const Row(
              children: [
                SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Searching. Switch your RaceBox on and close other '
                    'apps that use it.',
                  ),
                ),
              ],
            ),
          for (final d in _found.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.bluetooth),
                  title: Text(d.name!),
                  subtitle: Text('Signal ${d.rssi ?? '?'} dBm'),
                  onTap: () =>
                      _connect(RaceBoxDevice(id: d.deviceId, name: d.name!)),
                ),
              ),
            ),
          const SizedBox(height: 32),
          const Text('No RaceBox with you?', style: Kt.label),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _connect(SimulatedDevice()),
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('Try the simulated kart'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _example,
            icon: const Icon(Icons.insights),
            label: const Text('Open an example session'),
          ),
        ],
      ),
    );
  }
}
