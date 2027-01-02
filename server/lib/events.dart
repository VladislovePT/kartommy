import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'archive.dart';

/// What a member does in the race. Only one person drives first.
enum Role { first, drives, watches }

/// How the people of an event drive: all at once, or in turns in one kart.
enum EventKind { race, endurance }

/// The best lap of a member at the track of the event.
class SharedLap {
  const SharedLap({
    required this.us,
    required this.at,
    required this.simulated,
    required this.rev,
  });

  final int us;

  /// When it was driven.
  final String at;
  final bool simulated;

  /// Goes up with every new lap, so that a phone sees when to fetch it again.
  final int rev;

  Map<String, Object> toJson() => {
    'us': us,
    'at': at,
    'simulated': simulated,
    'rev': rev,
  };

  static SharedLap? parse(Map<dynamic, dynamic> j, int rev) {
    final us = j['us'], at = j['at'];
    if (us is! int || us <= 0 || at is! String) return null;
    if (at.length > 40 || DateTime.tryParse(at) == null) return null;
    return SharedLap(
      us: us,
      at: at,
      simulated: j['simulated'] == true,
      rev: rev,
    );
  }
}

class Member {
  Member({
    this.role = Role.drives,
    this.shares = false,
    this.lap,
    this.asked,
    this.board,
  });

  Role role;

  /// Lets the team have their best lap. There may be none yet.
  bool shares;
  SharedLap? lap;

  /// Email address of who asked for that lap.
  String? asked;

  /// Who they are on the track's own leaderboard: {name, row}.
  Map<String, String>? board;

  Map<String, Object?> toJson() => {
    'role': role.name,
    'shares': shares,
    'lap': lap?.toJson(),
    'asked': asked,
    'board': board,
  };

  /// What a phone sends. Null when it is not right.
  static Map<String, String>? parseBoard(Object? json) {
    if (json is! Map) return null;
    final name = json['name'], row = json['row'];
    if (name is! String || name.length > 80) return null;
    if (row is! String || row.length > 80) return null;
    return name.isEmpty && row.isEmpty ? null : {'name': name, 'row': row};
  }

  static Member fromJson(Map<dynamic, dynamic> j) => Member(
    role: Role.values.byName(j['role'] as String),
    shares: j['shares'] as bool,
    lap: switch (j['lap']) {
      final Map lap => SharedLap.parse(lap, lap['rev'] as int),
      _ => null,
    },
    asked: j['asked'] as String?,
    board: parseBoard(j['board']),
  );
}

/// A race that a team drives together. Only its members know about it.
class TeamEvent {
  TeamEvent._({
    required this.id,
    required this.code,
    required this.captain,
    required this.details,
    required this.members,
    required this.results,
    this.beat,
    this.plan,
    Map<String, int>? photos,
  }) : photos = photos ?? {};

  final String id, code;

  /// Email address of who made it, or who took over from them.
  String captain;

  /// Name, kind, track, kart, time and qualifying.
  Map<String, Object?> details;

  /// By email address, in the order in which they joined.
  final Map<String, Member> members;

  /// Whose lap the team compares with. Null for the fastest one.
  String? beat;

  /// The drives of the event by session: {by, driver, laps, bestUs, at,
  /// qualifying}.
  final Map<String, Map<String, Object?>> results;

  /// The pit plan of an endurance race, which the server only passes on.
  Map<dynamic, dynamic>? plan;

  /// Goes up with every change to the plan or the photos.
  int planRev = 0;

  /// What the phone called its last change, so that it knows that it arrived when
  /// the answer got lost.
  String? planChange;

  /// Pictures of the drivers and the team: ID and revision.
  final Map<String, int> photos;

  /// What phones get to see of all that.
  Map<String, Object?> get planJson => {
    'rev': planRev,
    'change': planChange,
    'plan': plan,
    'photos': photos,
  };

  Map<String, Object?> _toJson() => {
    'id': id,
    'code': code,
    'captain': captain,
    'details': details,
    'members': {
      for (final MapEntry(:key, :value) in members.entries) key: value.toJson(),
    },
    'beat': beat,
    'results': results,
    if (planRev > 0) 'pit': planJson,
  };

  static TeamEvent _fromJson(Map<dynamic, dynamic> j) =>
      TeamEvent._(
          id: j['id'] as String,
          code: j['code'] as String,
          captain: j['captain'] as String,
          details: (j['details'] as Map).cast(),
          members: {
            for (final MapEntry(:key, :value) in (j['members'] as Map).entries)
              key as String: Member.fromJson(value as Map),
          },
          beat: j['beat'] as String?,
          results: {
            for (final MapEntry(:key, :value) in (j['results'] as Map).entries)
              key as String: (value as Map).cast(),
          },
          plan: (j['pit'] as Map?)?['plan'] as Map?,
          photos: ((j['pit'] as Map?)?['photos'] as Map?)?.cast(),
        )
        ..planRev = (j['pit'] as Map?)?['rev'] as int? ?? 0
        ..planChange = (j['pit'] as Map?)?['change'] as String?;

