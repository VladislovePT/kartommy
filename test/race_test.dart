import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/competition/race_watch.dart';
import 'package:kartommy/competition/team_event.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/device/kart_device.dart';
import 'package:kartommy/leaderboard/leaderboard.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/ui/race_screen.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:kartommy/ui/watch_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

BoardRow row(int position, String name, int bestUs) => BoardRow(
  id: 'run-$name',
  position: position,
  name: name,
  kart: '${position + 4}',
  laps: 9,
  lastUs: bestUs + 310000,
  bestUs: bestUs,
);

/// A normal race: several phones stream at once and one watches.
void main() {
  setUpAll(loadFonts);

  group('the same moment for everyone', () {
    test('is the one that the slowest connection has', () {
      expect(RaceWatch.commonOffset([]), isNull);
      expect(RaceWatch.commonOffset([5000000]), 5000000);
      expect(RaceWatch.commonOffset([5000000, 4200000, 5100000]), 4200000);
    });

    test('does not wait for someone who is far behind or ahead', () {
      expect(
        RaceWatch.commonOffset([5000000, 4200000, 5100000, -30000000]),
        4200000,
      );
      expect(
        RaceWatch.commonOffset([5000000, 4200000, 5100000, 90000000]),
        4200000,
      );
    });
  });

  group('the order', () {
    TeamEvent event(Map<String, BoardLink?> links) => TeamEvent(
      id: 'e',
      code: 'K7RT4M',
      name: 'Race',
      track: batalha.layouts.first,
      at: DateTime(2027),
      captain: 'ana',
      members: [
        for (final MapEntry(:key, :value) in links.entries)
          TeamMember(id: key, name: key, board: value),
      ],
    );

    test('follows the leaderboard, for those who are linked to it', () {
      final board = Leaderboard(
        rows: [
          row(1, 'TIAGO', 55000000),
          row(2, 'STRANGER', 55100000),
          row(3, 'Kart 12', 55200000),
          row(4, 'ana', 55300000),
        ],
      );
      final entries = raceEntries(
        event({
          'ana': null,
          'kart': const BoardLink('Kart 12', 'run-Kart 12'),
          // Someone else has this kart in this heat.
          'before': const BoardLink('Kart 12', 'run-earlier'),
          'tiago': const BoardLink('Tiago', 'run-earlier'),
        }),
        const [],
        board,
      );
      // Ana has the same name, but nobody said that it is her.
      expect(
        [for (final e in entries) (e.member!.id, e.position)],
        [('tiago', 1), ('kart', 3)],
      );
    });

    test('a link without a row does not find one without an id', () {
      expect(
        const BoardLink(
          'Ana',
          '',
        ).find([const BoardRow(id: '', name: 'Somebody')]),
        isNull,
      );
    });
  });

  group('on the screen', () {
    final phones = Phones();
    setUp(phones.begin);
    tearDown(phones.finish);

    testWidgets('three stream and one is only on the leaderboard', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 2;
      const upright = Size(393, 852);
      tester.view.physicalSize = upright * 2;
      addTearDown(tester.view.reset);
      TrackMap.testTiles = SavedTiles();
      addTearDown(() => TrackMap.testTiles = null);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => phones.dir.path,
      );
      Future<void> shot(String name) async {
        if (!screenshots) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 600)),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('shots/race_$name.png'),
        );
      }

      Future<void> tap(Finder finder) async {
        await waitFor(tester, finder);
        await tester.ensureVisible(finder.first);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(finder.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }

      late AppController vlad, ana, tiago, rui;
      await tester.runAsync(() async {
        Future<AppController> phone(String name) async {
          final app = await phones.phone(
            name,
            as: '${name.toLowerCase()}@example.com',
          );
          await app.sync!.rename(name);
          return app;
        }

        vlad = await phone('Vlad');
        ana = await phone('Ana');
        tiago = await phone('Tiago');
        rui = await phone('Rui');
        await rui.selectTrack(batalha.layouts.first);
        await rui.selectKart(batalha.karts.last);
        // Confirmed at an earlier visit.
        await ana.setBoardName(batalha, 'ANA S.');
      });
      // A normal race unless somebody says otherwise.
      await tester.pumpWidget(KarTommyApp(rui));
      await tap(find.text('Sport'));
      await tap(find.text('New event'));
      await tester.enterText(find.byType(TextField), 'Sunday race');
      await tester.pump();
      await shot('new');
      await tap(find.widgetWithText(FilledButton, 'Create event'));
      await waitFor(tester, find.text('Team code'));
      final id = rui.sync!.events.all.single.id;
      expect(rui.sync!.events[id]!.kind, EventKind.race);
      await tester.pumpWidget(const SizedBox());

      final karts = <SimulatedDevice>[];
      await tester.runAsync(() async {
        final code = rui.sync!.events[id]!.code;
        for (final app in [ana, tiago, vlad]) {
          expect(await app.sync!.joinEvent(id, code, shares: false), isNull);
        }
        await ana.sync!.refreshEvents();
        expect(ana.sync!.events[id]!.me!.board!.name, 'ANA S.');
        // One behind the other on the track.
        for (final app in [ana, tiago, vlad]) {
          final kart = SimulatedDevice();
          karts.add(kart);
          await app.connect(kart);
          await until(() => app.ready, 'the kart');
          await app.startSession(event: app.sync!.events[id]);
          await Future<void>.delayed(const Duration(milliseconds: 1700));
        }
        // Rui opens the app again.
        rui = await phones.phone('Rui');
      });

      rui.fetchBoard = (_) async => Leaderboard(
        title: 'Heat 12',
        secondsLeft: 245,
        rows: [
          row(1, 'ANA S.', 54912000),
          row(2, 'DRIVER B', 55218000),
          row(3, 'TIAGO M', 55458000),
          row(4, 'KART 8', 55702000),
          row(5, 'RUI', 56020000),
        ],
      );

      await tester.pumpWidget(KarTommyApp(rui));
      await tap(find.text('Sport'));
      await waitFor(tester, find.text('Vlad is driving'));
      expect(find.text('Ana is driving'), findsOneWidget);
      expect(find.text('Watch live'), findsNothing);
      await shot('tab');
      await tap(find.text('Watch the race'));
      expect(find.byType(RaceScreen), findsOneWidget);
      await waitUntil(
        tester,
        () => find.byType(KartArrow).evaluate().length == 3,
      );
      expect(find.byType(KartArrow), findsNWidgets(3));
      await waitFor(tester, find.text('Euroindy: Heat 12, 4:05 left'));
      // Ana linked herself long ago, the others are not guessed.
      await waitFor(tester, find.text('1  Ana'));
      expect(find.textContaining(RegExp(r'^\d  ')), findsOneWidget);

      // Rui says who Tiago is, and who Rui is, without a RaceBox.
      await tap(find.text('Link names to show positions'));
      await waitFor(tester, find.text('ANA S.'));
      await tap(find.text('Tiago'));
      expect(find.text('Similar name, kart 7'), findsOneWidget);
      // Taken by Ana.
      expect(find.widgetWithText(BottomSheet, 'ANA S.'), findsNothing);
      await shot('link');
      await tap(find.text('TIAGO M'));
      expect(find.text('Is Tiago TIAGO M?'), findsOneWidget);
      await tap(find.text('Yes, link'));
      await waitFor(tester, find.text('P3'));
      final you = find.widgetWithText(ListTile, 'You');
      // Not while the server still takes the other link.
      await waitUntil(tester, () => tester.widget<ListTile>(you).onTap != null);
      await tap(you);
      await tap(find.text('RUI'));
      await tap(find.text('Yes, link'));
      await waitFor(tester, find.text('P5'));
      expect(rui.boardName(batalha), 'RUI');
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await waitFor(tester, find.text('3  Tiago'));
      expect(find.text('You'), findsOneWidget);
      if (screenshots) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 12)),
        );
        await waitUntil(tester, () => false);
      }
      await shot('watch');
      tester.view.physicalSize = const Size(852, 393) * 2;
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await shot('watch_wide');
      tester.view.physicalSize = upright * 2;
      await tester.pump(const Duration(milliseconds: 200));

      // Without Vlad on the map, and back again.
      await tap(find.byTooltip('Hide Vlad from the map'));
      expect(find.byType(KartArrow), findsNWidgets(2));
      expect(find.text('Hidden'), findsOneWidget);
      await tap(find.byTooltip('Show Vlad on the map'));
      await waitUntil(
        tester,
        () => find.byType(KartArrow).evaluate().length == 3,
      );

      // One driver in full, and back.
      await tap(find.text('Tiago'));
      await waitFor(tester, find.byType(WatchScreen));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(RaceScreen), findsOneWidget);

      // Small phones with large letters.
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in const [Size(320, 568), Size(568, 320)]) {
        tester.view.physicalSize = size * 2;
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
      }
      tester.view.physicalSize = upright * 2;
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pump(const Duration(milliseconds: 200));

      unawaited(vlad.stopSession());
      await waitFor(tester, find.text('Stopped driving'));
      expect(find.byType(KartArrow), findsNWidgets(2));

      await tester.pumpWidget(const SizedBox());
      for (final app in [ana, tiago, vlad]) {
        unawaited(app.disconnect());
      }
      await waitUntil(
        tester,
        () => [ana, tiago, vlad].every((a) => a.device == null),
      );
      await phones.closeApps();
      await tester.pump(const Duration(minutes: 6));
    });
  });
}
