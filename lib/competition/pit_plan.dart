import 'dart:math';

import 'package:flutter/foundation.dart';

/// How the stints are shared out.
enum Rotation {
  stops('Fixed number of stops'),
  fewest('Fewest stops'),
  equal('Equal drive time');

  const Rotation(this.label);

  final String label;
}

/// What the race asks for. Times are in milliseconds, and 0 switches a limit
/// off.
@immutable
class PitRules {
  const PitRules({
    this.raceMs = 7 * hour,
    this.maxStintMs = 30 * minute,
    this.pitMs = 3 * minute,
    this.rotation = Rotation.stops,
    this.stops = 14,
    this.minStintMs = 0,
    this.minDriveMs = 0,
    this.maxDriveMs = 0,
    this.minStops = 0,
    this.mustChange = true,
  });

  static const minute = 60 * 1000, hour = 60 * minute;
  static const longestRace = 48 * hour, mostStops = 200;

  final int raceMs;

  /// The longest that a driver may race before a stop.
  final int maxStintMs;

  /// The time in the pit lane, which counts against the race clock.
  final int pitMs;
  final Rotation rotation;

  /// Only for [Rotation.stops].
  final int stops;
  final int minStintMs, minDriveMs, maxDriveMs, minStops;

  /// The same driver may not go out again.
  final bool mustChange;

  PitRules copyWith({
    int? raceMs,
    int? maxStintMs,
    int? pitMs,
    Rotation? rotation,
    int? stops,
    int? minStintMs,
    int? minDriveMs,
    int? maxDriveMs,
    int? minStops,
    bool? mustChange,
  }) => PitRules(
    raceMs: (raceMs ?? this.raceMs).clamp(minute, longestRace),
    maxStintMs: (maxStintMs ?? this.maxStintMs).clamp(minute, longestRace),
    pitMs: (pitMs ?? this.pitMs).clamp(0, 2 * hour),
    rotation: rotation ?? this.rotation,
    stops: (stops ?? this.stops).clamp(0, mostStops),
    minStintMs: (minStintMs ?? this.minStintMs).clamp(0, longestRace),
    minDriveMs: (minDriveMs ?? this.minDriveMs).clamp(0, longestRace),
    maxDriveMs: (maxDriveMs ?? this.maxDriveMs).clamp(0, longestRace),
    minStops: (minStops ?? this.minStops).clamp(0, mostStops),
    mustChange: mustChange ?? this.mustChange,
  );

  /// Whether another [o] asks for other stints, and not only other warnings.
  bool plansLike(PitRules o) =>
      raceMs == o.raceMs &&
      maxStintMs == o.maxStintMs &&
      pitMs == o.pitMs &&
      rotation == o.rotation &&
      stops == o.stops &&
      minStops == o.minStops;

  Map<String, Object> toJson() => {
    'raceMs': raceMs,
    'maxStintMs': maxStintMs,
    'pitMs': pitMs,
    'rotation': rotation.name,
    'stops': stops,
    'minStintMs': minStintMs,
    'minDriveMs': minDriveMs,
    'maxDriveMs': maxDriveMs,
    'minStops': minStops,
    'mustChange': mustChange,
  };

  factory PitRules.fromJson(Map<String, dynamic> j) =>
      const PitRules().copyWith(
        raceMs: j['raceMs'] as int,
        maxStintMs: j['maxStintMs'] as int,
        pitMs: j['pitMs'] as int,
        rotation: Rotation.values.asNameMap()[j['rotation']],
        stops: j['stops'] as int,
        minStintMs: j['minStintMs'] as int,
        minDriveMs: j['minDriveMs'] as int,
        maxDriveMs: j['maxDriveMs'] as int,
        minStops: j['minStops'] as int,
        mustChange: j['mustChange'] as bool,
      );
}

/// What the phone in the kart does by itself in an endurance race. Everything
/// can also be done by hand, and put right.
@immutable
class Automation {
  const Automation({
    this.start = false,
    this.stops = false,
    this.swaps = false,
  });

  /// Starts the race clock when the kart leaves the grid.
  final bool start;

  /// Logs when the kart comes into the pit and goes out.
  final bool stops;

  /// Whoever the plan has next gets in, without a question.
  final bool swaps;

  bool get any => start || stops || swaps;

  Automation copyWith({bool? start, bool? stops, bool? swaps}) => Automation(
    start: start ?? this.start,
    stops: stops ?? this.stops,
    swaps: swaps ?? this.swaps,
  );

  Map<String, Object> toJson() => {
    'start': start,
    'stops': stops,
    'swaps': swaps,
  };