  static String? _text(Object? value, int most) {
    if (value is! String) return null;
    final clean = value.replaceAll(RegExp(r'[\x00-\x1f\x7f\s]+'), ' ').trim();
    return clean.isEmpty || clean.length > most ? null : clean;
  }

  /// What a phone sends. Null when it is not right.
  static Map<String, Object?>? parseDetails(Map<dynamic, dynamic> j) {
    final name = _text(j['name'], 60);
    final track = j['track'], kart = j['kart'], at = j['at'];
    if (name == null || track is! Map || at is! String) return null;
    if (jsonEncode(track).length > 20000) return null;
    if (kart != null && _text(kart, 30) == null) return null;
    final time = at.length > 40 ? null : DateTime.tryParse(at);
    if (time == null) return null;
    final kind = j['kind'];
    if (kind != null && !EventKind.values.any((k) => k.name == kind)) {
      return null;
    }
    final qualifying = _qualifying(j['qualifying']);
    if (qualifying == null && j['qualifying'] != null) return null;
    return {
      'name': name,
      // Older versions of the app do not say. Null is none.
      if (j.containsKey('qualifying')) 'qualifying': qualifying,
      // Older versions of the app do not say.
      'kind': ?kind,
      'track': track,
      'kart': _text(kart, 30),
      'at': time.toUtc().toIso8601String(),
    };
  }

  /// How long it takes, and the break between it and the race, in milliseconds.
  static Map<String, int>? _qualifying(Object? json) {
    const minute = 60 * 1000, day = 24 * 60 * minute;
    if (json case {
      'ms': final int ms,
      'breakMs': final int rest,
    } when ms >= minute && ms <= day && rest >= 0 && rest <= day) {
      return {'ms': ms, 'breakMs': rest};
    }
    return null;
  }

  static Map<String, Object?>? parseResult(String by, Map<dynamic, dynamic> j) {
    final laps = j['laps'], best = j['bestUs'], at = j['at'];
    if (laps is! int || laps < 0 || best is! int? || at is! String) return null;
    if (at.length > 40 || DateTime.tryParse(at) == null) return null;
    return {
      'by': by,
      'driver': _text(j['driver'], 60),
      'laps': laps,
      'bestUs': best,
      'at': at,
      if (j['qualifying'] == true) 'qualifying': true,
    };
  }
}

/// All events: ID.json, ID/PERSON.rbx with the best laps that members share, and
/// ID/PHOTO.jpg with the pictures of the pit plan.
class Events {
  Events._(this.root, this._all, this._personId);

  final Directory root;
  final Map<String, TeamEvent> _all;

  /// Names the files, so that they do not hold email addresses.
  final String Function(String email) _personId;
  Future<void> _last = Future.value();
  final _random = Random.secure();

  static const maxMembers = 50, maxPerCaptain = 200, maxResults = 500;

  /// A few minutes of driving.
  static const maxLapBytes = 700 * 1000;

  /// Laps and pictures in all the events of one captain.
  static const maxCaptainBytes = 50 * 1000 * 1000;

  static const maxPlan = 100 * 1000, maxPhotoBytes = 400 * 1000, maxPhotos = 40;

