import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/live_style.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/racebox_protocol.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy/ui/live_screen.dart';
import 'package:kartommy/ui/session_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_device.dart';
import 'support/fonts.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// Somebody is signed in, to a server that does not answer.
class _Vault implements LoginVault {
  @override
  Future<String?> read() async =>
      '{"server":"https://127.0.0.1:9","clientId":"c",'
      '"tokenEndpoint":"https://127.0.0.1:9/token","access":"a",'
      '"refresh":null,"expires":"2099-01-01T00:00:00Z",'
      '"email":"kart.driver@example.com"}';

  @override
  Future<void> write(String? v) async {}
}

/// Twelve laps of Batalha with two stops of 75 seconds, in laps 5 and 9.
List<Sample> endurance() {
  final start = DateTime.utc(2026, 12, 20, 15);
  final sim = RaceSimulator(
    batalha.outline,
    startUs: start.microsecondsSinceEpoch,
    laps: 12,
    mistakes: exampleMistakes,
    noiseMetres: 0.05,
  );
  final lap = sim.duration / 12;
  final stops = [lap * 4.5, lap * 8.5];
  final samples = <Sample>[];
  var late = 0;
  for (var i = 0; i / 25 < sim.duration; i++) {
    final s = sim.sampleAt(i / 25);
    void add(double speed) => samples.add(
      Sample(
        timeUs: s.timeUs + late * 40000,
        latitude: s.latitude,
        longitude: s.longitude,
        speed: speed,
        heading: s.heading,
        gX: s.gX,
        gY: s.gY,
      ),
    );
    if (stops.isNotEmpty && i / 25 >= stops.first) {
      stops.removeAt(0);
      for (var n = 0; n < 75 * 25; n++) {
        add(0);
        late++;
      }
    }
    add(s.speed);
  }
  return samples;
}

