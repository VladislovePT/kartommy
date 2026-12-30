import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/pit_zone.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/backup.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/device/phone_files.dart';
import 'package:kartommy/ui/backup_screen.dart';
import 'package:kartommy/ui/session_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_device.dart';
import 'support/fonts.dart';
import 'support/kart_simulator.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// Somewhere outside the app.
class _Outside extends PhoneFiles {
  _Outside(this.folder, {this.canSave = true});

  final Directory folder;

  @override
  final bool canSave;

  File? chosen;
  final saved = <File>[], shared = <String>[];

  @override
  Future<bool> save(File file) async {
    final name = file.uri.pathSegments.last;
    saved.add(await file.copy('${folder.path}/$name'));
    return true;
  }

  @override
  Future<void> share(File file) async => shared.add(file.uri.pathSegments.last);

  @override
  Future<File?> pick(File copy, {bool any = false}) async {
    if (chosen == null) return null;
    await copy.parent.create(recursive: true);
    return chosen!.copy(copy.path);
  }
}

void main() {
  late Directory dir;

  setUpAll(loadFonts);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kartommy_backup');
    TrackMap.testTiles = SavedTiles();
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
  });
  tearDown(() {
    TrackMap.testTiles = null;
    dir.deleteSync(recursive: true);
  });

  Future<AppController> phone(String name) async {
    final app = AppController(Store(Directory('${dir.path}/$name')));
    await app.load();
    return app;
  }

  /// Session IDs are the time in milliseconds.
  Future<void> nextMoment() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  Future<SessionInfo> drive(AppController app) async {
    await nextMoment();
    final kart = FakeDevice();
    await app.connect(kart);
    await app.saveTrack(KartSimulator.track);
    await app.startSession();
    kart.drive(0, 150);
    final info = (await app.stopSession())!;
    await app.disconnect();
    return info;
  }

  Directory out() => Directory('${dir.path}/export');
  List<String> json(AppController app) => [
    for (final s in app.sessions) jsonEncode(s.toJson()),
  ];

  test('everything comes back on another phone, byte for byte', () async {
    final old = await phone('old');
    final first = await drive(old);
    await nextMoment();
    await old.addExampleSession();
    await old.setKart([first], '390 cc');
    await old.share(old.sessions.last, true);
    final zone = PitZone.box(39.6, -8.8, 30);
    await old.setPitZone(KartSimulator.track, zone);

    final file = await old.exportSessions(out());
    final backup = await Backup.read(file);
    expect(backup.complete, isTrue);
    expect(backup.unreadable, 0);

    final next = await phone('new');
    expect(next.missingFrom(backup), hasLength(2));
    expect(await next.restore(backup), 2);
    // Also after closing the app.
    for (final app in [next, await phone('new')]) {
      expect(json(app), json(old));
      expect(app.ownTracks.single.id, KartSimulator.track.id);
      expect(app.pitZone(KartSimulator.track)!.toJson(), zone.toJson());
      for (final s in old.sessions) {
        expect(
          await app.store.dataFile(s.id).readAsBytes(),
          await old.store.dataFile(s.id).readAsBytes(),
        );
      }
    }
  });

  test('restoring leaves what is on the phone alone', () async {
    final app = await phone('one');
    final kept = await drive(app), lost = await drive(app);
    final backup = await Backup.read(await app.exportSessions(out()));
    await app.deleteSession(lost);
    await app.setKart([kept], '270 cc');
    expect(app.missingFrom(backup).single.id, lost.id);
    expect(await app.restore(backup), 1);
    expect(app.sessions.map((s) => s.id), [lost.id, kept.id]);
    expect(app.sessions.last.kart, '270 cc');
    expect(await app.restore(backup), 0);
    expect(app.sessions, hasLength(2));
  });

  test('a session that was split does not come back whole', () async {
    final app = await phone('one');
    final whole = await drive(app);
    final backup = await Backup.read(await app.exportSessions(out()));
    // What is left after a friend accepted a part.
    final rest = whole.part(
      '${whole.id}_1-2',
      startedAt: whole.startedAt,
      timer: null,
    );
    await app.store.saveSession(rest);
    await app.deleteSession(whole);
    final again = await phone('one');
    expect(again.sessions.single.id, rest.id);
    expect(again.missingFrom(backup), isEmpty);
  });

  test('one session alone changes no tracks on the other phone', () async {
    final old = await phone('old');
    await drive(old);
    final one = await drive(old);
    await old.setPitZone(KartSimulator.track, PitZone.box(39.6, -8.8, 30));
    final file = await old.exportSessions(out(), only: one);
    expect(
      file.uri.pathSegments.last,
      matches(r'^KarTommy Demo circuit \d{4}-\d\d-\d\d \d\d\.\d\d\.zip$'),
    );
    final backup = await Backup.read(file);
    expect(backup.sessions.single.id, one.id);
    // For looking into pit stops later.
    expect(backup.pitZones, hasLength(1));
    final next = await phone('new');
    expect(await next.restore(backup), 1);
    expect(next.ownTracks, isEmpty);
    expect(next.ownPitZone(KartSimulator.track), isFalse);
    expect(next.sessions.single.track!.name, 'Demo circuit');
  });

  test('only two simulated sessions stay shared', () async {
    final old = await phone('old');
    for (var i = 0; i < 2; i++) {
      await nextMoment();
      await old.share(await old.addExampleSession(), true);
    }
    final backup = await Backup.read(await old.exportSessions(out()));
    final next = await phone('new');
    await nextMoment();
    await next.share(await next.addExampleSession(), true);
    expect(await next.restore(backup), 2);
    expect(next.sessions.where((s) => s.shared), hasLength(2));
  });

  group('a bad file', () {
    Future<String> problem(File file) async {
      try {
        await Backup.read(file);
      } on BackupProblem catch (e) {
        return e.text;
      }
      return 'none';
    }

    Future<File> zip(Map<String, String> files) async {
      final file = File('${dir.path}/made.zip');
      final archive = Archive();
      files.forEach((k, v) => archive.add(ArchiveFile.string(k, v)));
      return file.writeAsBytes(ZipEncoder().encode(archive));
    }

    String about(int format) => jsonEncode({
      'format': format,
      'madeAt': '2026-12-30T12:00:00Z',
      'complete': true,
    });

    test('is refused with the reason', () async {
      final text = File('${dir.path}/a.txt')..writeAsStringSync('Hello');
      expect(await problem(text), contains('not a file with KarTommy'));
      expect(
        await problem(File('${dir.path}/b')..createSync()),
        contains('not a file with KarTommy'),
      );
      expect(
        await problem(await zip({'photo.txt': 'x'})),
        contains('not a file with KarTommy'),
      );
      expect(
        await problem(await zip({'kartommy.json': about(2)})),
        contains('newer version'),
      );
      expect(
        await problem(await zip({'kartommy.json': '{'})),
        contains('damaged'),
      );
    });

    test('that was cut off is refused', () async {
      final app = await phone('one');
      await drive(app);
      final file = await app.exportSessions(out());
      final bytes = await file.readAsBytes();
      for (final part in [0.2, 0.6, 0.99]) {
        final cut = File('${dir.path}/cut.zip');
        await cut.writeAsBytes(bytes.sublist(0, (bytes.length * part).round()));
        expect(await problem(cut), contains('damaged'));
      }
    });

    test('with one damaged recording gives the others', () async {
      final app = await phone('one');
      final good = await drive(app);
      final bad = await drive(app);
      final file = await app.exportSessions(out());
      final bytes = await file.readAsBytes();
      // The newest is packed first. The middle of its recording:
      final name = latin1.encode('sessions/${bad.id}/data.rbx');
      final at = latin1.decode(bytes).indexOf(latin1.decode(name));
      bytes[at + 5000] ^= 0xFF;
      await file.writeAsBytes(bytes);
      final next = await phone('new');
      expect(await next.restore(await Backup.read(file)), 1);
      expect(next.sessions.single.id, good.id);
      expect((await phone('new')).sessions.single.id, good.id);
    });

    test('cannot write outside the sessions', () async {
      final app = await phone('one');
      final info = (await drive(app)).toJson();
      final backup = await Backup.read(
        await zip({
          'kartommy.json': about(1),
          for (final id in ['..', '.x', 'a b'])
            'sessions/$id/session.json': jsonEncode({...info, 'id': id}),
          'sessions/other/session.json': jsonEncode({...info, 'id': 'one'}),
          'sessions/../../x/session.json': jsonEncode(info),
          'sessions/new/session.json': '{"id":"new"}',
          'sessions/fine/session.json': jsonEncode({...info, 'id': 'fine'}),
        }),
      );
      expect(backup.sessions.single.id, 'fine');
      expect(backup.unreadable, 5);
    });
  });

  group('screens', () {
    void size(WidgetTester tester, Size size) {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = size * 2;
      addTearDown(tester.view.reset);
    }

    Future<void> shot(WidgetTester tester, String name) async {
      if (!screenshots) return;
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('shots/$name.png'),
      );
    }

    Future<void> open(WidgetTester tester, Widget screen) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: karTommyTheme(),
          home: screen,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('save all, then restore them', (tester) async {
      size(tester, const Size(393, 852));
      final outside = _Outside(dir);
      late AppController old, next;
      await tester.runAsync(() async {
        old = await phone('old');
        for (var i = 0; i < 3; i++) {
          await drive(old);
        }
        next = await phone('new');
      });
      old.files = next.files = outside;
      await open(tester, BackupScreen(old));
      expect(find.textContaining('3 sessions with'), findsOneWidget);
      await tester.tap(find.text('Save to a file'));
      await waitFor(tester, find.text('Saved.'));
      expect(find.text('Saved.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'backup');

      await open(tester, BackupScreen(next));
      expect(find.textContaining('no sessions on this phone'), findsOneWidget);
      // Changed their mind.
      await tester.tap(find.text('Choose a file'));
      await waitUntil(
        tester,
        () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
      );
      outside.chosen = outside.saved.single;
      await tester.tap(find.text('Choose a file'));
      await waitFor(tester, find.text('Restore 3 sessions?'));
      await tester.pump(const Duration(seconds: 1));
      await shot(tester, 'restore');
      await tester.tap(find.text('Restore').last);
      await waitFor(tester, find.text('3 sessions restored.'));
      expect(next.sessions, hasLength(3));

      outside.chosen = File('${dir.path}/x')..writeAsStringSync('no zip');
      await tester.tap(find.text('Choose a file'));
      final refused = find.textContaining('not a file with KarTommy');
      await waitFor(tester, refused);
      expect(refused, findsOneWidget);

      // A small phone with the largest messages.
      size(tester, const Size(320, 568));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('export one session, on an iPhone', (tester) async {
      size(tester, const Size(393, 852));
      late AppController app;
      late SessionInfo info;
      await tester.runAsync(() async {
        app = await phone('one');
        info = await app.addExampleSession();
      });
      final outside = _Outside(dir, canSave: false);
      app.files = outside;
      await open(tester, SessionScreen(app, info));
      await waitFor(tester, find.byIcon(Icons.more_horiz));
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Export to a file'));
      await waitFor(tester, find.text('Save or share'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Save to a file'), findsNothing);
      await shot(tester, 'export_session');
      await tester.tap(find.text('Save or share'));
      await waitUntil(tester, () => outside.shared.isNotEmpty);
      expect(
        outside.shared.single,
        startsWith('KarTommy ${batalha.layouts.first.name}'),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  });
}
