import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:kartommy_recording/recording.dart';

import 'profile.dart';

/// One track or session summary, or the mark that it was deleted.
class Item {
  const Item(this.rev, this.value, this.size);

  /// How much room it takes here, in bytes.
  final int size;

  /// Goes up with every change, so that a phone sees what is new to it.
  final int rev;

  /// Null once deleted. The mark stays, so that other phones delete it too.
  final Object? value;
}

/// The recording of a session as it is on the server.
class Recording {
  const Recording(this.file, this.size, this.length);

  final File file;

  /// How much room it takes here.
  final int size;

  /// How long it is on the phone.
  final int length;

  bool get packed => file.path.endsWith(Archive._packed);

  static Future<Recording> _of(File file) async {
    final size = await file.length();
    if (!file.path.endsWith(Archive._packed)) {
      return Recording(file, size, size);
    }
    final start = BytesBuilder();
    await file.openRead(0, packedStart).forEach(start.add);
    return Recording(file, size, unpackedLength(start.takeBytes()));
  }

  /// All of it as the phone sent it, or only the bytes [from] up to [to].
  Stream<List<int>> read([int from = 0, int? to]) async* {
    if (!packed) {
      yield* file.openRead(from, to);
      return;
    }
    final path = file.path;
    yield await Isolate.run(
      () => unpack(File(path).readAsBytesSync(), from, to),
    );
  }
}

/// The person has no room left for a recording.
class StorageFull implements Exception {
  const StorageFull();
}

/// The person has more tracks and sessions than anyone drives.
class TooManyItems implements Exception {
  const TooManyItems();
}

/// Everything of one person:
///   track/ID.json, session/ID.json   the item with its revision
///   data/ID.ktr                      the recording of a session, made small
///   data/ID.rbx                      one that is still as the phone sent it
///   profile.json                     what friends see: name, links, picture
///   photo.jpg                        that picture
class Archive {
  Archive._(
    this.root,
    this._items,
    this._name,
    this._profile,
    this._recordings,
  );

  final Directory root;
  final Map<String, Item> _items;
  final Map<String, Recording> _recordings;
  String? _name;
  Profile _profile;
  Future<void> _last = Future.value();

  static const kinds = ['track', 'session'];

