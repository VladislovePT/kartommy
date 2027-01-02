import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:kartommy_recording/recording.dart';

import '../competition/team_event.dart';
import '../core/track.dart';
import '../core/venues.dart';
import '../data/store.dart';
import 'supported_tracks.dart';
import 'sync_server.dart';
import 'transfers.dart';

/// The tracks and sessions on this phone, by key: track/ID and session/ID.
abstract interface class SyncLocal {
  Iterable<String> get syncKeys;

  /// The item as JSON, or null when it is not on this phone.
  String? syncItem(String key);

  /// Takes over an item from the server.
  Future<void> applyItem(String key, Map<String, dynamic> value);

  /// Another phone deleted this.
  Future<void> applyDeletion(String key);

  /// What the friend gets, or null when it is no longer on this phone.
  Future<({SessionInfo info, Uint8List recording})?> partFor(Transfer transfer);

  /// The friend has it now, so it is taken out of the user's sessions.
  Future<void> handOver(Transfer transfer);

  /// The user's best lap at the track of an event, with its kart. Null when
  /// there is none, or when it is not better than the one the team [has] or it
  /// is from the session that was already [sent].
  Future<OwnLap?> bestLapFor(
    Track track,
    String? kart, {
    SharedLap? has,
    String? sent,
  });

  /// The sessions of the user's phone that were driven in an event.
  Iterable<EventDrive> get eventDrives;

  /// The user's name on the leaderboard of [track], if they confirmed one.
  String? boardNameAt(Track track);

  /// The officially supported tracks.
  SupportedTracks get supported;

  /// Whether the user's version of a track is still the [sent] one.
  bool isUnchangedSince(Venue sent);

  /// Uses the official version of a track instead of the user's own.
  Future<void> useOfficial(Venue venue);

  /// The IDs of the tracks that the sessions here were driven on.
  Set<String> get drivenTracks;

  /// The sessions whose recording is in the cloud and not on this phone.
  List<SessionInfo> get onlyInCloud;

  /// The account is gone: nothing here is shared or published any more, and
  /// what was only in the cloud leaves the list.
  Future<void> accountDeleted();

  File dataFile(String sessionId);
  Future<void> saveData(String sessionId, Stream<List<int>> bytes);
}

/// A session of an event. [driver] is null for the user.
typedef EventDrive = ({SessionInfo session, String? driver});

/// What this phone and the server last agreed on.
class SyncState {
  SyncState({this.account = ''});

  /// Server and person. The rest means nothing for another one.
  String account;

  /// Revision and hash of each item when it was last the same on both sides.
  final Map<String, (int, String)> items = {};

  /// Deleted on this phone, still to be told to the server.
  final Set<String> deleted = {};

  /// Null when the server does not tell, because it is an older one.
  CloudStorage? cloud;

  /// The sessions that stay on this phone because the server has no room, with
  /// what they would take there.
  final Map<String, int> noRoom = {};

  /// Whether the user has room, and it is the server that is full.
  bool get serverFull {
    final cloud = this.cloud, left = cloud?.left;
    if (cloud == null || left == null) return false;
    return cloud.serverFull ||
        noRoom.values.any((size) => size > left && cloud.fitsUser(size));
  }

  /// Sessions that the user has in the cloud only, so that this phone does not
  /// fetch their recordings again by itself.
  final Set<String> elsewhere = {};

  Map<String, dynamic> toJson() => {
    'account': account,
    'items': {
      for (final MapEntry(:key, value: (rev, hash)) in items.entries)
        key: [rev, hash],
    },
    'deleted': deleted.toList(),
    'cloud': ?cloud?.toJson(),
    if (noRoom.isNotEmpty) 'noRoom': noRoom,
    if (elsewhere.isNotEmpty) 'elsewhere': elsewhere.toList(),
  };

  factory SyncState.fromJson(Map<String, dynamic> j) {
    final state = SyncState(account: j['account'] as String? ?? '');
    for (final MapEntry(:key, :value)
        in (j['items'] as Map? ?? const {}).entries) {
      state.items[key as String] = (value[0] as int, value[1] as String);
    }
    state.deleted.addAll((j['deleted'] as List? ?? const []).cast());
    if (j['cloud'] case final Map<String, dynamic> cloud) {
      state.cloud = CloudStorage.fromJson(cloud);
    }
    state.noRoom.addAll((j['noRoom'] as Map? ?? const {}).cast());
    state.elsewhere.addAll((j['elsewhere'] as List? ?? const []).cast());
    return state;
  }

  void useAccount(String next) {
    if (account == next) return;
    account = next;
    items.clear();
    deleted.clear();
    cloud = null;
    noRoom.clear();
    elsewhere.clear();
  }

  /// To be called when the user deletes something.
  void markDeleted(String key) {
    if (items.containsKey(key)) deleted.add(key);
  }
}

class _NoRoom implements Exception {
  const _NoRoom();
}

/// Brings phone and server to the same state. Whatever was changed on this
/// phone since last time goes up, the rest comes down. When both changed, this
/// phone wins. Something that is merely missing is never taken as deleted.
class SyncRun {
  SyncRun(this.local, this.server, this.state, this.save);

