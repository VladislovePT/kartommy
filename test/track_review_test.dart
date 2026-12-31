import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/outline.dart';
import 'package:kartommy/core/pit_zone.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/track_draft.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/sync/track_review.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');
const ana = 'ana@example.com';

/// Ana's new track, a while north of Leiria.
Venue built({String name = 'Évora', String place = 'Évora, Portugal'}) {
  (double, double) up((double, double) p) => (p.$1 + 0.5, p.$2);
  final finish = leiria.layouts.first.finish;
  final (lat, lon) = up((finish.latitude, finish.longitude));
  return (TrackDraft(
          id: '77',
          finish: Gate(
            latitude: lat,
            longitude: lon,
            heading: finish.heading,
            width: finish.width,
          ),
        )
        ..name = name
        ..place = place
        ..outline = [for (final p in leiria.outline) up(p)])
      .venue!;
}

/// Batalha with its start line [metres] further on and its outline pulled.
Venue changed(double metres) {
  final draft = TrackDraft.ofVenue(batalha);
  final f = draft.finish!;
  final (lat, lon) = fromSide(f.latitude, f.longitude, f.heading - 90, metres);
  draft.finish = Gate(
    latitude: lat,
    longitude: lon,
    heading: f.heading,
    width: f.width,
  );
  final (a, o) = batalha.outline[100];
  draft.outline = pulled(
    draft.outline,
    fromSide(a, o, headingOn(batalha.outline, 100), 12),
  )!;
  return draft.venue!;
}

