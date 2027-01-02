import 'dart:async';

import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/venues.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/brake_cue.dart';
import 'package:kartommy/core/brake_zones.dart';
import 'package:kartommy/core/live_style.dart';
import 'package:kartommy/core/map_style.dart';
import 'package:kartommy/core/racebox_protocol.dart';

import 'support/kart_simulator.dart';

import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/session_type.dart';
import 'package:kartommy/core/weather.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/device/kart_device.dart';
import 'package:kartommy/leaderboard/leaderboard.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/ui/close_up_map.dart';
import 'package:kartommy/ui/cue_layer.dart';
import 'package:kartommy/ui/live_screen.dart';
import 'package:kartommy/ui/session_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_device.dart';
import 'support/fonts.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

/// Set to save pictures of the screens: flutter test --update-goldens
/// --dart-define=SCREENSHOTS=true test/app_test.dart
const screenshots = bool.fromEnvironment('SCREENSHOTS');

void main() {
  late Directory dir;
  late AppController app;
  late FakeDevice kart;

  setUpAll(loadFonts);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kartommy');
    app = AppController(Store(dir));
    kart = FakeDevice();
    TrackMap.testTiles = SavedTiles();
    // The map asks for a folder to keep its pictures in.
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

  void phone(WidgetTester tester, [Size size = const Size(393, 852)]) {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = size * 2;
    addTearDown(tester.view.reset);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (screenshots) {
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('shots/$name.png'),
      );
    }
  }

  test('records a drive, saves it and reads back the same laps', () async {
    await app.connect(kart);
    await app.saveTrack(KartSimulator.track);
    await app.startSession();
    kart.drive(0, 150);
    final live = app.live!.timer!.laps;
    expect(live, hasLength(3));
    final info = (await app.stopSession())!;
    expect(info.lapCount, 3);

    // As if the app had been restarted.
    final again = AppController(Store(dir));
    await again.load();
    expect(again.sessions.single.bestLapUs, info.bestLapUs);
    expect(again.ownTracks.single.name, 'Demo circuit');
    final replay = LapTimer.replay(
      info.track!,
      await again.store.loadSamples(info.id),
    );
    expect(
      [for (final l in replay.laps) l.sectorsUs],
      [for (final l in live) l.sectorsUs],
    );
    expect(
      [for (final l in replay.laps) l.durationUs],
      [for (final l in live) l.durationUs],
    );
  });

  test('the weather goes with the session, and "wet" ends with the day', () async {
    await app.connect(kart);
    await app.saveTrack(KartSimulator.track);
    expect(app.weather, Weather.clear);
    await app.selectWeather(Weather.wet);
    await app.startSession();
    kart.drive(0, 110);
    final info = (await app.stopSession())!;
    expect(info.weather, Weather.wet);

    final again = AppController(Store(dir));
    await again.load();
    expect(again.weather, Weather.wet);
    expect(again.sessions.single.weather, Weather.wet);
    expect(
      again.sessions.single.part('x', startedAt: DateTime(2027), timer: null),
      isA<SessionInfo>().having((s) => s.weather, 'weather', Weather.wet),
    );
    await again.setWeather(again.sessions.single, Weather.clear);
    expect(again.sessions.single.bestLapUs, info.bestLapUs);
    await again.store.saveSettings({'wetOn': '2026-12-1'});
    await again.load();
    expect(again.weather, Weather.clear);
    expect(again.sessions.single.weather, Weather.clear);

    // An older session stays as it was, so it is not sent to the server again.
    final old = info.toJson()..remove('weather');
    expect(SessionInfo.fromJson(old).weather, isNull);
    expect(SessionInfo.fromJson(old).toJson(), old);
    expect(SessionInfo.fromJson({...old, 'weather': 'fog'}).weather, isNull);
  });

  test('a session outside an event is practice until corrected', () async {
    await app.connect(kart);
    await app.saveTrack(KartSimulator.track);
    await app.startSession();
    kart.drive(0, 110);
    final info = (await app.stopSession())!;
    expect(info.type, SessionType.practice);
    // The same file as before there were types, so it is not sent again.
    expect(info.toJson().keys, isNot(contains('type')));

    await app.setType(info, SessionType.sprint);
    final again = AppController(Store(dir));
    await again.load();
    final saved = again.sessions.single;
    expect(saved.type, SessionType.sprint);
    expect(saved.withWeather(Weather.wet).type, SessionType.sprint);
    expect(
      saved.part('x', startedAt: DateTime(2027), timer: null).type,
      SessionType.sprint,
    );
  });

  test('every type survives being saved, in an event and without one', () {
    for (final event in [null, 'e1']) {
      for (final type in SessionType.values) {
        final json = SessionInfo(
          id: 'a',
          startedAt: DateTime(2027),
          deviceName: '',
          event: event,
          type: type,
        ).toJson();
        expect(SessionInfo.fromJson(json).type, type);
        // Which older apps and the event go by.
        expect(json['qualifying'] == true, type == SessionType.qualifying);
      }
    }
  });

  test('sessions of an event from before there were types', () {
    final json = SessionInfo(
      id: 'a',
      startedAt: DateTime(2027),
      deviceName: '',
      event: 'e1',
      type: null,
    ).toJson();
    expect(json.keys, isNot(contains('type')));
    final race = SessionInfo.fromJson(json);
    expect((race.type, race.raced), (null, true));
    expect(race.toJson(), json);
    final before = {...json, 'qualifying': true};
    expect(SessionInfo.fromJson(before).type, SessionType.qualifying);
    expect(SessionInfo.fromJson(before).toJson(), before);
    // From a newer app.
    expect(SessionInfo.fromJson({...json, 'type': 'drift'}).type, isNull);
  });

  test('the map look is saved, and nonsense in the file is ignored', () async {
    await app.setMapStyle(
      app.mapStyle.copyWith(trackWidth: 9, kartSize: 33, lensSize: 0.6),
    );
    await app.setCompareStyle(CompareStyle.lights);
    await app.setGhostLead(450);
    await app.setLiveStyle(LiveStyle.white);
    final again = AppController(Store(dir));
    await again.load();
    expect(again.mapStyle, app.mapStyle);
    expect(again.mapStyle.lapWidth, 2.25);
    expect(again.compareStyle, CompareStyle.lights);
    expect(again.ghostLeadMs, 450);
    expect(again.liveStyle, LiveStyle.white);
    await again.store.saveSettings({
      'map': {'trackWidth': 'wide', 'lapWidth': 0, 'lapOpacity': 7},
      'compareStyle': 'neon',
      'ghostLead': 99999,
      'liveStyle': 'disco',
    });
    await again.load();
    expect(again.mapStyle, const MapStyle(lapWidth: 1, lapOpacity: 1));
    expect(again.compareStyle, CompareStyle.satellite);
    expect(again.ghostLeadMs, AppController.maxGhostLeadMs);
    expect(again.liveStyle, LiveStyle.map);
  });

  test('settings from before 1.14 get the new standard look', () async {
    final old = const MapStyle(
      trackWidth: 6,
      trackOpacity: 0.43,
      kartSize: 33,
    ).toJson();
    await app.store.saveSettings({'map': old});
    await app.load();
    // The triangle was changed by the user, the rest was not.
    expect(app.mapStyle, const MapStyle(kartSize: 33));
    expect(app.fullGlass, isFalse);
    // From now on 6 px is a choice.
    await app.setMapStyle(app.mapStyle.copyWith(trackWidth: 6));
    await app.setFullGlass(true);
    final again = AppController(app.store);
    await again.load();
    expect(again.mapStyle, const MapStyle(trackWidth: 6, kartSize: 33));
    expect(again.fullGlass, isTrue);
  });

  test('a session cut off mid-message still opens', () async {
    await app.connect(kart);
    await app.startSession();
    kart.drive(0, 20);
    final info = (await app.stopSession())!;
    final file = File('${dir.path}/sessions/${info.id}/data.rbx');
    final bytes = await file.readAsBytes();
    await file.writeAsBytes(bytes.sublist(0, bytes.length - 30));
    expect(await app.store.loadSamples(info.id), hasLength(499));
  });

  test('times a drive recorded without a track afterwards', () async {
    await app.connect(kart);
    await app.selectTrack(null);
    await app.startSession();
    kart.drive(0, 110);
    final info = (await app.stopSession())!;
    expect(info.bestLapUs, isNull);
    final samples = await app.store.loadSamples(info.id);
    final timed = await app.retime(info, KartSimulator.track, samples);
    expect(timed.lapCount, 2);
    expect(app.sessions.single.bestLapUs! / 1e6, closeTo(46.9, 0.002));
  });

  test('keeps timing through a lost connection', () async {
    await app.connect(kart);
    await app.saveTrack(KartSimulator.track);
    await app.startSession();
    kart.drive(0, 30);
    kart.link.value = LinkState.disconnected;
    expect(app.ready, isFalse);
    kart.link.value = LinkState.connected;
    kart.drive(33, 150);
    expect(app.ready, isTrue);
    expect(app.live!.timer!.laps, hasLength(3));
    expect(app.live!.timer!.laps.any((l) => l.approximate), isFalse);
    await app.stopSession();
  });

  testWidgets('home, live timing and results', (tester) async {
    phone(tester);
    await tester.runAsync(() async {
      await app.connect(kart);
      await app.saveTrack(KartSimulator.track);
    });
    await tester.pumpWidget(KarTommyApp(app));
    await tester.runAsync(() async => kart.drive(0, 1));
    await tester.pump();
    expect(find.textContaining('Ready, 18 satellites'), findsOneWidget);
    await shot(tester, 'home');

    await tester.runAsync(() => tester.tap(find.text('Start recording')));
    await waitFor(tester, find.text('Cross the start line to begin'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Cross the start line to begin'), findsOneWidget);
    await tester.runAsync(() async => kart.drive(1, 126));
    await tester.pump();
    expect(find.text('Lap 3'), findsOneWidget);
    expect(find.text('Recording'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await shot(tester, 'live');
    phone(tester, const Size(852, 393));
    await tester.pump();
    await tester.pump();
    await shot(tester, 'live_wide');

    // The footer is below the map, and its words stay clear of the camera and
    // the line at the bottom of an iPhone.
    tester.view.padding = const FakeViewPadding(
      left: 118,
      right: 118,
      bottom: 42,
    );
    await tester.pump();
    final end = tester.getRect(find.text('End session'));
    expect(end.right, lessThanOrEqualTo(852 - 59));
    expect(end.bottom, lessThanOrEqualTo(393 - 21));
    expect(tester.getRect(find.text('Lap 3')).left, greaterThanOrEqualTo(59));
    expect(
      tester.getRect(find.byType(CloseUpMap)).bottom,
      lessThan(tester.getRect(find.text('Lap 3')).top),
    );
    await shot(tester, 'live_wide_notch');
    tester.view.resetPadding();
    await tester.pump();

    await tester.tap(find.byTooltip('Ghost kart'));
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(CloseUpMap), findsOneWidget);
    await shot(tester, 'ghost_wide');
    phone(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await shot(tester, 'ghost');
    await tester.tap(find.byTooltip('Hide the ghost kart'));
    await tester.pump();
    expect(find.byTooltip('Ghost kart'), findsOneWidget);
    expect(find.byType(CloseUpMap), findsOneWidget);

    kart.link.value = LinkState.disconnected;
    await tester.pump();
    expect(find.text('RaceBox lost, reconnecting'), findsOneWidget);
    kart.link.value = LinkState.connected;
    await tester.runAsync(() async => kart.drive(126, 250));

    late SessionInfo info;
    await tester.runAsync(() async => info = (await app.stopSession())!);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: Theme.of(tester.element(find.byType(Scaffold).first)),
        home: SessionScreen(app, info),
      ),
    );
    // Reading the recording takes a few rounds of real file access.
    await waitFor(tester, find.byType(DataTable));
    expect(find.text('Best lap'), findsOneWidget);
    expect(find.byType(DataTable), findsOneWidget);
    await shot(tester, 'results');
    await tester.runAsync(app.disconnect);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('small phone, large text: no screen overflows', (tester) async {
    phone(tester, const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(() async {
      await app.connect(kart);
      await app.saveTrack(KartSimulator.track);
      await app.startSession();
    });
    await tester.runAsync(() async => kart.drive(0, 110));
    await tester.pumpWidget(KarTommyApp(app));
    await tester.pump();
    await tester.runAsync(app.stopSession);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.flag_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New track'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('At the kart'));
    await tester.pump();
    expect(find.text('Direction'), findsOneWidget);
    await shot(tester, 'track_small');
    tester.view.viewInsets = const FakeViewPadding(bottom: 560);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Home track');
    await tester.runAsync(() => tester.tap(find.text('Save')));
    await waitUntil(tester, () => app.selectedTrack?.name == 'Home track');
    await tester.pump(const Duration(seconds: 1));
    final Track saved = app.selectedTrack!;
    expect(saved.name, 'Home track');
    expect(saved.finish.heading, closeTo(app.latest.value!.heading, 0.01));
    await tester.runAsync(app.disconnect);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('brake cues over every dashboard', (tester) async {
    phone(tester, const Size(852, 393));
    final sim = RaceSimulator(
      batalha.outline,
      startUs: 1766000000000000,
      laps: 3,
    );
    await tester.runAsync(() async {
      await app.addExampleSession();
      await app.setAssistance(true);
      await app.connect(kart);
      await app.selectTrack(batalha.layouts.first);
      await app.selectKart('390 cc');
      await app.startSession();
      // Only real laps count for a real drive, and the example is not one.
      await app.live!.prepared;
      expect(app.live!.cue, isNull);
      app.live!.cue = BrakeCue(
        (await app.bestZones(batalha.layouts.first, '390 cc')).zones!,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: LiveScreen(app),
      ),
    );
    final layer = find.byType(CueLayer);
    expect(layer, findsOneWidget);
    var sent = 0;
    Future<void> until(bool Function(Cue? cue) there) async {
      while (sent / 25 < sim.duration) {
        await tester.runAsync(
          () async => kart.send([sim.sampleAt(sent++ / 25)]),
        );
        if (there(app.live!.cue!.now)) break;
      }
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    }

    await until(
      (c) => c?.kind == ZoneKind.brake && c!.fill > 0.6 && c.fill < 1,
    );
    for (final style in [LiveStyle.map, LiveStyle.numbers, LiveStyle.white]) {
      await tester.runAsync(() => app.setLiveStyle(style));
      await tester.pump(const Duration(milliseconds: 50));
      await shot(tester, 'cue_fill_${style.name}');
    }
    // The buttons below the cue still work.
    await tester.tap(find.byTooltip('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Big numbers'), findsOneWidget);
    await tester.tapAt(const Offset(5, 380));
    await tester.pumpAndSettle();
    await tester.runAsync(() => app.setLiveStyle(LiveStyle.numbers));
    await until((c) => c?.kind == ZoneKind.brake && c!.fill == 1);
    await shot(tester, 'cue_brake');
    phone(tester, const Size(393, 852));
    await tester.pump(const Duration(milliseconds: 50));
    await shot(tester, 'cue_brake_upright');
    phone(tester, const Size(852, 393));
    await until((c) => c?.kind == ZoneKind.release);
    await shot(tester, 'cue_release');
    await tester.runAsync(() async {
      await app.stopSession();
      await app.disconnect();
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the ghost kart at Batalha', (tester) async {
    phone(tester, const Size(852, 393));
    final sim = RaceSimulator(
      batalha.outline,
      startUs: 1766000000000000,
      laps: 4,
      mistakes: exampleMistakes,
    );
    var sent = 0;
    void drive(double until) {
      final from = sent;
      sent = (until * 25).round();
      kart.send([for (var i = from; i < sent; i++) sim.sampleAt(i / 25)]);
    }

    await tester.runAsync(() async {
      await app.connect(kart);
      await app.selectTrack(batalha.layouts.first);
      await app.startSession();
      drive(20);
    });
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: LiveScreen(app),
      ),
    );
    await tester.pump();
    expect(find.byType(CloseUpMap), findsOneWidget);
    expect(find.textContaining('The ghost starts'), findsNothing);
    await tester.tap(find.byTooltip('Ghost kart'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('The ghost starts'), findsOneWidget);

    // Into the second lap, which loses time in T6.
    final timer = app.live!.timer!;
    while (timer.currentLapNumber < 2 || timer.currentLapUs! < 25e6) {
      await tester.runAsync(() async => drive(sent / 25 + 0.2));
    }
    Future<void> frames() async {
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await frames();
    expect(find.textContaining('The ghost starts'), findsNothing);
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() async => drive(sent / 25 + 1));
      await frames();
    }
    await shot(tester, 'ghost_batalha_wide');
    phone(tester, const Size(393, 852));
    await frames();
    await shot(tester, 'ghost_batalha');
    await tester.tap(find.byTooltip('Hide the ghost kart'));
    await frames();
    await shot(tester, 'close_up');
    phone(tester, const Size(852, 393));
    await frames();
    await shot(tester, 'close_up_wide');

    // The same moment on the bright dashboards.
    for (var i = 0; i < 250 && (app.live!.delta!.seconds ?? 0) < 0.1; i++) {
      await tester.runAsync(() async => drive(sent / 25 + 0.4));
    }
    for (final style in LiveStyle.values.skip(2)) {
      await tester.runAsync(() => app.setLiveStyle(style));
      await tester.pump();
      await shot(tester, 'behind_${style.name}');
    }
    await tester.runAsync(() => app.setLiveStyle(LiveStyle.colour));
    await tester.pump();
    expect(find.text('Behind'), findsOneWidget);

    // The place on the track's own leaderboard, at every size.
    app.fetchBoard = (_) async => Leaderboard(
      rows: [
        for (final (i, best) in [51084, 51419, 52155, 52792].indexed)
          BoardRow(
            id: '$i',
            name: 'Driver $i',
            position: i + 1,
            bestUs: best * 1000,
          ),
      ],
    );
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(() async {
      await app.setLiveBoard(true);
      await app.setBoardName(batalha, 'Driver 2');
    });
    for (final style in LiveStyle.values) {
      await tester.runAsync(() => app.setLiveStyle(style));
      for (final (name, size, scale) in const [
        ('', Size(393, 852), 1.0),
        ('_wide', Size(852, 393), 1.0),
        ('_small', Size(320, 568), 1.3),
        ('_small_wide', Size(568, 320), 1.3),
      ]) {
        phone(tester, size);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$style $name');
        expect(find.text('P3'), findsOneWidget);
        expect(find.text('Driver 1'), findsOneWidget);
        expect(find.text('+0.736'), findsOneWidget);
        await shot(tester, 'board_${style.name}$name');
      }
    }
    await tester.runAsync(() => app.setBoardName(batalha, 'Driver 0'));
    await tester.pump();
    expect(find.text('P1'), findsOneWidget);
    expect(find.text('−0.335'), findsOneWidget);
    await tester.runAsync(() => app.setBoardName(batalha, null));
    await tester.pump();
    expect(find.textContaining('tap to find yourself'), findsOneWidget);
    await tester.runAsync(() async {
      await app.stopSession();
      await app.disconnect();
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('plain dashboards show the same lap at every size', (
    tester,
  ) async {
    final ui = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          ui.add('${call.arguments}');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    phone(tester);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(() async {
      await app.connect(kart);
      await app.saveTrack(KartSimulator.track);
      await app.startSession();
    });
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: LiveScreen(app),
      ),
    );
    await tester.pump();
    final plain = LiveStyle.values.skip(1);
    Future<void> everySize(String state) async {
      for (final style in plain) {
        await tester.runAsync(() => app.setLiveStyle(style));
        for (final (name, size, scale) in const [
          ('', Size(393, 852), 1.0),
          ('_wide', Size(852, 393), 1.0),
          ('_small', Size(320, 568), 1.3),
          ('_small_wide', Size(568, 320), 1.3),
        ]) {
          phone(tester, size);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$style $name');
          expect(find.byType(CloseUpMap), findsNothing);
          expect(find.text('End session'), findsOneWidget);
          await shot(tester, 'plain_${style.name}_$state$name');
        }
      }
    }

    await everySize('start');
    await tester.runAsync(() async => kart.drive(0, 126));
    await everySize('ahead');
    // All those pictures may take longer than the wait for new data.
    await tester.runAsync(() async {
      await app.setLiveStyle(LiveStyle.colour);
      kart.drive(126, 127);
    });
    await tester.pump();
    expect(find.text('Ahead'), findsOneWidget);
    expect(find.text('Lap 3'), findsOneWidget);

    await tester.runAsync(() async => kart.link.value = LinkState.disconnected);
    await tester.pump();
    expect(find.text('RaceBox lost, reconnecting'), findsOneWidget);
    await tester.runAsync(() async => kart.link.value = LinkState.connected);

    // A tap saves the choice in the test's own time, so everything after it
    // needs turns of pumping and real file access.
    Future<void> files() async {
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
    }

    // Two quick taps bring the next style, not a single one.
    phone(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    await tester.runAsync(() => app.setLiveStyle(LiveStyle.numbers));
    await tester.pump();
    await tester.tapAt(const Offset(200, 300));
    await files();
    expect(app.liveStyle, LiveStyle.numbers);
    await tester.tapAt(const Offset(200, 300));
    await tester.tapAt(const Offset(210, 310));
    await files();
    expect(app.liveStyle, LiveStyle.lights);
    // Not waited for: it saves after the tap, which needs the test's own time.
    unawaited(app.setLiveStyle(LiveStyle.colour));
    await tester.pump();

    // Back to the map with the menu.
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    await tester.pump();
    unawaited(app.setDashboards(app.dashboards.remove(LiveStyle.white)));
    await tester.pump();
    await tester.tap(find.byTooltip('Dashboard'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Dash lights'), findsOneWidget);
    // Only the picked ones are here.
    expect(find.text('White, for daytime'), findsNothing);
    await shot(tester, 'plain_menu');
    await tester.tap(find.text('Track close up'));
    await files();
    expect(app.liveStyle, LiveStyle.map);
    expect(find.byType(CloseUpMap), findsOneWidget);

    var closed = false;
    unawaited(() async {
      await app.stopSession();
      await app.disconnect();
      closed = true;
    }());
    for (var i = 0; i < 10 && !closed; i++) {
      await files();
    }
    expect(closed, isTrue);
    expect(ui, [contains('immersiveSticky')]);
    await tester.pumpWidget(const SizedBox());
    expect(ui.last, contains('edgeToEdge'));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('live screen fits small phones both ways up', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(() async {
      await app.connect(kart);
      await app.saveTrack(KartSimulator.track);
      await app.startSession();
      kart.drive(0, 70);
    });
    phone(tester, const Size(320, 568));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: LiveScreen(app),
      ),
    );
    await tester.runAsync(() async => kart.drive(70, 72));
    await tester.pump();
    expect(find.textContaining('Delta to best'), findsOneWidget);
    await shot(tester, 'live_small');
    phone(tester, const Size(568, 320));
    await tester.pump();
    await shot(tester, 'live_small_wide');
    await tester.tap(find.byTooltip('Ghost kart'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await shot(tester, 'ghost_small_wide');
    phone(tester, const Size(320, 568));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await shot(tester, 'ghost_small');
    await tester.tap(find.byTooltip('Hide the ghost kart'));
    phone(tester, const Size(568, 320));
    await tester.pump();
    await tester.tap(find.text('vs session'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Best lap ever here'));
    await tester.pumpAndSettle();
    expect(find.text('vs best ever'), findsOneWidget);
    // The choice was saved in the test's own time, so real file access and
    // frames have to take turns from here on.
    var stopped = false;
    app.stopSession().then((_) => app.disconnect()).then((_) => stopped = true);
    await waitUntil(tester, () => stopped);
    expect(stopped, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  test('the simulated kart sends valid live data', () async {
    final sim = SimulatedDevice();
    final parser = RaceBoxParser();
    var count = 0;
    sim.bytes.listen((b) => count += parser.add(b).length);
    sim.open();
    await Future<void>.delayed(const Duration(seconds: 1));
    await sim.close();
    expect(count, inInclusiveRange(20, 30));
    expect(parser.corrupt, 0);
  });
}
