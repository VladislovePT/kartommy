import 'package:flutter/foundation.dart';

import '../data/store.dart';
import 'team_event.dart';

/// The events of the user's teams, also without a connection.
class EventList extends ChangeNotifier {
  EventList(this.store);

  final Store store;

  List<TeamEvent> _all = [];

  /// The next one first.
  List<TeamEvent> get all => _all;

  /// The server is from before events existed.
  bool serverTooOld = false;

  /// The session that the user's lap in each event is from, so that the same
  /// one is not sent again.
  final Map<String, String> sent = {};

  /// Which laps of teammates are on this phone: EVENT/PERSON and revision.
  final Map<String, int> _laps = {};

  /// Results that the server has: EVENT/SESSION with laps and best lap.
  final Map<String, String> reported = {};

  TeamEvent? operator [](String? id) =>
      _all.where((e) => e.id == id).firstOrNull;

  /// Somebody waits for the user's best lap.
  Iterable<TeamEvent> get asking =>
      _all.where((e) => e.me?.asked != null && !e.isOver(DateTime.now()));

  static String _key(TeamEvent e, TeamMember m) => '${e.id}/${m.id}';

  /// Whether the lap of [m] is on this phone, and not an older one of theirs.
  bool hasLap(TeamEvent e, TeamMember m) =>
      m.lap != null && _laps[_key(e, m)] == m.lap!.rev;

  Future<void> load() async {
    try {
      final json = await store.loadEvents();
      _all = _sorted([
        for (final e in json['events'] as List? ?? const [])
          ?TeamEvent.parse(e),
      ]);
      sent.addAll((json['sent'] as Map? ?? const {}).cast());
      _laps.addAll((json['laps'] as Map? ?? const {}).cast());
      reported.addAll((json['reported'] as Map? ?? const {}).cast());
    } catch (e) {
      // Comes back with the next sync.
      debugPrint('Could not read the events: $e');
    }
    notifyListeners();
  }

  static List<TeamEvent> _sorted(List<TeamEvent> events) =>
      events..sort((a, b) => a.at.compareTo(b.at));

  /// Takes over what the server says.
  Future<void> update(Map<String, dynamic> json) async {
    serverTooOld = false;
    _all = _sorted([
      for (final e in json['events'] as List) ?TeamEvent.parse(e),
    ]);
    bool known(String key) => this[key.split('/').first] != null;
    sent.removeWhere((id, _) => !known(id));
    reported.removeWhere((key, _) => !known(key));
    final gone = _laps.keys.where((k) => !known(k)).toList();
    for (final key in gone) {
      _laps.remove(key);
      await store.deleteEventLaps(key.split('/').first);
    }
    await save();
  }

  /// Takes over one event, after the user changed something.
  Future<TeamEvent?> put(Map<String, dynamic> json) async {
    final event = TeamEvent.parse(json);
    if (event == null) return null;
    _all = _sorted([
      for (final e in _all)
        if (e.id != event.id) e,
      event,
    ]);
    await save();
    return event;
  }

  Future<void> remove(String id) async {
    _all = [
      for (final e in _all)
        if (e.id != id) e,
    ];
    sent.remove(id);
    _laps.removeWhere((key, _) => key.startsWith('$id/'));
    reported.removeWhere((key, _) => key.startsWith('$id/'));
    await save();
    await store.deleteEventLaps(id);
  }

  Future<void> keepLap(
    TeamEvent e,
    TeamMember m,
    Stream<List<int>> recording,
  ) async {
    await store.saveEventLap(e.id, m.id, recording);
    _laps[_key(e, m)] = m.lap!.rev;
    await save();
  }

  /// Signed out.
  Future<void> forget() async {
    final ids = [for (final e in _all) e.id];
    _all = [];
    sent.clear();
    _laps.clear();
    reported.clear();
    serverTooOld = false;
    await save();
    for (final id in ids) {
      await store.deleteEventLaps(id);
    }
  }

  Future<void> save() {
    notifyListeners();
    return store.saveEvents({
      'events': [for (final e in _all) e.toJson()],
      'sent': sent,
      'laps': _laps,
      'reported': reported,
    });
  }
}
