import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/sync/lap_boards.dart';
import 'package:kartommy/core/weather.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/sync/access_login.dart';
import 'package:kartommy/sync/friends.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy/sync/transfers.dart';
import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/server.dart';
import 'package:kartommy_server/sign_in.dart';

import '../server/test/browser.dart';
import '../server/test/fake_access.dart';
import '../server/test/fake_service.dart';
import 'support/befriend.dart';
import 'support/fake_device.dart';
import 'support/kart_simulator.dart';

class MemoryVault implements LoginVault {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String? v) async => value = v;
}

/// The app on one phone, with its own files.
class Phone {
  Phone(this.dir, this.access, {MemoryVault? vault})
    : vault = vault ?? MemoryVault(),
      app = AppController(Store(dir)) {
    sync = SyncController(
      app,
      app.store,
      vault: this.vault,
      browser: (url) => access.approve(url),
      isRecording: () => app.live != null,
    );
    app.sync = sync;
  }

  final Directory dir;
  final FakeAccess access;
  final MemoryVault vault;
  final AppController app;
  late final SyncController sync;

  Future<void> load() async {
    await app.load();
    await sync.load();
  }

  /// Drives [seconds] and saves the session.
  Future<SessionInfo> drive(int seconds) async {
    final kart = FakeDevice();
    await app.connect(kart);
    await app.selectTrack(KartSimulator.track);
    await app.startSession();
    kart.drive(0, seconds);
    final info = (await app.stopSession())!;
    await app.disconnect();
    return info;
  }

  List<String> get sessions => [for (final s in app.sessions) s.id];
}