  static Automation? parse(Object? json) => json is! Map
      ? null
      : Automation(
          start: json['start'] == true,
          stops: json['stops'] == true,
          swaps: json['swaps'] == true,
        );
}

/// Someone who takes turns in the kart, with or without the app.
@immutable
class PitDriver {
  const PitDriver(this.id, this.name, {this.member});

  final String id, name;

  /// Which member of the team that is. Null for someone without the app.
  final String? member;

  Map<String, Object> toJson() => {'id': id, 'name': name, 'member': ?member};

  factory PitDriver.fromJson(Map<String, dynamic> j) => PitDriver(
    j['id'] as String,
    j['name'] as String,
    member: j['member'] as String?,
  );
}

/// One turn in the kart.
@immutable
class Stint {
  const Stint(this.driver, this.ms, {this.extra = false});

  /// The id of a [PitDriver].
  final String driver;

  /// How long it should take. The last one runs to the flag, whatever this is.
  final int ms;

  /// Added by itself, because the team stopped more often than planned.
  final bool extra;

  Map<String, Object> toJson() => {
    'driver': driver,
    'ms': ms,
    if (extra) 'extra': true,
  };

  factory Stint.fromJson(Map<String, dynamic> j) => Stint(
    j['driver'] as String,
    max(0, j['ms'] as int),
    extra: j['extra'] == true,
  );
}

/// From one moment to another, in milliseconds since 1970. [to] is null while it
/// lasts.
typedef Span = ({int from, int? to});

/// What really happened, in the time of the clock on the wall.
@immutable
class RaceClock {
  const RaceClock({this.start, this.pauses = const [], this.stops = const []});

  /// Null before the race.
  final int? start;

  /// When the race clock stood still.
  final List<Span> pauses;

  /// Into the pit lane and out again.
  final List<Span> stops;

  bool get started => start != null;
  bool get paused => pauses.isNotEmpty && pauses.last.to == null;
  bool get inPit => stops.isNotEmpty && stops.last.to == null;

  RaceClock _with({int? start, List<Span>? pauses, List<Span>? stops}) =>
      RaceClock(
        start: start ?? this.start,
        pauses: pauses ?? this.pauses,
        stops: stops ?? this.stops,
      );

  /// How far the race was at [wall].
  int raceAt(int wall) {
    final start = this.start;
    if (start == null) return 0;
    var ms = wall - start;
    for (final p in pauses) {
      final from = max(p.from, start), to = min(p.to ?? wall, wall);
      if (to > from) ms -= to - from;
    }
    return ms;
  }

  /// When the race is or was at [race], if the clock does not stop again.
  int wallAt(int race, int now) {
    var wall = start! + race;
    for (final p in pauses) {
      if (max(p.from, start!) >= wall) break;
      wall += max(0, (p.to ?? now) - max(p.from, start!));
    }
    return wall;
  }

  static Map<String, Object> _span(Span s) => {'from': s.from, 'to': ?s.to};
  static List<Span> _spans(Object? json) => [
    for (final s in json as List? ?? const [])
      (from: (s as Map)['from'] as int, to: s['to'] as int?),
  ];

  Map<String, Object> toJson() => {
    'start': ?start,
    'pauses': [for (final p in pauses) _span(p)],
    'stops': [for (final s in stops) _span(s)],
  };

  factory RaceClock.fromJson(Map<String, dynamic> j) => RaceClock(
    start: j['start'] as int?,
    pauses: _spans(j['pauses']),
    stops: _spans(j['stops']),
  );
}

/// Why a time in the pit log cannot be right.
enum LogProblem {
  order('That time does not fit between the stop before and the one after.'),
  future('That time has not happened yet.'),
  overlap('That stop overlaps one that is already in the log.');

  const LogProblem(this.text);

  final String text;
}

/// The plan of an endurance race and how it really goes. Every change gives a
/// new one.
@immutable
class PitPlan {
  const PitPlan({
    this.team = '',
    this.rules = const PitRules(),
    required this.drivers,
    required this.stints,
    this.clock = const RaceClock(),
    this.auto,
    this.ready = false,
  });

  /// A plan to start with, for the people of an event.
  factory PitPlan.fresh(List<PitDriver> drivers) {
    final all = drivers.isEmpty
        ? const [PitDriver('d1', 'Driver 1')]
        : drivers.take(maxDrivers).toList();
    return PitPlan(drivers: all, stints: const []).replanned(0);
  }

  static const maxDrivers = 16;

  final String team;
  final PitRules rules;

  /// Never empty.
  final List<PitDriver> drivers;

  /// Never empty.
  final List<Stint> stints;
  final RaceClock clock;

