import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../sync/access_login.dart';
import '../sync/sync_controller.dart';
import '../sync/sync_server.dart';
import 'pit_plan.dart';
import 'team_event.dart';

/// Whether the team sees the same as this phone.
enum RoomState {
  connecting('Connecting'),
  shared('Shared live with the team'),
  offline(
    'No connection. Changes stay on this phone and go to the team later.',
  ),
  serverTooOld(
    'Your server needs an update before the team can see this. It stays on '
    'this phone.',
  ),
  appTooOld('Made with a newer version. Update KarTommy to change it.');

  const RoomState(this.text);

  final String text;
}

class _Edit {
  _Edit(this.apply, {this.restored = false});

  final PitPlan Function(PitPlan plan) apply;

  /// A whole plan from before the app was closed.
  final bool restored;
}

/// The pit plan of one event while someone looks at it. Changes show at once and
/// go to the server; those of teammates come in as they make them. When two
/// people change something at the same time, the second change is made again on
/// top of the first.
class PlanRoom extends ChangeNotifier {
  /// The one of this phone, which all its pages and the drive that goes on use
  /// together. Everyone who asks for it has to [release] it.
  factory PlanRoom.of(SyncController sync, String id) {
    final rooms = _rooms[sync] ??= {};
    final room = rooms[id] ??= PlanRoom(sync, id);
    room._users++;
    return room;
  }

  static final _rooms = Expando<Map<String, PlanRoom>>();
  int _users = 0;

  void release() {
    if (--_users > 0) return;
    if (_rooms[sync]?[id] == this) _rooms[sync]!.remove(id);
    dispose();
  }

  PlanRoom(this.sync, this.id) {
    final event = _event;
    _base = event?.pit ?? const SharedPlan();
    _fallback = PitPlan.fresh(event == null ? const [] : crew(event));
    if (sync.events.drafts[id] case final draft?) {
      if (draft.change == _base.change) {
        _edits.add(_Edit((_) => draft.plan, restored: true));
      } else {
        // The list of events already brought what the team did since.
        lostDraft = !_same(draft.plan, _base.plan);
        scheduleMicrotask(_keep);
      }
    }
    _work();
    sync.events.addListener(_eventChanged);
    // Later, because a page may be drawing itself just now.
    scheduleMicrotask(() {
      if (_disposed) return;
      // Someone may have joined since.
      if (_base.plan == null) unawaited(sync.refreshEvents());
      unawaited(_listen());
      if (_edits.isNotEmpty) unawaited(_send());
    });
  }

  final SyncController sync;

  /// Of the event.
  final String id;

  TeamEvent? get _event => sync.events[id];

  /// Those of the team who drive, the first one first.
  static List<PitDriver> crew(TeamEvent e) => [
    for (final m in [
      ...e.members.where((m) => m.role == Role.first),
      ...e.members.where((m) => m.role == Role.drives),
    ])
      PitDriver(m.id, m.name, member: m.id),
  ];

  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  final _random = Random();
  bool _disposed = false;

  /// What the server has.
  late SharedPlan _base;

  /// What to show while nobody has changed anything.
  late PitPlan _fallback;

  /// What the server does not have yet.
  final List<_Edit> _edits = [];

  late PitPlan _plan;
  PitPlan get plan => _plan;
  Map<String, int> get photos => _base.photos;
  bool get canChange => !_base.unreadable;

  RoomState _state = RoomState.connecting;
  RoomState get state => _base.unreadable ? RoomState.appTooOld : _state;

  /// A change from before was dropped, because the team went on without it.
  bool lostDraft = false;

  static bool _same(PitPlan a, PitPlan? b) =>
      jsonEncode(a.toJson()) == jsonEncode(b?.toJson());

  void _work() =>
      _plan = _edits.fold(_base.plan ?? _fallback, (p, e) => e.apply(p));

  /// While there is no plan yet, it follows who is in the team.
  void _eventChanged() {
    final event = _event;
    if (event == null || _disposed) return;
    if (_base.plan == null && _edits.isEmpty && !_base.unreadable) {
      _fallback = PitPlan.fresh(crew(event));
      _work();
    }
    // A new picture goes there first.
    if (_sending == null && event.pit.rev > _base.rev) _catchUp(event.pit);
    notifyListeners();
  }

  void _use(SharedPlan pit) {
    _base = pit;
    _work();
    unawaited(_keep());
    notifyListeners();
  }

  Future<void> _keep() async {
    try {
      await sync.events.putPlan(
        id,
        _base,
        draft: _edits.isEmpty ? null : _plan,
      );
    } on FileSystemException catch (e) {
      debugPrint('Could not save the pit plan: $e');
    }
  }

  /// Changes the plan here and for the team. [apply] may run again on a newer
  /// plan, so it must not depend on when it runs.
  void change(PitPlan Function(PitPlan plan) apply) {
    if (!canChange || _disposed) return;
    final next = apply(_plan);
    if (identical(next, _plan)) return;
    _edits.add(_Edit(apply));
    _plan = next;
    notifyListeners();
    unawaited(_keep());
    unawaited(_send());
  }

