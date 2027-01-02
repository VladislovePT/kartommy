import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/sync/supported_tracks.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:kartommy_server/server.dart';
import 'package:kartommy_server/sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// A copy of [venue] as another track, about [north] metres away.
Map<String, dynamic> made(
  Venue venue,
  String id, {
  String? name,
  String? place,
  int version = 1,
  double north = 50000,
}) {
  final json = jsonDecode(jsonEncode(venue.toJson())) as Map<String, dynamic>;
  final up = north / 111319.49;
  for (final p in json['outline'] as List) {
    p[0] += up;
  }
  for (final c in json['corners'] as List) {
    c[1] += up;
  }
  for (final (i, t) in (json['layouts'] as List).indexed) {
    t['id'] = i == 0 ? id : '$id-reverse';
    t['name'] = name ?? id;
    for (final g in [t['finish'], ...t['sectors'] as List]) {
      g['lat'] += up;
    }
  }
  return json
    ..remove('pit')
    ..remove('timing')
    ..addAll({
      'id': id,
      'version': version,
      'name': name ?? id,
      'place': ?place,
    });
}

/// Two laps along [way] at 15 m/s, [side] metres beside it, from 60 m before the
/// start line to 30 m after it.
Iterable<Sample> _laps(List<(double, double)> way, double side) sync* {
  final (lat, lon) = way.first;
  final north = 111319.49, east = north * cos(lat * pi / 180);
  final points = [for (final (a, o) in way) toMetres(a, o, lat, lon)];
  final steps = <(Point<double>, Point<double>, double)>[];
  for (final (i, p) in points.indexed) {
    final to = points[(i + 1) % points.length] - p;
    steps.add((p, to, to.magnitude));
  }
  final lap = steps.fold(0.0, (sum, s) => sum + s.$3);
  var i = 0, before = 0.0;
  for (var k = 0; k * 0.6 < 2 * lap + 90; k++) {
    final at = lap - 60 + k * 0.6;
    while (before + steps[i % steps.length].$3 <= at) {
      before += steps[i++ % steps.length].$3;
    }
    final (p, to, length) = steps[i % steps.length];
    final f = (at - before) / length;
    yield Sample(
      timeUs: k * 40000,
      latitude: lat + (p.y + to.y * f - to.x / length * side) / north,
      longitude: lon + (p.x + to.x * f + to.y / length * side) / east,
      horizontalAccuracy: 0.4,
      satellites: 18,
      speed: 15,
    );
  }
}