  /// Null while nobody chose, and after a change with an older app. Then the
  /// phone in the kart does what its own settings say.
  final Automation? auto;

  /// The qualifying is over and the race comes next. The driver or the team says
  /// so, because races seldom start on time.
  final bool ready;

  PitPlan copyWith({
    String? team,
    PitRules? rules,
    List<PitDriver>? drivers,
    List<Stint>? stints,
    RaceClock? clock,
    Automation? auto,
    bool? ready,
  }) => PitPlan(
    team: team ?? this.team,
    rules: rules ?? this.rules,
    drivers: drivers ?? this.drivers,
    stints: stints ?? this.stints,
    clock: clock ?? this.clock,
    auto: auto ?? this.auto,
    ready: ready ?? this.ready,
  );

  int indexOf(String driver) => drivers.indexWhere((d) => d.id == driver);
  PitDriver? driver(String id) => drivers.where((d) => d.id == id).firstOrNull;

  /// Who comes after [driver] when everyone takes turns.
  String after(String driver) =>
      drivers[(indexOf(driver) + 1) % drivers.length].id;

  // Planning.

  /// Shares out the stints again. While the race goes on, only those that have
  /// not begun, in the time that is really left at [now].
  PitPlan replanned(int now) {
    if (!clock.started) {
      return copyWith(
        stints: _share(rules.raceMs, const {}, drivers.first.id, 0),
      );
    }
    final live = at(now), rows = live.rows;
    if (live.over) return this;
    final current = live.index;
    // In the pit the next driver may already be on the way.
    final begun = [...stints.take(current + 1)];
    final planned = max(
      1000,
      min(
        rules.maxStintMs,
        // The last stint has no length of its own.
        current == stints.length - 1 ? rules.maxStintMs : begun.last.ms,
      ),
    );
    final end = live.inPit
        ? live.pitSince!
        : max(rows[current].startMs + planned, live.now);
    final left = rules.raceMs - end - rules.pitMs;
    // Nobody has to come in any more.
    final enough = switch (rules.rotation) {
      Rotation.stops => rules.stops <= current,
      Rotation.fewest =>
        rules.minStops <= current &&
            rules.raceMs - rows[current].startMs <= rules.maxStintMs,
      Rotation.equal => false,
    };
    if ((left <= 0 || enough) && !live.inPit) return copyWith(stints: begun);
    begun.last = Stint(begun.last.driver, planned);
    final driven = <String, int>{};
    for (final r in rows.take(current + 1)) {
      final ms = r.index == current ? end - r.startMs : r.ms;
      driven[r.driver] = (driven[r.driver] ?? 0) + ms;
    }
    return copyWith(
      stints: [
        ...begun,
        ..._share(max(0, left), driven, after(begun.last.driver), current + 1),
      ],
    );
  }

  /// Stints for [time], beginning with [first], when everyone drove [driven]
  /// before and [stops] stops are behind them.
  List<Stint> _share(
    int time,
    Map<String, int> driven,
    String first,
    int stops,
  ) {
    final n = drivers.length, pit = rules.pitMs, most = rules.maxStintMs;
    final start = indexOf(first);
    String driverOf(int i) => drivers[(start + i) % n].id;
    Map<String, int> count(int k) => {
      for (var i = 0; i < min(k, n); i++)
        driverOf(i): k ~/ n + (i < k % n ? 1 : 0),
    };
    int drive(int k) => max(0, time - (k - 1) * pit);

    var k = max(
      max(1, ((time + pit) / (most + pit)).ceil()),
      rules.minStops - stops + 1,
    );
    switch (rules.rotation) {
      case Rotation.stops:
        k = max(1, rules.stops - stops + 1);
      case Rotation.fewest:
        break;
      case Rotation.equal:
        final before = driven.values.fold(0, (a, b) => a + b);
        for (var more = k; more < k + n * 8; more++) {
          final each = (before + drive(more)) / n, turns = count(more);
          if (drivers.every((d) {
            final rest = each - (driven[d.id] ?? 0);
            return turns[d.id] != null &&
                rest > 0 &&
                rest <= turns[d.id]! * most + 1;
          })) {
            k = more;
            break;
          }
        }
    }
    final left = drive(k), turns = count(k);
    if (rules.rotation == Rotation.fewest) {
      return [for (var i = 0; i < k; i++) Stint(driverOf(i), left ~/ k)];
    }

    // The fairest split: everyone gets up to the same total, as far as the
    // longest stint allows and without tiny ones.
    final least = min(left / k, max(left / k / 2, rules.minStintMs.toDouble()));
    double rest(String id, double level) => (level - (driven[id] ?? 0)).clamp(
      turns[id]! * min(least, most.toDouble()),
      turns[id]! * most.toDouble(),
    );
    var low = 0.0, high = 2.0 * (rules.raceMs + most);
    for (var i = 0; i < 60; i++) {
      final level = (low + high) / 2;
      final sum = turns.keys.fold(0.0, (a, id) => a + rest(id, level));
      sum < left ? low = level : high = level;
    }
    final split = {
      for (final MapEntry(key: id, value: c) in turns.entries)
        id: rest(id, high) / c,
    };
    // Too few stops for the longest stint: everything gets longer, with a
    // warning.
    final sum = turns.keys.fold(0.0, (a, id) => a + split[id]! * turns[id]!);
    final over = max(0.0, left - sum) / k;
    return [
      for (var i = 0; i < k; i++)
        Stint(driverOf(i), (split[driverOf(i)]! + over).round()),
    ];
  }

