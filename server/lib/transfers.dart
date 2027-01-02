import 'dart:convert';
import 'dart:io';

import 'archive.dart';

enum TransferState { waiting, accepted, declined }

/// A session, or a part of one, that someone hands to the friend who drove it.
class Transfer {
  Transfer._({
    required this.id,
    required this.from,
    required this.to,
    required this.session,
    required this.fromUs,
    required this.toUs,
    required this.info,
    this.state = TransferState.waiting,
  });

  final String id;

  /// Email addresses.
  final String from, to;

  /// Which part of which of the sender's sessions it is. Only for the sender,
  /// whose phone takes it out of that session afterwards.
  final String session;
  final int? fromUs, toUs;

  /// The session as the receiver gets it.
  final Map<dynamic, dynamic> info;
  TransferState state;

  /// How much room it takes here without the recording.
  late final _size = utf8.encode(jsonEncode(_toJson())).length;

  Map<String, dynamic> _toJson() => {
    'id': id,
    'from': from,
    'to': to,
    'session': session,
    'fromUs': fromUs,
    'toUs': toUs,
    'info': info,
    'state': state.name,
  };

  static Transfer _fromJson(Map<dynamic, dynamic> j) => Transfer._(
    id: j['id'] as String,
    from: j['from'] as String,
    to: j['to'] as String,
    session: j['session'] as String,
    fromUs: j['fromUs'] as int?,
    toUs: j['toUs'] as int?,
    info: j['info'] as Map,
    state: TransferState.values.byName(j['state'] as String),
  );

  /// What a phone sends. Null when it is not right.
  static Transfer? parse(
    String id,
    String from,
    String to,
    Map<dynamic, dynamic> j,
  ) {
    final session = j['session'], info = j['info'];
    final fromUs = j['fromUs'], toUs = j['toUs'];
    if (session is! String || !Archive.validId(session)) return null;
    if (info is! Map || info['id'] != id) return null;
    if (fromUs is! int? || toUs is! int?) return null;
    return Transfer._(
      id: id,
      from: from,
      to: to,
      session: session,
      fromUs: fromUs,
      toUs: toUs,
      // The device name holds the serial number of the RaceBox.
      // The rest is for the new owner to decide.
      info: {...info, 'device': ''}
        ..remove('shared')
        ..remove('cloud')
        ..remove('published'),
    );
  }
}

/// All transfers that are not finished yet: ID.json, and ID.rbx with the
/// recording until it was accepted or declined.
class Transfers {
  Transfers._(this.root, this._all);

  final Directory root;
  final Map<String, Transfer> _all;
  Future<void> _last = Future.value();