void main() {
  late Directory dir;
  late AppController app;
  late SyncController sync;

  setUpAll(loadFonts);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kartommy');
    app = AppController(Store(dir));
    sync = app.sync = SyncController(app, app.store, vault: _Vault());
    TrackMap.testTiles = SavedTiles();
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
  });
  tearDown(() {
    TrackMap.testTiles = null;
    dir.deleteSync(recursive: true);
  });

  void phone(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = size * 2;
    addTearDown(tester.view.reset);
  }

  /// Files are read and written between the frames, one step at a time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (!screenshots) return;
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('shots/$name.png'),
    );
  }

  Future<void> signIn() async {
    await sync.load();
    await sync.friends.update({
      'name': 'Vlad',
      'people': [
        {'id': 'a1', 'name': 'Ana', 'sessions': <Object>[]},
        {'id': 'b2', 'name': 'Bruno', 'sessions': <Object>[]},
      ],
    });
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
    sync.dispose();
  }

  Future<SessionInfo> save(List<Sample> samples) async {
    final info =
        SessionInfo(
          id: '20',
          startedAt: DateTime.utc(2026, 12, 20, 15),
          deviceName: 'RaceBox Mini S',
          kart: '390 cc',
        ).withLaps(
          batalha.layouts.first,
          LapTimer.replay(batalha.layouts.first, samples),
        );
    await app.store.saveSession(info);
    await app.store.saveData(
      info.id,
      Stream.value([
        for (final s in samples)
          ...RaceBoxProtocol.frame(0xFF, 0x01, encodeLiveData(s)),
      ]),
    );
    await app.load();
    return info;
  }

  testWidgets('offering a stint from a saved session', (tester) async {
    phone(tester, const Size(393, 852));
    late SessionInfo info;
    await tester.runAsync(() async {
      info = await save(endurance());
      await signIn();
    });
    await tester.pumpWidget(KarTommyApp(app));
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push<void>(
          MaterialPageRoute(builder: (_) => SessionScreen(app, info)),
        );
    await settle(tester);
    await shot(tester, 'transfer_session');
    // The list only builds what is near the screen.
    await tester.scrollUntilVisible(
      find.text('Another driver?'),
      120,
      scrollable: find
          .descendant(
            of: find.byType(SessionScreen),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axis == Axis.vertical,
            ),
          )
          .first,
    );
    await tester.ensureVisible(find.text('Another driver?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another driver?'));
    await settle(tester);
    // The time between the two stops is the first guess.
    expect(find.text('Stop of 1:15 in lap 5'), findsOneWidget);
    expect(find.text('Stop of 1:15 in lap 9'), findsOneWidget);
    expect(find.text('3 laps'), findsOneWidget);
    expect(find.text('Choose who drove'), findsOneWidget);
    await tester.tap(find.text('Ana'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'transfer');

    await tester.tap(find.byTooltip('Started later'));
    await tester.pump();
    expect(find.text('Start of lap 6'), findsOneWidget);
    await tester.tap(find.byTooltip('Started earlier'));
    await tester.tap(find.byTooltip('Started earlier'));
    await tester.pump();
    expect(find.text('Start of lap 5'), findsOneWidget);
    expect(find.text('4 laps'), findsOneWidget);
    await tester.tap(find.byTooltip('Started later'));
    await tester.pump();
    phone(tester, const Size(852, 393));
    await settle(tester);
    await shot(tester, 'transfer_wide');
    phone(tester, const Size(393, 852));
    await settle(tester);
    await tester.ensureVisible(find.text('Offer to Ana'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offer to Ana'));
    await waitFor(tester, find.textContaining('Ana can accept it'));
    // The page still has to slide away.
    await settle(tester);
    expect(find.textContaining('Ana can accept it'), findsOneWidget);
    expect(find.text('For Ana, not sent yet'), findsOneWidget);
    await shot(tester, 'transfer_sent');

    // For a third driver the next free part is the first guess.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await tester.ensureVisible(find.text('Another driver?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another driver?'));
    await settle(tester);
    expect(find.text('End of the session'), findsOneWidget);
    expect(find.textContaining('already offered'), findsNothing);
    await tester.tap(find.byTooltip('Started earlier'));
    await tester.pump();
    expect(find.textContaining('already offered to Ana'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);

    // Once Ana has it, the page of the old session closes.
    final done = app.handOver(sync.transfers.queued.single);
    var moved = false;
    done.then((_) => moved = true);
    await waitUntil(tester, () => moved);
    await settle(tester);
    expect(find.byType(SessionScreen), findsNothing);
    expect([for (final s in app.sessions) s.lapCount], [3, 4]);
    await end(tester);
  });

  testWidgets('changing drivers on every dashboard', (tester) async {
    phone(tester, const Size(393, 852));
    final kart = FakeDevice();
    final samples = endurance();
    await tester.runAsync(() async {
      await signIn();
      await app.connect(kart);
      await app.selectTrack(batalha.layouts.first);
      await app.startSession();
    });
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: LiveScreen(app),
      ),
    );
    await tester.runAsync(() async => kart.send(samples.take(25 * 100)));
    await tester.pump();
    final first = app.live!;
    await tester.tap(find.text('End session'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Change driver'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Who drives now?'), findsOneWidget);
    await shot(tester, 'driver');
    await tester.tap(find.text('Ana'));
    await waitUntil(tester, () => app.sessions.isNotEmpty);
    await tester.pump();
    expect(app.live, isNot(first));
    expect(find.text('Recording Ana'), findsOneWidget);
    expect(find.text('Cross the start line to begin'), findsOneWidget);
    await tester.runAsync(
      () async => kart.send(samples.skip(25 * 100).take(25 * 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'driver_live');

    // From the menu, on a dashboard without a map.
    app.setLiveStyle(LiveStyle.white);
    await settle(tester);
    expect(find.text('Recording Ana'), findsOneWidget);
    await shot(tester, 'driver_white');
    await tester.tap(find.byTooltip('Dashboard'));
    await tester.pumpAndSettle();
    await shot(tester, 'driver_menu');
    await tester.tap(find.text('Change driver'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('You'));
    await waitUntil(tester, () => app.sessions.length == 2);
    // Saving may have taken longer than the wait for new data.
    await tester.runAsync(
      () async => kart.send(samples.skip(25 * 200).take(25)),
    );
    await waitFor(tester, find.text('Recording'));
    expect(find.text('Recording'), findsOneWidget);
    expect(app.sessions, hasLength(2));
    expect(app.driverOf(app.sessions.first)!.name, 'Ana');
    var stopped = false;
    app.stopSession().then((_) => app.disconnect()).then((_) => stopped = true);
    await waitUntil(tester, () => stopped);
    await end(tester);
  });

  testWidgets('an offer from a friend', (tester) async {
    phone(tester, const Size(393, 852));
    final track = batalha.layouts.first;
    await tester.runAsync(() async {
      await app.load();
      await signIn();
      await sync.transfers.update({
        'sent': <Object>[],
        'received': [
          {
            'id': '1-ab',
            'from': {'id': 'a1', 'name': 'Ana'},
            'info': {
              'id': '1-ab',
              'startedAt': '2026-12-20T15:10:00Z',
              'device': '',
              'track': track.toJson(),
              'kart': '390 cc',
              'laps': 18,
              'bestUs': 46213000,
              'simulated': false,
            },
          },
          // Not something this version can read.
          {'id': '../x', 'from': null},
        ],
      });
    });
    await tester.pumpWidget(KarTommyApp(app));
    await settle(tester);
    expect(find.text('1'), findsOneWidget);
    await shot(tester, 'offer_home');
    await tester.tap(find.byTooltip('Friends'));
    await settle(tester);
    expect(find.text('Ana recorded your drive'), findsOneWidget);
    expect(find.textContaining('18 laps, best 46.213'), findsOneWidget);
    await shot(tester, 'offer');
    phone(tester, const Size(320, 568));
    await settle(tester);
    // The test refuses every request, as after Ana took it back.
    await tester.tap(find.text('Accept'));
    await settle(tester);
    expect(find.textContaining('Ana took this session back'), findsOneWidget);
    expect(sync.transfers.received.single.from.name, 'Ana');
    await end(tester);
  });
}