  /// Nobody changed a stint by hand.
  bool get sharedOutByItself {
    final fresh = replanned(0).stints;
    return fresh.length == stints.length &&
        fresh.indexed.every((s) {
          final (i, a) = s;
          return a.driver == stints[i].driver && a.ms == stints[i].ms;
        });
  }

  /// With other rules, and the stints shared out again when these ask for it.
  PitPlan withRules(PitRules next, int now) {
    final changed = copyWith(rules: next);
    return next.plansLike(rules) ? changed : changed.replanned(now);
  }

  PitPlan addDriver(PitDriver d, int now) =>
      drivers.length >= maxDrivers || driver(d.id) != null
      ? this
      : copyWith(drivers: [...drivers, d]).replanned(now);

  /// Whether [id] was in the kart already, so that the log needs them.
  bool hasDriven(String id, int now) =>
      clock.started &&
      stints.take(at(now).index + 1).any((s) => s.driver == id);

  PitPlan removeDriver(String id, int now) {
    if (drivers.length < 2 || hasDriven(id, now)) return this;
    final kept = [
      for (final d in drivers)
        if (d.id != id) d,
    ];
    final other = copyWith(drivers: kept);
    return other
        .copyWith(
          stints: [
            for (final s in stints)
              s.driver == id ? Stint(kept.first.id, s.ms, extra: s.extra) : s,
          ],
        )
        .replanned(now);
  }

  PitPlan rename(String id, String name) => copyWith(
    drivers: [
      for (final d in drivers)
        d.id == id ? PitDriver(d.id, name, member: d.member) : d,
    ],
  );

  /// Takes back what was planned since [old]. The race stays as it went.
  PitPlan withPlanOf(PitPlan old) => copyWith(
    rules: old.rules,
    drivers: old.drivers,
    stints: old.stints,
  )._withStops(clock.stops);

  /// Moves a driver in the order in which they take turns.
  PitPlan moveDriver(String id, int to, int now) {
    final from = indexOf(id);
    if (from < 0) return this;
    final moved = [...drivers];
    final d = moved.removeAt(from);
    moved.insert(to.clamp(0, moved.length), d);
    return copyWith(drivers: moved).replanned(now);
  }

  PitPlan _stint(int i, Stint Function(Stint) change) =>
      i < 0 || i >= stints.length
      ? this
      : copyWith(stints: [...stints]..[i] = change(stints[i]));

  PitPlan setDriver(int stint, String id) => driver(id) == null
      ? this
      : _stint(stint, (s) => Stint(id, s.ms, extra: s.extra));

  PitPlan setLength(int stint, int ms) => _stint(
    stint,
    (s) =>
        Stint(s.driver, ms.clamp(1000, PitRules.longestRace), extra: s.extra),
  );

  /// Splits the last stint in two.
  PitPlan addStint(int now) {
    if (stints.length > PitRules.mostStops) return this;
    final last = at(now).rows.last;
    final half = max(PitRules.minute, (last.ms - rules.pitMs) ~/ 2);
    return copyWith(
      stints: [
        ...stints.take(stints.length - 1),
        Stint(last.driver, half),
        Stint(after(last.driver), half),
      ],
    );
  }

  /// Not one that has begun: the log needs it.
  bool canRemove(int stint, int now) =>
      stints.length > 1 && (!clock.started || stint > at(now).index);

  PitPlan removeStint(int stint, int now) => canRemove(stint, now)
      ? copyWith(stints: [...stints]..removeAt(stint))
      : this;

  // The race.

  PitPlan startRace(int now) =>
      clock.started ? this : copyWith(clock: RaceClock(start: now));