  /// How long a recording can be, also when it comes packed.
  static const maxLength = 100 * 1000 * 1000;
  static const _packed = '.ktr', _plain = '.rbx';
  static final _id = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,99}$');

  /// Whether an ID from outside is safe to use as a file name.
  static bool validId(String id) => _id.hasMatch(id);

  static Future<Archive> open(Directory root) async {
    final items = <String, Item>{};
    for (final kind in kinds) {
      final dir = Directory('${root.path}/$kind');
      await dir.create(recursive: true);
      await for (final file in dir.list()) {
        if (file is! File || !file.path.endsWith('.json')) continue;
        final name = file.uri.pathSegments.last;
        final id = name.substring(0, name.length - 5);
        final json = jsonDecode(await file.readAsString()) as Map;
        items['$kind/$id'] = Item(
          json['rev'] as int,
          json['value'],
          await file.length(),
        );
      }
    }
    final data = Directory('${root.path}/data');
    await data.create();
    final recordings = <String, Recording>{};
    await for (final file in data.list()) {
      if (file is! File) continue;
      final name = file.uri.pathSegments.last;
      if (!name.endsWith(_packed) && !name.endsWith(_plain)) continue;
      final id = name.substring(0, name.length - _packed.length);
      try {
        final recording = await Recording._of(file);
        // Both are there when the server stopped just before it deleted one.
        if (recordings[id]?.packed ?? false) continue;
        recordings[id] = recording;
      } on FormatException catch (e) {
        stderr.writeln('Could not read ${file.path}: $e');
      }
    }
    final file = _profileFile(root);
    final about = await file.exists()
        ? jsonDecode(await file.readAsString()) as Map
        : const {};
    return Archive._(
      root,
      items,
      about['name'] as String?,
      Profile.fromJson(about),
      recordings,
    );
  }

  static File _profileFile(Directory root) => File('${root.path}/profile.json');

  /// The name that friends see. Null until the person chose one.
  String? get name => _name;

  Profile get profile => _profile;

  File get photo => File('${root.path}/photo.jpg');

  /// Phones from before there were profiles change only the name.
  Future<void> rename(String name) =>
      _inOrder(() => _saveProfile(name, _profile));

  /// Without [changesPhoto] the picture stays. Otherwise [newPhoto] takes its
  /// place, or nothing when that is null.
  Future<void> setProfile(
    String name, {
    required Map<String, String> links,
    required Map<String, String>? track,
    required bool public,
    bool changesPhoto = false,
    List<int>? newPhoto,
  }) => _inOrder(() async {
    var rev = _profile.photo;
    if (changesPhoto) {
      rev = newPhoto == null ? null : _profile.nextPhoto;
      if (newPhoto != null) {
        final tmp = File('${photo.path}.tmp');
        await tmp.writeAsBytes(newPhoto, flush: true);
        await tmp.rename(photo.path);
      }
    }
    await _saveProfile(
      name,
      Profile(links: links, photo: rev, track: track, public: public),
    );
    if (rev == null && await photo.exists()) await photo.delete();
  });

  /// Whether everyone here can open the profile, and not only friends.
  Future<void> setPublic(bool public) => _inOrder(
    () => _saveProfile(
      _name,
      Profile(
        links: _profile.links,
        photo: _profile.photo,
        track: _profile.track,
        public: public,
      ),
    ),
  );

  Future<void> _saveProfile(String? name, Profile profile) async {
    await _write(_profileFile(root), {'name': ?name, ...profile.toJson()});
    _name = name;
    _profile = profile;
  }

  /// Writes to a second file first, so that a crash leaves no half file.
  static Future<void> _write(File file, Object json) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(file.path);
  }

  /// Every session that is not deleted, by ID.
  Iterable<(String, Map<dynamic, dynamic>)> get sessions sync* {
    for (final MapEntry(:key, value: item) in _items.entries) {
      if (item.value case final Map<dynamic, dynamic> value
          when key.startsWith('session/')) {
        yield (key.split('/').last, value);
      }
    }
  }

  /// The sessions that the person shares, complete with their recording.
  Iterable<Map<dynamic, dynamic>> get shared sync* {
    for (final MapEntry(:key, value: item) in _items.entries) {
      if (key.startsWith('session/') &&
          sharedData(key.split('/').last) != null) {
        yield item.value as Map;
      }
    }
  }

  /// The recording of a session, if its owner shares it.
  Recording? sharedData(String id) {
    final value = _items['session/$id']?.value;
    if (value is! Map || value['shared'] != true) return null;
    return _recordings[id];
  }

  Item? operator [](String key) => _items[key];

  Recording? data(String id) => _recordings[id];

  File _file(String id, String kind) => File('${root.path}/data/$id$kind');

  /// How much room each recording takes, by session.
  Map<String, int> get sizes => {
    for (final MapEntry(:key, :value) in _recordings.entries) key: value.size,
  };

  /// Recordings, tracks and the summaries of sessions.
  int get used =>
      _recordings.values.fold(0, (sum, r) => sum + r.size) +
      _items.values.fold(0, (sum, item) => sum + item.size);

  /// Above the limit, so that someone whose storage is full can still change a
  /// name or a note.
  static const spare = 2 * 1000 * 1000;

  /// With those that were deleted, of which a mark stays.
  static const maxItems = 5000;

  Map<String, dynamic> index() => {
    for (final MapEntry(:key, value: item) in _items.entries)
      key: {
        'rev': item.rev,
        'deleted': item.value == null,
        if (key.startsWith('session/')) ...{
          // Phones from before 1.46 would send it again if this were false.
          'data':
              _recordings.containsKey(key.split('/').last) ||
              _keptOut(item.value),
          if (_keptOut(item.value) &&
              !_recordings.containsKey(key.split('/').last))
            'removed': true,
        },
      },
  };

  /// The person wants this session on their phones only. The summary stays here,
  /// so that all of them know.
  static bool _keptOut(Object? session) =>
      session is Map && session['cloud'] == false;

  /// Saves [value], or deletes when it is null. Returns the new revision.
  /// Throws [StorageFull] when it grows and the person would then be too far
  /// above [limit] bytes.
  Future<int> put(String key, Object? value, {int? limit}) =>
      _inOrder(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        final before = _items[key], old = before?.rev ?? 0;
        if (before == null && _items.length >= maxItems) {
          throw const TooManyItems();
        }
        final rev = now > old ? now : old + 1;
        final json = {'rev': rev, 'value': value};
        final item = Item(rev, value, utf8.encode(jsonEncode(json)).length);
        final more = item.size - (before?.size ?? 0);
        if (limit != null && more > 0 && used + more > limit + spare) {
          throw const StorageFull();
        }
        await _write(File('${root.path}/$key.json'), json);
        _items[key] = item;
        if ((value == null || _keptOut(value)) && key.startsWith('session/')) {
          final id = key.split('/').last;
          await _deleteFiles(id);
          _recordings.remove(id);
        }
        return item.rev;
      });

  static int _uploads = 0;

  Future<void> _deleteFiles(String id, {String? except}) async {
    for (final kind in const [_packed, _plain]) {
      final file = _file(id, kind);
      if (kind != except && await file.exists()) await file.delete();
    }
  }

  /// Writes what comes in to [file]. What goes wrong on the way, such as a
  /// refusal halfway, reaches the caller as it is.
  static Future<void> receive(File file, Stream<List<int>> bytes) async {
    final out = await file.open(mode: FileMode.write);
    try {
      await for (final part in bytes) {
        await out.writeFrom(part);
      }
      await out.flush();
    } finally {
      await out.close();
    }
  }

  /// Saves a recording, which the phone may have packed. A broken upload leaves
  /// nothing behind. Throws [StorageFull] when the person would then use more
  /// than [limit] bytes, and a [FormatException] when it is damaged.
  Future<void> putData(String id, Stream<List<int>> bytes, {int? limit}) async {
    final tmp = _file(id, '.${_uploads++}.tmp');
    try {
      await receive(tmp, bytes);
      final kind = await pack(tmp) ? _packed : _plain;
      final size = await tmp.length();
      await _inOrder(() async {
        final others = used - (_recordings[id]?.size ?? 0);
        if (limit != null && others + size > limit) throw const StorageFull();
        await _keep(id, tmp, kind);
      });
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  Future<void> _keep(String id, File tmp, String kind) async {
    final file = await tmp.rename(_file(id, kind).path);
    _recordings[id] = await Recording._of(file);
    await _deleteFiles(id, except: kind);
  }

  static Future<void> _lastPack = Future.value();

  /// Makes a file small, or checks one that is. Returns false when it stays as
  /// it is, because it did not come back the same. One at a time for everybody,
  /// so that there is time for those who drive live.
  static Future<bool> pack(File file) {
    final path = file.path;
    final result = _lastPack.then(
      (_) => Isolate.run(() {
        final file = File(path), bytes = file.readAsBytesSync();
        if (isPacked(bytes)) {
          if (unpackedLength(bytes) > maxLength) {
            throw const FormatException('Too long');
          }
          unpack(bytes);
          return true;
        }
        final small = tryPack(bytes);
        if (small == null) return false;
        file.writeAsBytesSync(small, flush: true);
        return true;
      }),
    );
    _lastPack = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Makes the recordings small that are still as a phone sent them.
  Future<void> packAll() async {
    for (final MapEntry(key: id, value: recording)
        in _recordings.entries.toList()) {
      if (recording.packed) continue;
      final tmp = _file(id, '.${_uploads++}.tmp');
      try {
        await recording.file.copy(tmp.path);
        if (!await pack(tmp)) continue;
        await _inOrder(() async {
          // Unless it was deleted or sent again in the meantime.
          if (_recordings[id] == recording) await _keep(id, tmp, _packed);
        });
      } catch (e) {
        stderr.writeln('Could not pack ${recording.file.path}: $e');
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    }
  }

  /// One change at a time.
  Future<T> _inOrder<T>(Future<T> Function() change) {
    final result = _last.then((_) => change());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
