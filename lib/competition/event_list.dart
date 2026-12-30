import 'package:flutter/foundation.dart';

import '../data/store.dart';
import 'pit_plan.dart';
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

  /// Pit plans that were changed here and that the server does not have yet, by
  /// event, with the last change that they are based on.
  final Map<String, ({String? change, PitPlan plan})> drafts = {};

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
      for (final MapEntry(:key, :value)
          in (json['drafts'] as Map? ?? const {}).entries) {
        final plan = PitPlan.parse((value as Map)['plan']);
        if (plan != null) {
          drafts[key as String] = (
            change: value['change'] as String?,
            plan: plan,
          );
        }
      }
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
    final before = [for (final e in _all) e.id];
    _all = _sorted([for (final e in json['events'] as List) ?_newest(e)]);
    bool known(String key) => this[key.split('/').first] != null;
    sent.removeWhere((id, _) => !known(id));
    reported.removeWhere((key, _) => !known(key));
    drafts.removeWhere((id, _) => !known(id));
    _laps.removeWhere((key, _) => !known(key));
    for (final id in before) {
      if (!known(id)) await store.deleteEventLaps(id);
    }
    await save();
  }

  /// The answer can be from before a change to the pit plan that is here already.
  TeamEvent? _newest(Object? json) {
    final event = TeamEvent.parse(json), old = this[event?.id]?.pit;
    return event == null || old == null || old.rev <= event.pit.rev
        ? event
        : TeamEvent.parse({...event.toJson(), 'pit': old.toJson()});
  }

  /// Takes over a pit plan, and what of it the server does not have yet.
  Future<void> putPlan(String id, SharedPlan pit, {PitPlan? draft}) async {
    if (this[id] == null) return;
    // An unreadable one stays that way until the event is fetched again.
    if (!pit.unreadable) {
      _all = [
        for (final e in _all)
          e.id == id
              ? TeamEvent.parse({...e.toJson(), 'pit': pit.toJson()}) ?? e
              : e,
      ];
    }
    draft == null
        ? drafts.remove(id)
        : drafts[id] = (change: pit.change, plan: draft);
    await save();
  }

  /// Takes over one event, after the user changed something.
  Future<TeamEvent?> put(Map<String, dynamic> json) async {
    final event = _newest(json);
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
    drafts.remove(id);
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
    drafts.clear();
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
      'drafts': {
        for (final MapEntry(key: id, value: d) in drafts.entries)
          id: {'change': d.change, 'plan': d.plan.toJson()},
      },
    });
  }
}