  static Future<Events> open(
    Directory root,
    String Function(String email) personId,
  ) async {
    await root.create(recursive: true);
    final all = <String, TeamEvent>{};
    await for (final file in root.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final e = TeamEvent._fromJson(
          jsonDecode(await file.readAsString()) as Map,
        );
        all[e.id] = e;
      } catch (e) {
        // One damaged file must not stop the rest.
        stderr.writeln('Could not read ${file.path}: $e');
      }
    }
    return Events._(root, all, personId);
  }

  TeamEvent? operator [](String id) => _all[id];

  Iterable<TeamEvent> of(String email) =>
      _all.values.where((e) => e.members.containsKey(email));

  TeamEvent? byCode(String code) =>
      _all.values.where((e) => e.code == code).firstOrNull;

  /// Whether [email] may know about the event [id].
  bool isMember(String id, String email) =>
      _all[id]?.members.containsKey(email) ?? false;

  File _file(String id) => File('${root.path}/$id.json');
  Directory _folder(String id) => Directory('${root.path}/$id');
  File lapFile(String id, String email) =>
      File('${_folder(id).path}/${_personId(email)}.rbx');

  Future<void> _write(File file, List<int> bytes) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }

  Future<void> _save(TeamEvent e) =>
      _write(_file(e.id), utf8.encode(jsonEncode(e._toJson())));

  /// Easy to read out: without 0 and O, 1, I and L.
  static const _letters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  String _newCode() {
    while (true) {
      final code = [
        for (var i = 0; i < 6; i++) _letters[_random.nextInt(_letters.length)],
      ].join();
      if (byCode(code) == null) return code;
    }
  }

  /// Makes an event, or changes one of the same captain. False when that is not
  /// allowed.
  Future<bool> put(String id, String email, Map<String, Object?> details) =>
      _inOrder(() async {
        final old = _all[id];
        if (old != null) {
          if (old.captain != email) return false;
          final before = old.details['track'];
          // Laps from another track or kart say nothing about this one.
          final moved =
              jsonEncode([old.details['track'], old.details['kart']]) !=
              jsonEncode([details['track'], details['kart']]);
          // An older app would otherwise turn it into another kind, and forget
          // the qualifying.
          old.details = {
            'kind': ?old.details['kind'],
            'qualifying': ?old.details['qualifying'],
            ...details,
          };
          if (moved) {
            old.beat = null;
            for (final m in old.members.values) {
              m.lap = null;
            }
          }
          if (jsonEncode(before) != jsonEncode(details['track'])) {
            for (final m in old.members.values) {
              m.board = null;
            }
          }
          await _save(old);
          return true;
        }
        if (_all.values.where((e) => e.captain == email).length >=
            maxPerCaptain) {
          return false;
        }
        final e = TeamEvent._(
          id: id,
          code: _newCode(),
          captain: email,
          details: details,
          members: {email: Member(role: Role.first)},
          results: {},
        );
        await _save(e);
        _all[id] = e;
        return true;
      });

  /// Runs [change] on an event and saves it. Everything stays as it was when
  /// [change] returns false.
  Future<bool> change(
    String id,
    Future<bool> Function(TeamEvent event) change,
  ) => _inOrder(() async {
    final e = _all[id];
    if (e == null || !await change(e)) return false;
    await _save(e);
    return true;
  });

  Future<bool> join(String id, String email) => change(id, (e) async {
    if (e.members.containsKey(email)) return true;
    if (e.members.length >= maxMembers) return false;
    e.members[email] = Member();
    return true;
  });

  Future<bool> removeMember(String id, String email) => change(id, (e) async {
    if (email == e.captain) return false;
    return _takeOut(e, email);
  });

  Future<bool> _takeOut(TeamEvent e, String email) async {
    if (e.members.remove(email) == null) return false;
    if (e.beat == email) e.beat = null;
    for (final m in e.members.values) {
      if (m.asked == email) m.asked = null;
    }
    await _deleteLap(e.id, email);
    return true;
  }

  /// Somebody leaves the server. Their drives go too, and whoever joined next
  /// becomes the captain in their place. An event without anyone else goes.
  Future<void> forget(String email) async {
    for (final id in _all.keys.toList()) {
      final e = _all[id];
      if (e == null) continue;
      if (e.captain == email && e.members.keys.every((m) => m == email)) {
        await delete(id, email);
        continue;
      }
      if (!e.members.containsKey(email) &&
          !e.results.values.any((r) => r['by'] == email) &&
          !_inPlan(e, email)) {
        continue;
      }
      Future<bool> out(TeamEvent e) async {
        await _takeOut(e, email);
        e.results.removeWhere((_, r) => r['by'] == email);
        if (e.captain == email) e.captain = e.members.keys.first;
        return true;
      }

      _inPlan(e, email)
          ? await _changePlan(id, (e) async {
              await _hideInPlan(e, email);
              return out(e);
            })
          : await change(id, out);
    }
  }

  static List<Map<dynamic, dynamic>> _maps(Object? list) => [
    if (list is List)
      for (final x in list)
        if (x is Map) x,
  ];

  bool _inPlan(TeamEvent e, String email) {
    final id = _personId(email);
    return _maps(
      e.plan?['drivers'],
    ).any((d) => d['member'] == id || d['id'] == id);
  }

  /// The team may be racing by this plan, so the stints stay, without saying
  /// whose they were.
  Future<void> _hideInPlan(TeamEvent e, String email) async {
    final person = _personId(email);
    final plan = jsonDecode(jsonEncode(e.plan)) as Map;
    for (final d in _maps(plan['drivers'])) {
      if (d['member'] != person && d['id'] != person) continue;
      final old = d['id'], id = 'former-${_newCode()}';
      d
        ..['id'] = id
        ..['name'] = 'Former driver'
        ..remove('member');
      for (final s in _maps(plan['stints'])) {
        if (s['driver'] == old) s['driver'] = id;
      }
      if (e.photos.remove(old) != null) {
        final file = photoFile(e.id, old as String);
        if (await file.exists()) await file.delete();
      }
    }
    e
      ..plan = plan
      ..planChange = null;
  }

  /// Throws [StorageFull] when [size] more bytes in [file] are too many for the
  /// events of its captain.
  Future<void> _fits(TeamEvent event, File file, int size) async {
    var sum = size;
    for (final e in _all.values.toList()) {
      if (e.captain != event.captain) continue;
      final folder = _folder(e.id);
      if (!await folder.exists()) continue;
      await for (final f in folder.list()) {
        if (f is File && f.path != file.path) sum += await f.length();
      }
    }
    if (sum > maxCaptainBytes) throw const StorageFull();
  }

  Future<void> _deleteLap(String id, String email) async {
    final file = lapFile(id, email);
    if (await file.exists()) await file.delete();
  }

  Future<bool> setRole(String id, String email, Role role) =>
      change(id, (e) async {
        final m = e.members[email];
        if (m == null) return false;
        if (role == Role.first) {
          for (final other in e.members.values) {
            if (other.role == Role.first) other.role = Role.drives;
          }
        }
        m.role = role;
        return true;
      });

  Future<bool> setBoard(String id, String email, Map<String, String>? board) =>
      change(id, (e) async {
        final m = e.members[email];
        if (m == null) return false;
        m.board = board;
        return true;
      });

  Future<bool> setShares(String id, String email, bool on) =>
      change(id, (e) async {
        final m = e.members[email]!;
        m
          ..shares = on
          ..asked = null;
        if (on) return true;
        m.lap = null;
        if (e.beat == email) e.beat = null;
        await _deleteLap(id, email);
        return true;
      });

  Future<bool> setLap(
    String id,
    String email,
    SharedLap lap,
    List<int> recording,
  ) => change(id, (e) async {
    final m = e.members[email]!;
    if (!m.shares) return false;
    await _fits(e, lapFile(id, email), recording.length);
    // The recording first: a lap never appears without one.
    await _write(lapFile(id, email), recording);
    m
      ..lap = lap
      ..asked = null;
    return true;
  });

  Future<bool> delete(String id, String email) => _inOrder(() async {
    final e = _all[id];
    if (e == null) return true;
    if (e.captain != email) return false;
    if (await _file(id).exists()) await _file(id).delete();
    _all.remove(id);
    _planNews.remove(id)?.complete();
    final folder = _folder(id);
    if (await folder.exists()) await folder.delete(recursive: true);
    return true;
  });

  final Map<String, Completer<void>> _planNews = {};

  Future<bool> _changePlan(
    String id,
    Future<bool> Function(TeamEvent event) apply,
  ) async {
    final done = await change(id, (e) async {
      if (!await apply(e)) return false;
      // Never the same again after a restart of the server.
      e.planRev = max(e.planRev + 1, DateTime.now().millisecondsSinceEpoch);
      return true;
    });
    if (done) _planNews.remove(id)?.complete();
    return done;
  }

  /// Changes the plan. False when somebody else did that after revision [after].
  Future<bool> setPlan(
    String id,
    int after,
    String? name,
    Map<dynamic, dynamic> plan,
  ) => _changePlan(id, (e) async {
    if (e.planRev != after) return false;
    e
      ..plan = plan
      ..planChange = name;
    return true;
  });

  /// Waits for up to [wait] while the plan is still at revision [after].
  Future<void> planNews(String id, int after, Duration wait) async {
    if (_all[id]?.planRev != after) return;
    final news = _planNews[id] ??= Completer();
    await news.future.timeout(wait, onTimeout: () {});
  }

  File photoFile(String id, String photo) =>
      File('${_folder(id).path}/$photo.jpg');

  /// Keeps a picture, or deletes it without [bytes].
  Future<bool> setPhoto(String id, String photo, List<int>? bytes) =>
      _changePlan(id, (e) async {
        final file = photoFile(id, photo);
        if (bytes == null) {
          if (e.photos.remove(photo) == null) return false;
          if (await file.exists()) await file.delete();
          return true;
        }
        if (!e.photos.containsKey(photo) && e.photos.length >= maxPhotos) {
          return false;
        }
        await _fits(e, file, bytes.length);
        await _write(file, bytes);
        e.photos[photo] = max(
          (e.photos[photo] ?? 0) + 1,
          DateTime.now().millisecondsSinceEpoch,
        );
        return true;
      });

  /// One change at a time.
  Future<T> _inOrder<T>(Future<T> Function() change) {
    final result = _last.then((_) => change());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  static bool validId(String id) => Archive.validId(id);
}
