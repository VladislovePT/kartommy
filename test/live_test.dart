import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/device/kart_device.dart';
import 'package:kartommy/live/live_info.dart';
import 'package:kartommy/live/live_point.dart';
import 'package:kartommy/live/live_sender.dart';
import 'package:kartommy/live/live_watcher.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/sync/access_login.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy/sync/sync_server.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/server.dart';
import 'package:material_ui/material_ui.dart';

import '../server/test/fake_access.dart';
import 'support/bad_line.dart';
import 'support/fake_device.dart';
import 'support/fonts.dart';
import 'support/kart_simulator.dart';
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

/// A drive on one phone, watched on another, through the login, the gate and
/// the real server.
void main() {
  late FakeAccess access;
  late Directory dir;
  late HttpServer http;
  final cleanUp = <Future<void> Function()>[];

  Future<void> startServer([int port = 0]) async {
    http = await KartommyServer(
      AccessGuard(team: access.url, audience: FakeAccess.audience),
      Directory('${dir.path}/server'),
    ).start(InternetAddress.loopbackIPv4, port);
    access.origin = http.port;
  }

  setUpAll(loadFonts);

  /// Flutter's tests otherwise answer every request themselves.
  Future<void> begin() async {
    HttpOverrides.global = null;
    dir = await Directory.systemTemp.createTemp('kartommy_live');
    access = await FakeAccess.start();
    await startServer();
  }

  Future<void> finish() async {
    for (final f in cleanUp.reversed) {
      await f();
    }
    cleanUp.clear();
    await http.close(force: true);
    await access.stop();
    await dir.delete(recursive: true);
  }

  Future<AppController> phone(String name, {String? as}) async {
    final app = AppController(Store(Directory('${dir.path}/$name')));
    final sync = app.sync = SyncController(
      app,
      app.store,
      vault: _Vault(),
      browser: (url) => access.approve(url),
      isRecording: () => app.live != null,
    );
    cleanUp.add(() async {
      app.sender.dispose();
      sync.dispose();
    });
    await app.load();
    await sync.load();
    access.email = as ?? 'vlad@example.com';
    await sync.signIn(access.url);
    expect(sync.problem, isNull);
    return app;
  }

  Future<void> until(bool Function() done, [String what = 'it']) async {
    for (var i = 0; !done(); i++) {
      if (i > 1000) fail('Waited too long for $what');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  final sim = KartSimulator(startUs: 1766000000000000);
  LivePoint point(int i) => LivePoint.of(sim.sampleAt(i / 25), i / 100);

  test('a point survives the way, with and without a delta', () {
    final sent = [
      point(7),
      LivePoint.of(sim.sampleAt(9), null),
      const LivePoint(
        timeUs: 1,
        latitude: -38.5,
        longitude: 170.25,
        speed: 0,
        heading: 359.999,
        delta: -12.34,
      ),
    ];
    final got = LivePoint.decode(LivePoint.encode(sent));
    expect(got, hasLength(3));
    for (final (i, p) in got.indexed) {
      expect(p.timeUs, sent[i].timeUs);
      expect(p.latitude, closeTo(sent[i].latitude, 1e-7));
      expect(p.longitude, closeTo(sent[i].longitude, 1e-7));
      expect(p.speed, closeTo(sent[i].speed, 0.006));
      final turn = (p.heading - sent[i].heading + 180) % 360 - 180;
      expect(turn, closeTo(0, 0.011));
    }
    expect([for (final p in got) p.delta], [0.07, null, -12.34]);
  });

  group('over a bad line', () {
    late AccessLogin login;
    late BadLine line;
    late LiveSender sender;
    late LiveWatcher watcher;

    setUp(() async {
      await begin();
      login = await AccessLogin.signIn(
        Uri.parse(access.url),
        HttpClient(),
        access.approve,
      );
      line = await BadLine.start(Uri.parse(access.url).port);
      cleanUp.add(line.stop);
      final tokens = HttpClient();
      final viaLine = AccessLogin.fromJson({
        ...login.toJson(),
        'server': 'http://127.0.0.1:${line.port}',
      });
      sender = LiveSender(
        (client) => SyncServer(viaLine, client, tokens: tokens),
        every: const Duration(milliseconds: 40),
        retry: const Duration(milliseconds: 60),
        patience: const Duration(milliseconds: 400),
        offlineAfter: const Duration(milliseconds: 300),
      );
      cleanUp.add(() async => sender.dispose());
      sender.start(() => const LiveInfo(kart: '390 cc').toJson());
      await until(() => sender.state == SenderState.live, 'the first answer');
      final list = await SyncServer(login, tokens).liveStreams();
      watcher = LiveWatcher(
        (client) => SyncServer(login, client),
        LiveDrive.fromServer((list['streams'] as List).single)!.id,
        retry: const Duration(milliseconds: 60),
      );
      cleanUp.add(() async => watcher.dispose());
    });
    tearDown(finish);

    test('the kart is live again first, then the gap fills', () async {
      for (var i = 0; i < 50; i++) {
        sender.add(point(i));
      }
      await until(() => watcher.points.length == 50, 'the first points');
      await until(() => sender.watching == 1, 'the viewer to be counted');

      line.silent = true;
      for (var i = 50; i < 3000; i++) {
        sender.add(point(i));
      }
      await until(() => sender.state == SenderState.offline, 'offline');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(watcher.points, hasLength(50));

      line.silent = false;
      await until(() => watcher.points.length > 50, 'news after the gap');
      expect(watcher.points.last.timeUs, point(2999).timeUs);
      expect(watcher.points.length, lessThan(3000));
      await until(() => watcher.points.length == 3000, 'the gap to fill');
      expect(
        [for (final p in watcher.points) p.timeUs],
        [for (var i = 0; i < 3000; i++) point(i).timeUs],
      );
      expect(sender.state, SenderState.live);

      sender.end();
      await until(() => watcher.ended, 'the end');
      expect(sender.report!.gaps, 1);
      expect(
        sender.report!.longest,
        greaterThan(const Duration(milliseconds: 500)),
      );
    });

    test('goes on after a restart of the server', () async {
      sender.add(point(0));
      await until(() => watcher.points.length == 1, 'the first point');
      final port = http.port;
      await http.close(force: true);
      await until(() => sender.state == SenderState.offline, 'offline');
      sender.add(point(1));
      await startServer(port);
      await until(() => watcher.points.length == 2, 'the second point');
      final list = await SyncServer(login, HttpClient()).liveStreams();
      final drive = LiveDrive.fromServer((list['streams'] as List).single)!;
      expect(drive.info.kart, '390 cc');
      expect(drive.mine, isTrue);
    });
  });

  group('app to app', () {
    setUp(begin);
    tearDown(finish);

    test('nobody can watch unless the driver allows it', () async {
      final a = await phone('a');
      final kart = FakeDevice();
      await a.connect(kart);
      await a.selectTrack(KartSimulator.track);
      await a.startSession();
      kart.drive(0, 10);
      expect(a.sender.state, SenderState.off);
      await a.stopSession();
      final server = a.sync!.serverVia(HttpClient())!;
      expect((await server.liveStreams())['streams'], isEmpty);
    });

    test('a friend sees the same laps, and the end', () async {
      final b = await phone('b', as: 'ana@example.com');
      final a = await phone('a');
      await a.setWatchable(true);
      final kart = FakeDevice();
      await a.connect(kart);
      await a.selectTrack(KartSimulator.track);
      await a.startSession();
      kart.drive(0, 110);
      await until(() => a.sender.state == SenderState.live, 'the sender');
      final list = await b.sync!.serverVia(HttpClient())!.liveStreams();
      final drive = LiveDrive.fromServer((list['streams'] as List).single)!;
      expect(drive.driver, 'vlad');
      expect(drive.mine, isFalse);

      final watcher = LiveWatcher((c) => b.sync!.serverVia(c), drive.id);
      cleanUp.add(() async => watcher.dispose());
      await until(() => watcher.live, 'the viewer');
      await until(() => watcher.info.laps.length == 2, 'the laps');
      expect(
        [for (final l in watcher.info.laps) l.durationUs],
        [for (final l in a.live!.timer!.laps) l.durationUs],
      );
      expect(watcher.info.track!.name, 'Demo circuit');
      await until(() => watcher.points.length == 2750, 'all points');
      // The driver compares with the first lap by now.
      expect(watcher.points.last.delta, isNotNull);

      final info = await a.stopSession();
      await until(() => watcher.ended, 'the end');
      expect(watcher.live, isFalse);
      // The recording on the phone is complete, as always.
      expect(info!.lapCount, 2);
      expect((await a.store.loadSamples(info.id)).length, 2750);
    });

    testWidgets('watching on the map', (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(393, 852) * 2;
      addTearDown(tester.view.reset);
      TrackMap.testTiles = SavedTiles();
      addTearDown(() => TrackMap.testTiles = null);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => dir.path,
      );
      Future<void> shot(String name) async {
        if (!screenshots) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
        await tester.pump();
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('shots/$name.png'),
        );
      }

      late AppController a, b;
      final kart = SimulatedDevice();
      await tester.runAsync(() async {
        b = await phone('b', as: 'ana@example.com');
        a = await phone('a');
        await a.setWatchable(true);
        await a.connect(kart);
        await a.selectTrack(batalha.layouts.first);
        await a.startSession();
        await until(() => a.sender.state == SenderState.live, 'the sender');
      });
      await tester.pumpWidget(KarTommyApp(b));
      await tester.tap(find.text('Friends'));
      await waitFor(tester, find.text('vlad is driving'));
      await shot('live_now');
      await tester.tap(find.text('vlad is driving'));
      await waitFor(tester, find.textContaining(RegExp(r'^Live')));
      await waitFor(tester, find.byType(KartArrow));
      if (screenshots) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 100)),
        );
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await shot('watch');

      await tester.runAsync(a.stopSession);
      await waitFor(tester, find.text('This drive is over'));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(a.disconnect);
      await tester.pump(const Duration(minutes: 6));
    });
  });

  test('settings remember the choice', () async {
    dir = await Directory.systemTemp.createTemp('kartommy_live');
    final app = AppController(Store(dir));
    await app.load();
    expect(app.watchable, isFalse);
    await app.setWatchable(true);
    final again = AppController(Store(dir));
    await again.load();
    expect(again.watchable, isTrue);
    expect(jsonEncode(await app.store.loadSettings()), contains('watchable'));
    await dir.delete(recursive: true);
  });
}
