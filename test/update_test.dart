import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy/ui/licenses.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:kartommy/update/release.dart';
import 'package:kartommy/update/updater.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/saved_tiles.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// Sends every request to a server on this computer instead of to GitHub.
class _Detour extends HttpOverrides {
  _Detour(this.server);

  final HttpServer server;

  HttpClient open() =>
      createHttpClient(null)
        ..connectionFactory = (_, _, _) =>
            Socket.startConnect(server.address, server.port);
}

/// Signed in, or not, to a server that gives this answer about its version.
class _Sync extends SyncController {
  _Sync(super.local, super.store, this.told);

  final (String?, String?)? told;

  @override
  bool get signedIn => told != null;

  @override
  Future<(String?, String?)> serverVersion() async => told!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kartommy/update');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final apk = List.generate(300000, (i) => i * 7 % 256);

  late Directory dir;
  late HttpServer server;
  late Map<String, Object?> latest;
  late Map<String, Map<String, String>> serverFiles;
  late int status, downloads;
  late List<int> served;
  late List<Object?> installs;
  String? refusal, reason;

  Updater updater({bool canInstall = true, String installed = '1.20.0'}) =>
      Updater(
        installed: installed,
        folder: Directory('${dir.path}/update'),
        canInstall: canInstall,
        // Plain addresses, because the server here has no certificate.
        http: () => _Plain(_Detour(server).open()),
      );