  /// What looked like the start at [from] was something else, such as the
  /// formation lap. The real one was at [to], or is still to come. Not when the
  /// race went on since.
  PitPlan moveStart(int from, int? to) =>
      clock.start != from || clock.stops.isNotEmpty || clock.pauses.isNotEmpty
      ? this
      : copyWith(clock: RaceClock(start: to));

  PitPlan resetRace() => copyWith(
    clock: const RaceClock(),
    ready: false,
    stints: [
      for (final s in stints)
        if (!s.extra) s,
    ],
  );

  /// The kart comes in. [stint] is the one that ends, so that two people who
  /// press at once log one stop.
  PitPlan pitIn(int stint, int now) =>
      !clock.started || clock.inPit || clock.stops.length != stint
      ? this
      : _withStops([...clock.stops, (from: now, to: null)]);

  PitPlan pitOut(int stint, int now) {
    if (!clock.inPit || clock.stops.length != stint + 1) return this;
    final since = clock.stops.last.from;
    return _withStops([
      ...clock.stops.take(stint),
      (from: since, to: max(since, now)),
    ]);
  }

  /// Takes back the last time that the kart came in or went out. [stops] and
  /// [inPit] are how the user saw it.
  PitPlan undoLast(int stops, {required bool inPit}) {
    if (clock.stops.isEmpty ||
        clock.stops.length != stops ||
        clock.inPit != inPit) {
      return this;
    }
    final before = [...clock.stops.take(stops - 1)];
    return _withStops(
      inPit ? before : [...before, (from: clock.stops.last.from, to: null)],
    );
  }

  PitPlan pause(int now) => !clock.started || clock.paused
      ? this
      : copyWith(
          clock: clock._with(pauses: [...clock.pauses, (from: now, to: null)]),
        );

  PitPlan resume(int now) => !clock.paused
      ? this
      : copyWith(
          clock: clock._with(
            pauses: [
              ...clock.pauses.take(clock.pauses.length - 1),
              (
                from: clock.pauses.last.from,
                to: max(clock.pauses.last.from, now),
              ),
            ],
          ),
        );

  /// Null when the race can have started at [start].
  LogProblem? problemWithStart(int start, int now) {
    if (start > now) return LogProblem.future;
    final first = [
      ...clock.stops,
      ...clock.pauses,
    ].fold(now, (a, s) => min(a, s.from));
    return start > first ? LogProblem.order : null;
  }

  /// The stops keep their times on the clock.
  PitPlan setStart(int start, int now) =>
      !clock.started || problemWithStart(start, now) != null
      ? this
      : copyWith(clock: clock._with(start: start));

  /// Null when [stop] can be at place [i] of the log.
  LogProblem? problemWithStop(int i, Span stop, int now) {
    if (max(stop.from, stop.to ?? stop.from) > now) return LogProblem.future;
    final before = i == 0 ? clock.start! : clock.stops[i - 1].to!;
    final after = i + 1 < clock.stops.length ? clock.stops[i + 1].from : null;
    if (stop.from <= before ||
        stop.to != null && stop.to! <= stop.from ||
        stop.to == null && after != null ||
        after != null && stop.to! >= after) {
      return LogProblem.order;
    }
    return null;
  }

  PitPlan setStop(int i, Span stop, int now) =>
      i >= clock.stops.length || problemWithStop(i, stop, now) != null
      ? this
      : _withStops([...clock.stops]..[i] = stop);

  PitPlan removeStop(int i, Span stop) =>
      i >= clock.stops.length || clock.stops[i] != stop
      ? this
      : _withStops([...clock.stops]..removeAt(i));

  /// Where a stop that nobody logged belongs.
  int _placeOf(Span stop) =>
      clock.stops.where((s) => s.from < stop.from).length;

  LogProblem? problemWithMissed(Span stop, int now) {
    if (stop.to == null || stop.to! >= now) return LogProblem.future;
    if (stop.from <= clock.start! || stop.to! <= stop.from) {
      return LogProblem.order;
    }
    final i = _placeOf(stop);
    final before = i == 0 ? null : clock.stops[i - 1];
    final after = i < clock.stops.length ? clock.stops[i] : null;
    return before != null && (before.to == null || before.to! >= stop.from) ||
            after != null && after.from <= stop.to!
        ? LogProblem.overlap
        : null;
  }

  PitPlan addMissed(Span stop, int now) =>
      !clock.started || problemWithMissed(stop, now) != null
      ? this
      : _withStops([...clock.stops]..insert(_placeOf(stop), stop));