void main() {
  final phones = Phones();
  late Directory folder;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('kartommy_tracks');
    phones.tracks = folder;
  });
  tearDown(() async {
    useDownloadedVenues(const []);
    await folder.delete(recursive: true);
  });

  void offer(Map<String, dynamic> track) =>
      File('${folder.path}/${track['id']}.json')
          .writeAsStringSync(jsonEncode(track));

  /// The server reads its tracks when it starts.
  Future<void> restart() async {
    final port = phones.http.port;
    await phones.http.close(force: true);
    await phones.startServer(port);
  }

  group('the tracks in server/tracks', () {
    final files = Directory('server/tracks').listSync().cast<File>();
    final all = [
      for (final f in files)
        Venue.fromJson(
          jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
        ),
    ];

    test('can be read by the app and fit together', () {
      for (final (i, v) in all.indexed) {
        expect(files[i].uri.pathSegments.last, '${v.id}.json');
        expect(Store.safeId.hasMatch(v.id), isTrue);
        final (lat, lon) = v.outline.first;
        for (final t in v.layouts) {
          for (final g in [t.finish, ...t.sectors]) {
            // Every line is on the outline.
            final near = v.outline.map(
              (p) => toMetres(p.$1, p.$2, g.latitude, g.longitude).magnitude,
            );
            expect(near.reduce((a, b) => a < b ? a : b), lessThan(20));
          }
        }
        for (final other in all.skip(i + 1)) {
          final (a, o) = other.outline.first;
          expect(toMetres(a, o, lat, lon).magnitude, greaterThan(1200));
        }
      }
      final ids = [
        for (final v in all)
          for (final t in v.layouts) t.id,
      ];
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('time a lap with all its sectors, both ways round', () {
      for (final v in all) {
        for (final (i, t) in v.layouts.indexed) {
          final way = i == 0 ? v.outline : v.outline.reversed.toList();
          // On the middle of the track, and near both edges.
          for (final side in [-3.0, 0.0, 3.0]) {
            final timer = LapTimer.replay(t, _laps(way, side));
            expect(timer.laps, hasLength(2), reason: '${t.id} $side');
            for (final lap in timer.laps) {
              expect(
                lap.sectorsUs.every((s) => s != null && s > 5000000),
                isTrue,
                reason: '${t.id} $side ${lap.sectorsUs}',
              );
            }
          }
        }
      }
    });

    test('are the same as in the app, or newer', () {
      for (final v in includedVenues) {
        final there = all.singleWhere((t) => t.id == v.id);
        expect(there.version, greaterThanOrEqualTo(v.version));
        if (there.version == v.version) {
          expect(jsonEncode(there.toJson()), jsonEncode(v.toJson()));
        }
      }
    });
  });

  test('knows which way round is the usual one', () {
    expect(batalha.clockwise, isTrue);
    final json = batalha.toJson();
    json['outline'] = (json['outline'] as List).reversed.toList();
    expect(Venue.fromJson(json).clockwise, isFalse);
  });

  group('with a server', () {
    setUp(phones.begin);
    tearDown(phones.finish);

    TrackOffer offered(AppController app, String id) =>
        app.supported.offers.singleWhere((o) => o.id == id);

    test(
      'a track is downloaded, stays without a connection and goes',
      () async {
        offer(made(leiria, 'evora', name: 'Kartódromo de Évora'));
        offer(made(leiria, 'faro', north: 90000));
        await restart();
        var app = await phones.phone('a');
        // Nothing comes by itself.
        expect(app.supported.offers, hasLength(2));
        expect(venues, includedVenues);

        expect(await app.sync!.downloadTrack(offered(app, 'evora')), isNull);
        await app.selectTrack(app.tracks.singleWhere((t) => t.id == 'evora'));
        expect(AppController.isBuiltIn(app.selectedTrack!), isTrue);

        await phones.closeApps();
        useDownloadedVenues(const []);
        await phones.http.close(force: true);
        app = await phones.phone('a');
        expect(app.selectedTrack!.name, 'Kartódromo de Évora');
        final venue = venues.last;
        expect(venue.id, 'evora');
        expect(app.supported.canRemove(venue), isTrue);
        expect(app.supported.canRemove(batalha), isFalse);

        // Also with lines that the user moved.
        await app.saveTrack(
          app.selectedTrack!.copyWithFinish(
            app.selectedTrack!.finish.copyWith(width: 20),
          ),
        );
        await app.removeDownload(venue);
        expect(app.selectedTrack, isNull);
        expect(app.ownTracks, isEmpty);
        expect(venues.map((v) => v.id), isNot(contains('evora')));
      },
    );

    test('needs no account, also for a newer version', () async {
      offer(made(leiria, 'evora'));
      // One server lets everybody have them, the other is behind Cloudflare.
      Future<HttpServer> open() => KartommyServer(
        null,
        Directory('${phones.dir.path}/open'),
        tracks: folder,
        signIn: SignInSettings(
          site: Uri.parse('https://kart.example.com'),
          google: LoginService.google('x'),
        ),
      ).start(InternetAddress.loopbackIPv4, 0);
      Future<SyncController> guest(AppController app, String server) async {
        final sync = SyncController(
          app,
          app.store,
          vault: MemoryVault(),
          guestServer: Uri.parse(server),
        );
        addTearDown(sync.dispose);
        await sync.load();
        return sync;
      }

      final app = AppController(Store(Directory('${phones.dir.path}/guest')));
      await app.load();
      final closed = await guest(app, phones.access.url);
      expect(await closed.refreshTracks(), contains('sign in first'));

      var http = await open();
      var sync = await guest(app, 'http://127.0.0.1:${http.port}');
      expect(await sync.refreshTracks(), isNull);
      expect(venues, includedVenues);
      expect(await sync.downloadTrack(offered(app, 'evora')), isNull);
      expect(venues.last.id, 'evora');
      await http.close(force: true);

      offer(made(leiria, 'evora', version: 2));
      http = await open();
      addTearDown(() => http.close(force: true));
      sync = await guest(app, 'http://127.0.0.1:${http.port}');
      expect(await sync.refreshTracks(), isNull);
      expect(venues.last.version, 2);
      expect(sync.signedIn, isFalse);
    });

    test('an update arrives with a sync, but keeps moved lines', () async {
      offer(batalha.toJson());
      offer(made(leiria, 'evora'));
      await restart();
      final app = await phones.phone('a');
      await app.sync!.downloadTrack(offered(app, 'evora'));
      await app.selectTrack(app.tracks.firstWhere((t) => t.id == 'evora'));
      final moved = batalha.layouts.last;
      await app.saveTrack(
        moved.copyWithFinish(moved.finish.copyWith(width: 22)),
      );
      await app.selectTrack(app.tracks.firstWhere((t) => t.id == 'evora'));

      final next = batalha.toJson()..['version'] = 2;
      next['layouts'] = [
        for (final t in batalha.layouts)
          t.copyWithFinish(t.finish.copyWith(width: 18)).toJson(),
      ];
      offer(next);
      offer(made(leiria, 'evora', name: 'Évora', version: 2));
      await restart();
      await app.sync!.syncNow();
      expect(app.sync!.problem, isNull);
      expect(venues.first.version, 2);
      expect(app.tracks.first.finish.width, 18);
      expect(app.tracks[1].finish.width, 22);
      expect(app.selectedTrack!.name, 'Évora');

      // An older one on the server changes nothing.
      offer(batalha.toJson());
      await restart();
      await app.sync!.syncNow();
      expect(venues.first.version, 2);
    });

    test('the track of a session comes along, unless it was removed', () async {
      offer(made(leiria, 'evora'));
      await restart();
      final app = await phones.phone('a');
      await app.store.saveSession(
        SessionInfo(
          id: 's1',
          startedAt: DateTime.utc(2026, 12, 30),
          deviceName: 'RaceBox',
          track: Venue.fromJson(made(leiria, 'evora')).layouts.first,
        ),
      );
      await app.load();
      await app.sync!.syncNow();
      expect(venues.last.id, 'evora');
      await app.removeDownload(venues.last);
      await app.sync!.syncNow();
      expect(venues, hasLength(includedVenues.length));
      // Asking for it still works.
      expect(await app.sync!.downloadTrack(offered(app, 'evora')), isNull);
      expect(venues.last.id, 'evora');
    });

    test('the layouts of a track come and go with it', () async {
      offer(made(leiria, 'evora', name: 'Évora'));
      offer(
        made(leiria, 'long', name: 'Évora, Long', north: 51000)
          ..['layoutOf'] = 'evora',
      );
      await restart();
      final app = await phones.phone('a');
      final tracks = app.supported;
      expect(tracks.mainOffers.map((o) => o.id), ['evora']);
      expect(tracks.layoutsOf(offered(app, 'evora')).single.id, 'long');
      expect(await app.sync!.downloadTrack(offered(app, 'evora')), isNull);
      final evora = venues.firstWhere((v) => v.id == 'evora');
      expect(mainVenues, hasLength(includedVenues.length + 1));
      expect(allLayouts(evora).map(layoutName), ['Main layout', 'Long']);

      // A new one arrives by itself, but not one that was taken off.
      await app.removeDownload(venues.firstWhere((v) => v.id == 'long'));
      offer(
        made(leiria, 'short', name: 'Évora, Short')..['layoutOf'] = 'evora',
      );
      await restart();
      await app.sync!.syncNow();
      expect(allLayouts(evora).map(layoutName), ['Main layout', 'Short']);
      await app.removeDownload(evora);
      expect(venues, includedVenues);
      await app.sync!.syncNow();
      expect(venues, includedVenues);
    });

    test('a track for a newer app is listed, not downloaded', () async {
      offer(made(leiria, 'evora')..['format'] = Venue.format + 1);
      await restart();
      final app = await phones.phone('a');
      expect(offered(app, 'evora').readable, isFalse);
      expect(app.supported.due({'evora'}), isEmpty);
      expect(await app.sync!.downloadTrack(offered(app, 'evora')), isNotNull);
      expect(venues, includedVenues);
    });
  });

  group('the page', () {
    setUpAll(loadFonts);
    setUp(() {
      TrackMap.testTiles = SavedTiles();
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => folder.path,
          );
    });
    tearDown(() => TrackMap.testTiles = null);

    testWidgets('finds a track, downloads it and opens it', (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(393, 852) * 2;
      addTearDown(tester.view.reset);
      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> shot(String name) async {
        if (!screenshots) return;
        await settle(tester);
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('shots/$name.png'),
        );
      }

      for (final v in includedVenues) {
        offer(v.toJson());
      }
      offer(
        made(
          leiria,
          'evora',
          name: 'Example track in Évora',
          place: 'Évora, Portugal',
        ),
      );
      offer(
        made(
          leiria,
          'sevilla',
          name: 'Example track in Seville',
          place: 'Seville, Spain',
          north: 90000,
        ),
      );
      late AppController app;
      await tester.runAsync(() async {
        await phones.begin();
        app = await phones.phone('a');
      });
      await tester.pumpWidget(KarTommyApp(app));
      await tester.tap(find.text('Tracks'));
      await settle(tester);
      await tester.ensureVisible(find.text('Find more tracks'));
      await settle(tester);
      await shot('tracks_tab');
      await tester.tap(find.text('Find more tracks'));
      await waitUntil(
        tester,
        () => find.text('Download').evaluate().length == 2,
      );
      await settle(tester);
      await shot('find_tracks');
      // The server got another one while the page was open.
      offer(made(leiria, 'faro', name: 'Example track in Faro', north: 130000));
      await tester.runAsync(restart);
      expect(find.text('Example track in Faro'), findsNothing);
      await tester.fling(
        find.text('Example track in Seville'),
        const Offset(0, 400),
        1000,
      );
      await waitUntil(
        tester,
        () => find.text('Example track in Faro').evaluate().isNotEmpty,
      );
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'evora');
      await tester.pump();
      // Accents do not matter.
      expect(find.text('Download'), findsOneWidget);
      await tester.tap(find.text('Download'));
      await waitUntil(tester, () => venues.length == 5);
      await tester.pump();
      expect(find.text('Download'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await tester.tap(find.text('Example track in Évora'));
      await waitUntil(
        tester,
        () => find.text('Use this track').evaluate().isNotEmpty,
      );
      await settle(tester);
      await tester.tap(find.byTooltip('Show menu'));
      await settle(tester);
      await tester.tap(find.text('Remove from my tracks'));
      await settle(tester);
      await tester.tap(find.text('Remove'));
      await waitUntil(tester, () => venues.length == 4);
      await settle(tester);
      expect(find.text('Download'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(phones.finish);
    });
  });
}
