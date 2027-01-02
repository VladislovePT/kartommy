import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/map_style.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/racebox_protocol.dart';
import 'package:kartommy/core/published.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/core/session_type.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/weather.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/leaderboard/leaderboard.dart';
import 'package:kartommy/live_session.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy/ui/brake_zones.dart';
import 'package:kartommy/ui/delta_chart.dart';
import 'package:kartommy/ui/lap_boards_screen.dart';
import 'package:kartommy/ui/lap_map_screen.dart';
import 'package:kartommy/ui/glass.dart';
import 'package:kartommy/ui/leaderboard_screen.dart';
import 'package:kartommy/ui/lights_view.dart';
import 'package:kartommy/ui/session_screen.dart';
import 'package:kartommy/ui/sync_button.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_glow.dart';
import 'package:kartommy/ui/track_icon.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

class _Vault implements LoginVault {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String? v) async => value = v;
}

/// The list of a session only builds what is near the screen.
Future<void> scrollTo(WidgetTester tester, Finder what) =>
    tester.scrollUntilVisible(
      what,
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

void main() {
  late Directory dir;
  late AppController app;

  setUpAll(loadFonts);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kartommy');
    app = AppController(Store(dir));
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

  /// Lets real file and picture loading happen between frames.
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

  testWidgets('each kind of session has its icon, and can be corrected', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    await tester.runAsync(() async {
      for (final (i, (type, laps, best)) in const [
        (SessionType.practice, 14, 62412000),
        (SessionType.qualifying, 9, 61874000),
        (SessionType.sprint, 22, 61530000),
        (SessionType.stint, 41, 62037000),
      ].indexed) {
        await app.store.saveSession(
          SessionInfo(
            id: 's$i',
            startedAt: DateTime(2026, 12, 20, 10 + i, 15),
            deviceName: 'RaceBox Mini S',
            track: batalha.layouts.first,
            kart: '390 cc',
            weather: Weather.clear,
            lapCount: laps,
            bestLapUs: best,
            type: type,
          ),
        );
      }
      await app.load();
    });
    await tester.pumpWidget(KarTommyApp(app));
    await settle(tester);
    await tester.tap(find.text('Tracks'));
    await settle(tester);
    await tester.tap(find.text('Euroindy Batalha'));
    await settle(tester);
    await tester.ensureVisible(find.text('390 cc'));
    await settle(tester);
    expect(find.text('Qualifying, 9 laps'), findsOneWidget);
    expect(find.text('Sprint race, 22 laps'), findsOneWidget);
    expect(find.text('Endurance stint, 41 laps'), findsOneWidget);
    await shot(tester, 'session_types');

    await tester.ensureVisible(find.text('14 laps'));
    await settle(tester);
    await tester.tap(find.text('14 laps'));
    await settle(tester);
    await tester.tap(find.text('Practice'));
    await settle(tester);
    await shot(tester, 'session_type_picker');
    await tester.tap(find.text('Endurance stint'));
    await waitFor(tester, find.text('Endurance stint'));
    await settle(tester);
    expect(find.text('Practice'), findsNothing);
    expect(
      app.sessions.firstWhere((s) => s.id == 's0').type,
      SessionType.stint,
    );
    await shot(tester, 'session_type');
  });

  testWidgets('every map tells who made its pictures', (tester) async {
    phone(tester, const Size(393, 852));
    await tester.pumpWidget(KarTommyApp(app));
    await settle(tester);
    final credits = find.byTooltip('Map credits');
    Future<void> check() async {
      expect(find.textContaining('Esri'), findsNothing);
      await tester.tap(credits);
      await tester.pumpAndSettle();
      expect(find.textContaining('Powered by Esri'), findsOneWidget);
      expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
      await shot(tester, 'map_credits');
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }

    await check();
    await tester.tap(find.byIcon(Icons.flag_rounded));
    await tester.pumpAndSettle();
    // The photo is only a background here.
    expect(credits, findsNothing);
    await tester.tap(find.text('Euroindy Batalha'));
    await settle(tester);
    await check();
    // Not behind the controls of a small phone or a sideways one.
    for (final size in const [Size(320, 568), Size(852, 393)]) {
      phone(tester, size);
      await settle(tester);
      await check();
    }
  });

  testWidgets('look at Batalha, choose a direction and use it', (tester) async {
    phone(tester, const Size(393, 852));
    await tester.pumpWidget(KarTommyApp(app));
    await tester.tap(find.byIcon(Icons.flag_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Euroindy Batalha'));
    await settle(tester);
    expect(find.text('T11'), findsOneWidget);
    await shot(tester, 'track_page');
    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide the layout'));
    await tester.pumpAndSettle();
    expect(find.text('T11'), findsNothing);
    await tester.tap(find.text('Anticlockwise'));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Use this track'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await settle(tester);
    expect(app.selectedTrack!.id, 'batalha-reverse');
    // Back on the home screen.
    expect(find.text('Euroindy Batalha, anticlockwise'), findsOneWidget);
    expect(find.text('Drive'), findsOneWidget);
    await settle(tester);
    await shot(tester, 'home_track');
    phone(tester, const Size(852, 393));
    await settle(tester);
    await shot(tester, 'home_track_wide');
    // Everything fits sideways, the button for starting above all.
    final tabs = tester.getRect(find.text('Tracks'));
    for (final text in ['Start recording', 'Connect your RaceBox']) {
      expect(find.text(text).hitTestable(), findsOneWidget, reason: text);
      expect(tester.getRect(find.text(text)).bottom, lessThan(tabs.top));
    }
  });

  testWidgets('assistance shows the brake zones on the track page', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    await tester.runAsync(() async {
      await app.addExampleSession();
      // The same laps with a kart that nobody named.
      final other = await app.addExampleSession();
      await app.setKart([other], null);
    });
    await tester.pumpWidget(KarTommyApp(app));
    await tester.tap(find.byIcon(Icons.flag_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Euroindy Batalha'));
    await settle(tester);
    expect(find.text('Brake zones'), findsNothing);
    expect(find.byType(BrakeZonesLayer), findsNothing);
    await tester.runAsync(() => app.setAssistance(true));
    await waitFor(tester, find.byType(BrakeZonesLayer));
    await settle(tester);
    await shot(tester, 'brake_zones');
    await tester.scrollUntilVisible(
      find.textContaining('fastest simulated laps'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Release'), findsOneWidget);
    final other = find.widgetWithText(ChoiceChip, '390 cc');
    await tester.ensureVisible(other);
    await tester.pumpAndSettle();
    await shot(tester, 'brake_zones_key');
    await tester.tap(other);
    await tester.pump();
    await waitFor(tester, find.byType(BrakeZonesLayer));
    // Nobody drove the other way round.
    await tester.scrollUntilVisible(
      find.text('Anticlockwise'),
      -100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anticlockwise'));
    await settle(tester);
    expect(find.byType(BrakeZonesLayer), findsNothing);
    await tester.scrollUntilVisible(
      find.textContaining('at least 3 good laps'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
  });

  testWidgets('brake zones come from the published laps first', (tester) async {
    phone(tester, const Size(393, 852));
    final track = batalha.layouts.first;
    final sync = app.sync = SyncController(app, app.store, vault: _Vault());
    final laps = <Map<String, Object>>[];
    await tester.runAsync(() async {
      final example = await app.addExampleSession();
      final bytes = await app.store.dataFile(example.id).readAsBytes();
      for (final lap in PublishedLaps.find(bytes, track)) {
        laps.add({
          'person': 'ana',
          'name': 'Ana',
          'mine': false,
          'session': 's1',
          'from': lap.from,
          'us': lap.us,
          'at': '2026-12-19T15:00:00Z',
        });
        await app.store.saveBoardLap(
          'ana-s1-${lap.from}',
          Stream.value(bytes.sublist(lap.from, lap.to)),
        );
      }
      await app.setAssistance(true);
    });
    Future<void> publish(int count, [String weather = 'clear']) =>
        tester.runAsync(
          () => sync.boards.update(track.id, {
            'boards': [
              {
                'kart': '390 cc',
                'weather': weather,
                'laps': laps.take(count).toList(),
              },
            ],
          }),
        );
    Future<void> shows(String text) =>
        waitFor(tester, find.textContaining(text, skipOffstage: false));
    await tester.pumpWidget(
      MaterialApp(
        theme: karTommyTheme(),
        home: SingleChildScrollView(
          child: ZoneFinder(
            app,
            track,
            builder: (_, finder) => BrakeZonesKey(finder!),
          ),
        ),
      ),
    );
    await shows('fastest simulated laps on this phone');
    await publish(5);
    await shows('5 fastest published laps');
    expect(find.textContaining('5 fastest published laps'), findsOneWidget);
    // Too few, and wet ones never count.
    await publish(2);
    await shows('fastest simulated laps on this phone');
    await publish(5, 'wet');
    await settle(tester);
    expect(find.textContaining('published laps,'), findsNothing);
    app.sync = null;
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
  });

  testWidgets('a light runs round the track on the main page, once', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    await tester.pumpWidget(KarTommyApp(app));
    await settle(tester);
    expect(find.byType(TrackGlow), findsOneWidget);
    await shot(tester, 'home_light');
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    // Nothing moves any more.
    expect(tester.binding.hasScheduledFrame, isFalse);
    final loop = smoothLoop(const [
      Offset.zero,
      Offset(90, 0),
      Offset(90, 60),
      Offset(0, 60),
    ]);
    expect(loop.computeMetrics().single.isClosed, isTrue);
    expect(loop.contains(const Offset(45, 30)), isTrue);
    expect(loop.contains(const Offset(1, 1)), isFalse);
  });

  testWidgets('the track list draws the layout of every track', (tester) async {
    phone(tester, const Size(393, 852));
    addTearDown(() => useDownloadedVenues(const []));
    final supported = [
      for (final f in Directory('server/tracks').listSync().whereType<File>())
        Venue.fromJson(
          jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
        ),
    ]..sort((a, b) => a.name.compareTo(b.name));
    useDownloadedVenues(supported);
    for (final v in venues) {
      final points = fitOutline(v.outline, const Size.square(52), margin: 4);
      var box = Rect.fromPoints(points.first, points.first);
      for (final p in points) {
        box = box.expandToInclude(Rect.fromPoints(p, p));
      }
      expect(box.longestSide, closeTo(44, 0.01), reason: v.name);
      expect(box.center.dx, closeTo(26, 0.01), reason: v.name);
      expect(box.center.dy, closeTo(26, 0.01), reason: v.name);
    }
    // North is up: the far end of Batalha's start straight is northeast.
    final batalhaPoints = fitOutline(batalha.outline, const Size.square(52));
    expect(batalhaPoints[5].dx, greaterThan(batalhaPoints.first.dx));
    expect(batalhaPoints[5].dy, lessThan(batalhaPoints.first.dy));

    // Only lines, so there is nothing to draw.
    await tester.runAsync(
      () => app.saveTrack(
        const Track(
          id: 'mine',
          name: 'Only a line',
          finish: Gate(latitude: 38.7, longitude: -9.1, heading: 0),
        ),
      ),
    );
    await tester.pumpWidget(KarTommyApp(app));
    await settle(tester);
    await tester.tap(find.text('Tracks'));
    await settle(tester);
    expect(find.byType(TrackIcon), findsNWidgets(mainVenues.length));
    expect(find.byIcon(Icons.flag_outlined), findsOneWidget);
    await shot(tester, 'track_icons');
    await tester.ensureVisible(find.text('Only a line'));
    await settle(tester);
    await shot(tester, 'track_icons_end');

    // The same when choosing one.
    await tester.runAsync(() => app.selectTrack(leiria.layouts.first));
    await tester.tap(find.text('Drive'));
    await settle(tester);
    await tester.tap(find.text(leiria.name));
    await settle(tester);
    expect(find.byType(TrackIcon), findsAtLeast(5));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await shot(tester, 'choose_track');
    await tester.scrollUntilVisible(find.text('Only a line'), 200);
    await settle(tester);
    await tester.tap(find.text('Only a line'));
    await waitUntil(tester, () => app.selectedTrack?.id == 'mine');
  });

  testWidgets('every included track has its page', (tester) async {
    phone(tester, const Size(393, 852));
    await tester.pumpWidget(KarTommyApp(app));
    await tester.tap(find.text('Tracks'));
    await settle(tester);
    await shot(tester, 'track_list');
    for (final venue in venues.skip(1)) {
      await tester.ensureVisible(find.text(venue.name));
      await settle(tester);
      await tester.tap(find.text(venue.name));
      await settle(tester);
      expect(find.text(venue.corners.last.name), findsOneWidget);
      // One track may only be driven one way, and none has live timing here.
      expect(
        find.text('Anticlockwise'),
        venue.layouts.length > 1 ? findsOneWidget : findsNothing,
      );
      expect(find.text('Sync with live timing'), findsNothing);
      await shot(tester, 'track_${venue.id}');
      await tester.pageBack();
      await settle(tester);
    }
  });

  testWidgets('settings change the lines, also on a small phone', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    await tester.pumpWidget(KarTommyApp(app));
    await tester.tap(find.text('Settings'));
    await settle(tester);
    // Only the preview of the lines needs a map.
    expect(find.byType(FlutterMap).hitTestable(), findsNothing);
    await tester.tap(find.text('Ever'));
    await tester.pump();
    expect(app.target, DeltaTarget.ever);
    expect(find.text('300 ms'), findsOneWidget);
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    await settle(tester);
    expect(app.ghostLeadMs, greaterThan(300));
    await tester.scrollUntilVisible(find.text('Visual'), 100);
    await settle(tester);
    await tester.tap(find.text('Visual'));
    await settle(tester);
    expect(find.text('20%'), findsOneWidget);
    expect(find.text('12 px'), findsOneWidget);
    expect(find.text('2.25 px'), findsOneWidget);
    expect(find.text('65%'), findsOneWidget);
    expect(find.text('20 px'), findsOneWidget);
    await shot(tester, 'visual');

    await tester.drag(find.byType(Slider).at(0), const Offset(-60, 0));
    await settle(tester);
    expect(app.mapStyle.trackWidth, lessThan(20));
    final line = tester.widget<PolylineLayer>(
      find.descendant(
        of: find.byType(TrackOutline),
        matching: find.byType(PolylineLayer),
      ),
    );
    expect(line.polylines.single.strokeWidth, app.mapStyle.trackWidth);

    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in const [Size(568, 320), Size(320, 568)]) {
      phone(tester, size);
      await settle(tester);
    }
    await tester.scrollUntilVisible(
      find.text('Back to the standard look'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.text('Back to the standard look'));
    await settle(tester);
    await tester.tap(find.text('Back to the standard look'));
    await settle(tester);
    expect(app.mapStyle, const MapStyle());
  });

  testWidgets('compare the laps of the example session', (tester) async {
    phone(tester, const Size(393, 852));
    late SessionInfo info;
    await tester.runAsync(() async => info = await app.addExampleSession());
    expect(info.lapCount, 6);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: SessionScreen(app, info),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('Compare laps on the track'));
    await settle(tester);
    expect(find.byType(LapMapScreen), findsOneWidget);
    // Opened on the best lap, so against the next best.
    expect(find.text('Lap 6'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2: ').last);
    await settle(tester);
    await shot(tester, 'compare_time');
    // Pull the pane up over the map.
    await tester.drag(find.byType(DeltaChart), const Offset(0, -500));
    await settle(tester);
    expect(find.text('Where time was lost'), findsOneWidget);
    await shot(tester, 'compare_open');
    final worst = find.textContaining('wider line');
    expect(worst, findsOneWidget);
    await tester.tap(worst);
    await settle(tester);
    await shot(tester, 'compare_corner');
    expect(find.textContaining('Only T6'), findsOneWidget);
    expect(find.textContaining('side by side'), findsOneWidget);

    // Half way through the corner lap 2 has dropped back.
    await tester.tap(find.byTooltip('Play both karts'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.textContaining('m behind'), findsOneWidget);
    await shot(tester, 'replay_corner');
    // Stops by itself when both are through.
    await tester.pump(const Duration(seconds: 30));
    expect(find.byTooltip('Play both karts'), findsOneWidget);

    await tester.tap(find.text('Whole lap'));
    await tester.pump();
    await tester.tap(find.byTooltip('Follow the kart'));
    await tester.tap(find.byTooltip('Play both karts'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.byTooltip('Stop following the kart'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(find.byTooltip('Play both karts'), findsOneWidget);
    // Moving the map by hand stops the following.
    await tester.drag(find.byType(TrackMap), const Offset(60, 40));
    await settle(tester);
    expect(find.byTooltip('Follow the kart'), findsOneWidget);

    await tester.tap(find.text('Lines'));
    await settle(tester);
    await shot(tester, 'compare_lines');
    await tester.tap(find.text('Speed'));
    await settle(tester);
    await shot(tester, 'compare_speed');

    // The lights: a map like the others, with a magnifier when wanted.
    await tester.tap(find.byTooltip('Style'));
    await tester.pumpAndSettle();
    await shot(tester, 'style_menu');
    await tester.tap(find.text('Lights'));
    await tester.pumpAndSettle();
    expect(find.byType(LightsLayer), findsOneWidget);
    expect(find.byType(MapTiles), findsNothing);
    expect(app.compareStyle, CompareStyle.lights);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Whole lap'));
    await settle(tester);
    await shot(tester, 'compare_lights');
    double zoom() =>
        MapCamera.of(tester.element(find.byType(LightsLayer))).zoom;
    final whole = zoom();
    final middle =
        tester.getCenter(find.byType(TrackMap)) - const Offset(0, 150);
    final one = await tester.startGesture(middle - const Offset(20, 0));
    final two = await tester.startGesture(middle + const Offset(20, 0));
    for (var i = 0; i < 5; i++) {
      await one.moveBy(const Offset(-10, 0));
      await two.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await one.up();
    await two.up();
    await settle(tester);
    expect(zoom(), greaterThan(whole + 0.5));
    await shot(tester, 'compare_lights_zoom');

    final lens = find.byWidgetPredicate(
      (w) => w is Glass && w.blur == 0,
      skipOffstage: false,
    );
    expect(lens, findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'T6'));
    await settle(tester);
    await shot(tester, 'compare_lights_corner');
    await tester.tap(find.byTooltip('Magnifier'));
    await settle(tester);
    expect(lens, findsOneWidget);
    await tester.tap(find.byTooltip('Play both karts'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.byTooltip('Pause'));
    await settle(tester);
    await shot(tester, 'compare_lens');

    // Pinching the lens makes it smaller, dragging moves it.
    final before = tester.getRect(lens);
    final a = await tester.startGesture(before.center - const Offset(80, 0));
    final b = await tester.startGesture(before.center + const Offset(80, 0));
    for (var i = 0; i < 4; i++) {
      await a.moveBy(const Offset(10, 0));
      await b.moveBy(const Offset(-10, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await settle(tester);
    final small = tester.getRect(lens);
    expect(small.width, lessThan(before.width * 0.8));
    expect(app.mapStyle.lensSize, lessThan(0.8));
    final still = zoom();
    await tester.drag(lens, const Offset(-60, 60));
    await settle(tester);
    expect(tester.getRect(lens).left, lessThan(small.left - 20));
    expect(zoom(), still);
    await shot(tester, 'compare_lens_small');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Whole lap'));
    await settle(tester);
    expect(find.text('The magnifier follows your kart'), findsOneWidget);
    await tester.tap(find.byTooltip('Play both karts'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 12));
    await tester.tap(find.byTooltip('Pause'));
    await settle(tester);
    await shot(tester, 'compare_lights_lap');
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in const [Size(320, 568), Size(852, 393)]) {
      phone(tester, size);
      await settle(tester);
    }
    await shot(tester, 'compare_lights_wide');

    await tester.tap(find.byTooltip('Style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Satellite photo'));
    await settle(tester);
    expect(find.byType(LightsLayer), findsNothing);
    expect(lens, findsNothing);
  });

  testWidgets('all laps together: replay, corners and choosing laps', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    late SessionInfo info;
    await tester.runAsync(() async => info = await app.addExampleSession());
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: SessionScreen(app, info),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('See all laps together'));
    await settle(tester);
    int karts() => find
        .descendant(
          of: find.byType(MarkerLayer),
          matching: find.byType(KartArrow),
        )
        .evaluate()
        .length;
    expect(karts(), 6);
    expect(find.textContaining('these 6 laps'), findsOneWidget);
    await tester.tap(find.byTooltip('Play all karts'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 40));
    await tester.tap(find.byTooltip('Pause'));
    await settle(tester);
    expect(find.textContaining('is last'), findsOneWidget);
    await shot(tester, 'all_laps');

    // Leaving a lap out starts over without it.
    await tester.scrollUntilVisible(
      find.byType(FilterChip).at(1),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byType(FilterChip).at(1));
    await settle(tester);
    expect(karts(), 5);
    await tester.tap(find.byType(FilterChip).at(1));
    await settle(tester);
    expect(karts(), 6);

    await tester.scrollUntilVisible(
      find.textContaining('Best on lap').first,
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.textContaining('Best on lap').first);
    await settle(tester);
    await tester.tap(find.textContaining('Best on lap').first);
    await settle(tester);
    await tester.tap(find.byTooltip('Play all karts'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    await shot(tester, 'all_laps_corner');
    await tester.pump(const Duration(seconds: 60));

    await tester.tap(find.byTooltip('Style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lights'));
    await settle(tester);
    expect(find.byType(LightsLayer), findsOneWidget);
    expect(karts(), 6);
    await tester.tap(find.byTooltip('Magnifier'));
    await settle(tester);
    await shot(tester, 'all_laps_lens');
    await tester.tap(find.byTooltip('Hide the magnifier'));
    await tester.tap(find.text('Whole lap'));
    await settle(tester);
    await tester.tap(find.byTooltip('Play all karts'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 25));
    await tester.tap(find.byTooltip('Pause'));
    await settle(tester);
    await shot(tester, 'all_laps_lights');
    expect(find.byTooltip('Play all karts'), findsOneWidget);

    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      phone(tester, size);
      await settle(tester);
    }
  });

  testWidgets('sync: off, a wrong address, and a login that ran out', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    final vault = _Vault();
    final sync = SyncController(app, app.store, vault: vault);
    app.sync = sync;
    await tester.pumpWidget(KarTommyApp(app));
    await settle(tester);
    expect(find.byTooltip('Account, optional'), findsOneWidget);
    await shot(tester, 'home_sync');
    await tester.tap(find.text('Settings'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Account and sync'), 100);
    await settle(tester);
    await tester.tap(find.text('Account and sync'));
    await settle(tester);
    expect(find.text('You do not need an account'), findsOneWidget);
    await shot(tester, 'account');
    Future<void> tap(Finder what) async {
      await tester.ensureVisible(what);
      await settle(tester);
      await tester.tap(what);
      await settle(tester);
    }

    expect(
      find.textContaining('our default server, kartommy.vladislove.win'),
      findsOneWidget,
    );
    await tap(find.text('Use another server'));
    await tester.enterText(find.byType(TextField), 'http://kart.example.com');
    await settle(tester);
    expect(find.textContaining('default server'), findsNothing);
    await tap(find.text('Sign in or create an account'));
    expect(find.textContaining('Type an address'), findsOneWidget);
    await shot(tester, 'sync_off');
    await tester.pumpWidget(const SizedBox());

    vault.value =
        '{"server":"https://kart.example.com","clientId":"c",'
        '"tokenEndpoint":"https://kart.example.com/token","access":"a",'
        '"refresh":null,"expires":"2020-01-01T00:00:00Z",'
        '"email":"kart.driver@example.com"}';
    // Reading files and starting to sync take turns with the frames.
    var loaded = false;
    sync.load().then((_) => sync.syncNow()).then((_) => loaded = true);
    for (var i = 0; i < 60 && !loaded; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(sync.needsSignIn, isTrue);
    phone(tester, const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(KarTommyApp(app));
    // Said on the home screen as well, or it might go unnoticed.
    expect(find.text('Sign in'), findsOneWidget);
    await shot(tester, 'home_sign_in');
    await tester.tap(find.text('Settings'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Account and sync'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Account and sync')),
      // Not below the bar.
      alignment: 0.5,
    );
    await settle(tester);
    await tester.tap(find.text('Account and sync'));
    await settle(tester);
    expect(find.text('Sign in again'), findsOneWidget);
    expect(find.text('kart.driver@example.com'), findsOneWidget);
    await shot(tester, 'sync_again');
    app.sync = null;
    sync.dispose();
  });

  testWidgets('signed in, the sync button is only a round cloud', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    final vault = _Vault()
      ..value =
          '{"server":"https://127.0.0.1:9","clientId":"c",'
          '"tokenEndpoint":"https://127.0.0.1:9/token","access":"a",'
          '"refresh":null,"expires":"2099-01-01T00:00:00Z",'
          '"email":"kart.driver@example.com"}';
    final sync = SyncController(app, app.store, vault: vault);
    app.sync = sync;
    await tester.runAsync(sync.load);
    await tester.pumpWidget(KarTommyApp(app));
    await tester.pump();
    final button = find.byType(SyncButton);
    Finder inside(Finder what) => find.descendant(of: button, matching: what);
    expect(find.byTooltip('Sync now'), findsOneWidget);
    expect(inside(find.byType(Text)), findsNothing);
    expect(inside(find.byIcon(Icons.cloud_done_outlined)), findsOneWidget);
    expect(tester.getSize(button), const Size.square(48));
    await shot(tester, 'home_signed_in');
    app.sync = null;
    sync.dispose();
  });

  testWidgets('a friend\'s shared session: download, look and compare', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    final vault = _Vault()
      ..value =
          '{"server":"https://127.0.0.1:9","clientId":"c",'
          '"tokenEndpoint":"https://127.0.0.1:9/token","access":"a",'
          '"refresh":null,"expires":"2099-01-01T00:00:00Z",'
          '"email":"kart.driver@example.com"}';
    final sync = SyncController(app, app.store, vault: vault);
    app.sync = sync;

    /// Laps at Batalha on a day in December.
    (SessionInfo, List<int>) drive(int day, List<Mistake> mistakes, int track) {
      final start = DateTime.utc(2026, 12, day, 15);
      final sim = RaceSimulator(
        batalha.outline,
        startUs: start.microsecondsSinceEpoch,
        laps: 4,
        mistakes: mistakes,
        noiseMetres: 0.05,
      );
      final samples = [
        for (var i = 0; i / 25 < sim.duration; i++) sim.sampleAt(i / 25),
      ];
      final layout = batalha.layouts[track];
      final info = SessionInfo(
        id: '$day',
        startedAt: start,
        deviceName: 'RaceBox Mini S',
      ).withLaps(layout, LapTimer.replay(batalha.layouts.first, samples));
      return (
        info,
        [
          for (final s in samples)
            ...RaceBoxProtocol.frame(0xFF, 0x01, encodeLiveData(s)),
        ],
      );
    }

    final (mine, myBytes) = drive(20, exampleMistakes, 0);
    final (anas, anasBytes) = drive(19, const [], 0);
    // The other way round is no comparison.
    final (reverse, _) = drive(18, const [], 1);
    await tester.runAsync(() async {
      await app.store.saveSession(mine);
      await app.store.saveData(mine.id, Stream.value(myBytes));
      await app.load();
      await sync.load();
      await sync.friends.update({
        'name': 'Vlad',
        'people': [
          {
            'id': 'a1',
            'name': 'Ana',
            'sessions': [anas.toJson(), reverse.toJson()],
          },
          {'id': 'b2', 'name': 'Bruno', 'sessions': <Object>[]},
          {'id': '../x', 'name': 'Nobody', 'sessions': <Object>[]},
        ],
      });
    });
    final ana = sync.friends.byId('a1')!;
    expect(sync.friends.people, hasLength(2));
    await tester.pumpWidget(KarTommyApp(app));
    await settle(tester);
    await tester.tap(find.byTooltip('Friends'));
    await settle(tester);
    expect(find.text('2 sessions, 2 tracks'), findsOneWidget);
    expect(find.text('Nothing shared yet'), findsOneWidget);
    await shot(tester, 'friends');

    await tester.tap(find.text('Ana'));
    await tester.pumpAndSettle();
    expect(find.text('Euroindy Batalha'), findsWidgets);
    expect(find.byIcon(Icons.download), findsOneWidget);
    await shot(tester, 'friend');
    // The test refuses every request.
    await tester.tap(find.byIcon(Icons.download));
    await settle(tester);
    expect(find.textContaining('no longer shares'), findsOneWidget);
    await tester.runAsync(
      () => sync.friends.keep(ana, anas, Stream.value(anasBytes)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('downloaded'), findsOneWidget);
    await tester.tap(find.textContaining('downloaded'));
    await settle(tester);
    expect(find.text('Best lap'), findsOneWidget);
    expect(find.text('Share with friends'), findsNothing);
    expect(find.text('You'), findsOneWidget);
    // From the session to the friend, all friends and the main page.
    for (var i = 0; i < 3; i++) {
      await tester.pageBack();
      await settle(tester);
    }

    await tester.tap(find.text('Tracks'));
    await settle(tester);
    expect(find.textContaining('1 session'), findsOneWidget);
    await shot(tester, 'tracks');
    await tester.tap(find.text('Euroindy Batalha'));
    await settle(tester);
    // The pane opens halfway, so its list has to come up first.
    Future<void> bring(Finder what) async {
      await tester.ensureVisible(what);
      await settle(tester);
    }

    expect(find.text('Kart not set'), findsOneWidget);
    await bring(find.text('Choose the kart'));
    await tester.tap(find.text('Choose the kart'));
    await settle(tester);
    expect(find.text('270 cc'), findsOneWidget);
    await shot(tester, 'kart_picker');
    await tester.tap(find.text('390 cc'));
    await settle(tester);
    expect(app.sessions.single.kart, '390 cc');
    expect(find.text('390 cc'), findsOneWidget);
    await shot(tester, 'sessions');
    await bring(find.textContaining('20/12/2026'));
    await tester.tap(find.textContaining('20/12/2026'));
    await settle(tester);
    // Another kart by name, and back.
    await tester.tap(find.text('390 cc'));
    await settle(tester);
    await tester.tap(find.text('Another kart'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '200CC');
    await tester.tap(find.text('Save'));
    await waitFor(tester, find.text('200 cc'));
    await settle(tester);
    expect(app.sessions.single.kart, '200 cc');
    await tester.tap(find.text('200 cc'));
    await settle(tester);
    await tester.tap(find.text('390 cc'));
    await settle(tester);
    expect(find.text('Weather not set'), findsOneWidget);
    await tester.tap(find.text('Wet'));
    await settle(tester);
    expect(find.text('Weather not set'), findsNothing);
    expect(app.sessions.single.weather, Weather.wet);
    expect(app.sessions.single.kart, '390 cc');
    await shot(tester, 'session_weather');
    expect(find.text('Only you can see this session.'), findsOneWidget);
    await tester.tap(find.text('Share with friends'));
    await waitFor(tester, find.textContaining('can download it'));
    await settle(tester);
    expect(app.sessions.single.shared, isTrue);
    expect(find.textContaining('can download it'), findsOneWidget);
    await shot(tester, 'share');
    // Only the one in the same direction. The list builds it once it is near.
    await scrollTo(tester, find.text('See all laps together'));
    await settle(tester);
    expect(find.text('Ana'), findsOneWidget);
    await tester.ensureVisible(find.text('Ana'));
    await tester.pump();
    await tester.tap(find.text('Ana'));
    await settle(tester);
    expect(find.byType(LapMapScreen), findsOneWidget);
    expect(find.textContaining('Ana, lap'), findsOneWidget);
    expect(find.textContaining('You, lap'), findsOneWidget);
    await tester.tap(find.byTooltip('Play both karts'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 25));
    await tester.tap(find.byTooltip('Pause'));
    await settle(tester);
    await shot(tester, 'compare_friend');

    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    phone(tester, const Size(320, 568));
    await settle(tester);
    await tester.pageBack();
    await settle(tester);
    await tester.pageBack();
    await settle(tester);
    app.sync = null;
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
  });

  testWidgets('publish a session and compare with the fastest lap', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    final vault = _Vault();
    final sync = SyncController(app, app.store, vault: vault);
    app.sync = sync;
    final track = batalha.layouts.first;
    List<int> drive(List<Mistake> mistakes) {
      final sim = RaceSimulator(
        batalha.outline,
        startUs: DateTime.utc(2026, 12, 20, 15).microsecondsSinceEpoch,
        laps: 4,
        mistakes: mistakes,
        noiseMetres: 0.05,
      );
      return [
        for (var i = 0; i / 25 < sim.duration; i++)
          ...RaceBoxProtocol.frame(
            0xFF,
            0x01,
            encodeLiveData(sim.sampleAt(i / 25)),
          ),
      ];
    }

    final mine = drive(exampleMistakes), anas = drive(const []);
    final fast = PublishedLaps.find(Uint8List.fromList(anas), track).first;
    late SessionInfo info;
    await tester.runAsync(() async {
      final laps = PublishedLaps.find(Uint8List.fromList(mine), track);
      info = SessionInfo(
        id: '20',
        startedAt: DateTime.utc(2026, 12, 20, 15),
        deviceName: 'RaceBox Mini S',
        track: track,
        kart: '390 cc',
        lapCount: laps.length,
        bestLapUs: laps.first.us,
      );
      await app.store.saveSession(info);
      await app.store.saveData(info.id, Stream.value(mine));
      await app.load();
      await sync.load();
      Map<String, Object> lap(String name, int us, int day, bool me) => {
        'person': name.toLowerCase(),
        'name': name,
        'mine': me,
        'session': 's$day',
        'from': fast.from,
        'us': us,
        'at': '2026-12-${day}T15:00:00Z',
      };
      await sync.boards.update(track.id, {
        'boards': [
          {
            'kart': '390 cc',
            'weather': 'clear',
            'laps': [
              lap('Ana', fast.us, 19, false),
              lap('Ana', fast.us + 50000, 19, false),
              lap('Vlad', laps.first.us, 20, true),
              lap('Rui', laps.first.us + 310000, 12, false),
            ],
          },
        ],
      });
      await app.store.saveBoardLap(
        'ana-s19-${fast.from}',
        Stream.value(anas.sublist(fast.from, fast.to)),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: SessionScreen(app, info),
      ),
    );
    await settle(tester);
    // Only someone who is signed in can publish.
    expect(find.text('Leaderboard'), findsNothing);
    expect(app.whyNotPublish(info), 'Choose the weather first.');
    await tester.tap(find.text('Clear'));
    await settle(tester);
    expect(app.whyNotPublish(app.sessions.single), isNull);

    // The test refuses every request, but signed in is all that this needs.
    vault.value = jsonEncode({
      'server': 'https://kart.example.com',
      'clientId': 'x',
      'tokenEndpoint': 'https://kart.example.com/token',
      'access': 'x',
      'refresh': 'x',
      'expires': '2099-01-01T00:00:00Z',
      'email': 'vlad@example.com',
    });
    await tester.runAsync(sync.load);
    await settle(tester);
    await scrollTo(tester, find.text('Leaderboard'));
    await settle(tester);
    await tester.tap(find.text('Leaderboard'));
    await settle(tester);
    expect(find.text('Who drove?'), findsOneWidget);
    await shot(tester, 'publish_ask');
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(app.sessions.single.published, isNull);
    await tester.tap(find.text('Leaderboard'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Rui');
    await tester.tap(find.text('Publish'));
    await waitUntil(tester, () => app.sessions.single.published != null);
    await settle(tester);
    expect(app.sessions.single.published!.driver, 'Rui');
    expect(find.textContaining('laps of Rui count'), findsOneWidget);
    await shot(tester, 'published');
    await tester.tap(find.text('Leaderboard'));
    await settle(tester);
    expect(app.sessions.single.published, isNull);

    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: LapBoardsScreen(app, track),
      ),
    );
    await settle(tester);
    // No connection here, so the laps are the ones from before.
    expect(find.text('Ana'), findsNWidgets(2));
    expect(find.text('Vlad (you)'), findsOneWidget);
    await shot(tester, 'fastest_laps');
    await tester.tap(find.text('390 cc'));
    await settle(tester);
    await tester.tap(find.text('270 cc'));
    await settle(tester);
    expect(find.text('Ana'), findsNothing);
    await tester.tap(find.text('270 cc'));
    await settle(tester);
    await tester.tap(find.text('390 cc'));
    await settle(tester);
    expect(find.text('Ana'), findsNWidgets(2));
    await tester.tap(find.text('Wet'));
    await settle(tester);
    expect(find.text('Ana'), findsNothing);
    await tester.tap(find.text('Clear'));
    await settle(tester);
    await tester.tap(find.text('Ana').first);
    await settle(tester);
    expect(find.byType(LapMapScreen), findsOneWidget);
    expect(find.textContaining('Ana, lap'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      phone(tester, size);
      await settle(tester);
    }
    app.sync = null;
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
  });

  testWidgets('live timing of the track: empty, a race, and no connection', (
    tester,
  ) async {
    phone(tester, const Size(393, 852));
    Future<Leaderboard> Function() answer = () async => const Leaderboard();
    app.fetchBoard = (_) => answer();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: LeaderboardScreen(app, batalha),
      ),
    );
    await settle(tester);
    expect(find.textContaining('Nobody is on the track'), findsOneWidget);

    BoardRow row(int pos, String name, int best) => BoardRow(
      id: 'run-$pos',
      position: pos,
      name: name,
      kart: '${pos + 4}',
      laps: 9,
      lastUs: best + 310000,
      bestUs: best,
    );
    answer = () async => Leaderboard(
      title: 'Heat 12',
      secondsLeft: 245,
      rows: [
        row(1, 'Driver A', 54912000),
        row(2, 'Driver B', 55458000),
        row(3, 'Driver C', 56020000),
      ],
    );
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.textContaining('Are you driving?'), findsOneWidget);
    expect(find.text('Heat 12, 4:05 left'), findsOneWidget);
    // A tap alone changes nothing.
    await tester.tap(find.text('Driver A'));
    await settle(tester);
    expect(find.text('Are you Driver A?'), findsOneWidget);
    await shot(tester, 'leaderboard_ask');
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(app.meAt(batalha), isNull);
    Future<void> choose(String name) async {
      await tester.tap(find.text(name));
      await settle(tester);
      await tester.tap(find.text('Yes, this is me'));
      await settle(tester);
    }

    await choose('Driver A');
    expect(app.boardName(batalha), 'Driver A');
    await tester.tap(find.text('Not me'));
    await settle(tester);
    expect(app.boardName(batalha), isNull);
    expect(app.meAt(batalha), isNull);
    await choose('Driver B');
    expect(find.text('This is you:'), findsOneWidget);
    expect(app.boardName(batalha), 'Driver B');
    await shot(tester, 'leaderboard');

    // The last known board stays while there is no connection.
    answer = () async => throw const SocketException('offline');
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.textContaining('No connection'), findsOneWidget);
    expect(find.text('Driver C'), findsOneWidget);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      phone(tester, size);
      await settle(tester);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('compare screen fits a small phone and a sideways one', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    late SessionInfo info;
    await tester.runAsync(() async => info = await app.addExampleSession());
    phone(tester, const Size(320, 568));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: SessionScreen(app, info),
      ),
    );
    await settle(tester);
    await scrollTo(tester, find.text('Compare laps on the track'));
    await settle(tester);
    await tester.tap(find.text('Compare laps on the track'));
    await settle(tester);
    expect(find.byType(LapMapScreen), findsOneWidget);
    phone(tester, const Size(852, 393));
    await settle(tester);
    await shot(tester, 'compare_wide');
  });

  test('moved lines on a built-in track can be reset', () async {
    await app.load();
    final original = app.tracks.first;
    await app.saveTrack(
      original.copyWithFinish(original.finish.copyWith(width: 20)),
    );
    expect(app.tracks.first.finish.width, 20);
    expect(app.ownTracks, isEmpty);
    expect(app.isAdjusted(app.tracks.first), isTrue);
    await app.deleteTrack(app.tracks.first);
    expect(app.tracks.first.finish.width, original.finish.width);
    expect(app.selectedTrack, same(original));
  });
}
