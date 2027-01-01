import 'package:flutter/foundation.dart';

import '../core/kart.dart';
import '../core/track.dart';
import '../data/store.dart';
import '../leaderboard/leaderboard.dart';
import 'pit_plan.dart';

/// How the people of an event drive.
enum EventKind {
  race('Normal race', 'Everyone drives at the same time, each in a kart.'),
  endurance('Endurance', 'The team takes turns in one kart.');

  const EventKind(this.label, this.explanation);

  final String label, explanation;

  /// Events from before there were kinds are normal races.
  static EventKind parse(Object? name) =>
      values.asNameMap()[name] ?? EventKind.race;
}

/// The laps before the race that decide who starts in front.
@immutable
class Qualifying {
  const Qualifying({this.ms = 15 * _minute, this.breakMs = 15 * _minute});

  static const _minute = 60 * 1000;
  static const shortest = _minute, longest = 24 * 60 * _minute;

  final int ms;

  /// From its end to the start of the race.
  final int breakMs;

  Map<String, dynamic> toJson() => {'ms': ms, 'breakMs': breakMs};

  static Qualifying? parse(Object? json) => switch (json) {
    {'ms': final int ms, 'breakMs': final int rest} => Qualifying(
      ms: ms,
      breakMs: rest,
    ),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is Qualifying && other.ms == ms && other.breakMs == breakMs;

  @override
  int get hashCode => Object.hash(ms, breakMs);
}

/// What a member does in the race.
enum Role {
  first('Drives first'),
  drives('Drives'),
  watches('Watches');

  const Role(this.label);

  final String label;
}

/// Who a member is on the track's own leaderboard. Somebody in the team said so.
class BoardLink {
  const BoardLink(this.name, this.row);

  /// The link to [row].
  BoardLink.to(BoardRow row) : this(row.name, row.id);

  final String name;

  /// The row in the heat in which it was linked. A name like "Kart 12" is
  /// somebody else in the next one.
  final String row;

  /// The row of the member in this heat, if it can only be theirs.
  BoardRow? find(List<BoardRow> rows) => findMe(
    rows,
    chosenId: row.isEmpty ? null : row,
    name: isPersonal(name) ? name : null,
  )?.$1;

  Map<String, dynamic> toJson() => {'name': name, 'row': row};

  static BoardLink? parse(Object? json) => switch (json) {
    {'name': final String name, 'row': final String row} => BoardLink(
      name,
      row,
    ),
    _ => null,
  };
}

/// The best lap that a member shares with the team.
class SharedLap {
  const SharedLap(this.us, this.at, this.rev, {this.simulated = false});

  final int us;
  final DateTime at;

  /// Another one for every lap that the member sends.
  final int rev;
  final bool simulated;

  Map<String, dynamic> toJson() => {
    'us': us,
    'at': at.toUtc().toIso8601String(),
    'rev': rev,
    'simulated': simulated,
  };

  factory SharedLap.fromJson(Map<String, dynamic> j) => SharedLap(
    j['us'] as int,
    DateTime.parse(j['at'] as String),
    j['rev'] as int,
    simulated: j['simulated'] == true,
  );
}

class TeamMember {
  const TeamMember({
    required this.id,
    required this.name,
    this.me = false,
    this.role = Role.drives,
    this.shares = false,
    this.lap,
    this.asked,
    this.board,
  });

  final String id, name;
  final bool me;
  final Role role;

  /// Lets the team have their best lap. There may be none yet.
  final bool shares;
  final SharedLap? lap;

  /// Who asked the user for a best lap.
  final String? asked;

  /// Null while nobody linked this member to the leaderboard.
  final BoardLink? board;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'me': me,
    'role': role.name,
    'shares': shares,
    'lap': lap?.toJson(),
    'asked': asked,
    'board': board?.toJson(),
  };

  factory TeamMember.fromJson(Map<String, dynamic> j) => TeamMember(
    id: j['id'] as String,
    name: j['name'] as String,
    me: j['me'] == true,
    role: Role.values.asNameMap()[j['role']] ?? Role.drives,
    shares: j['shares'] == true,
    lap: j['lap'] == null
        ? null
        : SharedLap.fromJson(j['lap'] as Map<String, dynamic>),
    asked: j['asked'] as String?,
    board: BoardLink.parse(j['board']),
  );
}

/// One drive of the event.
class EventResult {
  const EventResult({
    required this.session,
    required this.driver,
    required this.laps,
    required this.bestUs,
    required this.at,
  });

  final String session, driver;
  final int laps;
  final int? bestUs;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'id': session,
    'driver': driver,
    'laps': laps,
    'bestUs': bestUs,
    'at': at.toUtc().toIso8601String(),
  };

  factory EventResult.fromJson(Map<String, dynamic> j) => EventResult(
    session: j['id'] as String,
    driver: j['driver'] as String,
    laps: j['laps'] as int,
    bestUs: j['bestUs'] as int?,
    at: DateTime.parse(j['at'] as String),
  );
}

/// A race that a team drives together, as the server last told it.
class TeamEvent {
  const TeamEvent({
    required this.id,
    required this.code,
    required this.name,
    required this.track,
    required this.at,
    required this.captain,
    required this.members,
    this.kind = EventKind.race,
    this.kart,
    this.qualifying,
    this.beatId,
    this.results = const [],
    this.pit = const SharedPlan(),
  });

  final String id, code, name;
  final EventKind kind;
  final Track track;
  final String? kart;

  /// When the race starts.
  final DateTime at;

  /// Null when there is none.
  final Qualifying? qualifying;

  /// From when to when the qualifying should be.
  (DateTime, DateTime)? get qualifyingTimes {
    final q = qualifying;
    if (q == null) return null;
    final end = at.subtract(Duration(milliseconds: q.breakMs));
    return (end.subtract(Duration(milliseconds: q.ms)), end);
  }

