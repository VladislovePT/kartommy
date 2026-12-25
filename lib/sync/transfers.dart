import 'package:flutter/foundation.dart';

import '../data/store.dart';

/// Someone on the server, by the ID and name that friends see.
typedef Person = ({String id, String name});

enum TransferState {
  /// Not on the server yet.
  queued,
  waiting,
  accepted,
  declined,

  /// The server does not know this friend any more.
  failed,
}

/// A session of the user, or a part of one, on its way to the friend who drove
/// it.
class Transfer {
  const Transfer({
    required this.id,
    required this.to,
    required this.session,
    this.fromUs,
    this.toUs,
    this.state = TransferState.queued,
  });

  final String id;
  final Person to;

  /// The root of the session, see [rootOf].
  final String session;

  /// GPS time. Null for the start or end of the session.
  final int? fromUs, toUs;
  final TransferState state;

  /// The whole session, so none of its laps are the user's.
  bool get whole => fromUs == null && toUs == null;

  /// What is left of a session after a part was taken out gets a new ID, because
  /// a recording never changes: the old ID, _ and the seconds it goes from and
  /// to. This is the old ID, which an offer goes on to use.
  static String rootOf(String sessionId) => sessionId.split('_').first;

  static String partId(String root, int firstUs, int lastUs) =>
      '${root}_${firstUs ~/ 1000000}-${lastUs ~/ 1000000}';

  bool overlaps(int? from, int? to) =>
      (toUs == null || from == null || from < toUs!) &&
      (fromUs == null || to == null || to > fromUs!);

  Transfer withState(TransferState state) => Transfer(
    id: id,
    to: to,
    session: session,
    fromUs: fromUs,
    toUs: toUs,
    state: state,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'to': _personJson(to),
    'session': session,
    'fromUs': fromUs,
    'toUs': toUs,
    'state': state.name,
  };

  factory Transfer.fromJson(Map<String, dynamic> j) => Transfer(
    id: j['id'] as String,
    to: _person(j['to']),
    session: j['session'] as String,
    fromUs: j['fromUs'] as int?,
    toUs: j['toUs'] as int?,
    state: TransferState.values.byName(j['state'] as String),
  );
}

/// A session that a friend offers to the user.
class OfferedSession {
  const OfferedSession(this.id, this.from, this.info);

  final String id;
  final Person from;
  final SessionInfo info;

  Map<String, dynamic> toJson() => {
    'id': id,
    'from': _personJson(from),
    'info': info.toJson(),
  };

  factory OfferedSession.fromJson(Map<String, dynamic> j) => OfferedSession(
    j['id'] as String,
    _person(j['from']),
    SessionInfo.fromJson(j['info'] as Map<String, dynamic>),
  );
}

Map<String, dynamic> _personJson(Person p) => {'id': p.id, 'name': p.name};
Person _person(Object? j) {
  final map = j as Map<String, dynamic>;
  return (id: map['id'] as String, name: map['name'] as String);
}

/// Sessions on their way from one driver to another, also without a connection.
class TransferList extends ChangeNotifier {
  TransferList(this.store);

  final Store store;

  List<Transfer> _queued = [], _sent = [];
  List<OfferedSession> _received = [];

  /// Waiting to be sent to the server.
  List<Transfer> get queued => _queued;

  /// On the server.
  List<Transfer> get sent => _sent;
  List<Transfer> get outgoing => [..._sent, ..._queued];

  /// The user can accept or decline these.
  List<OfferedSession> get received => _received;

  /// The server is from before transfers existed.
  bool serverTooOld = false;

  Iterable<Transfer> of(String sessionId) {
    final root = Transfer.rootOf(sessionId);
    return outgoing.where((t) => t.session == root);
  }

  /// The friend who drove the whole session, until it is theirs or they
  /// declined it and the user kept it.
  Person? driverOf(String sessionId) =>
      of(sessionId).where((t) => t.whole).firstOrNull?.to;

  Future<void> load() async {
    try {
      final json = await store.loadTransfers();
      List<T> read<T>(String key, T Function(Map<String, dynamic>) of) => [
        for (final t in json[key] as List? ?? const [])
          of(t as Map<String, dynamic>),
      ];
      _queued = read('queued', Transfer.fromJson);
      _sent = read('sent', Transfer.fromJson);
      _received = read('received', OfferedSession.fromJson);
    } catch (e) {
      debugPrint('Could not read the transfers: $e');
    }
    notifyListeners();
  }

  Future<void> _save() {
    notifyListeners();
    return store.saveTransfers({
      'queued': [for (final t in _queued) t.toJson()],
      'sent': [for (final t in _sent) t.toJson()],
      'received': [for (final t in _received) t.toJson()],
    });
  }

  Future<void> add(Transfer t) {
    _queued = [..._queued, t];
    return _save();
  }

  /// Forgets one that the server does not have, or no longer has.
  Future<void> remove(String id) {
    _queued = _queued.where((t) => t.id != id).toList();
    _sent = _sent.where((t) => t.id != id).toList();
    return _save();
  }

  Future<void> answered(String id) {
    _received = _received.where((t) => t.id != id).toList();
    return _save();
  }

  /// The server has it, or refused it.
  Future<void> move(String id, TransferState state) {
    final t = _queued.where((t) => t.id == id).firstOrNull;
    if (t == null) return Future.value();
    final next = t.withState(state);
    if (state == TransferState.failed) {
      _queued = [for (final q in _queued) q.id == id ? next : q];
    } else {
      _queued = _queued.where((t) => t.id != id).toList();
      _sent = [..._sent.where((t) => t.id != id), next];
    }
    return _save();
  }

  /// Takes over what the server says.
  Future<void> update(Map<String, dynamic> json) {
    serverTooOld = false;
    _sent = [
      for (final t in json['sent'] as List)
        // An upload that was cut off is still in the queue of its phone.
        if (t['complete'] == true) ?_readSent(t),
    ];
    final ids = {for (final t in _sent) t.id};
    _queued = _queued.where((t) => !ids.contains(t.id)).toList();
    _received = [for (final t in json['received'] as List) ?_readOffer(t)];
    return _save();
  }

  static Transfer? _readSent(Object? json) {
    try {
      return Transfer.fromJson(json as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Skipped a transfer: $e');
      return null;
    }
  }

  static OfferedSession? _readOffer(Object? json) {
    try {
      final offer = OfferedSession.fromJson(json as Map<String, dynamic>);
      return Store.safeId.hasMatch(offer.id) && offer.from.name.isNotEmpty
          ? offer
          : null;
    } catch (e) {
      // From a newer version of the app, perhaps.
      debugPrint('Skipped an offered session: $e');
      return null;
    }
  }

  /// Signed out. What was not sent yet waits for the next time.
  Future<void> forget() {
    serverTooOld = false;
    _sent = [];
    _received = [];
    return _save();
  }
}
