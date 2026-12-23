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
class Archive {
  Archive._(this.root, this._items);

  final Directory root;
  final Map<String, Item> _items;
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
    return Archive._(root, items);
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
    final file = File('${root.path}/$key.json');
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({'rev': item.rev, 'value': value}),
      flush: true,
    );
    await tmp.rename(file.path);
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
