import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/sync/access_login.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/server.dart';

import '../server/test/fake_access.dart';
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

  Future<void> startServer([int port = 0]) async {
    http = await KartommyServer(
      AccessGuard(team: access.url, audience: FakeAccess.audience),
      Directory('${dir.path}/server'),
    ).start(InternetAddress.loopbackIPv4, port);
    access.origin = http.port;
  }

  setUp(() async {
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
    expect(a.sync.problem, contains('cannot be reached'));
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
