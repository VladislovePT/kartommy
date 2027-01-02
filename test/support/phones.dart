import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/server.dart';

import '../../server/test/fake_access.dart';

class MemoryVault implements LoginVault {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String? v) async => value = v;
}

/// Several phones that sign in to one real server, through a stand-in for
/// Cloudflare.
class Phones {
  late FakeAccess access;
  late Directory dir;
  late HttpServer http;

  /// The supported tracks on the server, none unless a test says so.
  Directory? tracks;
  StorageLimits storage = const StorageLimits();
  final cleanUp = <Future<void> Function()>[];

  /// Closes the app that is open on each phone.
  final _open = <String, Future<void> Function()>{};
  final _vaults = <String, MemoryVault>{};

  Future<void> startServer([int port = 0]) async {
    http = await KartommyServer(
      AccessGuard(team: access.url, audience: FakeAccess.audience),
      Directory('${dir.path}/server'),
      tracks: tracks,
      storage: storage,
      admins: const {'vlad@example.com'},
    ).start(InternetAddress.loopbackIPv4, port);
    access.origin = http.port;
  }

  Future<void> begin() async {
    // Flutter's tests otherwise answer every request themselves.
    HttpOverrides.global = null;
    dir = await Directory.systemTemp.createTemp('kartommy_phones');
    access = await FakeAccess.start();
    await startServer();
  }

  /// Closes the app on every phone.
  Future<void> closeApps() async {
    for (final f in cleanUp.reversed) {
      await f();
    }
    cleanUp.clear();
    _open.clear();
  }

  Future<void> finish() async {
    await closeApps();
    _vaults.clear();
    await http.close(force: true);
    await access.stop();
    // An app that was closed may still be finishing its last save.
    for (var tries = 0; ; tries++) {
      try {
        await dir.delete(recursive: true);
        return;
      } on FileSystemException {
        if (tries == 50) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  }

  /// Opens the app on the phone called [name]. The same name again is the same
  /// phone after the app was closed, still signed in.
  Future<AppController> phone(String name, {String? as}) async {
    // Two at once would write over each other's files.
    if (_open.remove(name) case final close?) {
      cleanUp.remove(close);
      await close();
    }
    final app = AppController(Store(Directory('${dir.path}/$name')));
    final again = _vaults.containsKey(name);
    final sync = app.sync = SyncController(
      app,
      app.store,
      vault: _vaults[name] ??= MemoryVault(),
      browser: (url) => access.approve(url),
      isRecording: () => app.live != null,
    );
    Future<void> close() async {
      app.sender.dispose();
      sync.dispose();
    }

    cleanUp.add(_open[name] = close);
    await app.load();
    await sync.load();
    if (again) return app;
    access.email = as ?? 'vlad@example.com';
    await sync.signIn(access.url);
    expect(sync.problem, isNull);
    return app;
  }
}

Future<void> until(bool Function() done, [String what = 'it']) async {
  for (var i = 0; !done(); i++) {
    if (i > 1000) fail('Waited too long for $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
