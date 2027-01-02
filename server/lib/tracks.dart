import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'archive.dart';

/// Checks a track that somebody sent in. The app defines what is in one, in
/// lib/core/venues.dart; every phone that downloads it has to be able to read
/// it.
abstract final class TrackCheck {
  static const maxNote = 500;
  static const _maxPoints = 5000;

  /// The track with only what belongs in it, or what is wrong with it.
  static (Map<String, dynamic>?, String?) check(Object? json) {
    if (json is! Map || json['format'] != 1) {
      return (null, 'The server needs an update to read this track.');
    }
    try {
      return _read(json);
    } on FormatException catch (e) {
      return (null, e.message);
    } on TypeError {
      return (null, 'This is not a complete track.');
    }
  }

  static (Map<String, dynamic>?, String?) _read(Map<dynamic, dynamic> j) {
    final id = j['id'] as String;
    if (!Archive.validId(id)) throw const FormatException('Not a track.');
    final outline = _places(j['outline'], 'The outline', _maxPoints);
    if (outline.length < 8) {
      throw const FormatException('The outline has too few points.');
    }
    var length = 0.0;
    var from = outline.last;
    for (final p in outline) {
      final step = _metres(from, p);
      if (step > 250) {
        throw const FormatException('The outline is not a closed loop.');
      }
      length += step;
      from = p;
    }
    if (length < 100 || length > 10000) {
      throw const FormatException('The outline is too short or too long.');
    }
    final layouts = j['layouts'] as List;
    if (layouts.isEmpty || layouts.length > 2) {
      throw const FormatException('A track has one or two directions.');
    }
    final checked = [for (final t in layouts) _layout(t as Map, outline)];
    if (checked.map((t) => t['id']).toSet().length != checked.length) {
      throw const FormatException('Both directions have the same ID.');
    }
    final zoom = j['imageryZoom'] as int;
    final pit = j['pit'] as List?;
    return (
      {
        'format': 1,
        'id': id,
        'version': j['version'] as int,
        // The track that this is another layout of.
        if (j['layoutOf'] case final String main
            when Archive.validId(main) && main != id)
          'layoutOf': main,
        'name': _text(j['name'], 80, 'name'),
        'place': _text(j['place'], 120, 'place'),
        'description': _text(j['description'], 3000, null),
        'facts': [
          for (final f in _short(j['facts'], 30))
            [_text((f as List)[0], 60, 'fact'), _text(f[1], 400, 'fact')],
        ],
        'note': _text(j['note'], 1000, null),
        'outline': outline,
        'corners': [
          for (final c in _short(j['corners'], 80))
            [
              _text((c as List)[0], 12, 'corner'),
              ..._place([c[1], c[2]], outline.first, 'A corner'),
            ],
        ],
        'layouts': checked,
        'imageryZoom': zoom.clamp(10, 22),
        'karts': [for (final k in _short(j['karts'], 40)) _text(k, 60, 'kart')],
        if (pit != null)
          'pit': [
            for (final p in _short(pit, 100))
              _place(p, outline.first, 'The pit zone'),
          ],
      },
      null,
    );
  }

  static List<dynamic> _short(Object? list, int most) {
    if ((list as List).length > most) {
      throw const FormatException('The track has too many parts.');
    }
    return list;
  }

  /// [required] names what may not be empty.
  static String _text(Object? value, int most, String? required) {
    final text = (value as String).trim();
    if (required != null && text.isEmpty) {
      throw FormatException('The $required is missing.');
    }
    if (text.length > most) {
      throw const FormatException('One of the texts is too long.');
    }
    return text;
  }

  static List<List<double>> _places(Object? list, String what, int most) => [
    for (final p in _short(list, most)) _place(p, null, what),
  ];

