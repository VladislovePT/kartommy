import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/sample.dart';
import '../data/store.dart';

/// A session of a friend.
class SharedSession {
  const SharedSession(this.info, {this.available = true});

  final SessionInfo info;

  /// Still shared. A downloaded one stays on this phone when it no longer is.
  final bool available;

  Map<String, dynamic> toJson() => {
    'info': info.toJson(),
    'available': available,
  };

  factory SharedSession.fromJson(Map<String, dynamic> j) => SharedSession(
    SessionInfo.fromJson(j['info'] as Map<String, dynamic>),
    available: j['available'] as bool,
  );
}

/// Someone else on the same server.
class Friend {
  const Friend(this.id, this.name, this.sessions);

  final String id, name;

  /// Newest first.
  final List<SharedSession> sessions;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sessions': [for (final s in sessions) s.toJson()],
  };

  factory Friend.fromJson(Map<String, dynamic> j) =>
      Friend(j['id'] as String, j['name'] as String, [
        for (final s in j['sessions'] as List)
          SharedSession.fromJson(s as Map<String, dynamic>),
      ]);

  /// As the server lists it.
  static Friend? fromServer(Map<String, dynamic> j) {
    final id = j['id'], name = j['name'], sessions = j['sessions'];
    if (id is! String || !Store.safeId.hasMatch(id)) return null;
    if (name is! String || name.isEmpty || sessions is! List) return null;
    return Friend(id, name, [
      for (final s in sessions)
        if (_session(s) case final info?) SharedSession(info),
    ]);
  }

  static SessionInfo? _session(Object? json) {
    try {
      final info = SessionInfo.fromJson(json as Map<String, dynamic>);
      return Store.safeId.hasMatch(info.id) ? info : null;
    } catch (e) {
      // From a newer version of the app, perhaps.
      debugPrint('Skipped a shared session: $e');
      return null;
    }
  }
}

/// The friends on the server and what was downloaded from them, also without a
/// connection.
class FriendList extends ChangeNotifier {
  FriendList(this.store);

  final Store store;

  List<Friend> _people = [];
  List<Friend> get people => _people;

  /// The name that friends see. Null while the server has not said.
  String? myName;

  /// The server is from before sharing existed.
  bool serverTooOld = false;

  final Set<String> _downloaded = {};

  bool isDownloaded(Friend friend, SessionInfo session) =>
      _downloaded.contains('${friend.id}/${session.id}');

  Friend? byId(String id) => _people.where((f) => f.id == id).firstOrNull;

  Future<void> load() async {
    try {
      final json = await store.loadFriends();
      _people = [
        for (final f in json['people'] as List? ?? const [])
          Friend.fromJson(f as Map<String, dynamic>),
      ];
      myName = json['name'] as String?;
    } catch (e) {
      // Comes back with the next sync.
      debugPrint('Could not read the friends: $e');
    }
    for (final f in _people) {
      for (final s in f.sessions) {
        if (await store.friendFile(f.id, s.info.id).exists()) {
          _downloaded.add('${f.id}/${s.info.id}');
        }
      }
    }
    notifyListeners();
  }

  /// Takes over what the server says. Downloaded sessions are never dropped.
  Future<void> update(Map<String, dynamic> json) async {
    serverTooOld = false;
    myName = json['name'] as String;
    await _replace([
      for (final p in json['people'] as List)
        ?Friend.fromServer(p as Map<String, dynamic>),
    ]);
  }

  /// Signed out: only what is on this phone is left.
  Future<void> forget() {
    serverTooOld = false;
    myName = null;
    return _replace(const []);
  }

  Future<void> _replace(List<Friend> next) {
    final before = {for (final f in _people) f.id: f};
    final ids = {for (final f in next) f.id};
    _people = [
      for (final f in next) _merge(f, before[f.id]),
      for (final f in before.values)
        if (!ids.contains(f.id))
          if (_merge(Friend(f.id, f.name, const []), f) case final kept
              when kept.sessions.isNotEmpty)
            kept,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return _save();
  }

  Friend _merge(Friend now, Friend? before) {
    final ids = {for (final s in now.sessions) s.info.id};
    return Friend(
      now.id,
      now.name,
      [
        ...now.sessions,
        for (final s in before?.sessions ?? const <SharedSession>[])
          if (!ids.contains(s.info.id) && isDownloaded(now, s.info))
            SharedSession(s.info, available: false),
      ]..sort((a, b) => b.info.startedAt.compareTo(a.info.startedAt)),
    );
  }

  Future<void> _save() {
    notifyListeners();
    return store.saveFriends({
      'name': myName,
      'people': [for (final f in _people) f.toJson()],
    });
  }

  Future<void> renamed(String name) {
    myName = name;
    return _save();
  }

  Future<void> keep(
    Friend friend,
    SessionInfo session,
    Stream<List<int>> recording,
  ) async {
    await store.saveFriendData(friend.id, session.id, recording);
    _downloaded.add('${friend.id}/${session.id}');
    notifyListeners();
  }

  Future<List<Sample>> samples(Friend friend, SessionInfo session) =>
      store.loadFriendSamples(friend.id, session.id);

  /// Deletes a download. It can be downloaded again while it is shared.
  Future<void> remove(Friend friend, SessionInfo session) async {
    _downloaded.remove('${friend.id}/${session.id}');
    final now = byId(friend.id);
    if (now != null) {
      final left = [
        for (final s in now.sessions)
          if (s.available || s.info.id != session.id) s,
      ];
      _people = [
        for (final f in _people)
          f.id == now.id ? Friend(f.id, f.name, left) : f,
      ];
    }
    await _save();
    final File file = store.friendFile(friend.id, session.id);
    if (await file.exists()) await file.delete();
  }
}
