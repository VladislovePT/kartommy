import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:kartommy/core/racebox_protocol.dart';
import 'package:kartommy/core/simulator.dart';
import 'package:kartommy/device/kart_device.dart';

/// Delivers a simulated drive instantly, cut into Bluetooth-sized pieces.
class FakeDevice implements KartDevice {
  @override
  String get id => 'fake';
  @override
  String get name => 'RaceBox Mini S 1234567890';
  @override
  final ValueNotifier<LinkState> link = ValueNotifier(LinkState.disconnected);
  final _bytes = StreamController<Uint8List>.broadcast(sync: true);

  @override
  Stream<Uint8List> get bytes => _bytes.stream;
  @override
  void open() => link.value = LinkState.connected;
  @override
  Future<void> close() async => link.value = LinkState.disconnected;

  final _sim = KartSimulator(startUs: 1766000000000000);

  void drive(int fromSecond, int toSecond) {
    final data = BytesBuilder();
    for (var i = fromSecond * 25; i < toSecond * 25; i++) {
      data.add(
        RaceBoxProtocol.frame(
          0xFF,
          0x01,
          encodeLiveData(_sim.sampleAt(i / 25)),
        ),
      );
    }
    final all = data.takeBytes();
    for (var i = 0; i < all.length; i += 61) {
      _bytes.add(all.sublist(i, i + 61 > all.length ? all.length : i + 61));
    }
  }
}
