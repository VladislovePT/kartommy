import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/outline.dart';
import 'package:kartommy/core/pit_zone.dart';
import 'package:kartommy/core/track_draft.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/backup.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/ui/session_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

Venue built({String id = '77', String name = 'Évora'}) =>
    (TrackDraft(id: id, finish: leiria.layouts.first.finish)
          ..name = name
          ..place = 'Évora, Portugal'
          ..outline = leiria.outline)
        .venue!;

void main() {
  tearDown(() {
    useOwnVenues(const []);
    useDownloadedVenues(const []);
  });

  group('saved', () {
    late Directory dir;
    late AppController app;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('kartommy_builder');
      app = AppController(Store(Directory('${dir.path}/a')));
      await app.load();
    });
    tearDown(() => dir.delete(recursive: true));

    test('a built track is there after a restart, and goes', () async {
      await app.saveVenue(built());
      expect(app.selectedTrack!.name, 'Évora');
      expect(venues.last.name, 'Évora');
      expect(officialVenues, hasLength(4));

      app = AppController(Store(Directory('${dir.path}/a')));
      useOwnVenues(const []);
      await app.load();
      expect(app.selectedTrack!.id, '77');
      expect(
        venues.last.outline.length,
        venueOf(app.selectedTrack!)!.outline.length,
      );

      // Lines moved from a session stay part of it.
      final track = app.selectedTrack!;
      await app.saveTrack(
        track.copyWithFinish(track.finish.copyWith(width: 25)),
      );
      expect(venues.last.layouts.single.finish.width, 25);
      expect(app.ownTracks, isEmpty);
      await app.resetVenue(venues.last);
      expect(venues, officialVenues);
      expect(app.selectedTrack, isNull);
    });

    test(
      'an own version of a supported track takes in older changes',
      () async {
        final first = batalha.layouts.first;
        await app.saveTrack(
          first.copyWithFinish(first.finish.copyWith(width: 20)),
        );
        final zone = PitZone.box(39.664, -8.8495, 40);
        await app.setPitZone(first, zone);
        expect(app.isEdited(batalha), isTrue);
        final draft = TrackDraft.ofVenue(
          batalha,
          layouts: app.layoutsOf(batalha),
          pit: app.pitZone(first),
        )..description = 'Mine';
        await app.saveVenue(draft.venue!);
        expect(venues.first.description, 'Mine');
        expect(venues.first.layouts.first.finish.width, 20);
        expect(venues.first.layouts.last.finish.width, 14);
        expect(venues, hasLength(4));
        expect(app.pitZone(first)!.corners, zone.corners);
        expect(app.ownPitZone(first), isFalse);
        await app.resetVenue(venues.first);
        expect(venues.first, same(batalha));
        expect(app.isEdited(batalha), isFalse);
        expect(app.selectedTrack, same(first));
      },
    );

    test('a file with everything brings it back', () async {
      await app.saveVenue(built());
      final file = await app.exportSessions(Directory('${dir.path}/out'));
      useOwnVenues(const []);
      final next = AppController(Store(Directory('${dir.path}/b')));
      await next.load();
      expect(venues, officialVenues);
      await next.restore(await Backup.read(file));
      expect(venues.last.name, 'Évora');
      expect(venues.last.place, 'Évora, Portugal');
    });
  });

  test('a built track syncs to the other phone, also when it goes', () async {
    final phones = Phones();
    await phones.begin();
    addTearDown(phones.finish);
    final a = await phones.phone('a');
    await a.saveVenue(built());
    await a.sync!.syncNow();
    useOwnVenues(const []);
    final b = await phones.phone('b');
    expect(venues.last.name, 'Évora');
    expect(b.tracks.last.id, '77');
    await b.resetVenue(venues.last);
    await b.sync!.syncNow();
    expect(b.sync!.problem, isNull);
    await a.sync!.syncNow();
    expect(a.sync!.problem, isNull);
    expect(a.syncKeys, isNot(contains('track/77')));
  });

  group('on the screen', () {
    late Directory dir;
    late AppController app;
    setUpAll(loadFonts);
    setUp(() {
      dir = Directory.systemTemp.createTempSync('kartommy_builder');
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

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(WidgetTester tester, String name) async {
      if (!screenshots) return;
      await settle(tester);
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('shots/$name.png'),
      );
    }

    MapController map(WidgetTester tester) =>
        tester.widget<TrackMap>(find.byType(TrackMap)).controller!;

    Future<void> press(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.pump();
      await tester.tap(find.text(text).last);
      await tester.pump(const Duration(milliseconds: 400));
    }

    /// Puts the crosshair [side] metres to the right of the outline.
    void aim(WidgetTester tester, int i, [double side = 0]) {
      final (lat, lon) = batalha.outline[i];
      final (a, o) = fromSide(lat, lon, headingOn(batalha.outline, i), side);
      map(tester).move(LatLng(a, o), 18);
    }

    testWidgets('from a drive to a whole track', (tester) async {
      phone(tester, const Size(393, 852));
      late SessionInfo info;
      await tester.runAsync(() async {
        await app.load();
        final example = await app.addExampleSession();
        // As if the app did not know this place.
        info = await app.retime(
          example,
          null,
          await app.store.loadSamples(example.id),
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: karTommyTheme(),
          home: SessionScreen(app, info),
        ),
      );
      await waitFor(tester, find.text('Make a track from this drive'));
      await press(tester, 'Make a track from this drive');
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'My Batalha');
      aim(tester, 0);
      await press(tester, 'Place here');
      await press(tester, 'Outline');
      await press(tester, 'Take it from this drive');
      expect(find.textContaining('About '), findsOneWidget);
      await shot(tester, 'builder_outline');
      aim(tester, 40, 5);
      await press(tester, 'Pull the outline here');
      expect(find.text('Undo'), findsOneWidget);
      await press(tester, 'Undo');
      await press(tester, 'Corners');
      await press(tester, 'Find the corners');
      expect(find.widgetWithText(ChoiceChip, 'T9'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      aim(tester, 100);
      await press(tester, 'Add one here');
      expect(find.widgetWithText(ChoiceChip, 'T10'), findsOneWidget);
      map(tester).move(const LatLng(39.6640, -8.8492), 17.3);
      await shot(tester, 'builder_corners');
      await press(tester, 'Pit');
      map(tester).move(const LatLng(39.66415, -8.8499), 19);
      await press(tester, 'Draw the zone here');
      await press(tester, 'Add a corner');
      await shot(tester, 'builder_pit');
      await press(tester, 'Details');
      await tester.enterText(
        find.widgetWithText(TextField, 'Town and country'),
        'Batalha, Portugal',
      );
      await press(tester, 'Lines');
      await press(tester, 'Karts also drive the other way round');
      await press(tester, 'Save');
      await waitUntil(tester, () => venues.length == 5);
      await settle(tester);
      final venue = venues.last;
      expect(venue.name, 'My Batalha');
      expect(venue.corners, hasLength(10));
      expect(venue.pit!.corners, hasLength(5));
      expect(venue.layouts, hasLength(2));
      await waitUntil(tester, () => app.sessions.single.lapCount > 0);
      expect(app.sessions.single.lapCount, 6);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('change a supported track by hand and go back', (tester) async {
      phone(tester, const Size(393, 852));
      await tester.runAsync(app.load);
      await tester.pumpWidget(KarTommyApp(app));
      await tester.tap(find.text('Tracks'));
      await settle(tester);
      await tester.tap(find.text('Euroindy Batalha'));
      await settle(tester);
      Future<void> menu(String item) async {
        await tester.tap(find.byTooltip('Show menu'));
        await settle(tester);
        await tester.tap(find.text(item));
        await settle(tester);
      }

      await menu('Edit the track');
      await press(tester, 'Outline');
      await press(tester, 'Draw it again by hand');
      for (var i = 0; i < batalha.outline.length; i += 8) {
        aim(tester, i);
        await press(tester, 'Add a point here');
      }
      await shot(tester, 'builder_drawing');
      await press(tester, 'Close the loop');
      // Nothing is lost by accident.
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.text('Keep editing'));
      await settle(tester);
      await press(tester, 'Save');
      await waitFor(tester, find.textContaining('You changed this track'));
      await settle(tester);
      expect(isOwnVenue(venues.first), isTrue);
      await shot(tester, 'builder_changed');
      expect(find.textContaining('You changed this track'), findsOneWidget);
      expect(find.text('Clockwise'), findsWidgets);
      await menu('Back to the official version');
      await tester.tap(find.text('Reset'));
      await waitUntil(tester, () => identical(venues.first, batalha));
      await settle(tester);
      expect(find.textContaining('You changed this track'), findsNothing);

      await menu('Add another layout');
      await press(tester, 'An empty map');
      await settle(tester);
      expect(find.text('New layout'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('Use this track'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('another layout goes in the track, as a copy or empty', (
      tester,
    ) async {
      phone(tester, const Size(393, 852));
      await tester.runAsync(app.load);
      await tester.pumpWidget(KarTommyApp(app));
      await tester.tap(find.text('Tracks'));
      await settle(tester);
      await tester.tap(find.text('Euroindy Batalha'));
      await settle(tester);
      Future<void> menu(String item) async {
        await tester.tap(find.byTooltip('Show menu'));
        await settle(tester);
        await tester.tap(find.text(item));
        await settle(tester);
      }

      await menu('Add another layout');
      await shot(tester, 'layout_from');
      await press(tester, 'A copy of Main layout');
      await settle(tester);
      expect(find.text('New layout'), findsOneWidget);
      await press(tester, 'Save');
      expect(find.text('Give the layout a name first.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Short');
      await press(tester, 'Save');
      await waitFor(tester, find.widgetWithText(ChoiceChip, 'Short'));
      await settle(tester);
      final made = venues.last;
      expect(made.name, 'Euroindy Batalha, Short');
      expect(made.layoutOf, 'batalha');
      expect(made.corners, hasLength(batalha.corners.length));
      expect(made.outline.length, closeTo(batalha.outline.length, 2));
      expect(made.layouts.map((t) => t.id), isNot(contains('batalha')));
      expect(made.layouts, hasLength(2));
      expect(made.pit!.corners, batalha.pit!.corners);
      expect(app.selectedTrack!.id, made.id);
      expect(isOwnVenue(venues.first), isFalse);
      // The page shows the new layout, with the name of the track.
      ChoiceChip chip(String name) =>
          tester.widget(find.widgetWithText(ChoiceChip, name));
      expect(chip('Short').selected, isTrue);
      expect(find.text('Euroindy Batalha'), findsOneWidget);
      expect(find.text('Sync with live timing'), findsOneWidget);
      await shot(tester, 'layouts');

      await menu('Edit the layout');
      expect(find.widgetWithText(TextField, 'Short'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Shorter');
      await press(tester, 'Save');
      await waitFor(tester, find.widgetWithText(ChoiceChip, 'Shorter'));
      await settle(tester);

      await menu('Add another layout');
      await press(tester, 'An empty map');
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Long');
      await press(tester, 'Save');
      expect(
        find.text('Draw the outline of this layout first.'),
        findsOneWidget,
      );
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.text('Leave'));
      await settle(tester);

      // One entry in the list.
      await tester.pageBack();
      await settle(tester);
      expect(find.textContaining('2 layouts'), findsOneWidget);
      expect(find.textContaining('Shorter'), findsNothing);
      await shot(tester, 'layouts_list');
      await tester.tap(find.text('Euroindy Batalha'));
      await settle(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Shorter'));
      await settle(tester);
      await menu('Delete this layout');
      await tester.tap(find.text('Delete').last);
      await waitUntil(tester, () => venues.length == 4);
      await settle(tester);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Use this track'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('every part fits a small phone with large text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.runAsync(app.load);
      for (final size in const [Size(320, 568), Size(568, 320)]) {
        phone(tester, size);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(KarTommyApp(app));
        await tester.tap(find.text('Tracks'));
        await settle(tester);
        await tester.tap(find.text('Euroindy Batalha'));
        await settle(tester);
        await tester.tap(find.byTooltip('Show menu'));
        await settle(tester);
        await tester.tap(find.text('Edit the track'));
        await settle(tester);
        for (final part in ['Outline', 'Corners', 'Pit', 'Details', 'Lines']) {
          await press(tester, part);
          expect(tester.takeException(), isNull, reason: '$part $size');
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    });
  });
}

(double, double) fromSide(double lat, double lon, double heading, double m) =>
    PitZone.box(lat, lon, heading, length: 0, width: 2 * m).corners[1];
