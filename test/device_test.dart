import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/device/kart_device.dart';
import 'package:kartommy/ui/device_screen.dart';
import 'package:kartommy/ui/live_screen.dart';
import 'package:kartommy/ui/signal_bars.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:universal_ble/universal_ble.dart';

import 'support/fake_bluetooth.dart';
import 'support/fake_device.dart';
import 'support/fonts.dart';
import 'support/kart_simulator.dart';
import 'support/saved_tiles.dart';

/// See app_test.dart.
const screenshots = bool.fromEnvironment('SCREENSHOTS');

void main() {
  late Directory dir;
  late AppController app;
  late FakeBluetooth bluetooth;

  setUpAll(loadFonts);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kartommy');
    app = AppController(Store(dir));
    UniversalBle.setInstance(bluetooth = FakeBluetooth());
    TrackMap.testTiles = SavedTiles();
  });
  tearDown(() {
    TrackMap.testTiles = null;
    dir.deleteSync(recursive: true);
  });

  const mine = (id: 'aa:bb:cc:dd:ee:01', name: 'RaceBox Mini S 2241503817');
  const other = (id: 'aa:bb:cc:dd:ee:02', name: 'RaceBox Mini 1130420956');
  const far = (id: 'aa:bb:cc:dd:ee:03', name: 'RaceBox Micro 3210044871');

  void phone(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = size * 2;
    addTearDown(tester.view.reset);
  }

  Future<void> wait() =>
      Future<void>.delayed(const Duration(milliseconds: 100));

  test('the last RaceBox is remembered after disconnecting', () async {
    await app.load();
    expect(app.lastRaceBoxId, isNull);
    await app.connect(RaceBoxDevice(id: mine.id, name: mine.name));
    await wait();
    expect(app.link, LinkState.connected);
    expect(app.lastRaceBoxId, mine.id);
    await app.disconnect();
    // The simulated kart does not take its place.
    await app.connect(FakeDevice());
    await app.setLiveUpright(true);
    await app.disconnect();

    final again = AppController(Store(dir));
    await again.load();
    expect(again.device, isNull);
    expect(again.lastRaceBoxId, mine.id);
    expect(again.liveUpright, isTrue);
  });

  test('settings from before 1.23 know the RaceBox too', () async {
    await app.store.saveSettings({
      'deviceId': mine.id,
      'deviceName': mine.name,
    });
    await app.load();
    expect(app.lastRaceBoxId, mine.id);
    expect(app.liveUpright, isFalse);
    await wait();
    await app.disconnect();
  });

  test('signal bars', () {
    expect(
      [
        for (final v in <double?>[-45, -65, -80, -95, null]) Signal.of(v).bars,
      ],
      [4, 3, 2, 1, 0],
    );
  });

  testWidgets('my RaceBox is marked and first', (tester) async {
    phone(tester, const Size(393, 852));
    await tester.runAsync(() async {
      await app.store.saveSettings({'lastRaceBox': mine.id});
      await app.load();
    });
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: DeviceScreen(app),
      ),
    );
    await tester.pump();
    bluetooth
      ..find(other.id, other.name, -68)
      ..find(far.id, far.name, -93)
      ..find('aa:bb:cc:dd:ee:04', 'Headphones', -40)
      ..find(mine.id, mine.name, -52);
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('dBm'), findsNothing);
    expect(find.text('Headphones'), findsNothing);
    expect(find.text('Last used, strong signal'), findsOneWidget);
    expect(find.text('Good signal'), findsOneWidget);
    expect(find.text('Weak signal'), findsOneWidget);
    expect(find.byIcon(Icons.sports_motorsports), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(mine.name)).dy,
      lessThan(tester.getTopLeft(find.text(other.name)).dy),
    );
    if (screenshots) {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/devices.png'),
      );
    }

    // One odd reading does not empty the bars.
    bluetooth.find(mine.id, mine.name, -75);
    await tester.pump();
    await tester.pump();
    expect(find.text('Last used, strong signal'), findsOneWidget);
  });

  testWidgets('live timing starts in landscape and can be turned', (
    tester,
  ) async {
    final turns = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        turns.add(call.arguments);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const landscape = [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ];
    const portrait = ['DeviceOrientation.portraitUp'];

    await tester.runAsync(() async {
      await app.connect(FakeDevice());
      await app.saveTrack(KartSimulator.track);
      await app.startSession();
    });
    Future<void> open() => tester.pumpWidget(
      MaterialApp(
        theme: karTommyTheme(),
        home: LiveScreen(app, key: UniqueKey()),
      ),
    );

    phone(tester, const Size(852, 393));
    await open();
    expect(turns, [landscape]);
    await tester.tap(find.byTooltip('Turn to portrait'));
    expect(turns.last, portrait);
    phone(tester, const Size(393, 852));
    await tester.pump();
    await tester.tap(find.byTooltip('Turn to landscape'));
    expect(turns.last, landscape);
    // Turning does not change the setting.
    expect(app.liveUpright, isFalse);

    await tester.pumpWidget(const SizedBox());
    expect(turns.last, isEmpty);

    turns.clear();
    await tester.runAsync(() => app.setLiveUpright(true));
    await open();
    expect(turns, [portrait]);
    await tester.runAsync(() async {
      await app.stopSession();
      await app.disconnect();
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