  static Future<Transfers> open(Directory root) async {
    await root.create(recursive: true);
    final all = <String, Transfer>{};
    await for (final file in root.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final t = Transfer._fromJson(
          jsonDecode(await file.readAsString()) as Map,
        );
        all[t.id] = t;
      } catch (e) {
        // One damaged file must not stop the rest.
        stderr.writeln('Could not read ${file.path}: $e');
      }
    }
    return Transfers._(root, all);
  }

  Transfer? operator [](String id) => _all[id];

  Iterable<Transfer> from(String email) =>
      _all.values.where((t) => t.from == email);

  /// Those that [email] can accept or decline.
  Iterable<Transfer> waitingFor(String email) => _all.values.where(
    (t) => t.to == email && t.state == TransferState.waiting && hasData(t.id),
  );

  File _data(String id) => File('${root.path}/$id.rbx');
  bool hasData(String id) => _data(id).existsSync();

  Future<void> _save(Transfer t) async {
    final file = File('${root.path}/${t.id}.json');
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(t._toJson()), flush: true);
    await tmp.rename(file.path);
  }

  /// Returns false when the ID is somebody else's. Sending the same one again
  /// changes nothing.
  Future<bool> add(Transfer t, {int? limit}) => _inOrder(() async {
    if (_all[t.id] case final old?) return old.from == t.from;
    if (from(t.from).length >= maxOpen ||
        limit != null && await _room(t.from) + t._size > limit) {
      throw const StorageFull();
    }
    await _save(t);
    _all[t.id] = t;
    return true;
  });

  /// How many someone can have under way.
  static const maxOpen = 300;

  /// What someone offers and was not taken yet, in bytes.
  Future<int> _room(String email, {String? except}) async {
    var sum = 0;
    for (final t in from(email).toList()) {
      sum += t._size;
      if (t.id != except && hasData(t.id)) sum += await _data(t.id).length();
    }
    return sum;
  }

  static int _uploads = 0;

  /// Saves the recording, made small. A broken upload leaves nothing behind.
  /// Throws [StorageFull] when the sender then offers more than [limit] bytes.
  Future<void> putData(String id, Stream<List<int>> bytes, {int? limit}) async {
    final tmp = File('${root.path}/$id.${_uploads++}.tmp');
    try {
      await Archive.receive(tmp, bytes);
      await Archive.pack(tmp);
      final size = await tmp.length();
      await _inOrder(() async {
        final t = _all[id];
        if (t?.state == TransferState.waiting) {
          if (limit != null &&
              await _room(t!.from, except: id) + size > limit) {
            throw const StorageFull();
          }
          await tmp.rename(_data(id).path);
        }
      });
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  /// Puts the session among those of the receiver, whose name for the sender
  /// is [sender]. Returns false when it is no longer offered. Throws
  /// [StorageFull] when the receiver may not have more than [limit] bytes.
  Future<bool> accept(
    String id,
    String email,
    Archive into,
    String sender, {
    int? limit,
  }) => _inOrder(() async {
    final t = _all[id];
    if (t == null || t.to != email) return false;
    // The answer to the first time may not have arrived.
    if (t.state == TransferState.accepted) return true;
    if (t.state != TransferState.waiting || !hasData(id)) return false;
    // The recording first: a session never appears without one.
    await into.putData(id, _data(id).openRead(), limit: limit);
    await into.put('session/$id', {...t.info, 'from': sender});
    await _finish(t, TransferState.accepted);
    return true;
  });

  Future<bool> decline(String id, String email) => _inOrder(() async {
    final t = _all[id];
    if (t == null || t.to != email) return false;
    if (t.state == TransferState.waiting) {
      await _finish(t, TransferState.declined);
    }
    return t.state == TransferState.declined;
  });

  Future<void> _finish(Transfer t, TransferState state) async {
    final before = t.state;
    t.state = state;
    try {
      await _save(t);
    } catch (_) {
      t.state = before;
      rethrow;
    }
    await _deleteData(t.id);
  }

  Future<void> _deleteData(String id) async {
    if (hasData(id)) await _data(id).delete();
  }

  /// Takes back an offer. When it was already accepted this returns false,
  /// unless the sender [knows] so and has taken the part out.
  Future<bool> remove(String id, String email, {required bool knows}) =>
      _inOrder(() async {
        final t = _all[id];
        if (t == null || t.from != email) return true;
        if (t.state == TransferState.accepted && !knows) return false;
        await _delete(id);
        return true;
      });

  /// Somebody leaves. What they handed over and was accepted stays with the
  /// receiver. What was offered to them stays with the sender, who is no longer
  /// asked to take it out.
  Future<void> forget(String email) => _inOrder(() async {
    for (final t in _all.values.toList()) {
      if (t.from == email || t.to == email) await _delete(t.id);
    }
  });

  Future<void> _delete(String id) async {
    final file = File('${root.path}/$id.json');
    if (await file.exists()) await file.delete();
    _all.remove(id);
    await _deleteData(id);
  }

  /// One change at a time.
  Future<T> _inOrder<T>(Future<T> Function() change) {
    final result = _last.then((_) => change());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