void main() {
  final phones = Phones();
  late Directory folder;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('kartommy_review');
    phones.tracks = folder;
    await File('server/tracks/batalha.json')
        .copy('${folder.path}/batalha.json');
  });
  tearDown(() async {
    useOwnVenues(const []);
    useDownloadedVenues(const []);
    await folder.delete(recursive: true);
  });

  /// The tracks that are known belong to the app that was opened last.
  Future<AppController> open(String name, {String? as}) async {
    await phones.closeApps();
    useOwnVenues(const []);
    useDownloadedVenues(const []);
    final app = await phones.phone(name, as: as);
    await app.sync!.syncNow();
    expect(app.sync!.problem, isNull);
    return app;
  }

  group('with a server', () {
    setUp(phones.begin);
    tearDown(phones.finish);

    test('a new track is sent in, approved and official for all', () async {
      var app = await open('ana', as: ana);
      await app.saveVenue(built());
      final (whole, _) = app.wholeVersion(venues.last);
      expect(await app.sync!.sendTrack(whole!, 'My home track'), isNull);
      expect(app.sync!.review.admin, isFalse);
      expect(app.sync!.review.of('77')!.state, SentState.waiting);

      app = await open('vlad');
      final review = app.sync!.review;
      expect(review.admin, isTrue);
      final s = review.waiting.single;
      expect((s.by, s.note, s.now), ('ana', 'My home track', null));
      expect(await app.sync!.approveTrack(s), isNull);
      expect(review.waiting, isEmpty);
      await app.sync!.syncNow();
      expect(await app.sync!.approveTrack(s), 'It changed just now.');
      expect(app.supported.offers.map((o) => o.id), contains('77'));

      app = await open('ana');
      expect(venues.last.name, 'Évora');
      expect(isOwnVenue(venues.last), isFalse);
      expect(officialVenues.last.id, '77');
      expect(app.selectedTrack!.id, '77');
      expect(app.syncKeys, isNot(contains('track/77')));
      expect(app.sync!.review.of('77')!.state, SentState.approved);
      await app.sync!.takeBackTrack('77');
      expect(app.sync!.review.mine, isEmpty);
      // Also on a phone where it was only their own track.
      app = await open('ana2', as: ana);
      expect(app.supported.offers.map((o) => o.id), contains('77'));

      // It stays off once Ana takes it off.
      app = await open('ana');
      await app.removeDownload(venues.last);
      await app.sync!.syncNow();
      expect(venues.map((v) => v.id), isNot(contains('77')));
    });

    test('a layout that is approved stays in its track', () async {
      // Also one from before layouts said which track they belong to.
      for (final (id, old) in const [('88', false), ('89', true)]) {
        var app = await open('ana', as: ana);
        final draft = TrackDraft.copyOf(batalha, id)..name = 'Short $id';
        final json = draft.venue!.toJson();
        if (old) {
          json
            ..remove('layoutOf')
            ..['name'] = 'Short $id';
        }
        await app.saveVenue(Venue.fromJson(json));
        expect(await app.sync!.sendTrack(venues.last, ''), isNull);
        app = await open('vlad');
        final s = app.sync!.review.waiting.single;
        expect((s.main, s.now), (old ? null : 'Euroindy Batalha', null));
        expect(await app.sync!.approveTrack(s), isNull);
        await app.sync!.syncNow();
        // It comes to everyone who has the track.
        expect(officialVenues.last.id, id);
        expect(allLayouts(batalha).map(layoutName).last, 'Short $id');
        expect(AppController.boardVenue(venues.last.layouts.first), batalha);
        expect(mainVenues, hasLength(4));
      }
      await open('ana');
      expect(allLayouts(batalha).map(layoutName), [
        'Main layout',
        'Short 88',
        'Short 89',
      ]);
      expect(officialVenues, hasLength(6));
    });

    test('changes made after sending it in are kept', () async {
      var app = await open('ana', as: ana);
      await app.saveVenue(changed(3));
      expect(
        await app.sync!.sendTrack(app.wholeVersion(venues.first).$1!, ''),
        isNull,
      );
      await app.saveVenue(changed(5));
      app = await open('vlad');
      final s = app.sync!.review.waiting.single;
      expect(s.now!.name, batalha.name);
      final lines = changesBetween(s.now!, s.venue);
      expect(lines.first, 'Start/finish line moved 3.0 m');
      expect(lines[1], startsWith('Outline moved up to '));
      expect(lines, hasLength(lessThan(5)));
      expect(changesBetween(batalha, batalha), isEmpty);
      final better = TrackDraft.ofVenue(s.venue)..description = 'Corrected';
      expect(await app.sync!.approveTrack(s, corrected: better.venue), isNull);
      await app.sync!.syncNow();
      expect(venues.first.description, 'Corrected');
      expect(venues.first.version, 2);
      // The server keeps its link to the live timing.
      expect(venues.first.timing!.address, batalha.timing!.address);

      app = await open('ana');
      expect(isOwnVenue(venues.first), isTrue);
      expect(officialVenues.first.version, 2);
      await app.resetVenue(venues.first);
      expect(venues.first.description, 'Corrected');

      app = await open('vlad');
      expect(await app.sync!.trackBefore(venues.first), isNull);
      expect(venues.first.version, 3);
      expect(venues.first.description, batalha.description);
      expect(await app.sync!.takeOffTrack(venues.first), isNull);
      expect(app.supported.offers, isEmpty);
      expect(await app.sync!.takeOffTrack(venues.first), isNotNull);
    });

    test('the user hears why a track is refused or sent back', () async {
      var app = await open('ana', as: ana);
      await app.saveVenue(built(place: ''));
      expect(app.wholeVersion(venues.last).$2, contains('town'));
      expect(
        await app.sync!.sendTrack(built(place: ''), ''),
        'The place is missing.',
      );
      expect(await app.sync!.takeOffTrack(batalha), isNotNull);
      expect(await app.sync!.sendTrack(built(), ''), isNull);
      app = await open('vlad');
      final s = app.sync!.review.waiting.single;
      expect(await app.sync!.returnTrack(s, 'No corners'), isNull);
      app = await open('ana');
      expect(app.sync!.review.of('77')!.reason, 'No corners');
      expect(isOwnVenue(venues.last), isTrue);
    });
  });

  group('on the screen', () {
    setUpAll(loadFonts);
    setUp(() {
      TrackMap.testTiles = SavedTiles();
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => folder.path,
          );
    });
    tearDown(() => TrackMap.testTiles = null);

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

    Future<void> press(WidgetTester tester, String text) async {
      // Further down a list, it does not exist yet.
      for (var i = 0; i < 20 && find.text(text).evaluate().isEmpty; i++) {
        final size = tester.view.physicalSize / tester.view.devicePixelRatio;
        await tester.dragFrom(
          Offset(size.width * 0.8, size.height * 0.8),
          const Offset(0, -200),
        );
        await settle(tester);
      }
      // In the middle, because the bar at the top covers the list.
      await Scrollable.ensureVisible(
        tester.element(find.text(text).last),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(find.text(text).last);
      await settle(tester);
    }

    /// Starts the app on another phone.
    Future<AppController> start(
      WidgetTester tester,
      String name, {
      String? as,
      Future<void> Function(AppController)? first,
    }) async {
      await tester.pumpWidget(const SizedBox());
      late AppController app;
      await tester.runAsync(() async {
        app = await open(name, as: as);
        await first?.call(app);
      });
      await tester.pumpWidget(KarTommyApp(app, key: UniqueKey()));
      await tester.tap(find.text('Tracks'));
      await settle(tester);
      return app;
    }

    for (final (size, scale) in const [
      (Size(393, 852), 1.0),
      (Size(320, 568), 1.3),
      (Size(740, 360), 1.0),
    ]) {
      testWidgets('from one phone to the other at $size', (tester) async {
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = size * 2;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final main = size.height == 852;
        await tester.runAsync(phones.begin);

        await start(
          tester,
          'ana',
          as: ana,
          first: (app) => app.saveVenue(changed(3)),
        );
        await press(tester, 'Euroindy Batalha');
        await tester.tap(find.byTooltip('Show menu'));
        await settle(tester);
        await press(tester, 'Send in for review');
        await tester.enterText(
          find.byType(TextField),
          'They painted a new start line.',
        );
        await settle(tester);
        if (main) await shot(tester, 'review_send');
        await press(tester, 'Send in');
        await waitFor(tester, find.textContaining('It waits for a review'));
        expect(find.textContaining('It waits for a review'), findsOneWidget);

        await start(tester, 'vlad');
        await press(tester, 'Review tracks (1)');
        if (main) await shot(tester, 'review_list');
        await press(tester, 'Euroindy Batalha');
        expect(find.textContaining('They painted'), findsOneWidget);
        expect(
          find.textContaining('Start/finish line moved 3.0 m'),
          findsOneWidget,
        );
        if (main) await shot(tester, 'review_track');
        await press(tester, 'Correct it');
        await press(tester, 'Details');
        await tester.enterText(
          find.widgetWithText(TextField, 'Town and country'),
          'Batalha, Portugal',
        );
        await press(tester, 'Save');
        await press(tester, 'Approve with your corrections');
        await press(tester, 'Approve');
        await waitFor(tester, find.text("Nothing is waiting for you."));
        await settle(tester);
        await waitUntil(tester, () => officialVenues.first.version == 2);
        expect(officialVenues.first.place, 'Batalha, Portugal');

        await start(tester, 'ana');
        expect(find.text('Euroindy Batalha was approved'), findsOneWidget);
        if (main) await shot(tester, 'review_approved');
        await tester.tap(find.byTooltip('Close').first);
        await waitUntil(
          tester,
          () => find.textContaining('was approved').evaluate().isEmpty,
        );
        expect(find.textContaining('was approved'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
        await tester.runAsync(phones.finish);
      });
    }
  });
}

/// The place [m] metres to the right.
(double, double) fromSide(double lat, double lon, double heading, double m) =>
    PitZone.box(lat, lon, heading, length: 0, width: 2 * m).corners[1];
