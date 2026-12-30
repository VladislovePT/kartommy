import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/track.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/backup.dart';
import 'package:kartommy/data/racechrono.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/device/phone_files.dart';
import 'package:kartommy/ui/backup_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/kart_simulator.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

class _Files extends PhoneFiles {
  File? chosen;

  @override
  bool get canSave => true;

  @override
  Future<File?> pick(File copy, {bool any = false}) async {
    expect(any, isTrue);
    if (chosen == null) return null;
    await copy.parent.create(recursive: true);
    return chosen!.copy(copy.path);
  }
}

String line(String body) {
  final sum = body.codeUnits.fold(0, (a, b) => a ^ b);
  return '\$$body*${sum.toRadixString(16).toUpperCase().padLeft(2, '0')}';
}

/// The way RaceChrono 10.3.8 writes it.
String nmea(Iterable<Sample> samples) {
  String two(int n) => '$n'.padLeft(2, '0');
  String angle(double v, int digits) {
    final a = v.abs(), whole = a.floor();
    final minutes = ((a - whole) * 60).toStringAsFixed(5).padLeft(8, '0');
    return '${'$whole'.padLeft(digits, '0')}$minutes';
  }

  final out = StringBuffer();
  for (final s in samples) {
    final t = DateTime.fromMicrosecondsSinceEpoch(s.timeUs, isUtc: true);
    final time =
        '${two(t.hour)}${two(t.minute)}${two(t.second)}'
        '.${'${t.millisecond}'.padLeft(3, '0')}';
    final place =
        '${angle(s.latitude, 2)},${s.latitude < 0 ? 'S' : 'N'},'
        '${angle(s.longitude, 3)},${s.longitude < 0 ? 'W' : 'E'}';
    out
      ..write(
        line(
          'GPRMC,$time,A,$place,${(s.speed * 3600 / 1852).toStringAsFixed(2)},'
          '${s.heading.toStringAsFixed(2)},'
          '${two(t.day)}${two(t.month)}${two(t.year % 100)},,,',
        ),
      )
      ..write('\r\n')
      ..write(
        line(
          'GPGGA,$time,$place,3,${s.satellites},,'
          '${s.altitude.toStringAsFixed(2)},M,,M,,',
        ),
      )
      ..write('\r\n');
  }
  return out.toString();
}

