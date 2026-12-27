import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/lap_timer.dart';
import '../leaderboard/leaderboard.dart';
import '../live/live_watcher.dart';
import '../sync/sync_server.dart';
import 'team_event.dart';

/// Someone who streams a drive in the race.
class RaceDriver {
  RaceDriver._(this.drive, this.watcher, this.slot);

  final LiveDrive drive;
  final LiveWatcher watcher;

  /// Which colour they have, for as long as the race is watched.
  final int slot;

  /// The user does not want to see this one.
  bool hidden = false;

  /// The friend in the kart, or else the owner of the phone.
  String get name => watcher.info.driver ?? drive.name;

  /// Which member of the team is in the kart, if that is certain.
  TeamMember? memberIn(TeamEvent event) {
    final driver = watcher.info.driver;
    if (driver == null && drive.person != null) {
      return event.member(drive.person!);
    }
    final named = event.members.where((m) => m.name == name).take(2).toList();
    return named.length == 1 ? named.single : null;
  }
}

/// Follows everyone who streams in a race, all at the same moment of the GPS
/// clock: each phone sends with its own delay, and without this two karts side
/// by side could look seconds apart.
class RaceWatch extends ChangeNotifier {
  RaceWatch(this._server, {this.retry = const Duration(seconds: 2)});

  final SyncServer? Function(HttpClient client) _server;
  final Duration retry;

  /// Whoever is later than this does not hold up the others.
  static const maxHoldUs = 4 * 1000000;

  final List<RaceDriver> _drivers = [];

  /// In the order in which they were found.
  List<RaceDriver> get drivers => _drivers;

  bool _paused = false;
  int? _commonUs;
  final _sinceAlign = Stopwatch()..start();

  /// Takes in the drives that go on now. One that is missing stays, because it
  /// may only be the connection: its watcher knows when it is over.
  void update(Iterable<LiveDrive> drives) {
    var changed = false;
    // The oldest first, so that phones mostly agree about the colours.
    for (final d in drives.toList()..sort((a, b) => a.id.compareTo(b.id))) {
      if (_drivers.any((o) => o.drive.id == d.id)) continue;
      // The next drive of the same phone takes the place of the last one.
      final last = _drivers
          .where(
            (o) =>
                o.watcher.ended &&
                o.drive.name == d.name &&
                o.drive.person == d.person,
          )
          .firstOrNull;
      if (last != null) _remove(last);
      final watcher = LiveWatcher(_server, d.id, info: d.info, retry: retry)
        ..addListener(notifyListeners);
      final driver = RaceDriver._(d, watcher, last?.slot ?? _freeSlot())
        ..hidden = last?.hidden ?? false;
      if (_paused || driver.hidden) watcher.pause();
      _drivers.add(driver);
      changed = true;
    }
    if (changed) notifyListeners();
  }

  int _freeSlot() {
    final used = {for (final d in _drivers) d.slot};
    var slot = 0;
    while (used.contains(slot)) {
      slot++;
    }
    return slot;
  }

  void _remove(RaceDriver driver) {
    _drivers.remove(driver);
    driver.watcher.dispose();
  }

  /// Someone who is hidden costs no data either.
  void setHidden(RaceDriver driver, bool hidden) {
    if (driver.hidden == hidden) return;
    driver.hidden = hidden;
    if (!_paused) hidden ? driver.watcher.pause() : driver.watcher.refresh();
    notifyListeners();
  }

  /// While another page is on top.
  void pause() {
    _paused = true;
    for (final d in _drivers) {
      d.watcher.pause();
    }
  }

  /// Also after the phone was asleep.
  void resume() {
    _paused = false;
    for (final d in _drivers) {
      if (!d.hidden) d.watcher.refresh();
    }
  }

  /// Brings everyone to the same moment. To be called several times a second.
  void align() {
    final passed = _sinceAlign.elapsedMicroseconds;
    _sinceAlign.reset();
    final live = [
      for (final d in _drivers)
        if (!d.hidden && d.watcher.live && d.watcher.offsetUs != null)
          d.watcher,
    ];
    final target = commonOffset([for (final w in live) w.offsetUs!]);
    if (target == null) return;
    final now = _commonUs;
    // Slowly, so that no kart jumps or drives backwards.
    final most = passed * 3 ~/ 10;
    final common = _commonUs = now == null || (target - now).abs() > maxHoldUs
        ? target
        : now + (target - now).clamp(-most, most);
    for (final w in live) {
      w.heldOffsetUs = w.offsetUs! - target <= maxHoldUs ? common : null;
    }
  }

  /// The latest moment that every kart has readings for, given how far each can
  /// be played back. Leaves out those that are far from most others: a kart
  /// with a bad connection, or a simulated one on a phone whose clock is wrong.
  @visibleForTesting
  static int? commonOffset(List<int> offsets) {
    if (offsets.isEmpty) return null;
    final sorted = [...offsets]..sort();
    final middle = sorted[sorted.length ~/ 2];
    return sorted
        .where((o) => (middle - o).abs() <= maxHoldUs ~/ 2)
        .reduce(min);
  }

  @override
  void dispose() {
    for (final d in _drivers) {
      d.watcher.dispose();
    }
    super.dispose();
  }
}

/// One line of the race: a kart that streams, a member who is only on the
/// track's leaderboard, or both.
class RaceEntry {
  const RaceEntry({this.driver, this.member, this.row, this.position});

  final RaceDriver? driver;
  final TeamMember? member;

  /// On the track's leaderboard, when this member is linked to it.
  final BoardRow? row;
  final int? position;

  /// The track's own times where there are any, because its positions come from
  /// them. The app's can also be from before the heat.
  int? get bestUs =>
      row?.bestUs ??
      LapTimer.bestOf(driver?.watcher.laps ?? const [])?.durationUs;
  int? get lastUs => row?.lastUs ?? driver?.watcher.laps.lastOrNull?.durationUs;
}

/// Everyone in the race: those with a position first, then by best lap.
List<RaceEntry> raceEntries(
  TeamEvent? event,
  List<RaceDriver> drivers,
  Leaderboard? board,
) {
  final rows = board?.rows ?? const <BoardRow>[];
  RaceEntry entry(TeamMember? member, [RaceDriver? driver]) {
    final row = member?.board?.find(rows);
    return RaceEntry(
      driver: driver,
      member: member,
      row: row,
      position: row == null ? null : placeOf(board!, row).position,
    );
  }

  final streaming = [
    for (final d in drivers) entry(event == null ? null : d.memberIn(event), d),
  ];
  final there = {for (final e in streaming) ?e.member?.id};
  const none = 1 << 52;
  return [
    ...streaming,
    for (final m in event?.members ?? const <TeamMember>[])
      if (!there.contains(m.id))
        if (entry(m) case final e when e.row != null) e,
  ]..sort(
    (a, b) => switch ((a.position ?? none).compareTo(b.position ?? none)) {
      0 => switch ((a.bestUs ?? none).compareTo(b.bestUs ?? none)) {
        // Never by chance, or rows would swap all the time.
        0 => (a.driver?.slot ?? none).compareTo(b.driver?.slot ?? none),
        final order => order,
      },
      final order => order,
    },
  );
}
