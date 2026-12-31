import 'package:flutter/foundation.dart';

import '../core/track.dart';
import '../core/venues.dart';
import '../data/store.dart';

enum SentState { waiting, approved, returned }

/// A track that the user sent in to become an officially supported one.
class SentTrack {
  const SentTrack(this.venue, this.state, this.reason);

  final Venue venue;
  final SentState state;

  /// Why it was sent back. Can be empty.
  final String reason;

  String get id => venue.id;

  factory SentTrack.fromJson(Map<String, dynamic> j) => SentTrack(
    Venue.fromJson(j['track'] as Map<String, dynamic>),
    SentState.values.byName(j['state'] as String),
    j['reason'] as String,
  );
}

/// A track of somebody that an admin can approve or send back.
class TrackSubmission {
  const TrackSubmission({
    required this.id,
    required this.rev,
    required this.by,
    required this.venue,
    required this.note,
    required this.at,
    required this.now,
    required this.near,
    this.main,
  });

  final String id, by, note;

  /// What the admin saw. The server refuses an answer to an earlier one.
  final int rev;
  final Venue venue;
  final DateTime at;

  /// The official version that it would replace. Null for a new track.
  final Venue? now;

  /// The names of other supported tracks at the same place.
  final List<String> near;

  /// The supported track that this is another layout of.
  final String? main;

  factory TrackSubmission.fromJson(Map<String, dynamic> j) => TrackSubmission(
    id: j['id'] as String,
    rev: j['rev'] as int,
    by: j['by'] as String,
    venue: Venue.fromJson(j['track'] as Map<String, dynamic>),
    note: j['note'] as String,
    at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int, isUtc: true),
    now: switch (j['now']) {
      final Map<String, dynamic> now => Venue.fromJson(now),
      _ => null,
    },
    near: (j['near'] as List).cast<String>().toList(),
    main: j['main'] as String?,
  );
}

/// The tracks that wait for an admin, and what became of the user's own. Only
/// as the server last said.
class TrackReview extends ChangeNotifier {
  /// Whether the user approves tracks.
  bool admin = false;

  List<SentTrack> _mine = [];
  List<TrackSubmission> _waiting = [];

  List<SentTrack> get mine => _mine;

  /// Empty for those who are not an admin.
  List<TrackSubmission> get waiting => _waiting;

  SentTrack? of(String id) => _mine.where((s) => s.id == id).firstOrNull;

  void update(Map<String, dynamic> json) {
    admin = json['admin'] == true;
    _mine = _read(json['mine'], SentTrack.fromJson, (s) => s.id);
    _waiting = _read(json['waiting'], TrackSubmission.fromJson, (s) => s.id)
      ..sort((a, b) => a.at.compareTo(b.at));
    notifyListeners();
  }

  static List<T> _read<T>(
    Object? json,
    T Function(Map<String, dynamic>) parse,
    String Function(T) id,
  ) {
    final all = <T>[];
    for (final s in json as List? ?? const []) {
      try {
        final one = parse(s as Map<String, dynamic>);
        if (Store.safeId.hasMatch(id(one))) all.add(one);
      } catch (e) {
        // From a newer server, perhaps.
        debugPrint('Skipped a track that was sent in: $e');
      }
    }
    return all;
  }

  void forget() {
    admin = false;
    _mine = [];
    _waiting = [];
    notifyListeners();
  }
}

/// What is different in [next], for the user, one line each.
List<String> changesBetween(Venue now, Venue next) {
  final changes = <String>[];
  double apart(Gate a, Gate b) =>
      toMetres(a.latitude, a.longitude, b.latitude, b.longitude).magnitude;
  void line(String name, Gate a, Gate b) {
    final moved = apart(a, b);
    final turned = ((b.heading - a.heading + 540) % 360 - 180).abs();
    if (moved >= 0.5) {
      changes.add('$name moved ${moved.toStringAsFixed(1)} m');
    } else if (turned >= 1 || (a.width - b.width).abs() >= 0.5) {
      changes.add('$name turned or resized');
    }
  }

  final a = now.layouts.first, b = next.layouts.first;
  line('Start/finish line', a.finish, b.finish);
  if (a.sectors.length != b.sectors.length) {
    changes.add(
      'Sector lines: ${a.sectors.length} before, '
      '${b.sectors.length} now',
    );
  } else {
    for (final (i, s) in a.sectors.indexed) {
      line('Sector line ${i + 1}', s, b.sectors[i]);
    }
  }
  // How far the new outline is from the old one at most.
  var farthest = 0.0;
  void compare(List<(double, double)> from, List<(double, double)> to) {
    for (final p in from) {
      var nearest = double.infinity;
      var last = to.last;
      for (final q in to) {
        final d = _toSegment(p, last, q);
        if (d < nearest) nearest = d;
        last = q;
      }
      if (nearest > farthest) farthest = nearest;
    }
  }

  compare(next.outline, now.outline);
  compare(now.outline, next.outline);
  if (farthest >= 0.5) {
    changes.add('Outline moved up to ${farthest.toStringAsFixed(1)} m');
  }
  if (now.clockwise != next.clockwise) {
    changes.add(
      'The usual way round is now '
      '${next.clockwise ? 'clockwise' : 'anticlockwise'}',
    );
  }
  if (now.layouts.length != next.layouts.length) {
    changes.add(
      next.layouts.length > 1
          ? 'Can now be driven both ways round'
          : 'Can now be driven one way round only',
    );
  }
  String corners(Venue v) =>
      [for (final c in v.corners) '${c.name} ${c.latitude} ${c.longitude}']
          .join(',');
  if (now.corners.length != next.corners.length) {
    changes.add(
      'Corners: ${now.corners.length} before, '
      '${next.corners.length} now',
    );
  } else if (corners(now) != corners(next)) {
    changes.add('Corners moved');
  }
  if ('${now.pit?.toJson()}' != '${next.pit?.toJson()}') {
    changes.add(
      now.pit == null
          ? 'New pit zone'
          : next.pit == null
          ? 'Pit zone taken away'
          : 'Pit zone changed',
    );
  }
  if (now.name != next.name) changes.add('Name: ${now.name} before');
  if (now.place != next.place) changes.add('Place: ${now.place} before');
  if (now.description != next.description) changes.add('Description changed');
  final before = {for (final (label, value) in now.facts) label: value};
  final after = {for (final (label, value) in next.facts) label: value};
  for (final label in {...before.keys, ...after.keys}) {
    if (before[label] != after[label]) {
      changes.add('$label: ${before[label] ?? 'nothing'} before');
    }
  }
  return changes;
}

/// Metres from [p] to the line from [a] to [b].
double _toSegment((double, double) p, (double, double) a, (double, double) b) {
  final from = toMetres(a.$1, a.$2, p.$1, p.$2);
  final to = toMetres(b.$1, b.$2, p.$1, p.$2);
  final d = to - from, length = d.x * d.x + d.y * d.y;
  final f = length == 0
      ? 0.0
      : (-(from.x * d.x + from.y * d.y) / length).clamp(0.0, 1.0);
  return (from + d * f).magnitude;
}