  static List<double> _place(Object? p, List<double>? near, String what) {
    final lat = ((p as List)[0] as num).toDouble();
    final lon = (p[1] as num).toDouble();
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 85 || lon.abs() > 180) {
      throw FormatException('$what is not on the map.');
    }
    if (near != null && _metres(near, [lat, lon]) > 5000) {
      throw FormatException('$what is far from the track.');
    }
    return [lat, lon];
  }

  static Map<String, dynamic> _layout(
    Map<dynamic, dynamic> t,
    List<List<double>> outline,
  ) {
    final id = t['id'] as String;
    if (!Archive.validId(id)) throw const FormatException('Not a track.');
    Map<String, dynamic> gate(Object? g) {
      final [lat, lon] = _place(
        [(g as Map)['lat'], g['lon']],
        outline.first,
        'A line',
      );
      final heading = (g['heading'] as num).toDouble();
      final width = (g['width'] as num).toDouble();
      if (!heading.isFinite || !(width >= 1 && width <= 100)) {
        throw const FormatException('A line has no direction or width.');
      }
      var nearest = double.infinity;
      for (final p in outline) {
        nearest = min(nearest, _metres(p, [lat, lon]));
      }
      // The points of an outline can be some way apart.
      if (nearest > 130) {
        throw const FormatException('A line is not on the outline.');
      }
      return {'lat': lat, 'lon': lon, 'heading': heading, 'width': width};
    }

    return {
      'id': id,
      'name': _text(t['name'], 120, 'name'),
      'finish': gate(t['finish']),
      'sectors': [for (final s in _short(t['sectors'], 20)) gate(s)],
    };
  }

  static double _metres(List<double> a, List<double> b) {
    const degree = 111319.49;
    final x = (b[1] - a[1]) * degree * cos(a[0] * pi / 180);
    final y = (b[0] - a[0]) * degree;
    return sqrt(x * x + y * y);
  }

  /// Metres between the start lines of two tracks.
  static double apart(Map<String, dynamic> a, Map<String, dynamic> b) {
    List<double> start(Map<String, dynamic> t) {
      final finish = ((t['layouts'] as List).first as Map)['finish'];
      if (finish is! Map) return const [90, 0];
      return [
        (finish['lat'] as num).toDouble(),
        (finish['lon'] as num).toDouble(),
      ];
    }

    return _metres(start(a), start(b));
  }
}

/// The officially supported tracks: those that come with the server, one file
/// each called ID.json, and those that an admin approved, in [_root]:
///   ID.json                the version of now, or {version, removed: true}
///   earlier/ID.VERSION.json
/// Of a track that is in both the higher version counts.
class SupportedTracks {
  SupportedTracks._(this._root, this._included, this._approved);

  final Directory _root;
  final Map<String, Map<String, dynamic>> _included, _approved;

  static Future<SupportedTracks> load(
    Directory included,
    Directory root,
  ) async {
    await Directory('${root.path}/earlier').create(recursive: true);
    return SupportedTracks._(
      root,
      await _read(included),
      await _read(root, removed: true),
    );
  }