  final SyncLocal local;
  final SyncServer server;
  final SyncState state;

  /// Keeps [state] after each step, so that an interrupted run goes on where
  /// it stopped.
  final Future<void> Function() save;

  int sent = 0, received = 0;

  /// Items that failed on their own, with the reason.
  final Map<String, Object> failed = {};

  static String hash(String json) =>
      sha256.convert(utf8.encode(json)).toString();

  Future<void> run() async {
    state.cloud = await server.storage();
    final remote = await server.items();
    final rest = {...local.syncKeys, ...remote.keys}.difference(state.deleted);
    final full = <String>{};
    var changed = false;
    for (final key in [
      // First what makes room.
      ...state.deleted,
      // Then tracks: they are small, and sessions may take a while.
      ...rest.toList()..sort((a, b) => b.compareTo(a)),
    ]) {
      try {
        if (await _item(key, remote[key])) {
          changed = true;
          await save();
        }
      } on _NoRoom {
        full.add(_session(key)!);
      } on ServerFull catch (e) {
        state.cloud?.left = 0;
        failed[key] = e;
      } on ItemRefused catch (e) {
        failed[key] = e;
      } on FormatException catch (e) {
        failed[key] = e;
      } on TypeError catch (e) {
        // From a newer version of the app, perhaps.
        failed[key] = e;
      }
    }
    state.noRoom.removeWhere((id, _) => !full.contains(id));
    // Summaries and tracks count too, and only the server knows their size.
    if (changed) state.cloud = await server.storage();
    await save();
  }

  /// Returns whether [state] changed.
  Future<bool> _item(String key, RemoteItem? there) async {
    final here = local.syncItem(key);
    final (rev, agreed) = state.items[key] ?? (null, null);

    if (state.deleted.contains(key) && here == null) {
      if (there != null && !there.deleted) await server.delete(key);
      if (_session(key) case final id?) state.cloud?.remove(id);
      state.items.remove(key);
      state.deleted.remove(key);
      return true;
    }

    final changedHere = here != null && hash(here) != agreed;
    final id = _session(key);
    final hasRecording = id != null && await local.dataFile(id).exists();
    if (here != null && (changedHere || there == null)) {
      // From the cloud of another account. There is nothing to send.
      if (id != null && there == null && !hasRecording) return false;
      await _sendData(key, there, here);
      final next = await server.put(key, here);
      state.items[key] = (next, hash(here));
      state.deleted.remove(key);
      if (_session(key) case final id? when _keptOut(here)) {
        state.cloud?.remove(id);
      }
      sent++;
      return true;
    }

    if (there == null) return state.items.remove(key) != null;
    if (there.rev == rev && here != null) {
      // The upload may have been cut off after the item itself.
      if (there.deleted) return false;
      return _sendData(key, there, here);
    }

    if (there.deleted) {
      if (here != null) {
        await local.applyDeletion(key);
        received++;
      }
      return state.items.remove(key) != null;
    }

    // Only on the phones that have it. There would be nothing to look at here.
    if (there.removed && !hasRecording) {
      if (here != null) await local.applyDeletion(key);
      state.elsewhere.remove(id);
      return state.items.remove(key) != null;
    }

    final value = await server.get(key);
    if (id != null &&
        there.hasData &&
        !hasRecording &&
        !state.elsewhere.contains(id)) {
      await local.saveData(id, await server.data(id));
    }
    // Changed by the user in the meantime: next time that goes up.
    if (local.syncItem(key) != here) return false;
    await local.applyItem(key, value);
    final now = local.syncItem(key);
    if (now == null) return false;
    state.items[key] = (there.rev, hash(now));
    received++;
    return true;
  }

  /// The user wants this session on their phones only.
  static bool _keptOut(String item) =>
      (jsonDecode(item) as Map)['cloud'] == false;

  Future<bool> _sendData(String key, RemoteItem? there, String here) async {
    final id = _session(key);
    if (id == null || (there?.hasData ?? false) || _keptOut(here)) return false;
    final file = local.dataFile(id);
    if (!await file.exists()) return false;
    final cloud = state.cloud;
    if (cloud == null) {
      await server.putData(id, file);
      return true;
    }
    // Not packed again each time to find out the same.
    if (state.noRoom[id] case final size? when !cloud.fits(size)) {
      throw const _NoRoom();
    }
    final packed = await _pack(file.path);
    if (cloud.fits(packed.length)) {
      try {
        await server.putPacked(id, packed);
        cloud.add(id, packed.length);
        return true;
      } on ServerFull {
        // Somebody else took the last room.
        cloud.left = 0;
      } on ItemRefused catch (e) {
        // Another phone was faster.
        if (e.status != HttpStatus.conflict) rethrow;
      }
    }
    state.noRoom[id] = packed.length;
    throw const _NoRoom();
  }

  /// Beside the app, because a long session takes a moment. If it would not come
  /// back the same it goes as it is.
  static Future<Uint8List> _pack(String path) => Isolate.run(() {
    final recording = File(path).readAsBytesSync();
    return tryPack(recording) ?? recording;
  });

  static String? _session(String key) =>
      key.startsWith('session/') ? key.substring(8) : null;
}
