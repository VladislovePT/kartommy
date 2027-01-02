import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/competition/pit_plan.dart';
import 'package:kartommy/competition/pit_watch.dart';
import 'package:kartommy/competition/plan_room.dart';
import 'package:kartommy/competition/team_event.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/session_type.dart';
import 'package:kartommy/core/simulated_drive.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/ui/live_screen.dart';
import 'package:kartommy/ui/message_banner.dart';
import 'package:kartommy/ui/message_view.dart';
import 'package:kartommy/ui/pit_dashboard.dart';
import 'package:kartommy/ui/track_builder_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_device.dart';
import 'support/fonts.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// Pit stops that the phone in the kart notices, up to the plan of the team.
void main() {
  setUpAll(loadFonts);
  final phones = Phones();

  late AppController vlad, ana;
  late FakeDevice kart;
  late PlanRoom wall;
  late SimulatedDrive drive;
  late int startMs;

  /// The kart stops on the grid at the end of a lap.
  var onGrid = true, forStart = false;

  /// The kart comes into the pit, every third lap.
  var mayStop = false;
  var at = 0;

  Sample send() {
    final s = drive.sampleAt(at++ / 25);
    kart.send([s]);
    return s;
  }

  /// Drives on until [done], as fast as the computer can.
  void go(bool Function() done, String what) {
    for (var i = 0; !done(); i++) {
      if (i > 25 * 400) fail('Drove too long for $what');
      send();
    }
  }

  void goFor(double seconds) {
    for (var i = 0; i < seconds * 25; i++) {
      send();
    }
  }

  Future<void> begin({
    Duration stand = const Duration(seconds: 40),
    bool grid = false,
  }) async {
    await phones.begin();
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
    await vlad.sync!.saveEvent(
      'e1',
      name: 'Batalha 7 hours',
      kind: EventKind.endurance,
      track: batalha.layouts.first,
      kart: null,
      at: DateTime.now(),
      qualifying: grid ? const Qualifying() : null,
    );
    final code = vlad.sync!.events['e1']!.code;
    expect(await ana.sync!.joinEvent('e1', code, shares: false), isNull);
    await vlad.sync!.refreshEvents();
    await vlad.sync!.syncNow();
    wall = PlanRoom(ana.sync!, 'e1');
    await until(
      () => wall.state == RoomState.shared && wall.plan.drivers.length == 2,
      'the team',
    );
    await vlad.setDetectPits(true);
    kart = FakeDevice();
    await vlad.connect(kart);
    at = 0;
    startMs = DateTime.now().millisecondsSinceEpoch;
    drive = SimulatedDrive(
      RaceSimulator(
        batalha.outline,
        startUs: startMs * 1000,
        mistakes: exampleMistakes,
      ),
      pitStop: () => grid && !mayStop ? null : stand,
      gridStop: () =>
          (grid || forStart) && onGrid ? const Duration(seconds: 8) : null,
    );
    wall.change(
      (p) => p.withRules(p.rules.copyWith(pitMs: 60000), 0).startRace(startMs),
    );
    await until(
      () => vlad.sync!.events['e1']!.pit.rev >= 0 && !wall.plan.clock.inPit,
    );
    await vlad.startSession(event: vlad.sync!.events['e1']);
    await until(() => vlad.pit!.race != null, 'the running race');
  }

  /// Before the race, with the kart on its way to the grid.
  Future<void> beforeRace(Automation auto, {String first = 'Vlad'}) async {
    await begin(grid: true);
    wall.change((p) {
      final reset = p.resetRace().copyWith(auto: auto);
      return reset.moveDriver(
        p.drivers.firstWhere((d) => d.name == first).id,
        0,
        0,
      );
    });
    await until(
      () =>
          !vlad.pit!.room!.plan.clock.started &&
          vlad.pit!.room!.plan.auto?.start == auto.start,
      'the plan',
    );
  }

  List<Span> stops() => wall.plan.clock.stops;

  group('in the race', () {
    setUp(begin);
    tearDown(() async {
      wall.dispose();
      await vlad.stopSession();
      await phones.finish();
    });

    test(
      'a stop goes into the plan, and the laps to the next driver',
      () async {
        final pit = vlad.pit!;
        go(() => pit.notice == PitNotice.entered, 'the pit');
        expect(pit.atPit, isTrue);
        final since = pit.since;
        expect(since, lessThan(pit.now));
        await until(() => stops().length == 1, 'the team to see it');
        expect(stops().single, (from: since, to: null));
        // Not asked while it can still be undone.
        expect(pit.asking, isNull);
        await until(() => pit.notice == null, 'the end of the notice');
        expect(pit.asking!.name, 'Ana');
        pit.accept(pit.asking!);
        expect(pit.asking, isNull);
        await until(() => vlad.liveDriver?.name == 'Ana', 'the change');
        expect(vlad.pit, same(pit));
        // Quicker than the phone can save.
        final [me, other] = pit.room!.plan.drivers;
        pit
          ..accept(me)
          ..accept(other)
          ..accept(me)
          ..accept(other);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(vlad.liveDriver?.name, 'Ana');
        pit
          ..accept(other)
          ..accept(me);
        await until(() => vlad.liveDriver == null, 'the user again');

        go(() => pit.notice == PitNotice.left, 'the way out');
        expect(pit.atPit, isFalse);
        await until(() => stops().single.to != null, 'the exit');
        expect(stops().single.to! - since, pit.lastMs);
        expect(pit.lastMs, inInclusiveRange(60000, 75000));
        expect(wall.plan.at(pit.now).index, 1);

        // A lap and a half later nothing else happened, until the next stop.
        goFor(60);
        expect(stops(), hasLength(1));
        go(() => pit.notice == PitNotice.entered, 'the second stop');
        await until(() => stops().length == 2, 'the second one');
      },
    );

    test('undo takes it back for everyone', () async {
      final pit = vlad.pit!;
      go(() => pit.atPit, 'the pit');
      await until(() => stops().length == 1);
      pit.undo();
      expect(pit.atPit, isFalse);
      await until(() => stops().isEmpty, 'the undo');
      // It stays that way for the rest of this visit.
      goFor(50);
      expect(pit.atPit, isFalse);

      // The team can too, long after the driver could.
      go(() => pit.atPit, 'the next stop');
      await until(() => stops().length == 1);
      await until(() => pit.notice == null);
      wall.change((p) => p.undoLast(1, inPit: true));
      await until(() => !pit.atPit, 'the undo of the team');
    });

    test('an undone exit goes on as the same stop', () async {
      final pit = vlad.pit!;
      go(() => pit.atPit, 'the pit');
      final since = pit.since;
      go(() => pit.notice == PitNotice.left, 'the way out');
      // Nobody answered, so it is who the plan says.
      await until(() => vlad.liveDriver?.name == 'Ana', 'the change');
      pit.undo();
      expect(pit.atPit, isTrue);
      expect(pit.since, since);
      await until(
        () => stops().length == 1 && stops().single.to == null,
        'the stop to be open',
      );
      pit.wentOut();
      expect(pit.atPit, isFalse);
      await until(() => stops().single.to != null, 'the end');
    });

    test('someone at the pit wall presses first', () async {
      final pit = vlad.pit!;
      goFor(20);
      final pressed = pit.now;
      wall.change((p) => p.pitIn(0, pressed));
      await until(() => vlad.pit!.race!.inPit, 'the button');
      // Still on the track, so the driver keeps the dashboard.
      expect(pit.atPit, isFalse);
      go(() => pit.atPit, 'the pit');
      expect(pit.notice, isNull);
      go(() => pit.notice == PitNotice.left, 'the way out');
      await until(() => stops().single.to != null, 'the exit');
      expect(stops().single.from, pressed);
    });
  });

  group('by itself', () {
    setUp(() {
      onGrid = true;
      mayStop = false;
    });
    tearDown(() async {
      wall.dispose();
      await vlad.stopSession();
      await phones.finish();
    });

    test('the clock starts on the grid, and every stop changes the '
        'driver', () async {
      await beforeRace(
        const Automation(start: true, stops: true, swaps: true),
        first: 'Ana',
      );
      final pit = vlad.pit!;
      final qualifying = vlad.live!.info.id;
      // Two laps of qualifying go to whoever is on the phone.
      onGrid = false;
      go(() => vlad.live!.info.lapCount == 1, 'the qualifying');
      expect(vlad.live!.info.qualifying, isTrue);
      expect(pit.stage, RaceStage.before);
      // Leaving the grid means nothing while nobody is ready for the race.
      onGrid = true;
      go(() => vlad.latest.value!.speed < 0.5, 'the grid');
      expect(pit.waitsForStart, isFalse);
      goFor(40);
      expect(wall.plan.clock.started, isFalse);
      go(() => vlad.latest.value!.speed < 0.5, 'the grid again');
      goFor(6);
      expect(pit.still, isTrue);
      pit.getReady();
      expect(pit.waitsForStart, isTrue);
      await until(() => vlad.live!.info.id != qualifying, 'the race session');
      await until(() => vlad.liveDriver?.name == 'Ana', 'the first driver');
      expect(vlad.live!.info.type, SessionType.stint);
      await until(
        () => vlad.sessions.any((s) => s.id == qualifying),
        'the save',
      );
      expect(
        vlad.sessions.firstWhere((s) => s.id == qualifying).qualifying,
        isTrue,
      );
      final standing = pit.now;
      onGrid = false;
      go(() => pit.notice == PitNotice.started, 'the start');
      await until(() => wall.plan.clock.started, 'the clock');
      expect(wall.plan.clock.start! - standing, inInclusiveRange(0, 4000));
      // The first lap is in the new session.
      go(() => vlad.live!.info.lapCount == 1, 'the first lap');
      expect(vlad.liveDriver?.name, 'Ana');

      mayStop = true;
      go(() => pit.notice == PitNotice.entered, 'the pit');
      await until(() => pit.notice == null, 'the end of the notice');
      expect(pit.asking, isNull);
      await until(() => vlad.liveDriver == null, 'the next driver');
      // The team changes its mind while the kart stands there.
      final anas = wall.plan.drivers.first.id;
      wall.change((p) => p.setDriver(1, anas));
      await until(() => vlad.liveDriver?.name == 'Ana', 'the other one');
      // And there was no stop at all.
      wall.change((p) => p.setDriver(1, p.drivers.last.id));
      await until(() => vlad.liveDriver == null, 'the first choice');
      wall.change((p) => p.undoLast(1, inPit: true));
      await until(() => vlad.liveDriver?.name == 'Ana', 'the same driver');
      expect(stops(), isEmpty);
    });

    test('a formation lap, and an undone start', () async {
      await beforeRace(const Automation(start: true));
      final pit = vlad.pit!;
      wall.change((p) => p.copyWith(ready: true));
      await until(() => pit.waitsForStart, 'the team');
      go(() => pit.notice == PitNotice.started, 'the formation lap');
      await until(() => wall.plan.clock.started, 'the clock');
      final first = wall.plan.clock.start!;
      go(() => vlad.latest.value!.speed < 0.5, 'the grid again');
      goFor(6);
      onGrid = false;
      go(() => pit.room!.plan.clock.start != first, 'the real start');
      await until(() => wall.plan.clock.start != first, 'the real start');
      expect(wall.plan.clock.start! - first, inInclusiveRange(40000, 120000));
      pit.undo();
      await until(() => wall.plan.clock.start == first, 'the undo');
    });

    test('not when the team wants to press the buttons', () async {
      await beforeRace(const Automation());
      final pit = vlad.pit!;
      expect(pit.waitsForStart, isFalse);
      goFor(150);
      expect(pit.notice, isNull);
      onGrid = false;
      // Nor after the driver is ready, and then changes their mind.
      pit.getReady();
      expect(pit.stage, RaceStage.ready);
      expect(pit.waitsForStart, isFalse);
      pit.getReady(on: false);
      expect(pit.stage, RaceStage.before);
      pit.startNow();
      expect(pit.race, isNotNull);
      pit.undo();
      expect(pit.stage, RaceStage.before);
      // Until the team has all of that.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final pressed = pit.now;
      wall.change((p) => p.startRace(pressed));
      await until(() => pit.race != null, 'the button');
      go(() => pit.atPit || pit.now - pressed > 200000, 'a few laps');
      expect(pit.atPit, isFalse);
      // The stop shows when the team says so, and the next driver goes out.
      final came = pit.now;
      wall.change((p) => p.pitIn(0, came));
      await until(() => pit.race!.inPit, 'the stop');
      final out = pit.now + 1000;
      goFor(2);
      wall.change((p) => p.pitOut(0, out));
      await until(() => vlad.liveDriver?.name == 'Ana', 'the next driver');
    });
  });

  test('in a normal race the driver sets the qualifying apart', () async {
    await begin();
    await vlad.stopSession();
    await vlad.sync!.saveEvent(
      'e2',
      name: 'Sprint',
      kind: EventKind.race,
      track: batalha.layouts.first,
      kart: null,
      at: DateTime.now(),
      qualifying: const Qualifying(),
    );
    TeamEvent event() => vlad.sync!.events['e2']!;
    await vlad.startSession(event: event());
    final pit = vlad.pit!, first = vlad.live!.info.id;
    expect(pit.stage, RaceStage.before);
    go(() => vlad.live!.info.lapCount == 2, 'the qualifying');
    pit.getReady();
    expect(pit.stage, isNull);
    expect(pit.notice, PitNotice.started);
    await until(() => vlad.live!.info.id != first, 'the race');
    go(() => vlad.live!.info.lapCount == 1, 'the race');
    await vlad.stopSession();
    await vlad.sync!.syncNow();
    await until(() => event().results.length == 2, 'the results');
    expect(event().results.map((r) => r.qualifying), [true, false]);
    // Another drive in this event is the race too.
    await vlad.startSession(event: event());
    expect(vlad.live!.info.type, SessionType.sprint);
    await vlad.stopSession();
    // Corrected by hand, which the event follows.
    final race = vlad.sessions.firstWhere(
      (s) => s.event == 'e2' && s.raced && s.lapCount > 0,
    );
    await vlad.setType(race, SessionType.qualifying);
    await vlad.sync!.syncNow();
    await until(
      () => event().results.every((r) => r.qualifying),
      'the correction',
    );
    wall.dispose();
    await phones.finish();
  });

  test('without an event it only shows the stop', () async {
    await begin();
    await vlad.stopSession();
    expect(vlad.pit, isNull);
    await vlad.setDetectPits(false);
    await vlad.startSession();
    expect(vlad.pit, isNull);
    await vlad.stopSession();
    await vlad.setDetectPits(true);
    await vlad.selectTrack(batalha.layouts.last);
    await vlad.startSession();
    final pit = vlad.pit!;
    expect(pit.room, isNull);
    go(() => pit.atPit, 'the pit');
    expect(pit.asking, isNull);
    go(() => !pit.atPit, 'the way out');
    expect(stops(), isEmpty);
    await vlad.stopSession();
    wall.dispose();
    await phones.finish();
  });

  testWidgets('what the driver sees', (tester) async {
    tester.view.devicePixelRatio = 2;
    void size(double w, double h) => tester.view.physicalSize = Size(w, h) * 2;
    size(852, 393);
    addTearDown(tester.view.reset);
    addTearDown(() => tester.runAsync(phones.finish));
    TrackMap.testTiles = SavedTiles();
    addTearDown(() => TrackMap.testTiles = null);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => phones.dir.path,
    );
    Future<void> step() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    Future<void> shot(String name) async {
      if (!screenshots) return;
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('shots/detect_$name.png'),
      );
    }

    /// Nothing may be cut off, whichever way up and on a small phone.
    Future<void> sizes(String name) async {
      for (final (w, h) in const [
        (320.0, 568.0),
        (568.0, 320.0),
        (393.0, 852.0),
      ]) {
        size(w, h);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await shot('${name}_upright');
      size(852, 393);
      await tester.pump(const Duration(milliseconds: 50));
      await shot(name);
    }

    await tester.runAsync(begin);
    final pit = vlad.pit!;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: LiveScreen(vlad),
      ),
    );
    await step();
    // The kart leaves the grid.
    wall.change(
      (p) => p.resetRace().copyWith(auto: const Automation(start: true)),
    );
    onGrid = true;
    forStart = true;
    await waitUntil(tester, () => pit.stage == RaceStage.before);
    await tester.runAsync(() async {
      goFor(30);
      go(() => (vlad.latest.value?.speed ?? 9) < 0.5, 'the grid');
    });
    await tester.runAsync(() async => goFor(4));
    await tester.pump();
    await sizes('before');
    await tester.tap(find.text('Get ready'));
    await waitUntil(tester, () => pit.waitsForStart);
    await tester.pump();
    expect(find.text('Start now'), findsOneWidget);
    await sizes('ready');
    await tester.runAsync(
      () async => go(() => pit.notice == PitNotice.started, 'the start'),
    );
    onGrid = false;
    await tester.pump();
    expect(find.text('Race started'), findsOneWidget);
    await sizes('started');
    await waitUntil(tester, () => pit.notice == null);
    wall.change((p) => p.copyWith(auto: const Automation(stops: true)));
    await waitUntil(tester, () => pit.auto.stops);
    await tester.runAsync(() async => go(() => pit.atPit, 'the pit'));
    await tester.pump();
    expect(find.text('PIT'), findsOneWidget);
    // A message of the team waits.
    vlad.sender.inbox.receive([
      {'id': 'm', 'title': 'Hi', 'text': '', 'urgent': true, 'ageMs': 0},
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('HI'), findsNothing);
    await sizes('entered');
    // Anywhere on the right.
    await tester.tapAt(const Offset(820, 30));
    await tester.pump();
    await tester.pump();
    expect(find.text('HI'), findsOneWidget);
    await tester.tapAt(const Offset(500, 200));
    await tester.pump();
    expect(find.text('HI'), findsOneWidget);
    await tester.tap(find.text('DISMISS'));
    await tester.pump();
    expect(find.byType(MessageView), findsNothing);
    expect(find.byType(PitDashboard), findsNothing);

    await tester.runAsync(() async {
      goFor(60);
      go(() => pit.atPit, 'the next stop');
      goFor(12);
    });
    await waitUntil(tester, () => pit.notice == null);
    await tester.pump();
    expect(find.byType(MessageView), findsNothing);
    expect(find.byType(PitDashboard), findsOneWidget);
    expect(find.widgetWithText(MessageBanner, 'Ana'), findsOneWidget);
    await sizes('pit');

    // Vlad goes out again.
    await tester.tap(find.text('Deny'));
    await step();
    await tester.tap(find.widgetWithText(ListTile, 'Vlad'));
    await step();
    expect(find.byType(MessageBanner), findsNothing);
    expect(pit.race!.next!.driver, wall.plan.drivers.first.id);
    await tester.pump(const Duration(milliseconds: 300));
    await shot('accepted');
    // And changes their mind, twice.
    for (final name in ['Ana', 'Vlad']) {
      await tester.tap(find.byTooltip('Choose the driver'));
      await step();
      if (name == 'Ana') await shot('driver_menu');
      await tester.tap(find.text(name).last);
      await step();
      expect(
        pit.race!.next!.driver,
        wall.plan.drivers.firstWhere((d) => d.name == name).id,
      );
      expect(find.byType(MessageBanner), findsNothing);
    }

    await tester.runAsync(
      () async => go(() => pit.notice == PitNotice.left, 'the way out'),
    );
    await step();
    expect(find.byType(PitDashboard), findsNothing);
    expect(find.textContaining('Pit time 1:0'), findsOneWidget);
    await sizes('out');
    await waitUntil(tester, () => pit.notice == null);
    await tester.pump();
    expect(find.byType(MessageBanner), findsNothing);

    // The zone can be corrected, and stays so.
    size(393, 852);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: TrackBuilderScreen.ofVenue(vlad, batalha),
      ),
    );
    await step();
    if (screenshots) await waitUntil(tester, () => false);
    await tester.tap(find.text('Pit'));
    await step();
    await shot('zone');
    final before = vlad.pitZone(batalha.layouts.first)!.corners;
    await tester.tap(find.text('Add a corner'));
    await step();
    await tester.tap(find.text('At the RaceBox'));
    await step();
    await tester.tap(find.text('Save'));
    await step();
    final after = vlad.pitZone(batalha.layouts.last)!.corners;
    expect(after, hasLength(before.length + 1));
    final kartAt = vlad.latest.value!;
    expect(after[1], (kartAt.latitude, kartAt.longitude));
    final tracks = File('${vlad.store.root.path}/tracks.json');
    await waitUntil(tester, tracks.existsSync);
    final again = AppController(vlad.store);
    unawaited(again.load());
    await waitUntil(tester, () => again.detectPits);
    expect(again.pitZone(batalha.layouts.first)!.corners, after);
    expect(again.isEdited(batalha), isTrue);
    useOwnVenues(const []);

    await tester.pumpWidget(const SizedBox());
    unawaited(vlad.stopSession());
    await waitUntil(tester, () => vlad.live == null);
    unawaited(vlad.disconnect());
    await waitUntil(tester, () => vlad.device == null);
    wall.dispose();
    await phones.closeApps();
    await tester.pump(const Duration(minutes: 6));
  });
}