  void _become(RoomState state) {
    if (_state == state || _disposed) return;
    _state = state;
    notifyListeners();
  }

  RoomState _failed(Object e) => e is ItemRefused && e.status == 404
      ? RoomState.serverTooOld
      : RoomState.offline;

  /// Pauses between two tries, which end when the page closes.
  final Set<Completer<void>> _pauses = {};
  Future<void> _rest(int tries) {
    final pause = Completer<void>();
    _pauses.add(pause);
    final timer = Timer(Duration(seconds: min(20, 2 << min(tries, 4))), () {
      if (!pause.isCompleted) pause.complete();
    });
    return pause.future.whenComplete(() {
      timer.cancel();
      _pauses.remove(pause);
    });
  }

  /// The last change whose answer got lost, and how many edits were in it.
  ({String name, int edits})? _unsure;

  /// Takes over what the server has instead of what this phone thought.
  void _catchUp(SharedPlan now) {
    if (_unsure case final u? when now.change == u.name) {
      // It had arrived after all.
      _edits.removeRange(0, u.edits);
    } else if (now.change != _base.change &&
        (_edits.firstOrNull?.restored ?? false)) {
      final draft = _edits.removeAt(0).apply(_plan);
      // The same when it had arrived, only the answer had not.
      lostDraft = !_same(draft, now.plan);
    }
    _unsure = null;
    if (now.unreadable) _edits.clear();
    _use(now);
  }

  Future<void>? _sending;
  Future<void> _send() =>
      _sending ??= _sendAll().whenComplete(() => _sending = null);

  Future<void> _sendAll() async {
    var tries = 0;
    while (_edits.isNotEmpty && !_disposed) {
      final server = sync.serverVia(_client);
      if (server == null) return;
      final count = _edits.length;
      final name = [
        for (var i = 0; i < 16; i++) _random.nextInt(16).toRadixString(16),
      ].join();
      try {
        if (_unsure != null) {
          final now = SharedPlan.fromJson(await server.pitPlan(id));
          if (_disposed) return;
          _catchUp(now);
          continue;
        }
        final answer = await server.changeEvent('PUT', '$id/plan', {
          'after': _base.rev,
          'change': name,
          'plan': _plan.toJson(),
        });
        if (_disposed) return;
        _edits.removeRange(0, count);
        _use(SharedPlan.fromJson(answer));
        _become(RoomState.shared);
        tries = 0;
      } on ItemRefused catch (e) {
        if (_disposed) return;
        if (e.status != 409) return _become(_failed(e));
        _unsure = (name: '', edits: 0);
      } catch (e) {
        if (_disposed) return;
        debugPrint('Plan not sent: $e');
        _unsure ??= (name: name, edits: count);
        _become(RoomState.offline);
        if (e is SignInNeeded) return;
        await _rest(tries++);
      }
    }
  }

  Future<void> _listen() async {
    var tries = 0;
    while (!_disposed) {
      final server = sync.serverVia(_client);
      if (server == null) return;
      try {
        final fresh = _state != RoomState.shared;
        final json = await server.pitPlan(
          id,
          after: fresh ? -1 : _base.rev,
          wait: const Duration(seconds: 25),
        );
        if (_sending case final sending?) {
          // Otherwise the own change would come in twice.
          await sending;
          continue;
        }
        if (_disposed) return;
        tries = 0;
        final now = SharedPlan.fromJson(json);
        if (now.rev != _base.rev || now.change != _base.change) _catchUp(now);
        _become(RoomState.shared);
        if (_edits.isNotEmpty) await _send();
      } catch (e) {
        if (_disposed) return;
        _become(_failed(e));
        if (e is SignInNeeded) return;
        await _rest(tries++);
      }
    }
  }

  final Set<String> _fetching = {};

  /// The picture of a driver or [SharedPlan.team], once it is on this phone.
  File? photo(String who) {
    final rev = photos[who];
    if (rev == null) return null;
    final file = sync.store.eventPhoto(id, who, rev);
    if (file.existsSync()) return file;
    if (_fetching.add('$who $rev')) unawaited(_fetch(who, rev));
    return null;
  }

  Future<void> _fetch(String who, int rev) async {
    try {
      final server = sync.serverVia(_client);
      if (server == null) return;
      final bytes = await server.eventPhoto(id, who);
      await sync.store.saveEventPhoto(id, who, rev, bytes);
      if (!_disposed) notifyListeners();
    } catch (e) {
      debugPrint('No picture: $e');
      // Not again with every frame.
      await Future<void>.delayed(const Duration(seconds: 15));
      _fetching.remove('$who $rev');
    }
  }

  Future<String?> setPhoto(String who, List<int>? bytes) =>
      sync.setPhoto(id, who, bytes);

  @override
  void dispose() {
    _disposed = true;
    sync.events.removeListener(_eventChanged);
    for (final pause in [..._pauses]) {
      if (!pause.isCompleted) pause.complete();
    }
    _client.close(force: true);
    super.dispose();
  }
}