  setUpAll(loadFonts);
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('kartommy');
    status = 200;
    downloads = 0;
    served = apk;
    installs = [];
    serverFiles = {
      'main': {'lib/server.dart': 'b2', 'test/server_test.dart': 't2'},
      '0123abc': {'lib/server.dart': 'b1', 'test/server_test.dart': 't1'},
      '089ac77': {'lib/server.dart': 'b2', 'test/server_test.dart': 't1'},
    };
    refusal = reason = null;
    latest = {
      'tag_name': 'v1.21.0',
      'body':
          '## New\r\n- **Ideal lap**\r\n- [Export](https://example.com) `csv`',
      'assets': [
        {'name': 'notes.txt', 'browser_download_url': 'https://github.com/n'},
        {
          'name': 'KarTommy-1.21.0.apk',
          'browser_download_url': 'https://github.com/file.apk',
          'size': apk.length,
          'digest': 'sha256:${sha256.convert(apk)}',
        },
      ],
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final answer = request.response..statusCode = status;
      if (request.uri.path.endsWith('.apk')) {
        downloads++;
        answer.add(served);
      } else if (request.uri.path.contains('/git/trees/')) {
        final name = request.uri.pathSegments.last;
        final files = serverFiles[name.replaceFirst(':server', '')];
        if (files == null) answer.statusCode = 404;
        answer.write(
          jsonEncode({
            'tree': [
              for (final MapEntry(:key, :value) in (files ?? {}).entries)
                {'path': key, 'type': 'blob', 'sha': value},
            ],
            'truncated': false,
          }),
        );
      } else {
        expect(
          request.uri.path,
          '/repos/VladislovePT/kartommy/releases/latest',
        );
        answer.write(jsonEncode(latest));
      }
      await answer.close();
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      installs.add(call.arguments);
      if (refusal case final code?) {
        throw PlatformException(code: code, message: reason);
      }
      return null;
    });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  test('versions compare number by number', () {
    bool newer(String a, String b) => AppRelease(version: a).isNewerThan(b);
    expect(newer('1.10.0', '1.9.0'), isTrue);
    expect(newer('1.9.0', '1.10.0'), isFalse);
    expect(newer('1.20.0', '1.20.0'), isFalse);
    expect(newer('1.20', '1.20.0'), isFalse);
    expect(newer('1.20.1', '1.20'), isTrue);
    expect(newer('2.0.0', '1.99.9'), isTrue);
  });

  test('reads a release, with or without the app', () {
    final release = AppRelease.parse(jsonEncode(latest));
    expect(release.version, '1.21.0');
    expect(release.notes, 'New\n• Ideal lap\n• Export csv');
    expect(release.file, Uri.parse('https://github.com/file.apk'));
    expect(release.size, apk.length);
    expect(AppRelease.parse('{"tag_name":"v2"}').file, isNull);
    expect(() => AppRelease.parse('[]'), throwsFormatException);
    expect(() => AppRelease.parse('{"tag_name":7}'), throwsFormatException);
  });

  test('finds, downloads once and installs', () async {
    final u = updater();
    await u.check();
    expect(u.step, UpdateStep.available);
    refusal = 'cancelled';
    await u.update();
    expect(u.step, UpdateStep.available);
    expect(u.problem, 'The update was not installed.');
    refusal = 'failed';
    reason = 'INSTALL_FAILED_INTERNAL_ERROR';
    await u.update();
    expect(
      u.problem,
      'Android could not install the update.\n\n'
      'Reason: INSTALL_FAILED_INTERNAL_ERROR',
    );
    refusal = null;
    await u.update();
    expect(u.step, UpdateStep.installing);
    expect(u.problem, isNull);
    expect(downloads, 1);
    expect(installs, hasLength(3));
    final file = File(installs.last! as String);
    expect(file.readAsBytesSync(), apk);
    // Kept until that version runs.
    await u.tidy();
    expect(file.existsSync(), isTrue);
    await updater(installed: '1.21.0').tidy();
    expect(file.existsSync(), isFalse);
  });

  test('never installs a damaged download', () async {
    final u = updater();
    await u.check();
    for (final bad in [apk.sublist(1), List.filled(apk.length, 0)]) {
      served = bad;
      await u.update();
      expect(u.step, UpdateStep.available);
      expect(u.problem, contains('damaged'));
    }
    status = 404;
    await u.update();
    expect(u.problem, contains('download stopped'));
    expect(installs, isEmpty);
  });

  test('nothing newer, and GitHub in trouble', () async {
    final u = updater(installed: '1.21.0');
    await u.check();
    expect(u.step, UpdateStep.upToDate);
    expect(u.release, isNull);
    status = 403;
    await u.check();
    expect(u.step, UpdateStep.idle);
    expect(u.problem, contains('in an hour'));
    status = 200;
    latest = {'message': 'Moved'};
    await u.check();
    expect(u.problem, contains('does not understand'));
    await server.close(force: true);
    await u.check();
    expect(u.problem, contains('Could not reach'));
  });

  test('knows whether the server is the latest, whatever the app is', () async {
    final u = updater(installed: '9.0.0');
    // Only its tests changed since.
    expect(await u.serverIsLatest('1.20.0 (089ac77)'), isTrue);
    expect(await u.serverIsLatest('1.19.0 (0123abc)'), isFalse);
    // A file that was added or taken away counts as well.
    serverFiles['main']!['lib/more.dart'] = 'c1';
    expect(await u.serverIsLatest('1.20.0 (089ac77)'), isFalse);
    // Not known: another commit, no commit, GitHub in trouble or no network.
    expect(await u.serverIsLatest('1.20.0 (fffffff)'), isNull);
    expect(await u.serverIsLatest('1.20.0'), isNull);
    status = 403;
    expect(await u.serverIsLatest('1.20.0 (089ac77)'), isNull);
    await server.close(force: true);
    expect(await u.serverIsLatest('1.20.0 (089ac77)'), isNull);
  });

  test('a check that nobody asked for keeps trouble to itself', () async {
    final u = updater();
    status = 500;
    await u.check(quiet: true);
    expect(u.step, UpdateStep.idle);
    expect(u.problem, isNull);
    await server.close(force: true);
    await u.check(quiet: true);
    expect(u.problem, isNull);
  });

  testWidgets('asks to update when the app opens', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(393, 852) * 2;
    addTearDown(tester.view.reset);
    TrackMap.testTiles = SavedTiles();
    addTearDown(() => TrackMap.testTiles = null);
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(Updater u) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        KarTommyApp(AppController(Store(dir))..updater = u),
      );
    }

    final question = find.text('Update to 1.21.0?');
    // The same version, a release without the app, and an iPhone.
    await open(updater(installed: '1.21.0'));
    await settle();
    expect(question, findsNothing);
    await open(updater(canInstall: false));
    await settle();
    expect(question, findsNothing);
    final assets = latest['assets'];
    latest['assets'] = const <Object?>[];
    await open(updater());
    await settle();
    expect(question, findsNothing);
    latest['assets'] = assets;
    // Already on another page when the answer comes.
    await open(updater());
    await tester.tap(find.byTooltip('Settings'));
    await settle();
    expect(question, findsNothing);

    await open(updater());
    await settle();
    expect(question, findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
    if (screenshots) {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/update_question.png'),
      );
    }
    await tester.tap(find.text('Later'));
    await settle();
    expect(question, findsNothing);
    expect(downloads, 0);

    await open(updater());
    await settle();
    await tester.tap(find.text('Update'));
    for (var i = 0; i < 20 && installs.isEmpty; i++) {
      await settle();
    }
    expect(find.text('Version 1.21.0 is out'), findsOneWidget);
    expect(installs, hasLength(1));
  });

  testWidgets('the About page', (tester) async {
    addLicenses();
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(393, 980) * 2;
    addTearDown(tester.view.reset);
    TrackMap.testTiles = SavedTiles();
    addTearDown(() => TrackMap.testTiles = null);

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) async {
      if (!screenshots) return;
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/$name.png'),
      );
    }

    Future<void> open(Updater u, {(String?, String?)? server}) async {
      final app = AppController(Store(dir))..updater = u;
      app.sync = _Sync(app, app.store, server);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(KarTommyApp(app));
      await tester.tap(find.byTooltip('Settings'));
      await settle();
      await shot('settings');
      await tester.scrollUntilVisible(find.text('About'), 100);
      await settle();
      await tester.tap(find.text('About'));
      await settle();
    }

    final newer = latest['tag_name'];
    latest['tag_name'] = 'v1.20.0';
    final older = find.textContaining('A newer server version is out.');
    final same = find.text('This is the latest server version.');
    await open(updater());
    expect(find.text('Server not connected'), findsOneWidget);
    await open(updater(), server: (null, 'No connection to the server.'));
    expect(find.text('Server version unknown'), findsOneWidget);
    expect(find.text('No connection to the server.'), findsOneWidget);
    await open(updater(), server: ('1.19.0 (0123abc)', null));
    expect(find.text('Server 1.19.0 (0123abc)'), findsOneWidget);
    expect(older, findsOneWidget);
    expect(same, findsNothing);
    await shot('about_server_older');
    await open(updater(), server: ('1.20.0 (089ac77)', null));
    latest['tag_name'] = newer;
    expect(find.text('Version 1.20.0'), findsOneWidget);
    expect(find.text('Server 1.20.0 (089ac77)'), findsOneWidget);
    expect(older, findsNothing);
    expect(same, findsOneWidget);
    await shot('about');
    await tester.tap(find.text('Map credits'));
    await settle();
    expect(find.textContaining('Powered by Esri'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await settle();
    await tester.tap(find.text('Licenses'));
    await settle();
    await shot('licenses');
    for (final (name, words) in const [
      ('KarTommy', 'PolyForm Noncommercial'),
      ('Barlow font', 'Barlow Project Authors'),
    ]) {
      final row = find.widgetWithText(ListTile, name);
      await tester.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(row);
      await settle();
      expect(find.textContaining(words), findsWidgets);
      await shot('license_${name.split(' ').first}');
      await tester.pageBack();
      await settle();
    }
    await tester.pageBack();
    await settle();
    await tester.tap(find.text('Check for updates'));
    await settle();
    expect(find.text('Version 1.21.0 is out'), findsOneWidget);
    expect(find.text('Check for updates'), findsNothing);
    await shot('about_update');
    refusal = 'signature';
    await tester.tap(find.textContaining('Update ('));
    for (var i = 0; i < 20 && installs.isEmpty; i++) {
      await settle();
    }
    await settle();
    expect(find.textContaining('signed with another key'), findsOneWidget);
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      tester.view.physicalSize = size * 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await settle();
    }
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.physicalSize = const Size(393, 980) * 2;

    // An iPhone only hears about it, and a release may come without the app.
    await open(updater(canInstall: false));
    await tester.tap(find.text('Check for updates'));
    await settle();
    expect(find.textContaining('An iPhone does not let'), findsOneWidget);
    expect(find.textContaining('Update ('), findsNothing);
    latest['assets'] = const <Object?>[];
    await open(updater());
    await tester.tap(find.text('Check for updates'));
    await settle();
    expect(find.textContaining('no app file on GitHub yet'), findsOneWidget);
    expect(find.text('Check for updates'), findsOneWidget);
  });
}

/// Asks for the same address without encryption.
class _Plain implements HttpClient {
  _Plain(this._inner);

  final HttpClient _inner;

  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      _inner.getUrl(url.replace(scheme: 'http'));

  @override
  set connectionTimeout(Duration? time) => _inner.connectionTimeout = time;

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