/// The whole way: app, login, gate and the real server.
void main() {
  late FakeAccess access;
  late Directory dir;
  late HttpServer http;
  final phones = <Phone>[];

  setUpAll(() async => access = await FakeAccess.start());
  tearDownAll(() => access.stop());

  var storage = const StorageLimits();

  Future<void> startServer([int port = 0, String version = '']) async {
    http = await KartommyServer(
      AccessGuard(team: access.url, audience: FakeAccess.audience),
      Directory('${dir.path}/server'),
      version: version,
      storage: storage,
    ).start(InternetAddress.loopbackIPv4, port);
    access.origin = http.port;
  }

  setUp(() async {
    storage = const StorageLimits();
    dir = await Directory.systemTemp.createTemp('kartommy_sync');
    access
      ..email = 'vlad@example.com'
      ..managedOAuth = true;
    await startServer();
  });
  tearDown(() async {
    for (final p in phones) {
      p.sync.dispose();
    }
    phones.clear();
    await http.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<Phone> phone(String name, {MemoryVault? vault}) async {
    final p = Phone(Directory('${dir.path}/$name'), access, vault: vault);
    phones.add(p);
    await p.load();
    return p;
  }

  Future<Phone> signedIn(String name) async {
    final p = await phone(name);
    await p.sync.signIn(access.url);
    expect(p.sync.problem, isNull);
    return p;
  }

  test('signs in by way of the server where that is allowed', () async {
    // Otherwise Cloudflare shows "null" instead of an address.
    final a = await signedIn('a');
    expect(access.registered['redirect_uris'], [AccessLogin.redirect]);
    final viaServer = '${access.url}/signin';
    access.allowed.add(viaServer);
    addTearDown(() => access.allowed.remove(viaServer));
    await a.sync.signOut();
    await a.sync.signIn(access.url);
    expect(a.sync.problem, isNull);
    expect(a.sync.signedIn, isTrue);
    expect(access.registered['redirect_uris'], [viaServer]);
    // Refusing it there is told as before.
    access.email = null;
    final b = await phone('b');
    await b.sync.signIn(access.url);
    expect(b.sync.problem, contains('access_denied'));
    expect(b.sync.signedIn, isFalse);
  });

  test('the app tells Cloudflare its page and logo', () async {
    await signedIn('a');
    expect(access.registered['client_uri'], AccessLogin.page);
    expect(access.registered['logo_uri'], AccessLogin.logo);
    // The picture is read from this repository.
    final file = AccessLogin.logo.split('/kartommy/main/').last;
    expect(File(file).existsSync(), isTrue);
  });

  test('the app learns which version the server runs', () async {
    final a = await phone('a');
    expect((await a.sync.serverVersion()).$2, contains('Sign in'));
    await a.sync.signIn(access.url);
    // A server that was built without a version.
    expect(await a.sync.serverVersion(), (null, null));
    final port = http.port;
    await http.close(force: true);
    final (version, problem) = await a.sync.serverVersion();
    expect(version, isNull);
    expect(problem, isNotNull);
    await startServer(port, '1.25.0 (089ac77)');
    expect(await a.sync.serverVersion(), ('1.25.0 (089ac77)', null));
  });

  test(
    'sessions are small on the server, and the app knows how small',
    () async {
      final a = await signedIn('a');
      final info = await a.drive(110);
      await a.sync.syncNow();
      final here = a.app.sizeHere(info)!, cloud = a.sync.cloud!;
      expect(here, a.app.dataFile(info.id).lengthSync());
      final file = File(
        '${dir.path}/server/vlad@example.com/data/${info.id}.ktr',
      );
      expect(cloud.sizes, {info.id: file.lengthSync()});
      expect(
        cloud.used - file.lengthSync(),
        // The summary, which counts too.
        allOf(greaterThan(0), lessThan(2000)),
      );
      expect(cloud.used, lessThan(here ~/ 4));
      // Also known without a connection, and on the other phone.
      final again = await phone('a', vault: a.vault);
      expect(again.sync.cloud!.sizes, cloud.sizes);
      final b = await signedIn('b');
      expect(b.sync.cloud!.sizes, cloud.sizes);
      expect(b.app.sizeHere(b.app.sessions.single), here);

      await a.app.deleteSession(info);
      await a.sync.syncNow();
      // Only the mark that it was deleted.
      expect(a.sync.cloud!.used, lessThan(100));
      expect(file.existsSync(), isFalse);
    },
  );

  test('says that the whole server is full, and goes on later', () async {
    final a = await signedIn('a');
    await a.drive(110);
    await a.sync.syncNow();
    final port = http.port;
    Future<void> restart(int? server) async {
      await http.close(force: true);
      storage = StorageLimits(20000000, const {}, server);
      await startServer(port);
    }

    await restart(a.sync.cloud!.used + 3000);
    final second = await a.drive(111);
    await a.sync.syncNow();
    expect(
      a.sync.problem,
      'The server is full. One session is only on this phone.',
    );
    expect(a.sync.serverFull, isTrue);
    expect(a.sync.withoutRoom, {second.id});

    await restart(null);
    await a.sync.syncNow();
    expect(a.sync.problem, isNull);
    expect(a.sync.serverFull, isFalse);
    expect(a.sync.withoutRoom, isEmpty);
  });

  test('sessions stay on the phone while the storage is full', () async {
    final a = await signedIn('a');
    final first = await a.drive(110);
    await a.sync.syncNow();
    final port = http.port;
    Future<void> restart(int limit) async {
      await http.close(force: true);
      storage = StorageLimits(limit);
      await startServer(port);
    }

    await restart(a.sync.cloud!.used * 3 ~/ 2);
    final second = await a.drive(111);
    await a.sync.syncNow();
    expect(
      a.sync.problem,
      'Your cloud storage is full. One session is only on this phone.',
    );
    expect(a.sync.withoutRoom, {second.id});
    expect(a.sync.cloud!.sizes.keys, [first.id]);
    expect(a.sessions, containsAll([first.id, second.id]));
    // The rest still syncs.
    await a.app.setKart([first], '390 cc');
    await a.sync.syncNow();
    final b = await signedIn('b');
    expect(b.sessions, [first.id]);
    expect(b.app.sessions.single.kart, '390 cc');

    // Room for it, from a deleted session.
    await a.app.deleteSession(first);
    await a.sync.syncNow();
    expect(a.sync.problem, isNull);
    expect(a.sync.withoutRoom, isEmpty);
    expect(a.sync.cloud!.sizes.keys, [second.id]);

    // Or from a higher limit.
    final third = await a.drive(112);
    await a.sync.syncNow();
    expect(a.sync.withoutRoom, {third.id});
    await restart(100000000);
    await a.sync.syncNow();
    expect(a.sync.problem, isNull);
    expect(a.sync.cloud!.sizes.keys, containsAll([second.id, third.id]));
  });

  test('a session can stay on the phones only, and go back', () async {
    final a = await signedIn('a');
    var info = await a.drive(110);
    await a.sync.syncNow();
    final b = await signedIn('b');
    expect(b.sessions, [info.id]);
    info = await a.app.share(info, true);
    final recording = a.app.dataFile(info.id).readAsBytesSync();

    expect(a.app.canChooseCloud(info), isTrue);
    info = await a.app.keepInCloud(info, false);
    expect((info.inCloud, info.shared), (false, false));
    final data = Directory('${dir.path}/server/vlad@example.com/data');
    // It must not go up again, from either phone or after a restart.
    final again = await phone('a', vault: a.vault);
    for (final p in [a, b, a, b, again]) {
      await p.sync.syncNow();
      expect(p.sync.problem, isNull);
      expect(p.sync.cloud!.used, lessThan(2000));
      expect(data.listSync(), isEmpty);
      expect(p.sessions, [info.id]);
      expect(p.app.sessions.single.inCloud, isFalse);
      expect(p.app.dataFile(info.id).readAsBytesSync(), recording);
    }
    // Other changes still reach the other phone.
    await b.app.setKart(b.app.sessions, '390 cc');
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.app.sessions.single.kart, '390 cc');
    expect(data.listSync(), isEmpty);
    // A new phone has nothing to show.
    final c = await signedIn('c');
    expect(c.sync.problem, isNull);
    expect(c.sessions, isEmpty);

    await a.app.keepInCloud(a.app.sessions.single, true);
    for (final p in [a, b, c]) {
      await p.sync.syncNow();
      expect(p.sessions, [info.id]);
      expect(p.app.sessions.single.inCloud, isTrue);
      expect(p.app.dataFile(info.id).readAsBytesSync(), recording);
    }
    expect(a.sync.cloud!.used, greaterThan(0));

    // Friends can only have what is in the cloud, so sharing puts it back.
    await a.app.keepInCloud(a.app.sessions.single, false);
    await a.sync.syncNow();
    expect((await a.app.share(a.app.sessions.single, true)).inCloud, isTrue);
    await a.sync.syncNow();
    expect(data.listSync(), hasLength(1));
  });

  test('a session can be in the cloud only, and come back', () async {
    final a = await signedIn('a');
    final info = await a.drive(110);
    await a.sync.syncNow();
    final b = await signedIn('b');
    final recording = a.app.dataFile(info.id).readAsBytesSync();
    final size = a.sync.cloud!.used;

    expect(a.app.canLeaveInCloud(info), isTrue);
    expect(await a.app.leaveInCloud(info), isNull);
    expect(a.app.dataFile(info.id).existsSync(), isFalse);
    // It does not come back by itself, also not after a change elsewhere.
    await b.app.setKart(b.app.sessions, '390 cc');
    await b.sync.syncNow();
    final again = await phone('a', vault: a.vault);
    for (final p in [a, again, a]) {
      await p.sync.syncNow();
      expect(p.sync.problem, isNull);
      expect(p.sessions, [info.id]);
      expect(p.app.isHere(p.app.sessions.single), isFalse);
      expect(p.app.sessions.single.kart, '390 cc');
      // The summary changed a little.
      expect(p.sync.cloud!.used, closeTo(size, 50));
    }
    await b.sync.syncNow();
    expect(b.app.isHere(b.app.sessions.single), isTrue);

    expect(await a.sync.fetchOwn(info), isNull);
    expect(a.app.dataFile(info.id).readAsBytesSync(), recording);
    expect(a.app.isHere(info), isTrue);

    // The other phone takes it out of the cloud. This one does not know yet, but
    // must not delete what is then the only copy apart from that phone's.
    await b.app.keepInCloud(b.app.sessions.single, false);
    await b.sync.syncNow();
    expect(await a.app.leaveInCloud(info), contains('stays on this phone'));
    expect(a.app.isHere(info), isTrue);
    await a.sync.syncNow();
    expect(a.app.canLeaveInCloud(a.app.sessions.single), isFalse);

    // Without a connection nobody knows, so it stays too.
    await b.app.keepInCloud(b.app.sessions.single, true);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.app.canLeaveInCloud(a.app.sessions.single), isTrue);
    final port = http.port;
    await http.close(force: true);
    expect(await a.app.leaveInCloud(info), isNotNull);
    expect(a.app.isHere(info), isTrue);
    await startServer(port);

    // In the cloud only here, and then taken out of it on the other phone.
    expect(await a.app.leaveInCloud(info), isNull);
    await b.app.keepInCloud(b.app.sessions.single, false);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.sync.problem, isNull);
    expect(a.sessions, isEmpty);
    await b.sync.syncNow();
    expect(b.sessions, [info.id]);
    expect(b.app.dataFile(info.id).readAsBytesSync(), recording);
    // Back in the cloud it is on both again.
    await b.app.keepInCloud(b.app.sessions.single, true);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.app.dataFile(info.id).readAsBytesSync(), recording);

    // Deleted everywhere, also where only the summary is.
    await a.app.leaveInCloud(a.app.sessions.single);
    await b.app.deleteSession(b.app.sessions.single);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.sessions, isEmpty);
    expect(a.sync.cloud!.used, lessThan(100));
  });

  test('a session and a track reach the other phone unchanged', () async {
    final a = await phone('a');
    // Recorded before there was a server.
    await a.app.saveTrack(KartSimulator.track);
    final info = await a.drive(110);
    expect(info.lapCount, 2);
    await a.sync.signIn(access.url);
    expect(a.sync.problem, isNull);
    expect(a.sync.email, 'vlad@example.com');
    expect(a.sync.lastSync, isNotNull);

    final b = await signedIn('b');
    expect(b.sessions, [info.id]);
    expect(b.app.sessions.single.bestLapUs, info.bestLapUs);
    expect(b.app.ownTracks.single.name, 'Demo circuit');
    expect(
      await b.app.dataFile(info.id).readAsBytes(),
      await a.app.dataFile(info.id).readAsBytes(),
    );
    // Also there after a restart, still signed in, with nothing left to do.
    final again = await phone('b', vault: b.vault);
    expect(again.sync.signedIn, isTrue);
    expect(again.sessions, [info.id]);
    final revision = File(
      '${dir.path}/server/vlad@example.com/session/${info.id}.json',
    ).readAsStringSync();
    await again.sync.syncNow();
    await a.sync.syncNow();
    expect(again.sync.problem, isNull);
    expect(
      File('${dir.path}/server/vlad@example.com/session/${info.id}.json')
          .readAsStringSync(),
      revision,
    );
  });

  test('deleting and changing go both ways', () async {
    final a = await signedIn('a'), b = await signedIn('b');
    final first = await a.drive(60), second = await b.drive(70);
    await a.sync.syncNow();
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.sessions.toSet(), {first.id, second.id});
    expect(b.sessions.toSet(), {first.id, second.id});

    await b.app.deleteSession(
      b.app.sessions.firstWhere((s) => s.id == first.id),
    );
    // Moving a line of a built-in track, and putting it back.
    final track = batalha.layouts.first;
    await b.app.saveTrack(
      track.copyWithFinish(track.finish.copyWith(width: 21)),
    );
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.sessions, [second.id]);
    expect(a.app.dataFile(first.id).existsSync(), isFalse);
    expect(a.app.tracks.first.finish.width, 21);
    await a.app.deleteTrack(a.app.tracks.first);
    await a.sync.syncNow();
    await b.sync.syncNow();
    expect(b.app.tracks.first.finish.width, track.finish.width);
    expect(b.sessions, [second.id]);
  });

  test('works offline and catches up, also with deletions', () async {
    final a = await signedIn('a');
    final old = await a.drive(60);
    await a.sync.syncNow();
    final port = http.port;
    await http.close(force: true);

    await a.app.deleteSession(a.app.sessions.single);
    final info = await a.drive(60);
    await a.sync.syncNow();
    expect(a.sync.problem, contains('server is down'));
    expect(a.sync.needsSignIn, isFalse);
    expect(a.sessions, [info.id]);

    // The app is closed before there is a connection again.
    await startServer(port);
    final again = await phone('a', vault: a.vault);
    await again.sync.syncNow();
    expect(again.sync.problem, isNull);
    final b = await signedIn('b');
    expect(b.sessions, [info.id]);
    expect(b.sessions, isNot(contains(old.id)));
  });

  test(
    'a server that lost its data gets it back, nothing is deleted',
    () async {
      final a = await signedIn('a');
      final info = await a.drive(60);
      await a.sync.syncNow();
      await http.close(force: true);
      await Directory('${dir.path}/server').delete(recursive: true);
      await startServer();
      await a.sync.syncNow();
      expect(a.sessions, [info.id]);
      expect((await signedIn('b')).sessions, [info.id]);
    },
  );

  test('renews its login, and asks again once it is withdrawn', () async {
    final a = await signedIn('a');
    final saved = a.vault.value;
    access.access.clear();
    final before = access.refreshes;
    final info = await a.drive(60);
    await a.sync.syncNow();
    expect(a.sync.problem, isNull);
    expect(access.refreshes, before + 1);
    // The new tokens were kept: the old ones are no use any more.
    expect(a.vault.value, isNot(saved));

    access.access.clear();
    access.refresh.clear();
    final later = await a.drive(60);
    await a.sync.syncNow();
    expect(a.sync.needsSignIn, isTrue);
    expect(a.sessions.toSet(), {info.id, later.id});
    await a.sync.signIn(access.url);
    expect(a.sync.needsSignIn, isFalse);
    expect((await signedIn('b')).sessions.toSet(), {info.id, later.id});
  });

  test('another account starts empty and deletes nothing', () async {
    final a = await signedIn('a');
    await a.drive(60);
    await a.sync.syncNow();
    access.email = 'friend@example.com';
    final friend = await signedIn('friend');
    expect(friend.sessions, isEmpty);
    // The same phone signed in as someone else keeps what it has.
    await a.sync.signOut();
    expect(a.vault.value, isNull);
    await a.sync.signIn(access.url);
    expect(a.sync.email, 'friend@example.com');
    expect(a.sessions, hasLength(1));
  });

  test('sharing: friends see, download and keep a session', () async {
    final ana = await signedIn('ana');
    final secret = await ana.drive(60), info = await ana.drive(110);
    await ana.app.share(info, true);
    await ana.app.setKart([info], '390 cc');
    await ana.sync.syncNow();
    expect(await ana.sync.rename('Ana'), isNull);

    access.email = 'friend@example.com';
    final vlad = await signedIn('vlad');
    await befriend(ana.sync, vlad.sync);
    final mine = await vlad.drive(110);
    var friend = vlad.sync.friends.people.single;
    expect(vlad.sync.friends.myName, 'friend');
    expect(friend.name, 'Ana');
    expect(friend.sessions.single.info.id, info.id);
    expect(friend.sessions.single.info.deviceName, isEmpty);
    expect(friend.sessions.single.info.kart, '390 cc');
    expect(friend.sessions.single.info.shared, isTrue);
    // Not mixed up with the user's own.
    expect(vlad.sessions, [mine.id]);
    expect(vlad.app.rivals(mine, null).single.who, 'Ana');
    expect(vlad.app.rivals(info, friend).single.who, 'You');

    // What is not shared cannot be fetched either.
    expect(await vlad.sync.download(friend, secret), contains('no longer'));
    expect(vlad.sync.friends.isDownloaded(friend, secret), isFalse);
    expect(await vlad.sync.download(friend, info), isNull);
    expect(vlad.sync.friends.isDownloaded(friend, info), isTrue);
    expect(
      await vlad.app.store.friendFile(friend.id, info.id).readAsBytes(),
      await ana.app.dataFile(info.id).readAsBytes(),
    );

    // Ana stops sharing. The download stays, also after a restart and offline.
    await ana.app.share(ana.app.sessions.first, false);
    await ana.sync.syncNow();
    await vlad.sync.syncNow();
    expect(vlad.sync.friends.people.single.sessions.single.available, isFalse);
    final again = await phone('vlad', vault: vlad.vault);
    friend = again.sync.friends.people.single;
    expect(again.sync.friends.isDownloaded(friend, info), isTrue);
    expect(await again.sync.friends.samples(friend, info), isNotEmpty);
    await again.sync.signOut();
    expect(again.sync.friends.people.single.name, 'Ana');
    await again.sync.friends.remove(friend, info);
    expect(again.sync.friends.people.single.sessions, isEmpty);
    expect(
      again.app.store.friendFile(friend.id, info.id).existsSync(),
      isFalse,
    );
  });

  test('published laps make a leaderboard for each kart and weather', () async {
    final track = KartSimulator.track.id;
    access.email = 'ana@example.com';
    final ana = await signedIn('ana');
    final first = await ana.drive(260), wet = await ana.drive(110);
    expect(ana.app.whyNotPublish(first), contains('Choose the kart'));
    await ana.app.setKart([first, wet], '390 cc');
    await ana.app.setWeather(first, Weather.clear);
    await ana.app.setWeather(wet, Weather.wet);
    SessionInfo of(Phone p, SessionInfo s) =>
        p.app.sessions.firstWhere((o) => o.id == s.id);
    final published = await ana.app.publish(of(ana, first));
    await ana.app.publish(of(ana, wet));
    expect(published.published!.laps.length, first.lapCount);
    expect(published.published!.laps.first.us, first.bestLapUs);
    await ana.sync.syncNow();
    await ana.sync.rename('Ana');

    access.email = 'vlad@example.com';
    final vlad = await signedIn('vlad');
    expect(await vlad.sync.refreshBoards(track), isNull);
    List<LapBoard> boards() => vlad.sync.boards.of(track)!;
    LapBoard board(Weather w) => boards().firstWhere((b) => b.weather == w);
    expect(boards(), hasLength(2));
    // One driver can have several places.
    final laps = board(Weather.clear).laps;
    expect(laps, hasLength(first.lapCount));
    expect(laps.map((l) => l.name).toSet(), {'Ana'});
    expect(laps.first.mine, isFalse);
    expect([for (final l in laps) l.us], [for (final l in laps) l.us]..sort());
    // Neither session is shared, and still the lap can be fetched, alone.
    expect(vlad.sync.friends.people, isEmpty);
    expect(await vlad.sync.downloadLap(track, laps.last), isNull);
    final (timer, samples) = (await vlad.sync.boards.read(
      laps.last,
      KartSimulator.track,
    ))!;
    expect(timer.best!.durationUs, laps.last.us);
    expect(
      samples.last.timeUs - samples.first.timeUs,
      lessThan(laps.last.us + 2100000),
    );

    // Ana's laps show Vlad where to brake.
    final [clear] = vlad.app.zoneBoards(KartSimulator.track);
    final zones = await vlad.app.findBoardZones(KartSimulator.track, clear);
    expect(
      [for (final l in zones!.laps) l.lap.durationUs],
      [for (final l in laps.take(zones.laps.length)) l.us],
    );

    // Vlad has a recording that Rui drove.
    final ruis = await vlad.drive(110);
    await vlad.app.setKart([ruis], '390CC');
    await vlad.app.setWeather(of(vlad, ruis), Weather.clear);
    await vlad.app.publish(of(vlad, ruis), driver: 'Rui');
    await vlad.sync.syncNow();
    await vlad.sync.refreshBoards(track);
    expect(boards(), hasLength(2));
    final rui = board(Weather.clear).laps.where((l) => l.name == 'Rui');
    expect(rui, hasLength(ruis.lapCount));
    expect(rui.first.mine, isFalse);

    // Offline and after a restart they are still there.
    final again = await phone('vlad', vault: vlad.vault);
    expect(again.sync.boards.of(track), hasLength(2));

    // The weather was wrong after all, and the other one comes off.
    await ana.app.setWeather(of(ana, wet), Weather.clear);
    await ana.app.unpublish(of(ana, first));
    await ana.sync.syncNow();
    await vlad.sync.refreshBoards(track);
    expect(boards(), hasLength(1));
    expect(
      board(Weather.clear).laps.where((l) => l.name == 'Ana'),
      hasLength(wet.lapCount),
    );
    // Its lap is private again.
    await vlad.app.store.boardLap(laps.last.key).delete();
    expect(
      await vlad.sync.downloadLap(track, laps.last),
      contains('no longer'),
    );
    await ana.app.deleteSession(of(ana, wet));
    await ana.sync.syncNow();
    await vlad.sync.refreshBoards(track);
    expect(board(Weather.clear).laps.map((l) => l.name).toSet(), {'Rui'});
  });

  test('moved lines time published laps again', () async {
    final a = await phone('a');
    final info = await a.drive(150);
    await a.app.setKart([info], '390 cc');
    await a.app.setWeather(a.app.sessions.single, Weather.clear);
    final before = await a.app.publish(a.app.sessions.single, driver: 'Rui');
    final track = info.track!;
    final after = await a.app.retime(
      before,
      track.copyWithFinish(track.finish.copyWith(width: 20)),
      await a.app.store.loadSamples(info.id),
    );
    expect(after.published!.driver, 'Rui');
    expect(after.published!.laps, hasLength(after.lapCount));
    expect(SessionInfo.fromJson(after.toJson()).toJson(), after.toJson());
    // A part of it that a friend gets is for the friend to publish.
    expect(
      after.part('x', startedAt: after.startedAt, timer: null).published,
      isNull,
    );
  });

  /// Ana and Rui are friends of Vlad, who can choose them.
  Future<(Phone, Phone, Phone)> team() async {
    access.email = 'ana@example.com';
    final ana = await signedIn('ana');
    access.email = 'rui@example.com';
    final rui = await signedIn('rui');
    access.email = 'vlad@example.com';
    final vlad = await signedIn('vlad');
    await befriend(vlad.sync, ana.sync);
    await befriend(vlad.sync, rui.sync);
    return (vlad, ana, rui);
  }

  Person person(Phone on, String name) {
    final f = on.sync.friends.people.firstWhere((f) => f.name == name);
    return (id: f.id, name: f.name);
  }

  test('changing drivers while recording', () async {
    final (vlad, ana, _) = await team();
    final tablet = await signedIn('tablet');
    final app = vlad.app;
    final kart = FakeDevice();
    await app.connect(kart);
    await app.selectTrack(KartSimulator.track);
    await app.startSession();
    // Ana starts: nobody drove a lap yet, so it stays one session.
    final first = app.live!.info.id;
    await app.changeDriver(person(vlad, 'ana'));
    expect(app.live!.info.id, first);
    kart.drive(0, 110);
    expect(app.liveDriver!.name, 'ana');
    // The recording goes on while the driver changes.
    final change = app.changeDriver(null);
    kart.drive(110, 111);
    await change;
    expect(app.liveDriver, isNull);
    kart.drive(111, 260);
    await app.changeDriver(person(vlad, 'ana'));
    // Compared with her own earlier laps, not with Vlad's.
    await app.live!.prepared;
    expect(app.live!.delta!.earlierBest!.lap.durationUs, closeTo(46.9e6, 2e3));
    kart.drive(260, 370);
    final last = (await app.stopSession())!;
    await app.disconnect();
    expect(vlad.sessions, hasLength(3));
    // No sample is lost or doubled.
    var samples = 0;
    for (final id in vlad.sessions) {
      samples += (await app.store.loadSamples(id)).length;
    }
    expect(samples, 370 * 25);
    final mine = app.sessions[1];
    expect(app.sessions.where(app.isMine).single.id, mine.id);
    expect(app.bestHere, mine.bestLapUs);

    // Known after a restart, before there was a connection.
    final again = await phone('vlad', vault: vlad.vault);
    expect(again.app.driverOf(last)!.name, 'ana');
    await again.sync.syncNow();
    expect(again.sync.problem, isNull);
    expect(again.sync.transfers.queued, isEmpty);
    // Everything stays with Vlad until Ana accepts.
    await ana.sync.syncNow();
    expect(ana.sessions, isEmpty);
    expect(ana.sync.transfers.received, hasLength(2));
    final offer = ana.sync.transfers.received.firstWhere(
      (o) =>
          o.info.lapCount == last.lapCount &&
          o.info.startedAt.isAfter(mine.startedAt),
    );
    expect(offer.from.name, 'vlad');
    expect(offer.info.bestLapUs, last.bestLapUs);
    await tablet.sync.syncNow();
    expect(tablet.sessions, hasLength(3));
    expect(tablet.app.sessions.where(tablet.app.isMine).single.id, mine.id);

    expect(await ana.sync.answer(offer, accept: true), isNull);
    await ana.sync.syncNow();
    final got = ana.app.sessions.single;
    expect(got.from, 'vlad');
    expect(got.shared, isFalse);
    expect(got.bestLapUs, last.bestLapUs);
    expect(
      await ana.app.dataFile(got.id).readAsBytes(),
      await again.app.dataFile(last.id).readAsBytes(),
    );
    final other = ana.sync.transfers.received.single;
    expect(await ana.sync.answer(other, accept: false), isNull);

    // Gone from all of Vlad's phones; the declined one is his to keep.
    await again.sync.syncNow();
    expect(again.sessions, isNot(contains(last.id)));
    expect(again.sessions, hasLength(2));
    await tablet.sync.syncNow();
    expect(tablet.sessions.toSet(), again.sessions.toSet());
    final declined = again.sync.transfers.sent.single;
    expect(declined.state, TransferState.declined);
    expect(await again.sync.takeBack(declined), isNull);
    expect(again.app.sessions.every(again.app.isMine), isTrue);
    await ana.sync.syncNow();
    expect(ana.sessions, hasLength(1));
  });

  test('handing over two parts of a saved session', () async {
    final (vlad, ana, rui) = await team();
    final app = vlad.app;
    final info = await vlad.drive(480);
    await app.share(info, true);
    final whole = app.sessions.single;
    final samples = await app.store.loadSamples(info.id);
    final laps = LapTimer.replay(info.track!, samples).laps;
    expect(laps, hasLength(10));
    // Vlad 1 to 3, Ana 4 to 6, Rui 7 and 8, Vlad 9 and 10.
    await app.offer(
      whole,
      samples,
      person(vlad, 'ana'),
      fromUs: laps[3].startUs,
      toUs: laps[5].endUs,
    );
    await app.offer(
      whole,
      samples,
      person(vlad, 'rui'),
      fromUs: laps[6].startUs,
      toUs: laps[7].endUs,
    );
    // Not twice.
    await app.offer(
      whole,
      samples,
      person(vlad, 'rui'),
      fromUs: laps[5].startUs,
    );
    expect(vlad.sync.transfers.queued, hasLength(2));
    await vlad.sync.syncNow();
    expect(vlad.sync.problem, isNull);

    Future<List<int>> times(Phone p, SessionInfo s) async {
      final timer = LapTimer.replay(
        s.track!,
        await p.app.store.loadSamples(s.id),
      );
      expect(s.lapCount, timer.laps.length);
      return [for (final l in timer.laps) l.durationUs];
    }

    List<int> were(int from, int to) => [
      for (final l in laps.sublist(from, to)) l.durationUs,
    ];
    await ana.sync.syncNow();
    final offer = ana.sync.transfers.received.single;
    expect(offer.info.lapCount, 3);
    expect(await ana.sync.answer(offer, accept: true), isNull);
    await ana.sync.syncNow();
    expect(await times(ana, ana.app.sessions.single), were(3, 6));

    // Rui has not answered: his part is still with Vlad.
    await vlad.sync.syncNow();
    expect(vlad.sessions, hasLength(2));
    expect(vlad.sessions, isNot(contains(info.id)));
    expect(app.dataFile(info.id).existsSync(), isFalse);
    expect(await times(vlad, app.sessions.last), were(0, 3));
    expect(await times(vlad, app.sessions.first), were(6, 10));
    expect(app.sessions.every((s) => s.shared), isTrue);
    expect(vlad.sync.transfers.sent.single.to.name, 'rui');

    // What is left can be offered again, but not the part that Rui has.
    final rest = app.sessions.first;
    final left = await app.store.loadSamples(rest.id);
    expect(app.offered(rest, left, null, null)!.to.name, 'rui');
    expect(app.offered(rest, left, laps[8].startUs, null), isNull);
    final before = app.sessions.last;
    await app.offer(
      before,
      await app.store.loadSamples(before.id),
      person(vlad, 'ana'),
    );
    await vlad.sync.syncNow();

    await rui.sync.syncNow();
    await rui.sync.answer(rui.sync.transfers.received.single, accept: true);
    await rui.sync.syncNow();
    expect(await times(rui, rui.app.sessions.single), were(6, 8));
    await vlad.sync.syncNow();
    expect(vlad.sessions, hasLength(2));
    expect(await times(vlad, app.sessions.last), were(0, 3));
    expect(await times(vlad, app.sessions.first), were(8, 10));

    await ana.sync.syncNow();
    await ana.sync.answer(ana.sync.transfers.received.single, accept: true);
    await ana.sync.syncNow();
    expect(await times(ana, ana.app.sessions.last), were(0, 3));
    await vlad.sync.syncNow();
    expect(await times(vlad, app.sessions.single), were(8, 10));
    expect(vlad.sync.transfers.outgoing, isEmpty);
    // The server has the same.
    expect((await signedIn('new')).sessions, vlad.sessions);
  });

  test('taking an offer back, and offering without a connection', () async {
    final (vlad, ana, _) = await team();
    final info = await vlad.drive(110);
    final samples = await vlad.app.store.loadSamples(info.id);
    final to = person(vlad, 'ana');
    await vlad.sync.syncNow();
    final port = http.port;
    await http.close(force: true);
    await vlad.app.offer(info, samples, to);
    await vlad.sync.syncNow();
    expect(vlad.sync.transfers.queued, hasLength(1));
    // Offline this is all on the phone.
    expect(await vlad.sync.takeBack(vlad.sync.transfers.queued.single), isNull);
    expect(vlad.app.isMine(info), isTrue);
    await vlad.app.offer(info, samples, to);
    await startServer(port);
    await vlad.sync.syncNow();
    final sent = vlad.sync.transfers.sent.single;
    await ana.sync.syncNow();
    final offer = ana.sync.transfers.received.single;
    expect(await vlad.sync.takeBack(sent), isNull);
    expect(await ana.sync.answer(offer, accept: true), contains('took'));
    await ana.sync.syncNow();
    expect(ana.sync.transfers.received, isEmpty);
    expect(ana.sessions, isEmpty);
    expect(vlad.sessions, [info.id]);

    // Too late to take back.
    await vlad.app.offer(info, samples, to);
    await vlad.sync.syncNow();
    await ana.sync.syncNow();
    await ana.sync.answer(ana.sync.transfers.received.single, accept: true);
    expect(
      await vlad.sync.takeBack(vlad.sync.transfers.sent.single),
      contains('already accepted'),
    );
    await vlad.sync.syncNow();
    expect(vlad.sessions, isEmpty);
    await ana.sync.syncNow();
  });

  test('a simulated session can change hands too', () async {
    final (vlad, ana, _) = await team();
    final info = await vlad.app.addExampleSession();
    await vlad.app.offer(
      info,
      await vlad.app.store.loadSamples(info.id),
      person(vlad, 'ana'),
    );
    await vlad.sync.syncNow();
    await ana.sync.syncNow();
    await ana.sync.answer(ana.sync.transfers.received.single, accept: true);
    await ana.sync.syncNow();
    expect(ana.app.sessions.single.simulated, isTrue);
    await vlad.sync.syncNow();
    expect(vlad.sessions, isEmpty);
    // Hers for good, and gone everywhere once she deletes it.
    access.email = 'ana@example.com';
    final tablet = await signedIn('tablet');
    expect(tablet.sessions, ana.sessions);
    await ana.app.deleteSession(ana.app.sessions.single);
    await ana.sync.syncNow();
    await tablet.sync.syncNow();
    expect(tablet.sessions, isEmpty);
  });

  test('sharing reaches the owner\'s other phone', () async {
    final a = await signedIn('a');
    final info = await a.drive(60);
    // Saved the way it was before sharing existed.
    expect(info.toJson().containsKey('shared'), isFalse);
    await a.app.share(info, true);
    await a.sync.syncNow();
    final b = await signedIn('b');
    expect(b.app.sessions.single.shared, isTrue);
    await b.app.share(b.app.sessions.single, false);
    await b.sync.syncNow();
    await a.sync.syncNow();
    expect(a.app.sessions.single.shared, isFalse);
  });

  test('simulated laps and the running session stay on the phone', () async {
    final a = await signedIn('a');
    await a.app.addExampleSession();
    final kart = FakeDevice();
    await a.app.connect(kart);
    await a.app.startSession();
    await a.sync.syncNow();
    final running = a.app.live!.info.id;
    await a.app.stopSession();
    await a.sync.syncNow();
    expect((await signedIn('b')).sessions, [running]);
  });

  test('shares at most two simulated sessions', () async {
    final ana = await signedIn('ana');
    final examples = <SessionInfo>[];
    for (var i = 0; i < 3; i++) {
      examples.add(await ana.app.addExampleSession());
    }
    Future<SessionInfo> share(int i, bool on) => ana.app.share(
      ana.app.sessions.firstWhere((s) => s.id == examples[i].id),
      on,
    );
    expect((await share(0, true)).shared, isTrue);
    expect((await share(1, true)).shared, isTrue);
    expect(ana.app.canShare(examples[2]), isFalse);
    expect((await share(2, true)).shared, isFalse);
    // Real sessions are not limited.
    expect((await ana.app.share(await ana.drive(60), true)).shared, isTrue);
    await ana.sync.syncNow();
    final tablet = await signedIn('tablet');
    expect(tablet.sessions, hasLength(3));

    access.email = 'friend@example.com';
    final vlad = await signedIn('vlad');
    await befriend(ana.sync, vlad.sync);
    List<String> seen() => [
      for (final s in vlad.sync.friends.people.single.sessions)
        if (s.info.simulated) s.info.id,
    ];
    expect(seen(), unorderedEquals([examples[0].id, examples[1].id]));
    final friend = vlad.sync.friends.people.single;
    expect(await vlad.sync.download(friend, examples[1]), isNull);

    // One place becomes free. Every phone keeps its own copy.
    access.email = 'vlad@example.com';
    expect((await share(0, false)).shared, isFalse);
    expect((await share(2, true)).shared, isTrue);
    await ana.sync.syncNow();
    expect(ana.sessions, hasLength(4));
    await tablet.sync.syncNow();
    expect(tablet.sessions, hasLength(4));
    expect(tablet.app.sessions.where((s) => s.shared), hasLength(3));
    await vlad.sync.syncNow();
    expect(seen(), unorderedEquals([examples[1].id, examples[2].id]));

    // Shared again after it was taken off the server.
    await share(2, false);
    await ana.sync.syncNow();
    expect((await share(0, true)).shared, isTrue);
    await ana.sync.syncNow();
    await vlad.sync.syncNow();
    expect(seen(), unorderedEquals([examples[0].id, examples[1].id]));
    expect(
      await vlad.sync.download(vlad.sync.friends.people.single, examples[0]),
      isNull,
    );
  });

  test('friend requests', () async {
    access.email = 'ana@example.com';
    final ana = await signedIn('ana');
    access.email = 'rui@example.com';
    final rui = await signedIn('rui');
    access.email = 'vlad@example.com';
    final vlad = await signedIn('vlad');
    final to = vlad.sync.friends.code!;
    expect(vlad.sync.friends.people, isEmpty);

    expect((await ana.sync.findPerson('AAAAAAAA')).$2, contains('Nobody'));
    final (found, problem) = await ana.sync.findPerson(to);
    expect(problem, isNull);
    expect((found!.name, found.tie), ('vlad', Tie.none));
    expect(await ana.sync.askFriend(to), isNull);
    expect(await rui.sync.askFriend(to), isNull);
    expect(ana.sync.friends.sent.single.name, 'vlad');
    expect(ana.sync.friends.people, isEmpty);

    // They wait, also after the app was closed.
    await vlad.sync.syncNow();
    final again = await phone('vlad', vault: vlad.vault);
    final (a, r) = switch (again.sync.friends.received) {
      [final a, final r] => (a, r),
      final other => fail('$other'),
    };
    expect((a.name, r.name), ('ana', 'rui'));
    expect(again.sync.friends.code, to);
    expect(await vlad.sync.answerFriend(a, accept: true), isNull);
    expect(await vlad.sync.answerFriend(r, accept: false), isNull);
    expect(vlad.sync.friends.received, isEmpty);
    expect(vlad.sync.friends.current.single.name, 'ana');

    // Rui is not told, and can still take it back.
    await rui.sync.syncNow();
    expect(rui.sync.friends.sent, hasLength(1));
    expect(
      await rui.sync.removeFriend(rui.sync.friends.sent.single.id),
      isNull,
    );
    expect(rui.sync.friends.sent, isEmpty);
    expect(
      await vlad.sync.answerFriend(r, accept: true),
      contains('took this request back'),
    );

    // What was downloaded outlives a friendship, but not as someone to choose.
    final info = await ana.drive(110);
    await ana.app.share(info, true);
    await ana.sync.syncNow();
    await vlad.sync.syncNow();
    final friend = vlad.sync.friends.people.single;
    expect(vlad.app.takers(null), [a]);
    expect(await vlad.sync.download(friend, info), isNull);
    expect(
      await ana.sync.removeFriend(ana.sync.friends.people.single.id),
      null,
    );
    expect(ana.sync.friends.people, isEmpty);
    await vlad.sync.syncNow();
    expect(vlad.sync.friends.current, isEmpty);
    expect(vlad.sync.friends.people.single.gone, isTrue);
    expect(vlad.app.takers(null), isEmpty);
    final later = await phone('vlad', vault: vlad.vault);
    expect(later.sync.friends.people.single.gone, isTrue);
  });

  test('says what is wrong when signing in fails', () async {
    final a = await phone('a');
    await a.sync.signIn('http://kart.example.com');
    expect(a.sync.problem, contains('Type an address'));
    access.managedOAuth = false;
    await a.sync.signIn(access.url);
    expect(a.sync.problem, contains('Managed OAuth'));
    access
      ..managedOAuth = true
      ..email = null;
    await a.sync.signIn(access.url);
    expect(a.sync.problem, contains('refused'));
    expect(a.sync.signedIn, isFalse);

    final cancel = SyncController(
      a.app,
      a.app.store,
      vault: MemoryVault(),
      browser: (_) => throw PlatformException(code: 'CANCELED'),
    );
    await cancel.signIn(access.url);
    expect(cancel.problem, 'Sign-in cancelled.');
    // An answer to a question this app did not ask.
    final forged = SyncController(
      a.app,
      a.app.store,
      vault: MemoryVault(),
      browser: (_) async => '${AccessLogin.redirect}?code=x&state=y',
    );
    await forged.signIn(access.url);
    expect(forged.problem, contains('interrupted'));
    cancel.dispose();
    forged.dispose();
  });

  test('says which server setting is wrong', () async {
    await http.close(force: true);
    http = await KartommyServer(
      AccessGuard(team: access.url, audience: 'typo'),
      Directory('${dir.path}/server'),
    ).start(InternetAddress.loopbackIPv4, 0);
    access.origin = http.port;
    final a = await phone('a');
    await a.sync.signIn(access.url);
    expect(a.sync.problem, contains('ACCESS_AUD is typo'));
    expect(a.sync.signedIn, isFalse);
  });

  test('deleting the account keeps what is on the phone', () async {
    final google = FakeService(access, 'google');
    final port = http.port;
    Future<void> own() async => http = await KartommyServer(
      null,
      Directory('${dir.path}/server'),
      signIn: SignInSettings(
        site: Uri.parse('http://127.0.0.1:$port'),
        google: google.service,
      ),
    ).start(InternetAddress.loopbackIPv4, port);
    await http.close(force: true);
    await own();
    Future<String> browser(Uri url) async {
      final browser = Browser(port);
      addTearDown(browser.close);
      final page = await browser.get('${url.path}?${url.query}');
      final sent = await browser.get('/oauth/google?t=${page.token}');
      final p = Uri.parse(sent.location!).queryParameters;
      var done = await browser.post('/oauth/google', {
        'id_token': google.note(p['nonce']!),
        'state': p['state']!,
      });
      if (!done.text.contains('You are signed in')) {
        done = await browser.post('/oauth/join', {
          't': done.token,
          'profile': 'private',
        });
      }
      return '${done.app}';
    }

    Future<(AppController, SyncController)> on(String name) async {
      final app = (await phone(name)).app;
      final sync = app.sync = SyncController(
        app,
        app.store,
        vault: MemoryVault(),
        browser: browser,
        isRecording: () => app.live != null,
      );
      addTearDown(sync.dispose);
      await sync.load();
      await sync.signIn('http://127.0.0.1:$port');
      expect(sync.problem, isNull);
      return (app, sync);
    }

    final (app, sync) = await on('a');
    expect(sync.friends.mine!.public, isFalse);
    final phoneA = phones.first;
    final kept = await phoneA.drive(110);
    final lost = await phoneA.drive(110);
    await app.share(kept, true);
    await sync.syncNow();
    final (other, otherSync) = await on('b');
    expect(other.sessions, hasLength(2));

    expect(await app.leaveInCloud(lost), isNull);
    expect([for (final s in app.onlyInCloud) s.id], [lost.id]);

    // Without a connection nothing changes.
    await http.close(force: true);
    expect(await sync.deleteAccount(), contains('No connection'));
    expect(sync.signedIn, isTrue);
    expect(app.sessions, hasLength(2));
    expect(app.sessions.any((s) => s.shared), isTrue);
    await own();

    expect(await sync.deleteAccount(), isNull);
    expect(sync.signedIn, isFalse);
    expect(sync.deleting, isFalse);
    expect([for (final s in app.sessions) s.id], [kept.id]);
    expect(app.sessions.single.shared, isFalse);
    expect(await app.store.dataFile(kept.id).exists(), isTrue);
    expect(
      Directory('${dir.path}/server/vlad@example.com').existsSync(),
      isFalse,
    );

    // The other phone keeps its own copies, and cannot delete it again.
    await otherSync.syncNow();
    expect(otherSync.needsSignIn, isTrue);
    expect(await otherSync.deleteAccount(), contains('it is gone'));
    expect(other.sessions, hasLength(2));

    // A new account starts with what is on the phone, shown to nobody.
    await sync.signIn('http://127.0.0.1:$port');
    expect(sync.problem, isNull);
    expect(sync.cloud!.sizes.keys, [kept.id]);
    expect([for (final s in app.sessions) s.id], [kept.id]);
  });

  test('says who can delete the account behind Cloudflare Access', () async {
    final a = await signedIn('a');
    final info = await a.drive(110);
    await a.sync.syncNow();
    expect(await a.sync.deleteAccount(), contains('Ask the owner'));
    expect(a.sync.signedIn, isTrue);
    await a.sync.syncNow();
    expect(a.sync.cloud!.sizes.keys, [info.id]);
  });

  test('the login moves from Cloudflare to the server itself', () async {
    final a = await signedIn('a');
    final info = await a.drive(110);
    await a.sync.syncNow();
    final old = a.vault.value!;

    // The owner takes Cloudflare Access away. The server keeps its address.
    final google = FakeService(access, 'google');
    final port = http.port;
    await http.close(force: true);
    final site = Uri.parse('http://127.0.0.1:$port');
    http = await KartommyServer(
      null,
      Directory('${dir.path}/server'),
      signIn: SignInSettings(site: site, google: google.service),
    ).start(InternetAddress.loopbackIPv4, port);
    Future<String> browser(Uri url) async {
      final browser = Browser(port);
      addTearDown(browser.close);
      final page = await browser.get('${url.path}?${url.query}');
      final sent = await browser.get('/oauth/google?t=${page.token}');
      final p = Uri.parse(sent.location!).queryParameters;
      final done = await browser.post('/oauth/google', {
        'id_token': google.note(p['nonce']!),
        'state': p['state']!,
      });
      return '${done.app}';
    }

    // The phone still has the login from Cloudflare, whose address is gone.
    final login = jsonDecode(old) as Map
      ..['server'] = '$site'
      ..['tokenEndpoint'] = '$site/cdn-cgi/access/oauth/token';
    final vault = MemoryVault()..value = jsonEncode(login);
    final sync = SyncController(
      a.app,
      a.app.store,
      vault: vault,
      browser: browser,
    );
    addTearDown(sync.dispose);
    await sync.load();
    await sync.syncNow();
    expect(sync.needsSignIn, isTrue);

    await sync.signIn('$site');
    expect(sync.problem, isNull);
    expect(sync.email, 'vlad@example.com');
    expect(a.sessions, [info.id]);
    expect(sync.cloud!.sizes.keys, [info.id]);

    // Signing out makes the key of this phone worthless.
    final phones = File('${dir.path}/server/phones.json');
    expect(jsonDecode(phones.readAsStringSync()), hasLength(1));
    await sync.signOut();
    for (var i = 0; i < 200; i++) {
      if ((jsonDecode(phones.readAsStringSync()) as Map).isEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(jsonDecode(phones.readAsStringSync()), isEmpty);
  });

  test('server addresses', () {
    expect(
      '${AccessLogin.parseServer(' kart.example.com ')}',
      'https://kart.example.com',
    );
    expect(
      '${AccessLogin.parseServer('https://kart.example.com/some/page')}',
      'https://kart.example.com',
    );
    for (final bad in [
      '',
      'http://kart.example.com',
      'https://a@b.c',
      'ftp://x',
    ]) {
      expect(AccessLogin.parseServer(bad), isNull, reason: bad);
    }
  });
}