  /// Keeps a stint for every time that the kart went out or will.
  PitPlan _withStops(List<Span> stops) {
    final next = clock._with(stops: stops);
    final all = [...stints];
    while (all.length > stops.length + 1 && all.last.extra) {
      all.removeLast();
    }
    while (all.length < stops.length + 1) {
      // The one that would have been the last ends with this stop after all.
      final i = all.length - 1;
      final from = i == 0 ? 0 : next.raceAt(stops[i - 1].to!);
      all[i] = Stint(
        all[i].driver,
        max(1000, next.raceAt(stops[i].from) - from),
        extra: all[i].extra,
      );
      all.add(Stint(after(all[i].driver), rules.maxStintMs, extra: true));
    }
    return copyWith(clock: next, stints: all);
  }

  /// The plan by itself, as if everything goes right.
  List<StintRow> get planned {
    final rows = <StintRow>[];
    var x = 0;
    for (final (i, s) in stints.indexed) {
      final last = i == stints.length - 1;
      final ms = last ? rules.raceMs - x : s.ms;
      rows.add(StintRow(i, s.driver, x, ms, s.ms, last: last));
      x += ms + rules.pitMs;
    }
    return rows;
  }

  PitView at(int now) => PitView(this, now);

  Map<String, Object> toJson() => {
    'team': team,
    'rules': rules.toJson(),
    'drivers': [for (final d in drivers) d.toJson()],
    'stints': [for (final s in stints) s.toJson()],
    'clock': clock.toJson(),
    'auto': ?auto?.toJson(),
    if (ready) 'ready': true,
  };

  static final _safeId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,60}$');

  /// Null when it cannot be read, because it is from a newer version perhaps.
  static PitPlan? parse(Object? json) {
    if (json == null) return null;
    try {
      final j = json as Map<String, dynamic>;
      final plan = PitPlan(
        team: j['team'] as String,
        rules: PitRules.fromJson(j['rules'] as Map<String, dynamic>),
        drivers: [
          for (final d in j['drivers'] as List)
            PitDriver.fromJson(d as Map<String, dynamic>),
        ],
        stints: [
          for (final s in j['stints'] as List)
            Stint.fromJson(s as Map<String, dynamic>),
        ],
        clock: RaceClock.fromJson(j['clock'] as Map<String, dynamic>),
        auto: Automation.parse(j['auto']),
        ready: j['ready'] == true,
      );
      final ok =
          plan.drivers.isNotEmpty &&
          // They become file names.
          plan.drivers.every((d) => _safeId.hasMatch(d.id)) &&
          plan.stints.length > plan.clock.stops.length &&
          plan.stints.every((s) => plan.driver(s.driver) != null) &&
          plan.clock.stops
              .take(max(0, plan.clock.stops.length - 1))
              .every((s) => s.to != null);
      return ok ? plan : null;
    } catch (e) {
      debugPrint('Skipped a pit plan: $e');
      return null;
    }
  }
}

/// The plan as the server has it.
@immutable
class SharedPlan {
  const SharedPlan({
    this.rev = 0,
    this.change,
    this.plan,
    this.photos = const {},
    this.unreadable = false,
  });

  final int rev;

  /// What the phone that made the last change called it.
  final String? change;

  /// Null while nobody changed anything.
  final PitPlan? plan;

  /// Pictures by the ID of the driver, or [team], and their revisions.
  final Map<String, int> photos;

  /// Made with a newer version of the app. Saving would destroy it.
  final bool unreadable;

  static const team = 'team';

  Map<String, Object> toJson() => {
    'rev': rev,
    'change': ?change,
    'plan': ?plan?.toJson(),
    'photos': photos,
  };

  factory SharedPlan.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const SharedPlan();
    final plan = PitPlan.parse(j['plan']);
    return SharedPlan(
      rev: j['rev'] as int? ?? 0,
      change: j['change'] as String?,
      plan: plan,
      photos: {
        for (final MapEntry(:key, :value)
            in (j['photos'] as Map? ?? {}).entries)
          if (key is String && value is int && PitPlan._safeId.hasMatch(key))
            key: value,
      },
      unreadable: plan == null && j['plan'] != null,
    );
  }
}

/// One stint in the time of the race.
class StintRow {
  const StintRow(
    this.index,
    this.driver,
    this.startMs,
    this.ms,
    this.plannedMs, {
    this.last = false,
    this.begun = false,
    this.done = false,
  });

  final int index;
  final String driver;
  final int startMs, ms;

  /// What it should have taken.
  final int plannedMs;

  /// Runs to the flag.
  final bool last;
  final bool begun, done;
  int get endMs => startMs + ms;
}

enum WarningLevel { look, bad }

typedef PitWarning = ({WarningLevel level, String text});