  /// When the first karts go out, for the qualifying or the race.
  DateTime get begins => qualifyingTimes?.$1 ?? at;

  /// When the race began, or should.
  DateTime get raceStart {
    final real = kind == EventKind.endurance ? pit.plan?.clock.start : null;
    return real == null ? at : DateTime.fromMillisecondsSinceEpoch(real);
  }

  /// Whether [r] was over before the race. A drive that went on into it was not.
  bool isQualifying(EventResult r) {
    if (qualifying == null) return false;
    final least = Duration(microseconds: r.laps * (r.bestUs ?? 0));
    return !r.at.add(least).isAfter(raceStart);
  }

  /// The member who made it.
  final String captain;
  final List<TeamMember> members;

  /// Whose lap everyone compares with. Null for the fastest one.
  final String? beatId;

  /// In the order in which they were driven.
  final List<EventResult> results;

  /// The pit plan, for an endurance race.
  final SharedPlan pit;

  /// Long races go on after midnight, and some for more than a day.
  bool isOver(DateTime now) {
    const hour = Duration(hours: 1);
    final plan = kind == EventKind.endurance ? pit.plan : null;
    final race = plan == null
        ? Duration.zero
        : Duration(milliseconds: plan.rules.raceMs);
    final started = plan?.clock.start;
    final start = started == null
        ? at
        : DateTime.fromMillisecondsSinceEpoch(started);
    return now.isAfter(at.add(hour * 12)) &&
        now.isAfter(start.add(race + hour * 3));
  }

  TeamMember? get me => members.where((m) => m.me).firstOrNull;
  bool get mine => me?.id == captain;

  /// What [role] is called here: in a normal race nobody drives first.
  String labelOf(Role role) => kind == EventKind.race && role == Role.first
      ? Role.drives.label
      : role.label;

  TeamMember? member(String id) => members.where((m) => m.id == id).firstOrNull;

  /// Those with a lap, the fastest first.
  List<TeamMember> get ranking =>
      members.where((m) => m.lap != null).toList()..sort((a, b) {
        final real = a.lap!.simulated;
        // Nobody can drive a simulated lap.
        if (real != b.lap!.simulated) return real ? 1 : -1;
        return a.lap!.us.compareTo(b.lap!.us);
      });

  /// The member whose lap everyone compares with. Null while there is none.
  TeamMember? get beat {
    final chosen = beatId == null ? null : member(beatId!);
    return chosen?.lap != null ? chosen : ranking.firstOrNull;
  }

  int get laps => results.fold(0, (sum, r) => sum + r.laps);

  int? get bestUs {
    int? best;
    for (final r in results) {
      final us = r.bestUs;
      if (us != null && (best == null || us < best)) best = us;
    }
    return best;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'kind': kind.name,
    'track': track.toJson(),
    'kart': kart,
    'at': at.toUtc().toIso8601String(),
    'qualifying': ?qualifying?.toJson(),
    'captain': captain,
    'members': [for (final m in members) m.toJson()],
    'beat': beatId,
    'results': [for (final r in results) r.toJson()],
    'pit': pit.toJson(),
  };

  /// Null when it cannot be read, because it is from a newer version of the app
  /// perhaps.
  static TeamEvent? parse(Object? json) {
    try {
      final j = json as Map<String, dynamic>;
      final event = TeamEvent(
        id: j['id'] as String,
        code: j['code'] as String,
        name: j['name'] as String,
        kind: EventKind.parse(j['kind']),
        track: Track.fromJson(j['track'] as Map<String, dynamic>),
        kart: tidyKart(j['kart']),
        at: DateTime.parse(j['at'] as String).toLocal(),
        qualifying: Qualifying.parse(j['qualifying']),
        captain: j['captain'] as String,
        members: [
          for (final m in j['members'] as List)
            TeamMember.fromJson(m as Map<String, dynamic>),
        ],
        beatId: j['beat'] as String?,
        results: [
          for (final r in j['results'] as List)
            EventResult.fromJson(r as Map<String, dynamic>),
        ]..sort((a, b) => a.at.compareTo(b.at)),
        pit: SharedPlan.fromJson(j['pit'] as Map<String, dynamic>?),
      );
      // They become file names.
      final ids = [event.id, for (final m in event.members) m.id];
      return ids.every(Store.safeId.hasMatch) ? event : null;
    } catch (e) {
      debugPrint('Skipped an event: $e');
      return null;
    }
  }
}

/// What someone sees of an event before joining it.
class EventPreview {
  const EventPreview({
    required this.id,
    required this.name,
    required this.kind,
    required this.track,
    required this.kart,
    required this.at,
    required this.captain,
    required this.people,
    required this.joined,
  });

  factory EventPreview.fromJson(Map<String, dynamic> j) => EventPreview(
    id: j['id'] as String,
    name: j['name'] as String,
    kind: EventKind.parse(j['kind']),
    track: Track.fromJson(j['track'] as Map<String, dynamic>),
    kart: tidyKart(j['kart']),
    at: DateTime.parse(j['at'] as String).toLocal(),
    captain: j['captain'] as String,
    people: j['people'] as int,
    joined: j['joined'] == true,
  );

  final String id, name, captain;
  final EventKind kind;
  final Track track;
  final String? kart;
  final DateTime at;
  final int people;
  final bool joined;
}

/// A lap of the user, ready to be sent.
class OwnLap {
  const OwnLap({
    required this.session,
    required this.us,
    required this.at,
    required this.simulated,
    required this.recording,
  });

  /// The session it is from.
  final String session;
  final int us;
  final DateTime at;
  final bool simulated;
  final Uint8List recording;
}
