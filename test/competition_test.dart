import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/competition/team_event.dart';
import 'package:kartommy/core/analysis.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/device/kart_device.dart';
import 'package:kartommy/live/lap_against.dart';
import 'package:kartommy/live/live_point.dart';
import 'package:kartommy/live/live_sender.dart';
import 'package:kartommy/live/live_watcher.dart';
import 'package:kartommy/live/team_message.dart';
import 'package:kartommy/live_session.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/ui/code_boxes.dart';
import 'package:kartommy/ui/live_screen.dart';
import 'package:kartommy/ui/message_view.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:kartommy/ui/watch_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_device.dart';
import 'support/fonts.dart';
import 'support/kart_simulator.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// A team on several phones, through the login, the gate and the real server.
void main() {
  setUpAll(loadFonts);

  test('a code is found in a whole message', () {
    expect(CodeFormatter.clean('k7r t4m', 6), 'K7RT4M');
    expect(CodeFormatter.clean('K7RT4M99', 6), 'K7RT4M');
    expect(
      CodeFormatter.clean(
        'Join my team for BATALHA 3 hours in KarTommy.\nTeam code: K7RT4M',
        6,
      ),
      'K7RT4M',
    );
  });

  test('without a choice the fastest real lap counts', () {
    TeamMember member(String id, int? us, {bool simulated = false}) =>
        TeamMember(
          id: id,
          name: id,
          lap: us == null
              ? null
              : SharedLap(us, DateTime(2026), 1, simulated: simulated),
        );
    TeamEvent event(String? beat) => TeamEvent(
      id: 'e',
      code: 'K7RT4M',
      name: 'Race',
      track: KartSimulator.track,
      at: DateTime(2027),
      captain: 'a',
      beatId: beat,
      members: [
        member('a', 60),
        member('b', 58),
        member('c', 50, simulated: true),
        member('d', null),
      ],
    );
    expect(event(null).beat!.id, 'b');
    expect(event('a').beat!.id, 'a');
    // No longer shared.
    expect(event('d').beat!.id, 'b');
  });

  group('against a lap', () {
    final sim = KartSimulator(startUs: 1766000000000000);
    // Lap 2 takes 46.9 s, lap 3 46.1 s.
    final samples = [for (var i = 0; i < 25 * 160; i++) sim.sampleAt(i / 25)];
    final laps = LapTimer.replay(KartSimulator.track, samples).laps;
    final points = [for (final s in samples) LivePoint.of(s, null)];
    LapAgainst against() => LapAgainst(
      LapTrace.build(samples, laps[2], KartSimulator.track.finish)!,
      KartSimulator.track,
    );

    test('the gap grows over the lap, and the last lap is compared', () {
      final a = against();
      final (start, end) = (laps[1].startUs, laps[1].endUs);
      a.update(points, laps.sublist(0, 2), start, end);
      final half = points.firstWhere((p) => p.timeUs >= start + 23450000);
      expect(a.secondsAt(half.timeUs), closeTo(0.4, 0.03));
      expect(a.lastLap!.number, 2);
      expect(a.last!.delta.last, closeTo(0.8, 0.01));
      expect(a.losses, isNotEmpty);
    });

    test('says nothing about what the connection lost', () {
      final a = against();
      final start = laps[1].startUs;
      final broken = [
        for (final p in points)
          if (p.timeUs < start + 10000000 || p.timeUs > start + 20000000) p,
      ];
      a.update(broken, laps.sublist(0, 2), start, laps[1].endUs);
      int at(int us) => points.firstWhere((p) => p.timeUs >= start + us).timeUs;
      expect(a.secondsAt(at(9000000)), isNotNull);
      expect(a.secondsAt(at(25000000)), isNull);
      expect(a.last, isNull);
      // Until it comes after all.
      a.update(points, laps.sublist(0, 2), start, laps[1].endUs);
      expect(a.secondsAt(at(25000000)), isNotNull);
      expect(a.last, isNotNull);
    });
  });

  group('a team', () {
    final phones = Phones();
    setUp(phones.begin);
    tearDown(phones.finish);

    /// Drives on the made-up track and saves it.
    Future<void> practise(AppController app, int seconds) async {
      final kart = FakeDevice();
      await app.connect(kart);
      await app.selectTrack(KartSimulator.track);
      await app.startSession();
      kart.drive(0, seconds);
      await app.stopSession();
      await app.disconnect();
    }

    Future<String> make(AppController app, {String id = 'e1'}) async {
      expect(
        await app.sync!.saveEvent(
          id,
          name: 'Night race',
          kind: EventKind.endurance,
          track: KartSimulator.track,
          kart: null,
          at: DateTime.now().add(const Duration(hours: 1)),
        ),
        isNull,
      );
      return app.sync!.events[id]!.code;
    }

    test('drives against the lap of a teammate, also offline', () async {
      final ana = await phones.phone('ana', as: 'ana@example.com');
      await practise(ana, 160);
      final eve = await phones.phone('eve', as: 'eve@example.com');
      var vlad = await phones.phone('vlad');
      final code = await make(vlad);

      final (seen, _) = await ana.sync!.findEvent(code);
      expect(seen!.name, 'Night race');
      expect(await ana.sync!.joinEvent(seen.id, code, shares: true), isNull);
      await until(
        () => ana.sync!.events['e1']!.me!.lap != null,
        'the lap to go up',
      );
      expect(ana.sync!.events['e1']!.me!.lap!.us, closeTo(46100000, 20000));

      expect(await vlad.sync!.refreshEvents(), isNull);
      var event = vlad.sync!.events['e1']!;
      expect(event.beat!.name, 'ana');
      expect(vlad.sync!.events.hasLap(event, event.beat!), isTrue);

      // At the track without internet, after the app was closed.
      final port = phones.http.port;
      await phones.http.close(force: true);
      vlad = await phones.phone('vlad');
      event = vlad.sync!.events['e1']!;
      final kart = FakeDevice();
      await vlad.connect(kart);
      await vlad.startSession(event: event);
      expect(vlad.live!.info.track!.name, 'Demo circuit');
      await vlad.live!.prepared;
      expect(vlad.teamLapOf, 'ana');
      kart.drive(0, 30);
      // In the very first lap.
      final delta = vlad.live!.delta!;
      expect(delta.againstTeam, isTrue);
      expect(delta.reference!.lap.durationUs, closeTo(46100000, 20000));
      expect(delta.seconds, greaterThan(0.3));

      // The driver prefers the own best lap, but only for this event.
      await vlad.setTarget(DeltaTarget.session);
      kart.drive(30, 110);
      expect(delta.againstTeam, isFalse);
      await vlad.setTarget(DeltaTarget.team);
      kart.drive(110, 160);
      expect(delta.againstTeam, isTrue);

      // The hotspot is on.
      expect(vlad.sender.state, isNot(SenderState.live));
      await phones.startServer(port);
      await until(() => vlad.sender.state == SenderState.live, 'the sender');
      Future<List<LiveDrive>> seenBy(AppController app) async => [
        for (final s
            in (await app.sync!
                    .serverVia(HttpClient())!
                    .liveStreams())['streams']
                as List)
          ?LiveDrive.fromServer(s),
      ];
      expect((await seenBy(ana)).single.event, 'e1');
      expect(await seenBy(eve), isEmpty);

      await vlad.stopSession();
      expect(vlad.target, DeltaTarget.session);
      await vlad.sync!.syncNow();
      await vlad.sync!.syncNow();
      await ana.sync!.refreshEvents();
      final result = ana.sync!.events['e1']!.results.single;
      expect(result.driver, 'vlad');
      expect(result.laps, 3);
    });

    test('a faster lap replaces the shared one, until sharing ends', () async {
      final ana = await phones.phone('ana', as: 'ana@example.com');
      await practise(ana, 60);
      final vlad = await phones.phone('vlad');
      final code = await make(vlad);
      expect(await ana.sync!.joinEvent('e1', code, shares: false), isNull);
      await ana.sync!.refreshEvents();
      expect(ana.sync!.events['e1']!.me!.lap, isNull);

      await vlad.sync!.refreshEvents();
      var event = vlad.sync!.events['e1']!;
      final member = event.members.firstWhere((m) => !m.me);
      expect(await vlad.sync!.askForLap(event, member), isNull);
      await ana.sync!.refreshEvents();
      event = ana.sync!.events['e1']!;
      expect(event.me!.asked, 'vlad');
      expect(ana.sync!.events.asking, hasLength(1));

      expect(await ana.sync!.setSharesLap(event, true), isNull);
      await until(() => ana.sync!.events['e1']!.me!.lap != null, 'a lap');
      final first = ana.sync!.events['e1']!.me!.lap!;
      expect(first.us, closeTo(48200000, 20000));
      await vlad.sync!.refreshEvents();

      await practise(ana, 160);
      await ana.sync!.refreshEvents();
      expect(ana.sync!.events['e1']!.me!.lap!.us, closeTo(46100000, 20000));
      event = vlad.sync!.events['e1']!;
      await vlad.sync!.refreshEvents();
      event = vlad.sync!.events['e1']!;
      expect(vlad.sync!.events.hasLap(event, event.beat!), isTrue);
      final lap = await vlad.loadEventLap(event, event.beat!, event.track);
      expect(lap!.lap.durationUs, closeTo(46100000, 20000));

      expect(
        await ana.sync!.setSharesLap(ana.sync!.events['e1']!, false),
        isNull,
      );
      await vlad.sync!.refreshEvents();
      expect(vlad.sync!.events['e1']!.beat, isNull);
    });

    test('a message reaches the driver, or the team hears that not', () async {
      final ana = await phones.phone('ana', as: 'ana@example.com');
      final vlad = await phones.phone('vlad');
      await ana.sync!.joinEvent('e1', await make(vlad), shares: false);
      await vlad.connect(FakeDevice());
      await vlad.startSession(event: vlad.sync!.events['e1']);
      final inbox = vlad.sender.inbox..visible = true;
      await until(() => vlad.sender.state == SenderState.live, 'the sender');
      final streams =
          (await ana.sync!.serverVia(HttpClient())!.liveStreams())['streams']
              as List;
      final watcher = LiveWatcher(
        (c) => ana.sync!.serverVia(c),
        LiveDrive.fromServer(streams.single)!.id,
      );
      phones.cleanUp.add(() async => watcher.dispose());
      await until(() => watcher.messages != null, 'the viewer');
      expect(watcher.driverCanRead, isTrue);

      const box = TeamMessage('Box', 'Next lap', urgent: true);
      expect(await watcher.say(box), isNull);
      await until(() => inbox.current != null, 'the message');
      expect(inbox.current, box);
      await until(
        () =>
            watcher.messages!.isNotEmpty &&
            watcher.stateOf(watcher.messages!.single) == MessageState.shown,
        'the team to hear of it',
      );
      expect(watcher.messages!.single.by, 'ana');

      // Live timing is not on the screen when the drive ends.
      inbox.visible = false;
      expect(await watcher.say(const TeamMessage('Push', '')), isNull);
      await until(() => watcher.messages!.length == 2, 'the second one');
      expect(watcher.stateOf(watcher.messages!.last), MessageState.waiting);
      await vlad.stopSession();
      expect(inbox.current, isNull);
      await until(() => watcher.ended, 'the end');
      expect(watcher.stateOf(watcher.messages!.last), MessageState.missed);
      expect(await watcher.say(box), contains('over'));
    });

    test('a slow answer does not bring back what is gone since', () async {
      final ana = await phones.phone('ana', as: 'ana@example.com');
      final vlad = await phones.phone('vlad');
      final code = await make(vlad);
      Future<void> join() async {
        expect(await ana.sync!.joinEvent('e1', code, shares: false), isNull);
        // Also lets the refresh end that joining starts.
        await ana.sync!.refreshEvents();
        expect(ana.sync!.events.all, hasLength(1));
      }

      /// Starts a refresh, whose answer waits on the way until [done].
      Future<Future<void>> refreshUntil(Future<void> done) async {
        final asked = Completer<void>();
        phones.access.onAnswer = (q) async {
          if (q.method != 'GET' || q.uri.path != '/api/events') return;
          phones.access.onAnswer = null;
          asked.complete();
          await done;
        };
        final refresh = ana.sync!.refreshEvents();
        await asked.future;
        return refresh;
      }

      // Ana leaves while the answer is on its way.
      await join();
      var go = Completer<void>();
      var slow = await refreshUntil(go.future);
      final event = ana.sync!.events['e1']!;
      expect(await ana.sync!.removeMember(event, event.me!), isNull);
      expect(ana.sync!.events.all, isEmpty);
      go.complete();
      await slow;
      expect(ana.sync!.events.all, isEmpty);

      // Vlad deletes the event, and then Ana looks again.
      await join();
      go = Completer<void>();
      slow = await refreshUntil(go.future);
      expect(await vlad.sync!.deleteEvent(vlad.sync!.events['e1']!), isNull);
      final again = ana.sync!.refreshEvents();
      go.complete();
      await again;
      expect(ana.sync!.events.all, isEmpty);
      await slow;
    });

    test('leaving, and an event that is deleted', () async {
      final ana = await phones.phone('ana', as: 'ana@example.com');
      final vlad = await phones.phone('vlad');
      final code = await make(vlad);
      expect(await ana.sync!.joinEvent('e1', code, shares: true), isNull);
      final mine = ana.sync!.events['e1']!;
      expect(await ana.sync!.removeMember(mine, mine.me!), isNull);
      expect(ana.sync!.events.all, isEmpty);
      await vlad.sync!.refreshEvents();
      expect(vlad.sync!.events['e1']!.members, hasLength(1));

      expect(await ana.sync!.joinEvent('e1', code, shares: true), isNull);
      expect(await vlad.sync!.deleteEvent(vlad.sync!.events['e1']!), isNull);
      await ana.sync!.refreshEvents();
      expect(ana.sync!.events.all, isEmpty);
      final (_, problem) = await ana.sync!.findEvent(code);
      expect(problem, contains('No event has this code'));
      await phones.http.close(force: true);
      expect(await vlad.sync!.setSharesLap(mine, true), contains('server'));
    });

    testWidgets('all the way on the screen', (tester) async {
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
        await tester.pump(const Duration(milliseconds: 600));
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('shots/comp_$name.png'),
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

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }

      final track = batalha.layouts.first, kart = batalha.karts.last;
      late AppController vlad, ana, tiago;
      await tester.runAsync(() async {
        ana = await phones.phone('ana', as: 'ana@example.com');
        await ana.sync!.rename('Ana');
        await ana.addExampleSession();
        tiago = await phones.phone('tiago', as: 'tiago@example.com');
        await tiago.sync!.rename('Tiago');
        vlad = await phones.phone('vlad');
        await vlad.sync!.rename('Vlad');
        await vlad.selectTrack(track);
        await vlad.selectKart(kart);
      });

      // Vlad makes the event.
      await tester.pumpWidget(KarTommyApp(vlad));
      await tap(find.text('Sport'));
      await waitFor(tester, find.text('New event'));
      await shot('empty');
      await tap(find.text('New event'));
      final create = find.widgetWithText(FilledButton, 'Create event');
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'Batalha 3 hours');
      await tap(find.text('Endurance'));
      await tester.pump();
      await shot('new');
      await tap(create);
      await waitFor(tester, find.text('Team code'));
      final event = vlad.sync!.events.all.single;
      expect(event.track.id, track.id);
      expect(event.kart, kart);
      expect(event.kind, EventKind.endurance);
      expect(event.me!.shares, isTrue);
      expect(find.text(event.code), findsOneWidget);

      // Tiago joins without sharing.
      await tester.runAsync(
        () => tiago.sync!.joinEvent(event.id, event.code, shares: false),
      );

      // Ana joins with the code.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(KarTommyApp(ana));
      await tap(find.text('Sport'));
      await tap(find.text('Join'));
      await tester.enterText(find.byType(TextField), event.code.toLowerCase());
      await waitFor(tester, find.text('Batalha 3 hours'));
      await shot('join');
      await tap(find.widgetWithText(FilledButton, 'Join the team'));
      await waitUntil(
        tester,
        () => ana.sync!.events[event.id]?.me?.lap != null,
      );
      await waitFor(tester, find.textContaining('Saved on this phone'));
      await shot('event_ana');

      // Vlad chooses Ana's lap.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(KarTommyApp(vlad));
      await tap(find.text('Sport'));
      await waitUntil(
        tester,
        () => vlad.sync!.events[event.id]!.beat?.name == 'Ana',
      );
      await shot('tab');
      await tap(find.text('Batalha 3 hours'));
      await tap(find.text('Change lap'));
      await tap(find.text('Ana'));
      await shot('beat');
      await tap(find.text('Ask'));
      await waitFor(tester, find.text('Tiago sees that in the event.'));
      await tap(find.text('Use the lap of Ana'));
      await waitUntil(
        tester,
        () => vlad.sync!.events[event.id]!.beatId != null,
      );
      await waitFor(
        tester,
        find.text('Everyone compares with this lap, simulated'),
      );
      // Until the message is gone.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      await shot('event');
      await waitFor(tester, find.text("Connect the RaceBox"));
      expect(find.text('Connect the RaceBox'), findsOneWidget);

      // And drives.
      final device = SimulatedDevice();
      await tester.runAsync(() async {
        await vlad.connect(device);
        await until(() => vlad.ready, 'the kart');
      });
      await tester.pump();
      if (screenshots) tester.view.physicalSize = const Size(852, 393) * 2;
      await tap(find.text('Start driving'));
      await waitFor(tester, find.byType(LiveScreen));
      expect(vlad.live!.info.event, event.id);
      await waitUntil(tester, () => vlad.live!.delta!.seconds != null);
      expect(find.text('vs Ana'), findsOneWidget);
      if (screenshots) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 66)),
        );
        await tester.pump();
      }
      await shot('driver');

      // The team watches.
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = upright * 2;
      await tester.pumpWidget(KarTommyApp(tiago));
      await tap(find.text('Sport'));
      await waitFor(tester, find.text('Vlad is driving'));
      await shot('tab_live');
      await tap(find.text('Watch live'));
      await waitFor(tester, find.textContaining('Lap of Ana'));
      await waitFor(tester, find.byType(KartArrow));
      await waitFor(
        tester,
        find.textContaining(RegExp('(Behind|Ahead of) Ana')),
      );
      if (screenshots) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 20)),
        );
        // Nothing was fetched meanwhile.
        await waitUntil(tester, () => false);
      }
      await shot('watch');
      tester.view.physicalSize = const Size(852, 393) * 2;
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await shot('watch_wide');
      tester.view.physicalSize = upright * 2;
      await tester.pump(const Duration(milliseconds: 200));

      // Tiago tells Vlad to come in.
      for (final (urgent, title) in [(true, 'BOX'), (false, 'BOX')]) {
        await tap(find.text('Message Vlad'));
        expect(find.text(title), findsNWidgets(2));
        await shot('messages');
        await tap(urgent ? find.text(title).first : find.text(title).last);
        await waitFor(tester, find.text('On its way'));
        await tester.pumpWidget(const SizedBox());
        if (screenshots) tester.view.physicalSize = const Size(852, 393) * 2;
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: karTommyTheme(),
            home: LiveScreen(vlad),
          ),
        );
        await waitFor(tester, find.byType(MessageView));
        expect(vlad.sender.inbox.current, TeamMessage.standard[urgent ? 1 : 0]);
        expect(find.text('Return to Pit on your next lap'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 100));
        await shot(urgent ? 'driver_urgent' : 'driver_normal');
        // Not a moment longer than it should.
        await waitUntil(tester, () => vlad.sender.inbox.current == null);
        await tester.pump();
        expect(find.byType(MessageView), findsNothing);
        await waitUntil(tester, () => vlad.sender.inbox.unconfirmed.isEmpty);
        await tester.pumpWidget(const SizedBox());
        tester.view.physicalSize = upright * 2;
        await tester.pumpWidget(KarTommyApp(tiago));
        await tap(find.text('Sport'));
        await tap(find.text('Watch live'));
        await waitFor(tester, find.text('Shown to Vlad'));
      }
      await waitFor(tester, find.byType(KartArrow));
      await shot('watch_told');

      if (screenshots) {
        // The hotspot is gone.
        unawaited(vlad.sync!.signOut());
        await waitFor(tester, find.textContaining('Last seen'));
        await waitFor(tester, find.textContaining('Last seen 7 s'));
        await shot('watch_lost');
      } else {
        // Not awaited: it began among the frames, so it ends there too.
        unawaited(vlad.stopSession());
        await waitFor(tester, find.text('This drive is over'));
      }
      await back();
      expect(find.byType(WatchScreen), findsNothing);

      await tester.pumpWidget(const SizedBox());
      unawaited(vlad.disconnect());
      await waitUntil(tester, () => vlad.device == null);
      await phones.closeApps();
      await tester.pump(const Duration(minutes: 6));
    });
  });
}
