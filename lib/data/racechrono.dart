import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import '../core/lap_timer.dart';
import '../core/racebox_protocol.dart';
import '../core/sample.dart';
import '../core/track.dart';
import 'backup.dart';
import 'store.dart';

/// A drive from RaceChrono, turned into a session of this app.
class RaceChronoDrive {
  const RaceChronoDrive(this.info, this.recording);

  /// With the track it was driven on, when that is known, and its laps.
  final SessionInfo info;

  /// As if the RaceBox had sent it.
  final Uint8List recording;

  static const deviceName = 'RaceChrono';

  /// Reads a .nmea file, or a zip with some in it. The track is the one of
  /// [tracks] with the most laps, and the first of those. Throws a
  /// [BackupProblem].
  static Future<List<RaceChronoDrive>> read(File file, List<Track> tracks) {
    final path = file.path;
    return Isolate.run(() {
      final drives = <String, RaceChronoDrive>{};
      for (final text in _texts(path)) {
        final samples = parseNmea(text);
        if (!samples.any((s) => s.usable)) continue;
        final drive = _drive(samples, tracks);
        drives[drive.info.id] = drive;
      }
      if (drives.isEmpty) throw const BackupProblem(_none);
      return [...drives.values]
        ..sort((a, b) => b.info.startedAt.compareTo(a.info.startedAt));
    });
  }

  static const _none =
      'There is no RaceChrono drive in this file. Export the session from '
      'RaceChrono as NMEA, and choose the .nmea file or a zip with it.';

  static Iterable<String> _texts(String path) sync* {
    final bytes = File(path).readAsBytesSync();
    // Every zip starts with these letters.
    if (bytes.length < 2 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      yield latin1.decode(bytes);
      return;
    }
    final texts = <String>[];
    try {
      final zip = ZipDecoder().decodeBytes(bytes, verify: true);
      if (zip.find('kartommy.json') != null) {
        throw const BackupProblem(
          'This is a file from KarTommy. Open it under Restore.',
        );
      }
      for (final entry in zip) {
        final name = entry.name.toLowerCase();
        // A Mac adds hidden files with the same ending.
        if (!entry.isFile ||
            !name.endsWith('.nmea') ||
            name.startsWith('__macosx/')) {
          continue;
        }
        texts.add(latin1.decode(entry.readBytes()!));
      }
    } on BackupProblem {
      rethrow;
    } catch (_) {
      throw const BackupProblem(
        'This file is damaged or not complete. Try to copy it again.',
      );
    }
    yield* texts;
  }

  static RaceChronoDrive _drive(List<Sample> samples, List<Track> tracks) {
    final first = samples.firstWhere((s) => s.usable);
    Track? track;
    LapTimer? timer;
    for (final t in tracks) {
      final away = toMetres(
        t.finish.latitude,
        t.finish.longitude,
        first.latitude,
        first.longitude,
      );
      if (away.magnitude > 5000) continue;
      final laps = LapTimer.replay(t, samples);
      if (laps.laps.length > (timer?.laps.length ?? 0)) {
        track = t;
        timer = laps;
      }
    }
    final recording = BytesBuilder(copy: false);
    for (final s in samples) {
      recording.add(RaceBoxProtocol.frame(0xFF, 0x01, encodeLiveData(s)));
    }
    return RaceChronoDrive(
      SessionInfo(
        // The same file gives the same session, so it is not added twice.
        id: '${first.timeUs ~/ 1000}',
        startedAt: DateTime.fromMicrosecondsSinceEpoch(
          first.timeUs,
          isUtc: true,
        ),
        deviceName: deviceName,
      ).withLaps(track, timer),
      recording.takeBytes(),
    );
  }
}

/// The readings in NMEA 0183 text. RaceChrono writes two lines for each: RMC has
/// the time, place, speed and direction, and GGA the height and satellites.
/// Damaged lines and all others are skipped.
List<Sample> parseNmea(String text) {
  final samples = <Sample>[];
  List<String>? rmc, gga;
  void finish() {
    if (rmc case final r?) {
      if (_sample(r, gga?[1] == r[1] ? gga : null) case final s?) {
        samples.add(s);
      }
    }
    rmc = gga = null;
  }

  for (final line in const LineSplitter().convert(text)) {
    final f = _fields(line);
    // The first two letters say which satellites were used.
    if (f == null || f[0].length != 5) continue;
    final List<String>? other;
    switch (f[0].substring(2)) {
      case 'RMC' when f.length >= 10:
        if (rmc != null) finish();
        rmc = f;
        other = gga;
      case 'GGA' when f.length >= 10:
        gga = f;
        other = rmc;
      default:
        continue;
    }
    if (other?[1] == f[1]) finish();
  }
  finish();
  return samples;
}

/// Null when the line is damaged.
List<String>? _fields(String line) {
  final start = line.indexOf(r'$'), star = line.lastIndexOf('*');
  if (start < 0 || star < start || line.length < star + 3) return null;
  var sum = 0;
  for (var i = start + 1; i < star; i++) {
    sum ^= line.codeUnitAt(i);
  }
  if (int.tryParse(line.substring(star + 1, star + 3), radix: 16) != sum) {
    return null;
  }
  return line.substring(start + 1, star).split(',');
}

final _time = RegExp(r'^(\d\d)(\d\d)(\d\d)(?:\.(\d{1,6}))?$');
final _date = RegExp(r'^(\d\d)(\d\d)(\d\d)$');

Sample? _sample(List<String> rmc, List<String>? gga) {
  final time = _time.firstMatch(rmc[1]), date = _date.firstMatch(rmc[9]);
  final lat = _degrees(rmc[3], rmc[4]), lon = _degrees(rmc[5], rmc[6]);
  if (time == null || date == null || lat == null || lon == null) return null;
  int at(RegExpMatch m, int group) => int.parse(m[group]!);
  return Sample(
    timeUs:
        DateTime.utc(
          2000 + at(date, 3),
          at(date, 2),
          at(date, 1),
          at(time, 1),
          at(time, 2),
          at(time, 3),
        ).microsecondsSinceEpoch +
        int.parse((time[4] ?? '').padRight(6, '0')),
    latitude: lat,
    longitude: lon,
    positionValid: rmc[2] == 'A' && gga?[6] != '0',
    // From knots.
    speed: _number(rmc[7]) * 1852 / 3600,
    heading: _number(rmc[8]),
    satellites: (int.tryParse(gga?[7] ?? '') ?? 0).clamp(0, 255),
    altitude: _number(gga?[9]),
  );
}

/// Empty when RaceChrono did not know it.
double _number(String? text) {
  final v = double.tryParse(text ?? '');
  return v == null || !v.isFinite ? 0 : v;
}

/// "3939.82168" and "N" are 39 degrees and 39.82168 minutes.
double? _degrees(String value, String side) {
  final v = double.tryParse(value);
  if (v == null || !v.isFinite) return null;
  final whole = v ~/ 100;
  final degrees = whole + (v - whole * 100) / 60;
  return switch (side) {
    'N' || 'E' when degrees <= 180 => degrees,
    'S' || 'W' when degrees <= 180 => -degrees,
    _ => null,
  };
}