/// How urgent the next stop is.
enum BoxCall { none, soon, now, overLimit }

/// A piece of a strip. Without a driver it is a stop.
typedef StripPart = ({int from, int to, String? driver, bool coming});

/// The race at one moment: what happened, and what comes if everyone sticks to
/// the plan from here.
class PitView {
  PitView(this.plan, int wall) : wall = max(wall, plan.clock.start ?? wall) {
    final clock = plan.clock, race = plan.rules.raceMs;
    now = min(clock.raceAt(this.wall), race);
    final planned = plan.planned;
    if (!clock.started) {
      rows = planned;
      offsetMs = 0;
      return;
    }
    final result = <StintRow>[];
    var start = 0;
    for (final (i, s) in plan.stints.indexed) {
      final last = i == plan.stints.length - 1;
      final stop = i < clock.stops.length ? clock.stops[i] : null;
      final begun = i <= index;
      final int end;
      if (stop != null) {
        end = min(clock.raceAt(stop.from), race);
      } else if (last || over && begun) {
        end = race;
      } else {
        end = begun ? max(start + s.ms, now) : start + s.ms;
      }
      result.add(
        StintRow(
          i,
          s.driver,
          start,
          end - start,
          last ? planned[i].ms : s.ms,
          last: last,
          begun: begun,
          done: stop != null || over && begun,
        ),
      );
      start = stop?.to != null
          ? clock.raceAt(stop!.to!)
          : stop != null
          ? max(end + plan.rules.pitMs, now)
          : end + plan.rules.pitMs;
    }
    rows = result;
    final next = min(index + 1, rows.length - 1);
    offsetMs = rows[next].startMs - planned[next].startMs;
  }

  final PitPlan plan;

  /// The time on the wall, in milliseconds since 1970.
  final int wall;

  /// How far the race is.
  late final int now;
  late final List<StintRow> rows;

  /// How much later the next stint begins than planned. Negative for earlier.
  late final int offsetMs;

  PitRules get _rules => plan.rules;
  bool get started => plan.clock.started;
  bool get over => started && now >= _rules.raceMs;
  bool get running => started && !over;
  bool get paused => plan.clock.paused;
  bool get inPit => plan.clock.inPit;
  int get stops => plan.clock.stops.length;
  int get leftMs => _rules.raceMs - now;

  /// The stint that goes on, or the one that ended with the stop that goes on.
  late final int index = inPit ? stops - 1 : stops;

  /// When the kart came in, in the time of the race.
  int? get pitSince =>
      inPit ? plan.clock.raceAt(plan.clock.stops.last.from) : null;
  int get inPitMs => now - (pitSince ?? now);

  StintRow get current => rows[index];
  StintRow? get next => index + 1 < rows.length ? rows[index + 1] : null;
  int get stintMs => now - current.startMs;

  /// Until the planned stop, and until the longest stint is over.
  int get boxInMs =>
      (current.last ? _rules.maxStintMs : current.plannedMs) - stintMs;
  int get limitInMs => _rules.maxStintMs - stintMs;

  /// Nobody has to come in any more.
  bool get toFlag => leftMs <= limitInMs && (current.last || leftMs <= boxInMs);

  static const _soon = 3 * PitRules.minute;

  BoxCall get call {
    if (!running || inPit || toFlag) return BoxCall.none;
    if (limitInMs <= 0) return BoxCall.overLimit;
    if (boxInMs <= 0) return BoxCall.now;
    return boxInMs <= _soon ? BoxCall.soon : BoxCall.none;
  }

  /// When the race is at [race], for the wall clock. Before the start that is
  /// counted from [planned].
  DateTime clockAt(int race, DateTime planned) => started
      ? DateTime.fromMillisecondsSinceEpoch(plan.clock.wallAt(race, wall))
      : planned.add(Duration(milliseconds: race));

  /// How long and how often everyone drives.
  Map<String, ({int ms, int stints})> get totals {
    final all = {for (final d in plan.drivers) d.id: (ms: 0, stints: 0)};
    for (final r in rows) {
      final t = all[r.driver]!;
      all[r.driver] = (ms: t.ms + max(0, r.ms), stints: t.stints + 1);
    }
    return all;
  }

  int get averageDriveMs =>
      totals.values.fold(0, (a, t) => a + t.ms) ~/ plan.drivers.length;

