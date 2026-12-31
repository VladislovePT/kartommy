import 'dart:convert';
import 'dart:io';

/// One track or session summary, or the mark that it was deleted.
class Item {
  const Item(this.rev, this.value);

  /// Goes up with every change, so that a phone sees what is new to it.
  final int rev;

  /// Null once deleted. The mark stays, so that other phones delete it too.
  final Object? value;
}

/// Everything of one person:
///   track/ID.json, session/ID.json   the item with its revision
///   data/ID.rbx                      the recording of a session
///   profile.json                     the name that friends see
class Archive {
  Archive._(this.root, this._items, this._name);

  final Directory root;
  final Map<String, Item> _items;
  String? _name;
  Future<void> _last = Future.value();

  static const kinds = ['track', 'session'];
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
        items['$kind/$id'] = Item(json['rev'] as int, json['value']);
      }
    }
    await Directory('${root.path}/data').create();
    return Archive._(root, items, await _readName(_profile(root)));
  }

  static File _profile(Directory root) => File('${root.path}/profile.json');

  static Future<String?> _readName(File file) async {
    if (!await file.exists()) return null;
    return (jsonDecode(await file.readAsString()) as Map)['name'] as String;
  }

  /// What friends see. Null until the person chose one.
  String? get name => _name;

  Future<void> rename(String name) => _inOrder(() async {
    await _write(_profile(root), {'name': name});
    _name = name;
  });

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
  File? sharedData(String id) {
    final value = _items['session/$id']?.value;
    if (value is! Map || value['shared'] != true) return null;
    final file = data(id);
    return file.existsSync() ? file : null;
  }

  Item? operator [](String key) => _items[key];

  File data(String id) => File('${root.path}/data/$id.rbx');

  Map<String, dynamic> index() => {
    for (final MapEntry(:key, value: item) in _items.entries)
      key: {
        'rev': item.rev,
        'deleted': item.value == null,
        if (key.startsWith('session/'))
          'data': data(key.split('/').last).existsSync(),
      },
  };

  /// Saves [value], or deletes when it is null. Returns the new revision.
  Future<int> put(String key, Object? value) => _inOrder(() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final old = _items[key]?.rev ?? 0;
    final item = Item(now > old ? now : old + 1, value);
    await _write(File('${root.path}/$key.json'), {
      'rev': item.rev,
      'value': value,
    });
    _items[key] = item;
    if (value == null && key.startsWith('session/')) {
      final recording = data(key.split('/').last);
      if (await recording.exists()) await recording.delete();
    }
    return item.rev;
  });

  static int _uploads = 0;

  /// Saves a recording. A broken upload leaves nothing behind.
  Future<void> putData(String id, Stream<List<int>> bytes) async {
    final tmp = File('${root.path}/data/$id.${_uploads++}.tmp');
    try {
      final sink = tmp.openWrite();
      try {
        await sink.addStream(bytes);
        await sink.flush();
      } finally {
        await sink.close();
      }
      await _inOrder(() => tmp.rename(data(id).path));
    } catch (_) {
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
  }

  /// One change at a time.
  Future<T> _inOrder<T>(Future<T> Function() change) {
    final result = _last.then((_) => change());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
