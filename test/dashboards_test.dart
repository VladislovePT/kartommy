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

  test('a double tap goes through the picked ones, in order', () {
    const standard = Dashboards();
    expect(standard.others, isEmpty);
    final mine = standard
        .move(4, 0)
        .remove(LiveStyle.numbers)
        .remove(LiveStyle.lights);
    expect(mine.picked, [LiveStyle.colour, LiveStyle.map, LiveStyle.white]);
    expect(mine.others, [LiveStyle.numbers, LiveStyle.lights]);
    expect(mine.after(LiveStyle.colour), LiveStyle.map);
    expect(mine.after(LiveStyle.white), LiveStyle.colour);
    expect(mine.after(LiveStyle.lights), LiveStyle.colour);
    expect(mine.add(LiveStyle.lights).picked.last, LiveStyle.lights);
    expect(mine.add(LiveStyle.map).picked, mine.picked);

    var one = mine;
    for (final style in LiveStyle.values) {
      one = one.remove(style);
    }
    expect(one.picked, hasLength(1));
    expect(one.after(one.picked.single), one.picked.single);
  });

  test('the choice is saved, and nonsense in the file is ignored', () async {
    await app.setDashboards(app.dashboards.move(0, 3).remove(LiveStyle.map));
    // The map was on the screen last.
    expect(app.liveStyle, LiveStyle.numbers);
    final again = AppController(Store(dir));
    await again.load();
    expect(again.dashboards.picked, app.dashboards.picked);
    expect(again.liveStyle, LiveStyle.numbers);

    await app.store.saveSettings({
      'liveStyle': 'map',
      'dashboards': ['white', 'disco', 7, 'white', 'lights'],
    });
    await again.load();
    expect(again.dashboards.picked, [LiveStyle.white, LiveStyle.lights]);
    expect(again.liveStyle, LiveStyle.white);
    for (final json in [
      null,
      3,
      <String>[],
      {'order': 1},
    ]) {
      expect(Dashboards.fromJson(json).picked, const Dashboards().picked);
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
    expect(app.dashboards.picked.first, LiveStyle.colour);

    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.text('Add dashboard'), findsNothing);
    for (final name in ['Big numbers', 'Dash lights']) {
      await tester.tap(find.byTooltip('Remove $name'));
      await settle();
    }
    expect(app.dashboards.picked, [
      LiveStyle.colour,
      LiveStyle.map,
      LiveStyle.white,
    ]);
    await shot(tester, 'dashboards');

    await tester.tap(find.text('Add dashboard'));
    await settle();
    expect(find.byType(DashboardPreview), findsNWidgets(2));
    await tester.tap(find.text('Dash lights'));
    await settle();
    expect(app.dashboards.picked.last, LiveStyle.lights);
    await shot(tester, 'dashboards_gallery');
    // A second tap takes it out again.
    await tester.tap(find.text('Dash lights'));
    await settle();
    expect(app.dashboards.picked, hasLength(3));
    await tester.tap(find.byTooltip('Back'));
    await settle();

    for (final name in ['Full colour, for daytime', 'Track close up']) {
      await tester.tap(find.byTooltip('Remove $name'));
      await settle();
    }
    // The last one cannot be removed.
    await tester.tap(find.byTooltip('Remove White, for daytime'));
    await settle();
    expect(app.dashboards.picked, [LiveStyle.white]);
    expect(app.liveStyle, LiveStyle.white);

    Future<void> everySize(String page) async {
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
          await shot(tester, '${page}_${upright ? 'up' : 'side'}$name');
        }
      }
    }

    await everySize('dashboards');
    tester.view.physicalSize = const Size(393, 852) * 2;
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await settle();
    await tester.tap(find.text('Add dashboard'));
    await settle();
    await everySize('gallery');
    // The last save is done.
    var saved = false;
    unawaited(app.setLiveUpright(false).then((_) => saved = true));
    await waitUntil(tester, () => saved);
    expect(saved, isTrue);
  });
}