  static Future<Map<String, Map<String, dynamic>>> _read(
    Directory folder, {
    bool removed = false,
  }) async {
    final all = <String, Map<String, dynamic>>{};
    if (!await folder.exists()) return all;
    await for (final file in folder.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final text = await file.readAsString();
        final id = file.uri.pathSegments.last.replaceFirst('.json', '');
        if (removed) {
          if (jsonDecode(text) case {'removed': true, 'version': int _}) {
            all[id] = jsonDecode(text) as Map<String, dynamic>;
            continue;
          }
        }
        final track = parse(text);
        if (track['id'] != id) {
          throw const FormatException('Named after another track');
        }
        all[id] = track;
      } catch (e) {
        // One damaged file must not hide the others.
        stderr.writeln('Could not read ${file.path}: $e');
      }
    }
    return all;
  }

  /// Checks what the server itself needs to know about a track.
  static Map<String, dynamic> parse(String text) {
    final json = jsonDecode(text);
    if (json case {
      'format': int _,
      'id': final String id,
      'version': int _,
      'name': String _,
      'place': String _,
      'layouts': final List<dynamic> layouts,
    } when Archive.validId(id)) {
      if (layouts.isNotEmpty &&
          layouts.every((t) => t is Map && t['id'] is String)) {
        return json as Map<String, dynamic>;
      }
    }
    throw const FormatException('Not a track');
  }

  /// Also when it was taken off the list.
  Map<String, dynamic>? _latest(String id) {
    final a = _approved[id], b = _included[id];
    if (a == null || b == null) return a ?? b;
    return (b['version'] as int) > (a['version'] as int) ? b : a;
  }

  Map<String, dynamic>? operator [](Object? id) {
    if (id is! String) return null;
    final track = _latest(id);
    return track == null || track['removed'] == true ? null : track;
  }

  /// Those that come with the server first, then by ID, which for tracks from
  /// the app is when they were made.
  Iterable<Map<String, dynamic>> get all => [
    ..._included.keys,
    for (final id in _approved.keys.toList()..sort())
      if (!_included.containsKey(id)) id,
  ].map((id) => this[id]).nonNulls;

  /// Enough to choose from, and for a phone to see what is new.
  List<Map<String, dynamic>> get list => [
    for (final t in all)
      {
        for (final key in const ['id', 'version', 'format', 'name', 'place'])
          key: t[key],
        'layouts': [for (final l in t['layouts'] as List) l['id']],
        'layoutOf': ?mainOf(t)?['id'],
      },
  ]..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));

  /// The supported track that [track] is another layout of. When it does not say
  /// so, that is the oldest one whose start line is close.
  Map<String, dynamic>? mainOf(Map<String, dynamic> track) {
    if (this[track['layoutOf']] case final main?) return main;
    for (final t in all) {
      if (t['id'] == track['id']) return null;
      if (this[t['layoutOf']] != null) continue;
      if (TrackCheck.apart(t, track) < 300) return t;
    }
    return null;
  }

  /// Whether another track already has a layout of [track].
  bool clashes(Map<String, dynamic> track) {
    Set<Object?> ids(Map<String, dynamic> t) => {
      for (final l in t['layouts'] as List) (l as Map)['id'],
    };
    final mine = ids(track);
    return all.any(
      (t) => t['id'] != track['id'] && ids(t).intersection(mine).isNotEmpty,
    );
  }

  /// The names of the other tracks within [metres].
  List<String> near(Map<String, dynamic> track, {double metres = 1200}) => [
    for (final t in all)
      if (t['id'] != track['id'] && TrackCheck.apart(t, track) < metres)
        t['name'] as String,
  ];

  File _file(String id) => File('${_root.path}/$id.json');
  File _earlier(String id, int version) =>
      File('${_root.path}/earlier/$id.$version.json');

  /// Makes [track] the version of now, with the next number. Changes have to
  /// come one after the other.
  Future<void> publish(Map<String, dynamic> track) async {
    final id = track['id'] as String;
    final before = _latest(id);
    await _put(id, {
      ...track,
      'version': before == null ? 1 : (before['version'] as int) + 1,
    });
  }

  /// Phones that have it keep it, but nobody can download it any more.
  Future<bool> takeOff(String id) async {
    final now = this[id];
    if (now == null) return false;
    await _put(id, {'version': now['version'], 'removed': true});
    return true;
  }

  Future<int?> _versionBefore(String id, int version) async {
    for (var v = version - 1; v > 0; v--) {
      if (await _earlier(id, v).exists()) return v;
    }
    return null;
  }

  /// Brings back the version before this one, with a new number so that phones
  /// take it. A track that was taken off comes back as it was.
  Future<bool> goBack(String id) async {
    final now = _latest(id);
    if (now == null) return false;
    final version = now['version'] as int;
    final before = await _versionBefore(
      id,
      now['removed'] == true ? version + 1 : version,
    );
    if (before == null) return false;
    await publish(parse(await _earlier(id, before).readAsString()));
    return true;
  }

  Future<void> _put(String id, Map<String, dynamic> next) async {
    if (this[id] case final now?) {
      await _write(_earlier(id, now['version'] as int), now);
    }
    await _write(_file(id), next);
    _approved[id] = next;
  }

  static Future<void> _write(File file, Object value) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(value), flush: true);
    await tmp.rename(file.path);
  }
}

enum SubmissionState { waiting, approved, returned }

/// A track that somebody sent in. There is one for each person and track, so
/// sending it again replaces it.
class Submission {
  Submission._({
    required this.by,
    required this.track,
    required this.note,
    required this.at,
    required this.rev,
    this.state = SubmissionState.waiting,
    this.reason = '',
  });

  /// An email address.
  final String by;
  final Map<String, dynamic> track;
  final String note;
  final int at;

  /// Goes up each time it is sent, so that nobody approves what they did not
  /// see.
  final int rev;
  SubmissionState state;

  /// Why it was sent back.
  String reason;

  String get trackId => track['id'] as String;

  Map<String, dynamic> _toJson() => {
    'by': by,
    'track': track,
    'note': note,
    'at': at,
    'rev': rev,
    'state': state.name,
    'reason': reason,
  };

  static Submission _fromJson(Map<String, dynamic> j) => Submission._(
    by: j['by'] as String,
    track: j['track'] as Map<String, dynamic>,
    note: j['note'] as String,
    at: j['at'] as int,
    rev: j['rev'] as int,
    state: SubmissionState.values.byName(j['state'] as String),
    reason: j['reason'] as String,
  );
}

