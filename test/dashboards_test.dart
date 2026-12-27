import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/live_style.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/ui/dashboard_preview.dart';
import 'package:kartommy/ui/settings_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

void main() {
  late Directory dir;
  late AppController app;

  setUpAll(loadFonts);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kartommy_dashboards');
    app = AppController(Store(dir));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> shot(WidgetTester tester, String name) async {
    if (!screenshots) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/$name.png'),
    );
  }

  test('a double tap goes through those that are on, in order', () {
    const standard = Dashboards();
    expect(standard.on, LiveStyle.values);
    final mine = standard
        .move(4, 0)
        .turn(LiveStyle.numbers, on: false)
        .turn(LiveStyle.lights, on: false);
    expect(mine.on, [LiveStyle.colour, LiveStyle.map, LiveStyle.white]);
    expect(mine.after(LiveStyle.colour), LiveStyle.map);
    expect(mine.after(LiveStyle.white), LiveStyle.colour);
    // Chosen in the menu, although it is off.
    expect(mine.after(LiveStyle.lights), LiveStyle.colour);
    expect(
      mine.turn(LiveStyle.lights, on: true).on,
      contains(LiveStyle.lights),
    );

    var one = mine;
    for (final style in LiveStyle.values) {
      one = one.turn(style, on: false);
    }
    expect(one.on, hasLength(1));
    expect(one.after(one.on.single), one.on.single);
  });

  test('the choice is saved, and nonsense in the file is ignored', () async {
    await app.setDashboards(
      app.dashboards.move(0, 3).turn(LiveStyle.map, on: false),
    );
    // It was on the screen last.
    expect(app.liveStyle, LiveStyle.numbers);
    final again = AppController(Store(dir));
    await again.load();
    expect(again.dashboards.all, app.dashboards.all);
    expect(again.dashboards.on, app.dashboards.on);
    expect(again.liveStyle, LiveStyle.numbers);

    final names = [for (final s in LiveStyle.values) s.name];
    for (final (json, order, on) in [
      (null, LiveStyle.values, LiveStyle.values),
      ({'order': 3, 'off': names}, LiveStyle.values, LiveStyle.values),
      (
        {
          'order': ['white', 'disco', 7, 'white'],
          'off': ['map'],
        },
        [
          LiveStyle.white,
          LiveStyle.map,
          LiveStyle.numbers,
          LiveStyle.lights,
          LiveStyle.colour,
        ],
        [
          LiveStyle.white,
          LiveStyle.numbers,
          LiveStyle.lights,
          LiveStyle.colour,
        ],
      ),
    ]) {
      final read = Dashboards.fromJson(json);
      expect(read.all, order);
      expect(read.on, on);
    }
  });

  testWidgets('choose and order them, with previews at every size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(393, 900) * 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: SettingsScreen(app),
      ),
    );
    await tester.tap(find.text('Dashboards'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(DashboardPreview), findsNWidgets(5));
    // The drive in the pictures is ahead of its best lap.
    expect(find.text('Ahead'), findsOneWidget);
    expect(find.text('Lap 3'), findsNWidgets(5));
    await shot(tester, 'dashboards');

    // The last one goes to the top.
    final handle = find.byIcon(Icons.drag_handle);
    final drag = await tester.startGesture(tester.getCenter(handle.last));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 20; i++) {
      await drag.moveBy(const Offset(0, -35));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(app.dashboards.all.first, LiveStyle.colour);

    await tester.tap(find.byType(Switch).at(2));
    await tester.pump();
    await tester.tap(find.byType(Switch).at(3));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(app.dashboards.on, [
      LiveStyle.colour,
      LiveStyle.map,
      LiveStyle.white,
    ]);
    expect(find.text('Off'), findsNWidgets(2));
    await shot(tester, 'dashboards_chosen');
    for (final i in [0, 1]) {
      await tester.tap(find.byType(Switch).at(i));
      await tester.pump();
    }
    // The last one that is on cannot be switched off.
    expect(tester.widget<Switch>(find.byType(Switch).at(4)).onChanged, isNull);
    expect(app.liveStyle, LiveStyle.white);

    for (final upright in [false, true]) {
      // Not waited for: the taps before it save in the test's own time.
      unawaited(app.setLiveUpright(upright));
      for (final (name, size, scale) in const [
        ('', Size(393, 852), 1.0),
        ('_small', Size(320, 568), 1.3),
        ('_wide', Size(852, 393), 1.0),
      ]) {
        tester.view.physicalSize = size * 2;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        await shot(tester, 'dashboards_${upright ? 'up' : 'side'}$name');
      }
    }
    // The last save is done.
    var saved = false;
    unawaited(app.setLiveUpright(false).then((_) => saved = true));
    await waitUntil(tester, () => saved);
    expect(saved, isTrue);
  });
}
