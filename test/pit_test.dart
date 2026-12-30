import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/competition/pit_plan.dart';
import 'package:kartommy/competition/plan_room.dart';
import 'package:kartommy/competition/team_event.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/ui/pit_parts.dart';
import 'package:kartommy/ui/pit_race_view.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');
const _min = PitRules.minute;

/// The pit wall of an endurance race on several phones and the real server.
void main() {
  setUpAll(loadFonts);
  final phones = Phones();

  Future<AppController> phone(String name) async {
    final app = await phones.phone(
      name,
      as: '${name.toLowerCase()}@example.com',
    );
    await app.sync!.rename(name);
    return app;
  }

  Future<void> make(AppController app, List<AppController> team) async {
    expect(
      await app.sync!.saveEvent(
        'e1',
        name: 'Batalha 7 hours',
        kind: EventKind.endurance,
        track: batalha.layouts.first,
        kart: null,
        at: DateTime.now(),
      ),
      isNull,
    );
    final code = app.sync!.events['e1']!.code;
    for (final other in team) {
      expect(await other.sync!.joinEvent('e1', code, shares: false), isNull);
    }
    await app.sync!.refreshEvents();
  }

  /// Closing an app sooner than its last save would test something else.
  bool draftSaved(AppController app) {
    final file = File('${app.store.root.path}/events.json');
    final saved = (jsonDecode(file.readAsStringSync()) as Map)['drafts'] as Map;
    final draft = app.sync!.events.drafts['e1'];
    return draft != null &&
        jsonEncode((saved['e1'] as Map?)?['plan']) ==
            jsonEncode(draft.plan.toJson());
  }

  int now() => DateTime.now().millisecondsSinceEpoch;

  group('a team', () {
    setUp(phones.begin);
    tearDown(phones.finish);

    test('plans and races together, also when one is offline', () async {
      final vlad = await phone('Vlad'), ana = await phone('Ana');
      await make(vlad, [ana]);
      final a = PlanRoom(vlad.sync!, 'e1'), b = PlanRoom(ana.sync!, 'e1');
      expect([for (final d in a.plan.drivers) d.name], ['Vlad', 'Ana']);
      await until(
        () => a.state == RoomState.shared && b.state == RoomState.shared,
        'both',
      );

      a.change((p) => p.addDriver(const PitDriver('d9', 'Rui'), 0));
      await until(() => b.plan.drivers.length == 3, 'the driver');
      // At the same moment: both stay.
      a.change((p) => p.copyWith(team: 'Night Cats'));
      b.change((p) => p.withRules(p.rules.copyWith(stops: 5), 0));
      await until(
        () => [
          a,
          b,
        ].every((r) => r.plan.team == 'Night Cats' && r.plan.rules.stops == 5),
        'both changes',
      );

      final start = now() - 40 * _min;
      a.change((p) => p.startRace(start));
      await until(() => b.plan.clock.started, 'the start');
      // Both press at once: one stop.
      a.change((p) => p.pitIn(0, start + 20 * _min));
      b.change((p) => p.pitIn(0, start + 20 * _min + 300));
      await until(() => a.plan.clock.inPit && b.plan.clock.inPit, 'the stop');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(a.plan.clock.stops, hasLength(1));
      expect(a.plan.toJson(), b.plan.toJson());

      // Ana loses the connection, and closes the app.
      final port = phones.http.port;
      await phones.http.close(force: true);
      b.change((p) => p.pitOut(0, start + 23 * _min));
      expect(b.plan.clock.inPit, isFalse);
      await until(() => b.state == RoomState.offline, 'the loss');
      await until(() => draftSaved(ana), 'the draft');
      b.dispose();
      final again = await phones.phone('Ana');
      final c = PlanRoom(again.sync!, 'e1');
      expect(c.plan.clock.inPit, isFalse);
      await phones.startServer(port);
      await until(() => !a.plan.clock.inPit, 'what Ana did');
      expect(a.plan.clock.stops.single.to, start + 23 * _min);
      await until(() => again.sync!.events.drafts.isEmpty, 'no draft');
      expect(c.lostDraft, isFalse);

      // The list of events does not bring back an older plan.
      await vlad.sync!.refreshEvents();
      expect(vlad.sync!.events['e1']!.pit.plan!.toJson(), a.plan.toJson());

      expect(await a.setPhoto('d9', [1, 2, 3]), isNull);
      await until(() => c.photo('d9') != null, 'the picture');
      expect(c.photo('d9')!.readAsBytesSync(), [1, 2, 3]);
      a.dispose();
      c.dispose();
    });

    test('a change without a connection does not undo what the team did after '
        'it', () async {
      final vlad = await phone('Vlad'), ana = await phone('Ana');
      await make(vlad, [ana]);
      final a = PlanRoom(vlad.sync!, 'e1');
      await until(() => a.state == RoomState.shared);
      a.change((p) => p.copyWith(team: 'One'));
      await until(() => vlad.sync!.events['e1']!.pit.plan != null);
      await ana.sync!.refreshEvents();
      final port = phones.http.port;
      await phones.http.close(force: true);
      final b = PlanRoom(ana.sync!, 'e1');
      b.change((p) => p.copyWith(team: 'Two'));
      await until(() => draftSaved(ana), 'the draft');
      b.dispose();
      final again = await phones.phone('Ana');
      await phones.startServer(port);
      a.change((p) => p.startRace(now()));
      await until(() => vlad.sync!.events['e1']!.pit.plan!.clock.started);
      final c = PlanRoom(again.sync!, 'e1');
      await until(() => c.plan.clock.started);
      expect(c.lostDraft, isTrue);
      expect(c.plan.team, 'One');
      a.dispose();
      c.dispose();
    });

    test('nor when the list of events comes first', () async {
      final vlad = await phone('Vlad'), ana = await phone('Ana');
      await make(vlad, [ana]);
      final a = PlanRoom(vlad.sync!, 'e1');
      await until(() => a.state == RoomState.shared);
      a.change((p) => p.copyWith(team: 'One'));
      await until(() => vlad.sync!.events['e1']!.pit.plan != null);
      await ana.sync!.refreshEvents();
      final port = phones.http.port;
      await phones.http.close(force: true);
      final b = PlanRoom(ana.sync!, 'e1');
      b.change((p) => p.copyWith(team: 'Two'));
      await until(() => draftSaved(ana), 'the draft');
      b.dispose();
      final again = await phones.phone('Ana');
      await phones.startServer(port);
      a.change((p) => p.startRace(now()));
      await until(() => vlad.sync!.events['e1']!.pit.plan!.clock.started);
      await again.sync!.refreshEvents();
      final c = PlanRoom(again.sync!, 'e1');
      await until(() => c.plan.clock.started);
      expect(c.lostDraft, isTrue);
      expect(c.plan.team, 'One');
      a.dispose();
      c.dispose();
    });
  });

  group('on the screen', () {
    testWidgets('from the plan to the flag', (tester) async {
      const upright = Size(393, 852);
      tester.view
        ..physicalSize = upright * 2
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      addTearDown(() => tester.runAsync(phones.finish));
      TrackMap.testTiles = SavedTiles();
      addTearDown(() => TrackMap.testTiles = null);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => phones.dir.path,
      );

      Future<void> show(Finder finder) async {
        unawaited(
          Scrollable.ensureVisible(
            tester.element(finder.first),
            alignment: 0.5,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      Future<void> tap(Finder finder) async {
        await waitFor(tester, finder);
        // Not the tabs, which stay where they are.
        if (Scrollable.maybeOf(tester.element(finder.first)) != null) {
          await show(finder);
        }
        await tester.tap(finder.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }

      Future<void> shot(String name) async {
        if (!screenshots) return;
        // Pictures are read from the disk meanwhile.
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 200));
        }
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('shots/pit_$name.png'),
        );
      }

      late AppController vlad;
      late PlanRoom other;
      await tester.runAsync(() async {
        await phones.begin();
        vlad = await phone('Vlad');
        final team = [
          for (final n in ['Ana', 'Tiago', 'Rui']) await phone(n),
        ];
        await make(vlad, team);
        other = PlanRoom(team.first.sync!, 'e1');
        await until(
          () =>
              other.state == RoomState.shared && other.plan.drivers.length == 4,
          'the whole team',
        );
        const photos = String.fromEnvironment('PHOTOS');
        for (final (i, d) in other.plan.drivers.indexed) {
          final file = File('$photos/$i.jpg');
          if (photos.isNotEmpty && file.existsSync()) {
            expect(await other.setPhoto(d.id, file.readAsBytesSync()), isNull);
          }
        }
      });

      await tester.pumpWidget(KarTommyApp(vlad));
      await tap(find.text('Sport'));
      await tap(find.text('Batalha 7 hours'));
      await waitFor(tester, find.text('7 h, 4 drivers, 14 stops'));
      await tap(find.text('Pit plan'));
      await waitFor(tester, find.text(RoomState.shared.text));
      expect(find.text('The plan fits all the rules.'), findsOneWidget);
      await tap(find.text('Team name'));
      await tester.enterText(find.byType(TextField), 'Night Cats');
      await tap(find.text('OK'));
      expect(find.text('Night Cats'), findsNWidgets(2));
      if (screenshots) await waitUntil(tester, () => false);
      await tester.drag(find.byType(ListView).last, const Offset(0, 2000));
      await tester.pump(const Duration(milliseconds: 600));
      await shot('plan');
      await show(find.text('Rotation'));
      await shot('drivers');

      await tap(find.text('Add a driver without the app'));
      await tester.enterText(find.byType(TextField), 'Marta');
      await tap(find.text('OK'));
      await tap(find.text('Longest stint'));
      await tester.enterText(find.byType(TextField), 'x');
      await tap(find.text('OK'));
      expect(find.text('Type minutes, such as 28 or 28:30.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '35');
      await tap(find.text('OK'));
      expect(find.text('35 min'), findsOneWidget);
      await waitUntil(tester, () => other.plan.rules.maxStintMs == 35 * _min);
      expect(other.plan.drivers.last.name, 'Marta');

      await tap(find.byTooltip('One stop less'));
      await waitUntil(tester, () => other.plan.rules.stops == 13);
      await tap(find.widgetWithText(ActionChip, 'Undo'));
      await waitUntil(tester, () => other.plan.rules.stops == 14);
      expect(other.plan.stints, hasLength(15));

      // The second stint for the first driver, which breaks a rule.
      await show(find.text('2').first);
      await tap(find.text('2'));
      await tap(find.text('Change driver'));
      await tap(find.widgetWithText(ListTile, 'Vlad').last);
      await waitFor(tester, find.text('Same driver again'));
      await shot('warning');
      await tap(find.widgetWithText(ActionChip, 'Undo'));
      expect(find.text('Same driver again'), findsNothing);
      await show(find.text('Drive time per driver'));
      await shot('stints');

      // The race.
      await tap(find.text('Race'));
      expect(find.text('Ready to start'), findsOneWidget);
      await shot('ready');
      await tap(find.text('Start the race clock'));
      await waitUntil(tester, () => other.plan.clock.started);
      expect(find.text('On track, stint 1'), findsOneWidget);
      // It began a while ago.
      final start = now() - 58 * _min - 20000;
      other.change((p) => p.setStart(start, now()));
      await waitFor(tester, find.text('Box now'));
      await tap(find.text('Add a forgotten stop'));
      await tester.enterText(
        find.byType(TextField),
        formatWall(
          DateTime.fromMillisecondsSinceEpoch(start + 27 * _min),
          seconds: true,
        ),
      );
      await tap(find.text('OK'));
      // Three minutes later is suggested.
      await tap(find.text('OK'));
      await waitUntil(tester, () => other.plan.clock.stops.length == 1);
      await waitFor(tester, find.text('On track, stint 2'));
      await show(find.byType(PitBoard));
      await tester.pump(const Duration(milliseconds: 600));
      await shot('race');
      await show(find.text('Add a forgotten stop'));
      await shot('log');
      await tap(find.text('Ana is in the pit'));
      await waitUntil(tester, () => other.plan.clock.inPit);
      expect(find.text('Goes out next'), findsOneWidget);
      await show(find.byType(PitBoard));
      await shot('in_pit');
      // Rui goes out instead.
      await tap(find.text('Goes out next'));
      await tap(find.widgetWithText(ListTile, 'Rui').last);
      await tap(find.text('Rui is out'));
      await waitUntil(tester, () => !other.plan.clock.inPit);
      expect(find.text('too short'), findsOneWidget);
      await tap(find.text('Undo last'));
      await waitUntil(tester, () => other.plan.clock.inPit);
      await tap(find.text('Pause clock'));
      await waitUntil(tester, () => other.plan.clock.paused);
      await tap(find.text('Resume clock'));
      await waitUntil(tester, () => !other.plan.clock.paused);

      tester.view.physicalSize = const Size(852, 393) * 2;
      await tester.pump(const Duration(milliseconds: 600));
      await shot('wide');
      // Small phones with large letters.
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in const [Size(320, 568), Size(568, 320)]) {
        tester.view.physicalSize = size * 2;
        for (final page in ['Plan', 'Race']) {
          await tester.pump(const Duration(milliseconds: 600));
          await tap(find.text(page));
        }
      }
      tester.view.physicalSize = upright * 2;
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pump(const Duration(milliseconds: 600));

      // The end.
      other.change((p) => p.setStart(now() - 8 * PitRules.hour, now()));
      await waitFor(tester, find.text('The race is over'));
      await tap(find.text('Reset'));
      await tap(find.widgetWithText(FilledButton, 'Reset'));
      await waitUntil(tester, () => !other.plan.clock.started);
      expect(find.text('Ready to start'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      other.dispose();
      await phones.closeApps();
      await tester.pump(const Duration(minutes: 6));
    });
  });

  // Compares with the web version: node writes what that one plans.
  const web = String.fromEnvironment('WEB_PLANS');
  test('plans like the web version', () {
    for (final j in jsonDecode(File(web).readAsStringSync()) as List) {
      final rules = PitRules(
        raceMs: ((j['T'] as num) * _min).round(),
        maxStintMs: ((j['M'] as num) * _min).round(),
        pitMs: ((j['P'] as num) * _min).round(),
        stops: j['stops'] as int,
        minStops: j['minStops'] as int,
        rotation: switch (j['mode']) {
          'fast' => Rotation.fewest,
          'equal' => Rotation.equal,
          _ => Rotation.stops,
        },
      );
      final plan = PitPlan(
        rules: rules,
        drivers: [
          for (var i = 0; i < (j['n'] as int); i++) PitDriver('d$i', 'D$i'),
        ],
        stints: const [],
      ).replanned(0);
      final want = j['stints'] as List;
      expect(plan.stints, hasLength(want.length), reason: '$j');
      for (final (i, s) in want.indexed) {
        expect(plan.stints[i].driver, 'd${s['d']}');
        expect(
          plan.stints[i].ms / _min,
          closeTo(s['len'] as num, 0.02),
          reason: '$j at $i',
        );
      }
    }
  }, skip: web.isEmpty);
}