void main() {
  late Directory dir;
  final start = DateTime.utc(2026, 10, 24, 16, 44, 8, 880);

  List<Sample> drive({DateTime? at, double seconds = 150}) {
    final sim = KartSimulator(startUs: (at ?? start).microsecondsSinceEpoch);
    return [for (var i = 0; i / 25 < seconds; i++) sim.sampleAt(i / 25)];
  }

  setUpAll(loadFonts);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kartommy_racechrono');
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<AppController> phone(String name) async {
    final app = AppController(Store(Directory('${dir.path}/$name')));
    await app.load();
    return app;
  }

  File text(String content) =>
      File('${dir.path}/drive.nmea')..writeAsStringSync(content);

  File zip(Map<String, String> files) {
    final archive = Archive();
    files.forEach((k, v) => archive.add(ArchiveFile.string(k, v)));
    return File('${dir.path}/drive.zip')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
  }

  group('NMEA', () {
    // An invented place.
    const rmc =
        'GPRMC,164408.880,A,3845.60000,N,00912.30000,W,10.00,349.91,241026,,,';
    const gga =
        'GPGGA,164408.880,3845.60000,N,00912.30000,W,3,14,,119.78,M,,M,,';

    test('is read with its units', () {
      final s = parseNmea('${line(rmc)}\r\n${line(gga)}\r\n').single;
      expect(s.timeUs, start.microsecondsSinceEpoch);
      expect(s.latitude, closeTo(38.76, 1e-9));
      expect(s.longitude, closeTo(-9.205, 1e-9));
      expect(s.speedKmh, closeTo(18.52, 1e-9));
      expect(s.heading, 349.91);
      expect(s.altitude, 119.78);
      expect(s.satellites, 14);
      expect(s.usable, isTrue);
    });

    test(
      'works in either order, without height, and from other satellites',
      () {
        expect(parseNmea('${line(gga)}\n${line(rmc)}').single.altitude, 119.78);
        expect(parseNmea(line(rmc)).single.usable, isTrue);
        expect(
          parseNmea(line(rmc.replaceFirst('GP', 'GN'))).single.usable,
          isTrue,
        );
      },
    );

    test('skips what is damaged or unknown', () {
      final good = line(rmc);
      expect(parseNmea(good.replaceFirst('3845.6', '3845.7')), isEmpty);
      expect(parseNmea(good.substring(0, 40)), isEmpty);
      for (final body in [
        'GPRMC,,V,,,,,,,241026,,,',
        'GPRMC,164408,A,x,N,1,W,1,1,241026,,,',
        'GPRMC,164408,A,3845.6,N,00912.3,W,1,1,,,,',
        'GPRMC',
        'GPGSV,1,1,01',
        '',
      ]) {
        expect(parseNmea(line(body)), isEmpty, reason: body);
      }
      final odd = parseNmea(line(rmc.replaceFirst('10.00,349.91', 'NaN,')))
          .single;
      expect((odd.speed, odd.heading), (0, 0));
    });

    test('without a position is not used for timing', () {
      expect(
        parseNmea(line(rmc.replaceFirst(',A,', ',V,'))).single.usable,
        isFalse,
      );
      expect(
        parseNmea('${line(rmc)}\n${line(gga.replaceFirst(',W,3,', ',W,0,'))}')
            .single
            .usable,
        isFalse,
      );
    });
  });

  test('a drive gets its track and the right lap times', () async {
    final app = await phone('one');
    await app.saveTrack(KartSimulator.track);
    final drives = await app.readRaceChrono(text(nmea(drive())));
    final added = await app.addDrives(drives);
    final info = added.single;
    expect(info.track!.id, KartSimulator.track.id);
    expect(info.deviceName, 'RaceChrono');
    expect(info.startedAt, start);
    expect(info.simulated, isFalse);
    expect(info.shared, isFalse);
    expect(info.lapCount, 3);
    expect(info.bestLapUs! / 1e6, closeTo(45.9, 0.31));
    // Also after closing the app.
    final again = await phone('one');
    expect(again.sessions.single.toJson(), info.toJson());
    final samples = await again.store.loadSamples(info.id);
    expect(samples, hasLength(150 * 25));
    expect(await again.addDrives(drives), isEmpty);
    expect(again.sessions, hasLength(1));
  });

  test('the direction that was driven decides between layouts', () async {
    final app = await phone('one');
    Track turned(Track t) => Track(
      id: 'turned',
      name: 'Turned',
      finish: t.finish.copyWith(heading: (t.finish.heading + 180) % 360),
    );
    await app.saveTrack(KartSimulator.track);
    // Chosen, but driven the other way round.
    await app.saveTrack(turned(KartSimulator.track));
    expect(app.selectedTrack!.id, 'turned');
    final read = await app.readRaceChrono(text(nmea(drive())));
    expect(read.single.info.track!.id, KartSimulator.track.id);
  });

  test('the chosen track wins when two have the same laps', () async {
    final app = await phone('one');
    const same = 'same';
    final t = KartSimulator.track;
    await app.saveTrack(t);
    await app.saveTrack(
      Track(id: same, name: 'Same', finish: t.finish, sectors: t.sectors),
    );
    final file = text(nmea(drive()));
    expect((await app.readRaceChrono(file)).single.info.track!.id, same);
    await app.selectTrack(t);
    expect((await app.readRaceChrono(file)).single.info.track!.id, t.id);
  });

  test('an unknown place is saved without a track', () async {
    final app = await phone('one');
    final read = await app.readRaceChrono(text(nmea(drive())));
    final info = (await app.addDrives(read)).single;
    expect(info.track, isNull);
    expect(info.lapCount, 0);
  });

  test('a zip gives every drive in it, newest first', () async {
    final app = await phone('one');
    final later = start.add(const Duration(hours: 2));
    final read = await app.readRaceChrono(
      zip({
        'a.nmea': nmea(drive(seconds: 5)),
        'folder/b.NMEA': nmea(drive(at: later, seconds: 5)),
        '__MACOSX/._a.nmea': 'x',
        'a_lap_list.ods': 'x',
      }),
    );
    expect(read.map((d) => d.info.startedAt), [later, start]);
  });

  test('other files are refused with the reason', () async {
    final app = await phone('one');
    Future<String> problem(File file) async {
      try {
        await app.readRaceChrono(file);
      } on BackupProblem catch (e) {
        return e.text;
      }
      return 'none';
    }

    for (final f in [
      text(''),
      text('Hello'),
      File('${dir.path}/photo')..writeAsBytesSync([0xFF, 0xD8, 0, 1]),
    ]) {
      expect(await problem(f), contains('as NMEA'));
    }
    expect(await problem(zip({'a.rcz': 'x'})), contains('as NMEA'));
    expect(
      await problem(zip({'kartommy.json': '{}'})),
      contains('under Restore'),
    );
    final whole = zip({'a.nmea': nmea(drive(seconds: 5))}).readAsBytesSync();
    final cut = File('${dir.path}/cut')
      ..writeAsBytesSync(whole.sublist(0, whole.length ~/ 2));
    expect(await problem(cut), contains('damaged'));
  });

  testWidgets('import on the backup page', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(393, 1000) * 2;
    addTearDown(tester.view.reset);
    final files = _Files();
    late AppController app;
    await tester.runAsync(() async {
      app = await phone('one');
      await app.saveTrack(
        Track(
          id: 'mine',
          name: batalha.name,
          finish: KartSimulator.track.finish,
        ),
      );
    });
    app.files = files;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: BackupScreen(app),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final button = find.text('Choose a RaceChrono file');
    Future<void> shot(String name) async {
      if (!screenshots) return;
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('shots/$name.png'),
      );
    }

    // Changed their mind.
    await tester.tap(button);
    await waitUntil(
      tester,
      () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
    );

    files.chosen = File('${dir.path}/x')..writeAsBytesSync(utf8.encode('no'));
    await tester.tap(button);
    await waitFor(tester, find.textContaining('no RaceChrono drive'));

    files.chosen = text(nmea(drive()));
    await tester.tap(button);
    await waitFor(tester, find.text('Import 1 session?'));
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.textContaining('${batalha.name}, 3 laps, best'),
      findsOneWidget,
    );
    await shot('import_question');
    await tester.tap(find.text('Import'));
    await waitFor(tester, find.text('1 session imported.'));
    expect(app.sessions, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    await shot('import');

    await tester.tap(button);
    await waitFor(tester, find.text('Already on this phone.'));
    expect(app.sessions, hasLength(1));

    // A small phone.
    tester.view.physicalSize = const Size(320, 568) * 2;
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
