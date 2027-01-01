import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/competition/pit_plan.dart';
import 'package:kartommy/competition/plan_room.dart';
import 'package:kartommy/competition/team_event.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/keyboard.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// Making an event with a qualifying, and an endurance race from its own page.
void main() {
  setUpAll(loadFonts);
  final phones = Phones();

  testWidgets('from a new event to the race', (tester) async {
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
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    Future<void> tap(Finder finder) async {
      await waitFor(tester, finder);
      await tester.ensureVisible(finder.first);
      await settle();
      await tester.tap(finder.first);
      await settle();
    }

    Future<void> top() async {
      await tester.drag(find.byType(ListView).last, const Offset(0, 3000));
      await settle();
    }

    Future<void> shot(String name) async {
      if (!screenshots) return;
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('shots/event_$name.png'),
      );
    }

    /// Nothing may be cut off on a small phone with large letters.
    Future<void> small() async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      for (final size in const [Size(320, 568), Size(568, 320)]) {
        tester.view.physicalSize = size * 2;
        await settle();
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.view.physicalSize = upright * 2;
      await settle();
    }

    late AppController vlad, ana;
    await tester.runAsync(() async {
      await phones.begin();
      vlad = await phones.phone('vlad');
      await vlad.sync!.rename('Vlad');
      await vlad.selectTrack(batalha.layouts.first);
      ana = await phones.phone('ana', as: 'ana@example.com');
      await ana.sync!.rename('Ana');
    });
    await tester.pumpWidget(KarTommyApp(vlad));
    await tap(find.text('Sport'));
    await tap(find.text('New event'));
    await tester.enterText(find.byType(TextField), 'Batalha 3 hours');

    // A normal race can have a qualifying too, and nothing else.
    expect(find.text('Race length'), findsNothing);
    await tap(find.text('Qualifying'));
    expect(find.text('09:30 to 09:45, race at 10:00'), findsOneWidget);
    await shot('new_race');
    await tap(find.text('Length'));
    await typeOnPhone(tester, '20');
    await tap(find.text('OK'));
    await tap(find.text('Break before the race'));
    await typeOnPhone(tester, '10');
    await tap(find.text('OK'));
    expect(find.text('09:30 to 09:50, race at 10:00'), findsOneWidget);

    await tap(find.text('Endurance'));
    await tap(find.text('Race length'));
    await typeOnPhone(tester, '3:00');
    await tap(find.text('OK'));
    expect(find.text('3 h'), findsOneWidget);
    await shot('new_endurance');
    await tap(find.text('Race start'));
    await tap(find.text('Pit stops'));
    await tap(find.text('Driver changes'));
    await shot('new_automatic');
    await small();
    await tap(find.text('Create event'));
    await waitFor(tester, find.text('Team code'));
    await settle();
    final made = vlad.sync!.events.all.single;
    expect(
      made.qualifying,
      const Qualifying(ms: 20 * 60000, breakMs: 10 * 60000),
    );
    expect(
      find.text('Automatic: race start, pit stops, driver changes'),
      findsNothing,
    );
    expect(find.textContaining('Qualifying planned in'), findsOneWidget);
    // Days before the race there is nothing to start.
    expect(find.text('Start the race clock'), findsNothing);

    // The team has the plan, without anyone opening it.
    late PlanRoom other;
    await tester.runAsync(() async {
      await ana.sync!.joinEvent(made.id, made.code, shares: false);
      other = PlanRoom(ana.sync!, made.id);
    });
    await waitUntil(tester, () => other.plan.rules.raceMs == 3 * PitRules.hour);
    expect(other.plan.auto!.swaps, isTrue);
    expect(ana.sync!.events[made.id]!.qualifying, made.qualifying);
    other.change(
      (p) => p.addDriver(PlanRoom.crew(ana.sync!.events[made.id]!).last, 0),
    );
    await waitFor(tester, find.text('3 h, 2 drivers, 6 stops'));

    // The qualifying goes on.
    // Not in real time: the page may be asking the server just now.
    unawaited(
      vlad.sync!.saveEvent(
        made.id,
        name: made.name,
        kind: made.kind,
        track: made.track,
        kart: made.kart,
        at: DateTime.now().add(const Duration(minutes: 22)),
        qualifying: made.qualifying,
      ),
    );
    await settle();
    await waitFor(tester, find.text('Before the race'));
    await shot('qualifying');
    await small();

    // Ana drives first, here and in the plan.
    await tap(find.widgetWithText(ListTile, 'Ana'));
    await tap(find.text('Drives first'));
    await waitUntil(tester, () => other.plan.drivers.first.name == 'Ana');

    // The race, all from this page.
    await tap(find.text('Get ready for the race'));
    await waitUntil(tester, () => other.plan.ready);
    await waitFor(tester, find.text('Ready for the race'));
    await shot('ready');
    await small();
    await tap(find.text('Start the race clock'));
    await waitUntil(tester, () => other.plan.clock.started);
    await waitFor(tester, find.textContaining('Ana drives, box in'));
    await top();
    await shot('race');
    await small();
    await tap(find.text('Ana is in the pit'));
    await waitUntil(tester, () => other.plan.clock.inPit);
    await waitFor(tester, find.text('In the pit, Vlad next'));
    await top();
    await shot('pit');
    await tap(find.text('Vlad is out'));
    await waitUntil(tester, () => !other.plan.clock.inPit);

    // The switches are with the race too.
    await tap(find.text('Pit plan'));
    await settle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await settle();
    await tap(find.text('Driver changes'));
    await waitUntil(tester, () => !other.plan.auto!.swaps);
    await shot('switches');

    await tester.pumpWidget(const SizedBox());
    other.dispose();
    await phones.closeApps();
    await tester.pump(const Duration(minutes: 6));
  });
}
