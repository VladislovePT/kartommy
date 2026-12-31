import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';

import '../core/pit_zone.dart';
import '../core/venues.dart';
import 'store.dart';

/// Why a file cannot be restored, in words for the user.
class BackupProblem implements Exception {
  const BackupProblem(this.text);

  final String text;

  @override
  String toString() => text;
}

/// Sessions in a file, to keep or to pass on. It is an ordinary zip:
///   kartommy.json              what it is, with tracks and pit zones
///   sessions/ID/session.json   summary and track
///   sessions/ID/data.rbx       the messages from the RaceBox, unchanged
class Backup {
  const Backup({
    required this.file,
    required this.madeAt,
    required this.complete,
    required this.sessions,
    this.tracks = const [],
    this.pitZones = const {},
    this.unreadable = 0,
  });

  /// Raised when an older app could no longer read the file.
  static const format = 1;

  final File file;
  final DateTime madeAt;

  /// All sessions of a phone, not only some that were passed on.
  final bool complete;

  /// Newest first.
  final List<SessionInfo> sessions;

  /// Tracks that the user drew, or whose lines they moved.
  final List<SavedTrack> tracks;

  /// Pit zones that the user drew, by place.
  final Map<String, PitZone> pitZones;

  /// Sessions in the file that this version of the app cannot read.
  final int unreadable;

  static String _info(String id) => 'sessions/$id/session.json';
  static String _data(String id) => 'sessions/$id/data.rbx';

  /// Writes [sessions] of [store] to [to]. Runs beside the app, because packing
  /// long recordings takes a while.
  static Future<void> write(
    File to, {
    required Store store,
    required List<SessionInfo> sessions,
    required bool complete,
    List<SavedTrack> tracks = const [],
    Map<String, PitZone> pitZones = const {},
    String? version,
  }) async {
    final about = jsonEncode({
      'format': format,
      'app': ?version,
      'madeAt': DateTime.now().toUtc().toIso8601String(),
      'complete': complete,
      'tracks': [for (final t in tracks) t.toJson()],
      'pitZones': {
        for (final MapEntry(:key, :value) in pitZones.entries)
          key: value.toJson(),
      },
    });
    final parts = [
      for (final s in sessions)
        (s.id, jsonEncode(s.toJson()), store.dataFile(s.id).path),
    ];
    final path = to.path;
    await to.parent.create(recursive: true);
    await Isolate.run(() => _pack(path, about, parts));
  }

  static Future<void> _pack(
    String path,
    String about,
    List<(String, String, String)> parts,
  ) async {
    final zip = ZipFileEncoder()..create(path);
    try {
      zip.addArchiveFile(ArchiveFile.string('kartommy.json', about));
      for (final (id, info, data) in parts) {
        zip.addArchiveFile(ArchiveFile.string(_info(id), info));
        final file = File(data);
        if (await file.exists()) await zip.addFile(file, _data(id));
      }
    } finally {
      await zip.close();
    }
  }

  /// Looks into a file that the user chose. Throws a [BackupProblem].
  static Future<Backup> read(File file) {
    final path = file.path;
    return Isolate.run(
      () => _open(path, (zip) {
        final about = zip.find('kartommy.json');
        if (about == null) throw const BackupProblem(_other);
        final json = _json(about);
        final made = json['format'];
        if (made is! int) throw const BackupProblem(_other);
        if (made > format) {
          throw const BackupProblem(
            'This file is from a newer version of KarTommy. Update the app '
            'first.',
          );
        }
        final sessions = <SessionInfo>[];
        var unreadable = 0;
        for (final entry in zip) {
          final id = _sessionFile.firstMatch(entry.name)?[1];
          if (id == null) continue;
          try {
            final info = SessionInfo.fromJson(_json(entry));
            if (info.id != id || !Store.safeId.hasMatch(id)) {
              throw FormatException('Not a session', id);
            }
            sessions.add(info);
          } catch (_) {
            unreadable++;
          }
        }
        return Backup(
          file: File(path),
          madeAt: DateTime.parse(json['madeAt'] as String),
          complete: json['complete'] == true,
          sessions: sessions
            ..sort((a, b) => b.startedAt.compareTo(a.startedAt)),
          tracks: [
            for (final t in json['tracks'] as List? ?? const [])
              SavedTrack.fromJson(t as Map<String, dynamic>),
          ],
          pitZones: {
            for (final MapEntry(:key, :value)
                in (json['pitZones'] as Map? ?? const {}).entries)
              '$key': ?PitZone.parse(value),
          },
          unreadable: unreadable,
        );
      }),
    );
  }

  /// Puts the recordings of [ids] into [store], each one whole or not at all,
  /// and gives the sessions that worked.
  Future<Set<String>> unpack(Store store, Iterable<String> ids) {
    final path = file.path;
    final to = {for (final id in ids) id: store.dataFile(id).path};
    return Isolate.run(
      () => _open(path, (zip) {
        final done = <String>{};
        for (final MapEntry(key: id, value: data) in to.entries) {
          final tmp = File('$data.tmp');
          // A session can be known without its recording.
          final entry = zip.find(_data(id));
          if (entry != null) {
            tmp.parent.createSync(recursive: true);
            try {
              final bytes = entry.readBytes();
              if (bytes == null) continue;
              tmp.writeAsBytesSync(bytes, flush: true);
              tmp.renameSync(data);
            } on FileSystemException {
              // The phone is full, so the next ones will not fit either.
              if (tmp.existsSync()) tmp.deleteSync();
              throw const BackupProblem(
                'Could not save the sessions. Is there enough space?',
              );
            } catch (_) {
              // This recording is damaged. The others may be fine.
              continue;
            } finally {
              entry.clear();
            }
          }
          done.add(id);
        }
        return done;
      }),
    );
  }

  static final _sessionFile = RegExp(r'^sessions/([^/]+)/session\.json$');

  static const _other = 'This is not a file with KarTommy sessions.';

  static Map<String, dynamic> _json(ArchiveFile entry) =>
      jsonDecode(utf8.decode(entry.readBytes()!)) as Map<String, dynamic>;

  static T _open<T>(String path, T Function(Archive zip) use) {
    final start = File(path).openSync();
    final List<int> mark;
    try {
      mark = start.readSync(2);
    } finally {
      start.closeSync();
    }
    // Every zip starts with these letters.
    if (mark.length < 2 || mark[0] != 0x50 || mark[1] != 0x4B) {
      throw const BackupProblem(_other);
    }
    final input = InputFileStream(path);
    try {
      return use(ZipDecoder().decodeStream(input, verify: true));
    } on BackupProblem {
      rethrow;
    } catch (_) {
      throw const BackupProblem(
        'This file is damaged or not complete. Try to copy it again.',
      );
    } finally {
      input.closeSync();
    }
  }
}