/// The tracks that were sent in, one file each, and what admins do with them.
class Submissions {
  Submissions._(this._root, this._all, this.tracks);

  final Directory _root;

  /// By [_key].
  final Map<String, Submission> _all;
  final SupportedTracks tracks;
  Future<void> _last = Future.value();

  static const maxWaiting = 20;

  static Future<Submissions> open(
    Directory root,
    SupportedTracks tracks,
    String Function(String email) personId,
  ) async {
    await root.create(recursive: true);
    final all = <String, Submission>{};
    await for (final file in root.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final s = Submission._fromJson(
          jsonDecode(await file.readAsString()) as Map<String, dynamic>,
        );
        all['${personId(s.by)}-${s.trackId}'] = s;
      } catch (e) {
        stderr.writeln('Could not read ${file.path}: $e');
      }
    }
    return Submissions._(root, all, tracks);
  }

  Iterable<MapEntry<String, Submission>> get waiting =>
      _all.entries.where((e) => e.value.state == SubmissionState.waiting);

  Iterable<Submission> of(String email) =>
      _all.values.where((s) => s.by == email);

  File _file(String key) => File('${_root.path}/$key.json');

  Future<void> _save(String key, Submission s) =>
      SupportedTracks._write(_file(key), s._toJson());

  /// Live timing is only set by whoever runs the server, because it makes the
  /// phones read another website. All layouts of a track have the same.
  Map<String, dynamic> _withTiming(Map<String, dynamic> track) => {
    ...track,
    'timing':
        ?(tracks[track['id']]?['timing'] ??
        tracks[track['layoutOf']]?['timing']),
  };

  /// Returns what is wrong with it.
  Future<String?> send(
    String key,
    String email,
    Map<String, dynamic> track,
    String note,
  ) => _inOrder(() async {
    if (tracks.clashes(track)) return 'Another track has the same ID.';
    final main = tracks[track['layoutOf']];
    if (main != null && TrackCheck.apart(main, track) > 3000) {
      return 'This is too far from ${main['name']} to be a layout of it.';
    }
    final before = _all[key];
    final others = of(
      email,
    ).where((s) => s.state == SubmissionState.waiting && !identical(s, before));
    if (others.length >= maxWaiting) {
      return 'Too many of your tracks are waiting for a review.';
    }
    final s = Submission._(
      by: email,
      track: _withTiming(track),
      note: note,
      at: DateTime.now().millisecondsSinceEpoch,
      rev: max(DateTime.now().millisecondsSinceEpoch, (before?.rev ?? 0) + 1),
    );
    await _save(key, s);
    _all[key] = s;
    return null;
  });

  Future<void> remove(String key) => _inOrder(() => _delete(key));

  Future<void> _delete(String key) async {
    if (_all.remove(key) == null) return;
    final file = _file(key);
    if (await file.exists()) await file.delete();
  }

  /// Somebody leaves. Tracks that were approved stay on the list, which does not
  /// say who sent them.
  Future<void> forget(String email) => _inOrder(() async {
    for (final MapEntry(:key, :value) in _all.entries.toList()) {
      if (value.by == email) await _delete(key);
    }
  });

  /// Puts it on the list, with the changes of the admin in [corrected]. Returns
  /// false when it is not waiting any more, or changed since.
  Future<bool> approve(
    String key,
    Object? rev, [
    Map<String, dynamic>? corrected,
  ]) => _answer(key, rev, SubmissionState.approved, '', (s) async {
    final track = corrected ?? s.track;
    if (track['id'] != s.trackId || tracks.clashes(track)) return false;
    await tracks.publish(_withTiming(track));
    return true;
  });

  Future<bool> sendBack(String key, Object? rev, String reason) =>
      _answer(key, rev, SubmissionState.returned, reason, (_) async => true);

  Future<bool> _answer(
    String key,
    Object? rev,
    SubmissionState state,
    String reason,
    Future<bool> Function(Submission) first,
  ) => _inOrder(() async {
    final s = _all[key];
    if (s == null || s.state != SubmissionState.waiting || s.rev != rev) {
      return false;
    }
    if (!await first(s)) return false;
    s
      ..state = state
      ..reason = reason;
    await _save(key, s);
    return true;
  });

  Future<bool> takeOff(String id) => _inOrder(() => tracks.takeOff(id));
  Future<bool> goBack(String id) => _inOrder(() => tracks.goBack(id));

  /// One change at a time.
  Future<T> _inOrder<T>(Future<T> Function() change) {
    final result = _last.then((_) => change());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