  /// What a rule says about the stints, by their number.
  late final List<List<PitWarning>> warnings = [
    for (final r in rows)
      [
        // Half a second, because lengths are typed in whole seconds.
        if (r.ms <= 0)
          (level: WarningLevel.bad, text: 'No time left')
        else if (r.ms > _rules.maxStintMs + 500)
          (
            level: WarningLevel.bad,
            text: 'Over ${formatMinutes(_rules.maxStintMs)} min',
          )
        else if (r.ms < _rules.minStintMs - 500)
          (
            level: WarningLevel.look,
            text: 'Under ${formatMinutes(_rules.minStintMs)} min',
          ),
        if (r.index > 0 && rows[r.index - 1].driver == r.driver)
          (
            level: _rules.mustChange ? WarningLevel.bad : WarningLevel.look,
            text: 'Same driver again',
          ),
      ],
  ];

  /// What a rule says about the race as a whole.
  List<String> get problems {
    final all = totals;
    return [
      for (final d in plan.drivers) ...[
        if (all[d.id]!.stints == 0) '${d.name} has no stint.',
        if (all[d.id]!.ms < _rules.minDriveMs - 500)
          '${d.name} drives ${formatSpan(all[d.id]!.ms)}, less than the '
              '${formatMinutes(_rules.minDriveMs)} minutes that everyone needs.',
        if (_rules.maxDriveMs > 0 && all[d.id]!.ms > _rules.maxDriveMs + 500)
          '${d.name} drives ${formatSpan(all[d.id]!.ms)}, more than the '
              '${formatMinutes(_rules.maxDriveMs)} minutes allowed.',
      ],
      if (rows.length - 1 < _rules.minStops)
        '${rows.length - 1} stops planned, the rules need ${_rules.minStops}.',
    ];
  }

  /// The strip of the plan, or with [real] of the race: what happened, then what
  /// is to come.
  List<StripPart> strip({required bool real}) {
    final race = _rules.raceMs, all = real ? rows : plan.planned;
    final parts = <StripPart>[];
    void add(int from, int to, String? driver) {
      from = from.clamp(0, race);
      to = to.clamp(0, race);
      if (to <= from) return;
      if (!real) {
        parts.add((from: from, to: to, driver: driver, coming: false));
        return;
      }
      if (from < now) {
        parts.add((
          from: from,
          to: min(to, now),
          driver: driver,
          coming: false,
        ));
      }
      if (to > now) {
        parts.add((from: max(from, now), to: to, driver: driver, coming: true));
      }
    }

    for (final r in all) {
      add(r.startMs, r.endMs, r.driver);
      if (r.index + 1 < all.length) {
        add(r.endMs, all[r.index + 1].startMs, null);
      }
    }
    return parts;
  }

  /// What happens when the stints are shared out with another [rotation], for
  /// choosing one.
  static ({int stops, int pitMs, int least, int most}) preview(
    PitPlan plan,
    Rotation rotation,
    int now,
  ) {
    final other = plan
        .copyWith(rules: plan.rules.copyWith(rotation: rotation))
        .replanned(now)
        .at(now);
    final times = [
      for (final t in other.totals.values)
        if (t.ms > 0) t.ms,
    ];
    return (
      stops: other.rows.length - 1,
      pitMs: (other.rows.length - 1) * plan.rules.pitMs,
      least: times.isEmpty ? 0 : times.reduce(min),
      most: times.isEmpty ? 0 : times.reduce(max),
    );
  }
}

/// "28:30", or "1:05:00" from an hour on.
String formatSpan(int ms) {
  final s = (ms.abs() / 1000).round();
  String two(int n) => '$n'.padLeft(2, '0');
  final rest = '${s ~/ 60 % 60}'.padLeft(s >= 3600 ? 2 : 1, '0');
  return '${ms < 0 && s > 0 ? '−' : ''}${s >= 3600 ? '${s ~/ 3600}:' : ''}'
      '$rest:${two(s % 60)}';
}

/// A number of minutes, such as "3" or "2.5".
String formatMinutes(int ms) {
  final minutes = ms / PitRules.minute;
  return minutes == minutes.roundToDouble()
      ? '${minutes.round()}'
      : minutes.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
}

/// Reads "28", "28.5" or "28,5" as minutes, "28:30" with seconds, and "1:05:00".
int? parseSpan(String text) {
  final parts = text.trim().replaceAll(',', '.').split(':');
  if (parts.length > 3) return null;
  final numbers = [for (final p in parts) double.tryParse(p.trim())];
  if (numbers.any((n) => n == null || !n.isFinite || n < 0)) return null;
  final seconds = switch (numbers) {
    [final m?] => m * 60,
    [final m?, final s?] => m * 60 + s,
    [final h?, final m?, final s?] => h * 3600 + m * 60 + s,
    _ => 0.0,
  };
  return seconds > 7 * 24 * 3600 ? null : (seconds * 1000).round();
}
