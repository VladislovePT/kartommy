import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/sample.dart';
import '../data/store.dart';
import 'driver_profile.dart';
import 'transfers.dart';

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

/// Someone whose request the user accepted, or the other way round.
class Friend {
  const Friend(
    this.id,
    this.name,
    this.sessions, {
    this.gone = false,
    this.profile = const DriverProfile(),
  });

  final String id, name;

  /// Newest first.
  final List<SharedSession> sessions;

  /// No longer a friend. Only what was downloaded from them is left.
  final bool gone;

  final DriverProfile profile;

  Map<String, dynamic> toJson() => {
    ...profile.toJson(),
    'id': id,
    'name': name,
    if (gone) 'gone': true,
    'sessions': [for (final s in sessions) s.toJson()],
  };

  factory Friend.fromJson(Map<String, dynamic> j) => Friend(
    j['id'] as String,
    j['name'] as String,
    [
      for (final s in j['sessions'] as List)
        SharedSession.fromJson(s as Map<String, dynamic>),
    ],
    gone: j['gone'] == true,
    profile: DriverProfile.fromJson(j),
  );

  /// As the server lists it.
  static Friend? fromServer(Map<String, dynamic> j) {
    final id = j['id'], name = j['name'], sessions = j['sessions'];
    if (id is! String || !Store.safeId.hasMatch(id)) return null;
    if (name is! String || name.isEmpty || sessions is! List) return null;
    return Friend(id, name, [
      for (final s in sessions)
        if (_session(s) case final info?) SharedSession(info),
    ], profile: DriverProfile.fromJson(j));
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

/// How someone stands to the user.
enum Tie { none, me, sent, received, friends }

/// Whom a code belongs to.
class FoundPerson {
  const FoundPerson(this.id, this.name, this.tie);

  final String id, name;
  final Tie tie;

  factory FoundPerson.fromJson(Map<String, dynamic> j) => FoundPerson(
    j['id'] as String,
    j['name'] as String,
    Tie.values.asNameMap()[j['tie']] ?? Tie.none,
  );
}

/// The friends on the server and what was downloaded from them, also without a
/// connection.
class FriendList extends ChangeNotifier {
  FriendList(this.store);

  final Store store;

  List<Friend> _people = [];

  /// Friends, and those who were and left a download.
  List<Friend> get people => _people;

  Iterable<Friend> get current => _people.where((f) => !f.gone);

  /// What others type to send the user a request. Null while the server has not
  /// said, or when it is from before there were requests. Such a server shows
  /// everyone to everyone.
  String? code;

  /// Requests that wait for the user's answer, and those of the user.
  List<Person> received = const [], sent = const [];

  /// The name that friends see. Null while the server has not said.
  String? myName;

  /// As which the user is in the lists of others.
  String? myId;

  /// What friends see of the user. Null while the server has not said, or when
  /// it is from before there were profiles.
  DriverProfile? mine;

  /// The names of the pictures that are on this phone.
  Set<String> _faces = {};

  int? _photoOf(String id) =>
      id == myId ? mine?.photo : byId(id)?.profile.photo;

  /// The picture of a friend or the user. Null when there is none here.
  File? faceOf(String? id) {
    final rev = id == null ? null : _photoOf(id);
    if (rev == null) return null;
    final file = store.face(id!, rev);
    return _faces.contains(file.uri.pathSegments.last) ? file : null;
  }

  /// Whose picture is still to be fetched.
  List<(String, int)> get missingFaces => [
    for (final id in {?myId, for (final f in current) f.id})
      if (_photoOf(id) case final rev? when faceOf(id) == null) (id, rev),
  ];

  Future<void> keepFace(String id, int rev, Stream<List<int>> bytes) async {
    await store.saveFace(id, rev, bytes);
    final name = store.face(id, rev).uri.pathSegments.last;
    // The user may have signed out, or have another picture, by now.
    if (_photoOf(id) != rev) return store.deleteFace(name);
    _faces.add(name);
    notifyListeners();
  }

  /// Also of those who are no longer friends.
  Future<void> _dropOldFaces() async {
    final now = {
      for (final id in {?myId, for (final f in current) f.id})
        if (_photoOf(id) case final rev?)
          store.face(id, rev).uri.pathSegments.last,
    };
    final old = _faces.difference(now);
    _faces = _faces.intersection(now);
    for (final name in old) {
      await store.deleteFace(name);
    }
  }

  /// What the server answers after the user changed the profile.
  Future<void> profileSaved(
    Map<String, dynamic> json, {
    List<int>? photo,
  }) async {
    myName = json['name'] as String;
    final now = mine = DriverProfile.fromJson(
      json['profile'] as Map<String, dynamic>,
    );
    if ((myId, now.photo, photo) case (final id?, final rev?, final photo?)) {
      await keepFace(id, rev, Stream.value(photo));
    }
    await _save();
  }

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
      _readMine(json);
      _readRequests(json);
      _faces = await store.loadFaces();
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
    _readMine(json);
    _readRequests(json);
    await _replace([
      for (final p in json['people'] as List)
        ?Friend.fromServer(p as Map<String, dynamic>),
    ]);
  }

  void _readMine(Map<String, dynamic> json) {
    final id = json['id'];
    myId = id is String && Store.safeId.hasMatch(id) ? id : null;
    mine = switch (json['profile']) {
      final Map<String, dynamic> profile => DriverProfile.fromJson(profile),
      _ => null,
    };
  }

  void _readRequests(Map<String, dynamic> json) {
    List<Person> read(String key) => [
      for (final p in json[key] as List? ?? const [])
        if (p case {'id': final String id, 'name': final String name}
            when name.isNotEmpty && Store.safeId.hasMatch(id))
          (id: id, name: name),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    code = json['code'] as String?;
    received = read('received');
    sent = read('sent');
  }

  /// Signed out: only what is on this phone is left.
  Future<void> forget() {
    serverTooOld = false;
    myName = myId = code = null;
    mine = null;
    received = sent = const [];
    return _replace(const []);
  }

  Future<void> _replace(List<Friend> next) {
    final before = {for (final f in _people) f.id: f};
    final ids = {for (final f in next) f.id};
    _people = [
      for (final f in next) _merge(f, before[f.id]),
      for (final f in before.values)
        if (!ids.contains(f.id))
          if (_merge(Friend(f.id, f.name, const [], gone: true), f)
              case final kept when kept.sessions.isNotEmpty)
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
      gone: now.gone,
      profile: now.profile,
    );
  }

  Future<void> _save() async {
    notifyListeners();
    await _dropOldFaces();
    List<Object> people(List<Person> all) => [
      for (final p in all) {'id': p.id, 'name': p.name},
    ];
    await store.saveFriends({
      'id': myId,
      'name': myName,
      'profile': ?mine?.toJson(),
      'code': code,
      'received': people(received),
      'sent': people(sent),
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
          f.id == now.id
              ? Friend(f.id, f.name, left, gone: f.gone, profile: f.profile)
              : f,
      ];
    }
    await _save();
    final File file = store.friendFile(friend.id, session.id);
    if (await file.exists()) await file.delete();
  }
}
