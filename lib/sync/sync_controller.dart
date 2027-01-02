import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

import '../competition/event_list.dart';
import '../competition/pit_plan.dart';
import '../competition/team_event.dart';
import '../core/track.dart';
import '../core/venues.dart';
import '../data/store.dart';
import 'access_login.dart';
import 'driver_profile.dart';
import 'friends.dart';
import 'lap_boards.dart';
import 'supported_tracks.dart';
import 'sync_run.dart';
import 'sync_server.dart';
import 'track_review.dart';
import 'transfers.dart';

/// Where the login is kept.
abstract interface class LoginVault {
  Future<String?> read();
  Future<void> write(String? value);
}

/// The phone's own encrypted storage.
class PhoneVault implements LoginVault {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static const _key = 'sync_login';

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? value) => value == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: value);
}

/// Keeps this phone in step with the user's server, if they have one. Never in
/// the way: everything is saved on the phone first and nothing waits for this.
class SyncController extends ChangeNotifier {
  SyncController(
    this.local,
    this.store, {
    LoginVault? vault,
    OpenBrowser? browser,
    this.isRecording = _never,
    Uri? guestServer,
  }) : _vault = vault ?? PhoneVault(),
       _browser = browser ?? _openBrowser,
       _guestServer = guestServer ?? Uri.https(standardServer);

  /// Used unless the user types another one.
  static const standardServer = 'kartommy.vladislove.win';

  final SyncLocal local;
  final Store store;
  late final friends = FriendList(store);
  late final transfers = TransferList(store);
  late final events = EventList(store);
  late final boards = LapBoards(store);
  final review = TrackReview();
  final LoginVault _vault;
  final OpenBrowser _browser;

  /// Where supported tracks come from without an account.
  final Uri _guestServer;

  /// No syncing while the kart is on track.
  final bool Function() isRecording;

  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 15);

  SyncState _state = SyncState();
  AccessLogin? _login;
  Timer? _timer;
  Future<void>? _running;
  bool _again = false;

  String? get email => _login?.email;
  String? get address => _login?.server.host;
  bool get signedIn => _login != null;

  /// The server of whoever is signed in, over a connection of the caller's own.
  SyncServer? serverVia(HttpClient client) => switch (_login) {
    final login? => SyncServer(login, client, tokens: _client),
    null => null,
  };

  /// The room that recordings take on the server, as of the last sync. Null when
  /// signed out, or when the server is from before it told.
  CloudStorage? get cloud => signedIn ? _state.cloud : null;

  /// The sessions that are only on this phone because the server has no room.
  Set<String> get withoutRoom => signedIn ? _state.noRoom.keys.toSet() : {};

  bool _signingIn = false;
  bool get signingIn => _signingIn;
  bool get syncing => _running != null;

  /// When phone and server last matched completely.
  DateTime? lastSync;

  /// The last sync went well, except that the server has no room for more.
  bool _full = false;

  /// Why the last attempt did not work, for the user.
  String? problem;
  bool needsSignIn = false;

  bool _down = false;

  /// The last answer was that the server is down or too busy.
  bool get serverDown => signedIn && _down;

  /// Nobody can put more on the server, until it gets more room.
  bool get serverFull => signedIn && _state.serverFull;

  /// Where people can help to pay for the server, as it said last. Null when it
  /// does not ask for that.
  Uri? get support => cloud?.support;

  static bool _never() => false;

  static Future<String> _openBrowser(Uri url) => FlutterWebAuth2.authenticate(
    url: '$url',
    callbackUrlScheme: AccessLogin.scheme,
  );

  Future<void> load() async {
    _state = SyncState.fromJson(await store.loadSync());
    await friends.load();
    await transfers.load();
    await events.load();
    await boards.load();
    try {
      final saved = await _vault.read();
      if (saved != null) {
        _use(AccessLogin.fromJson(jsonDecode(saved) as Map<String, dynamic>));
      }
    } catch (e) {
      // For example after moving to another phone: the encrypted storage does
      // not come along. The user can sign in again.
      debugPrint('Could not read the login: $e');
    }
    notifyListeners();
    changed();
  }

  void _use(AccessLogin login) {
    _login = login..onChanged = _keep;
    _state.useAccount('${login.server} ${login.email}');
  }

  Future<void> _keep(AccessLogin login) =>
      _vault.write(jsonEncode(login.toJson()));

  Future<void> signIn(String server) async {
    if (_signingIn) return;
    problem = null;
    final uri = AccessLogin.parseServer(server);
    if (uri == null) {
      problem = 'Type an address like kart.example.com.';
      return notifyListeners();
    }
    _signingIn = true;
    notifyListeners();
    try {
      final login = await AccessLogin.signIn(uri, _client, _browser);
      login.email = (await SyncServer(login, _client).me()).email;
      await _running;
      _use(login);
      needsSignIn = false;
      await _keep(login);
      await _save();
    } on PlatformException catch (e) {
      problem = e.code == 'CANCELED'
          ? 'Sign-in cancelled.'
          : 'The browser could not be opened (${e.message ?? e.code}).';
    } catch (e) {
      problem = _explain(e);
    } finally {
      _signingIn = false;
      notifyListeners();
    }
    if (problem == null) await syncNow();
  }

  /// Everything stays on the phone and on the server.
  Future<void> signOut() async {
    _timer?.cancel();
    final old = _login?..onChanged = null;
    _login = null;
    lastSync = null;
    problem = null;
    needsSignIn = false;
    _down = false;
    notifyListeners();
    await _vault.write(null);
    // Without a connection the phone forgets the login all the same.
    if (old != null) unawaited(old.revoke(_client).catchError((_) {}));
    await friends.forget();
    await transfers.forget();
    await events.forget();
    await boards.forget();
    review.forget();
    _others.clear();
  }

  bool _deleting = false;
  bool get deleting => _deleting;

  /// Deletes the account on the server and signs out. What is on this phone
  /// stays. Returns what went wrong, for the user.
  Future<String?> deleteAccount() async {
    if (_deleting) return null;
    if (isRecording()) return 'Finish your drive first.';
    _deleting = true;
    _timer?.cancel();
    notifyListeners();
    try {
      // What is under way would otherwise arrive in between.
      await _running;
      final problem = await _ask(
        (server) => server.deleteAccount(),
        refused:
            'Your server needs an update before the app can delete your '
            'account.',
        explain: true,
      );
      if (problem != null && needsSignIn) {
        return 'The server does not know this phone any more. If you deleted '
            'the account just now, it is gone and you can sign out. Otherwise '
            'sign in again first.';
      }
      if (problem != null) return problem;
      await signOut();
      for (final t in transfers.queued.toList()) {
        await transfers.remove(t.id);
      }
      _state = SyncState();
      await _save();
      await local.accountDeleted();
      return null;
    } finally {
      _deleting = false;
      notifyListeners();
    }
  }

  /// Something on this phone changed. Waits a moment for more to come.
  void changed() => _soon(const Duration(seconds: 3));

  void _soon(Duration wait) {
    _timer?.cancel();
    if (_login == null || needsSignIn) return;
    _timer = Timer(wait, () => unawaited(syncNow()));
  }

  void markDeleted(String key) {
    _state.markDeleted(key);
    unawaited(_save());
  }

  Future<void> _save() => store.saveSync(_state.toJson());

  Future<void> syncNow() {
    if (_login == null || _deleting || isRecording()) return Future.value();
    if (_running case final running?) {
      _again = true;
      return running;
    }
    _timer?.cancel();
    final run = _sync().whenComplete(() {
      _running = null;
      // Closing the app does not wait for this.
      if (_disposed) return;
      notifyListeners();
      if (_again) {
        _again = false;
        changed();
      } else if (problem != null && !_full) {
        // Perhaps there is a connection later.
        _soon(const Duration(minutes: 5));
      }
    });
    _running = run;
    notifyListeners();
    return run;
  }

  Future<void> _sync() async {
    final login = _login!;
    _full = false;
    try {
      // Before sessions change hands, so that the event gets the whole ones.
      await _updateEvents(login);
      if (_login != login) return;
      // Then, so that what was handed over does not go up any more, and what
      // was accepted comes down.
      final late = await _transfer(login);
      if (_login != login) return;
      final run = SyncRun(local, SyncServer(login, _client), _state, _save);
      await run.run();
      if (_login != login) return;
      await _updateTracks(login);
      if (_login != login) return;
      await _updateFriends(login);
      if (_login != login) return;
      needsSignIn = false;
      _down = false;
      final waiting = _state.noRoom.length;
      if (run.failed.isEmpty && !late && waiting > 0) {
        _full = true;
        problem =
            '${serverFull ? 'The server is full' : 'Your cloud storage is full'}. '
            '${waiting == 1 ? 'One session is' : '$waiting sessions are'} only '
            'on this phone.';
      } else if (run.failed.isEmpty && !late) {
        problem = null;
        lastSync = DateTime.now();
      } else {
        debugPrint('Not synced: ${run.failed}');
        problem = run.failed.isEmpty
            ? 'A session could not be handed over yet.'
            : run.failed.length == 1
            ? 'One item could not be synced. The rest is up to date.'
            : '${run.failed.length} items could not be synced. The rest is up '
                  'to date.';
      }
    } catch (e) {
      if (_login != login) return;
      needsSignIn = e is SignInNeeded;
      _down = e is ServerDown;
      problem = _explain(e);
    }
  }

  Future<void>? _updatingEvents, _nextEvents;

  /// How many changes to events the user made since the app was opened.
  int _eventChanges = 0;

  /// Brings the events up to date, and what each side lacks: the user's best
  /// lap and drives there, the lap to beat here.
  Future<void> _updateEvents(AccessLogin login) {
    final running = _updatingEvents;
    if (running == null) {
      return _updatingEvents = _eventsNow(login)
          .whenComplete(() => _updatingEvents = null);
    }
    // That one may have asked the server before the latest change, so there is
    // one more after it, for everybody who asks until then.
    return _nextEvents ??= running.catchError((_) {}).then((_) {
      _nextEvents = null;
      if (_disposed || _login != login) return null;
      return _updateEvents(login);
    });
  }

  /// For the pages about events, which cannot wait for the next sync. Returns
  /// what went wrong, for the user.
  Future<String?> refreshEvents() async {
    final login = _login;
    if (login == null || isRecording()) return null;
    try {
      await _updateEvents(login);
      return null;
    } catch (e) {
      return _explain(e);
    }
  }

  Future<void> _eventsNow(AccessLogin login) async {
    final server = SyncServer(login, _client);
    try {
      Map<String, dynamic> answer;
      int changes;
      do {
        changes = _eventChanges;
        answer = await server.events();
        if (_login != login) return;
        // Else it can be from before what the user changed meanwhile, such as
        // leaving an event.
      } while (changes != _eventChanges);
      await events.update(answer);
      await _reportDrives(server);
      for (final event in [...events.all]) {
        if (_login != login) return;
        try {
          await _shareBoardName(server, event);
        } on ItemRefused catch (e) {
          // The server is from before there were links.
          debugPrint('Not linked: $e');
        }
        try {
          await _shareLap(server, event);
          await _fetchLap(server, events[event.id] ?? event);
        } on ItemRefused catch (e) {
          // Someone else changed it just now.
          debugPrint('No lap: $e');
        } on FileSystemException catch (e) {
          debugPrint('No lap: $e');
        }
      }
    } on ItemRefused catch (e) {
      debugPrint('No events: $e');
      events.serverTooOld = e.status == 404;
    } on FormatException catch (e) {
      debugPrint('No events: $e');
    } on TypeError catch (e) {
      debugPrint('No events: $e');
    }
  }

  /// Tells the team the name that the user confirmed on this track's
  /// leaderboard before, so that nobody has to link it again.
  Future<void> _shareBoardName(SyncServer server, TeamEvent event) async {
    final me = event.me, name = local.boardNameAt(event.track);
    if (me == null || me.board != null || name == null) return;
    if (event.kind != EventKind.race || event.isOver(DateTime.now())) return;
    await events.put(
      await server.changeEvent(
        'PUT',
        '${event.id}/members/${me.id}/board',
        BoardLink(name, '').toJson(),
      ),
    );
  }

  Future<void> _shareLap(SyncServer server, TeamEvent event) async {
    final me = event.me;
    if (me == null || !me.shares) return;
    final lap = await local.bestLapFor(
      event.track,
      event.kart,
      has: me.lap,
      sent: me.lap == null ? null : events.sent[event.id],
    );
    if (lap == null) return;
    final answer = await server.changeEvent('PUT', '${event.id}/lap', {
      'us': lap.us,
      'at': lap.at.toUtc().toIso8601String(),
      'simulated': lap.simulated,
      'data': base64Encode(lap.recording),
    });
    events.sent[event.id] = lap.session;
    await events.put(answer);
  }

  /// Fetches the lap to beat, so that it is there without internet too.
  Future<void> _fetchLap(SyncServer server, TeamEvent event) async {
    final beat = event.beat;
    if (beat == null || events.hasLap(event, beat)) return;
    await events.keepLap(event, beat, await server.eventLap(event.id, beat.id));
  }

  Future<void> _reportDrives(SyncServer server) async {
    for (final (:session, :driver) in local.eventDrives.toList()) {
      final event = events[session.event];
      final key = '${session.event}/${session.id}';
      final state =
          '${session.lapCount} ${session.bestLapUs} ${driver ?? ''}'
          '${session.qualifying ? ' qualifying' : ''}';
      if (event == null || events.reported[key] == state) continue;
      // Also when it is refused: the same again would not help.
      events.reported[key] = state;
      try {
        await events.put(
          await server.changeEvent('PUT', '${event.id}/results/${session.id}', {
            'driver': driver,
            'laps': session.lapCount,
            'bestUs': session.bestLapUs,
            'at': session.startedAt.toUtc().toIso8601String(),
            if (session.qualifying) 'qualifying': true,
          }),
        );
      } on ItemRefused catch (e) {
        debugPrint('No result: $e');
      } catch (_) {
        events.reported.remove(key);
        rethrow;
      }
    }
  }

  static const _eventChanged = 'Someone else changed this event just now.';

  /// Changes an event on the server. Returns what went wrong, for the user.
  Future<String?> _changeEvent(
    String method,
    String path, {
    Object value = const <String, Object>{},
    String refused = _eventChanged,
  }) async {
    final problem = await _ask((server) async {
      final answer = await server.changeEvent(method, path, value);
      _eventChanges++;
      await events.put(answer);
    }, refused: refused);
    if (problem == null || problem == refused) unawaited(refreshEvents());
    return problem;
  }

  /// Makes an event, or changes the one with this [id].
  Future<String?> saveEvent(
    String id, {
    required String name,
    required EventKind kind,
    required Track track,
    required String? kart,
    required DateTime at,
    Qualifying? qualifying,
  }) => _changeEvent(
    'PUT',
    id,
    value: {
      'name': name,
      'kind': kind.name,
      'track': track.toJson(),
      'kart': kart,
      'at': at.toUtc().toIso8601String(),
      // Also when there is none, so that the server forgets an earlier one.
      'qualifying': qualifying?.toJson(),
    },
    refused: 'The server did not accept this event.',
  );

  /// Looks up a team code. The other half of the result is what went wrong.
  Future<(EventPreview?, String?)> findEvent(String code) async {
    EventPreview? found;
    final problem = await _ask(
      (server) async =>
          found = EventPreview.fromJson(await server.eventByCode(code)),
      refused: events.serverTooOld
          ? 'Your server needs an update before you can join a team.'
          : 'No event has this code. Check it with your teammate.',
    );
    return (found, problem);
  }

  Future<String?> joinEvent(
    String id,
    String code, {
    required bool shares,
  }) async {
    final problem = await _changeEvent(
      'POST',
      '$id/join',
      value: {'code': code, 'shares': shares},
      refused: 'You cannot join this event any more.',
    );
    // Its track may not be on this phone yet.
    if (problem == null) changed();
    return problem;
  }

  /// Compares the whole team with the lap of [person], or with the fastest one.
  Future<String?> setBeat(TeamEvent event, String? person) =>
      _changeEvent('PUT', '${event.id}/beat', value: {'person': person});

  Future<String?> setSharesLap(TeamEvent event, bool on) =>
      _changeEvent('PUT', '${event.id}/shares', value: {'on': on});

  Future<String?> askForLap(TeamEvent event, TeamMember member) =>
      _changeEvent('POST', '${event.id}/ask/${member.id}');

  Future<String?> setRole(TeamEvent event, TeamMember member, Role role) =>
      _changeEvent(
        'PUT',
        '${event.id}/members/${member.id}',
        value: {'role': role.name},
      );

  /// Says who [member] is on the track's leaderboard. Null for nobody.
  Future<String?> linkBoard(
    TeamEvent event,
    TeamMember member,
    BoardLink? link,
  ) => _changeEvent(
    'PUT',
    '${event.id}/members/${member.id}/board',
    value: link?.toJson() ?? const {'name': null},
    refused:
        'Not changed. Your server needs an update, or someone changed the team '
        'just now.',
  );

  /// Sets the picture of a driver or a team in the pit plan, or takes it away
  /// without [bytes].
  Future<String?> setPhoto(String event, String photo, List<int>? bytes) =>
      _ask(
        (server) async => events.putPlan(
          event,
          SharedPlan.fromJson(
            await server.changeEvent(
              bytes == null ? 'DELETE' : 'PUT',
              '$event/photos/$photo',
              bytes == null ? const {} : {'data': base64Encode(bytes)},
            ),
          ),
          draft: events.drafts[event]?.plan,
        ),
        refused: 'Your server did not accept this picture.',
      );

  Future<String?> removeMember(TeamEvent event, TeamMember member) => member.me
      ? _endEvent(event, '${event.id}/members/${member.id}')
      : _changeEvent('DELETE', '${event.id}/members/${member.id}');

  Future<String?> deleteEvent(TeamEvent event) => _endEvent(event, event.id);

  Future<String?> _endEvent(TeamEvent event, String path) =>
      _ask((server) async {
        try {
          await server.changeEvent('DELETE', path);
        } on ItemRefused catch (e) {
          // Somebody else was first.
          if (e.status != 404) rethrow;
        }
        _eventChanges++;
        await events.remove(event.id);
      }, refused: _eventChanged);

  /// Fetches the list of supported tracks, newer versions of those on this
  /// phone, and those that a session or an event here was driven on.
  Future<void> _updateTracks(AccessLogin login) async {
    final server = SyncServer(login, _client), tracks = local.supported;
    try {
      await tracks.update(await server.tracks());
      final needed = {
        ...local.drivenTracks,
        for (final e in events.all) e.track.id,
      };
      for (final offer in tracks.due(needed)) {
        if (_login != login) return;
        try {
          await tracks.keep(offer.id, await server.track(offer.id));
        } on FormatException catch (e) {
          debugPrint('No track ${offer.id}: $e');
        } on TypeError catch (e) {
          debugPrint('No track ${offer.id}: $e');
        }
      }
      final submissions = await server.submissions();
      if (_login != login) return;
      review.update(submissions);
      await _settleApproved(login, server);
    } on ItemRefused catch (e) {
      // The server is from before it had tracks.
      debugPrint('No tracks: $e');
    } on FormatException catch (e) {
      debugPrint('No tracks: $e');
    } on TypeError catch (e) {
      debugPrint('No tracks: $e');
    }
  }

  /// A track of the user that was approved becomes the official one here too,
  /// unless they went on changing it.
  Future<void> _settleApproved(AccessLogin login, SyncServer server) async {
    for (final s in review.mine) {
      if (s.state != SentState.approved) continue;
      final offer = local.supported.offers
          .where((o) => o.id == s.id && o.readable)
          .firstOrNull;
      if (offer == null) continue;
      // Also on their other phones, where it goes as their own track.
      if (!local.supported.has(offer) && !local.supported.wasRemoved(offer)) {
        await local.supported.keep(offer.id, await server.track(offer.id));
      }
      if (_login != login) return;
      if (local.supported.has(offer) && local.isUnchangedSince(s.venue)) {
        await local.useOfficial(s.venue);
      }
    }
  }

  static const _noReview =
      'Your server needs an update before it can take in '
      'tracks.';

  Future<void> _fetchReview(SyncServer server) async =>
      review.update(await server.submissions());

  /// Fetches what waits for a review. Returns what went wrong, for the user.
  Future<String?> refreshReview() => _ask(_fetchReview, refused: _noReview);

  /// Sends a track in to become an officially supported one, or sends it again.
  Future<String?> sendTrack(Venue venue, String note) => _ask(
    (server) async {
      await server.changeTracks('PUT', 'submissions/${venue.id}', {
        'track': venue.toJson(),
        'note': note,
      });
      await _fetchReview(server);
    },
    refused: _noReview,
    explain: true,
  );

  /// Takes a track back from the review, or puts the answer away.
  Future<String?> takeBackTrack(String id) => _ask((server) async {
    await server.changeTracks('DELETE', 'submissions/$id');
    await _fetchReview(server);
  }, refused: _noReview);

  Future<String?> _answerTrack(
    TrackSubmission s,
    String answer,
    Map<String, Object> value,
  ) async {
    final problem = await _ask(
      (server) async {
        await server.changeTracks('POST', 'submissions/${s.id}/$answer', {
          'rev': s.rev,
          ...value,
        });
        await _fetchReview(server);
      },
      refused: 'This track changed just now. Look at it again.',
      explain: true,
    );
    if (problem == null) unawaited(syncNow());
    return problem;
  }

  /// Puts a track on the official list, as it is or [corrected].
  Future<String?> approveTrack(TrackSubmission s, {Venue? corrected}) =>
      _answerTrack(s, 'approve', {'track': ?corrected?.toJson()});

  Future<String?> returnTrack(TrackSubmission s, String reason) =>
      _answerTrack(s, 'return', {'reason': reason});

  /// Takes a track off the official list. Phones that have it keep it.
  Future<String?> takeOffTrack(Venue venue) =>
      _changeOfficial('DELETE', 'tracks/${venue.id}');

  /// Brings the version before this one back for everybody.
  Future<String?> trackBefore(Venue venue) =>
      _changeOfficial('POST', 'tracks/${venue.id}/back');

  Future<String?> _changeOfficial(String method, String path) async {
    final problem = await _ask(
      (server) => server.changeTracks(method, path),
      refused:
          'There is nothing to change: the server has no earlier version, '
          'or the track is not on its list.',
    );
    if (problem == null) await syncNow();
    return problem;
  }

  /// Fetches the list of supported tracks for the page that shows them. Without
  /// an account there are no syncs, so newer versions of those on this phone come
  /// along here.
  /// Returns what went wrong, for the user.
  Future<String?> refreshTracks() => _ask(
    (server) async {
      final tracks = local.supported;
      await tracks.update(await server.tracks());
      if (signedIn) return;
      for (final offer in tracks.due(const {})) {
        await tracks.keep(offer.id, await server.track(offer.id));
      }
    },
    guest: true,
    refused: 'Your server needs an update before it can offer tracks.',
  );

  /// Puts a supported track on the user's list, with its other layouts. Returns
  /// what went wrong.
  Future<String?> downloadTrack(TrackOffer offer) => _ask(
    (server) async {
      final tracks = local.supported;
      for (final o in [offer, ...tracks.layoutsOf(offer)]) {
        if (o != offer && !o.readable) continue;
        await tracks.keep(o.id, await server.track(o.id));
      }
    },
    guest: true,
    refused: '${offer.name} is no longer offered.',
  );

  Future<void> _updateFriends(AccessLogin login) async {
    try {
      final server = SyncServer(login, _client);
      final people = await server.people();
      if (_login != login) return;
      await friends.update(people);
      await _fetchFaces(login, server);
    } on ItemRefused catch (e) {
      debugPrint('No friends: $e');
      friends.serverTooOld = e.status == 404;
    } on FormatException catch (e) {
      debugPrint('No friends: $e');
    } on TypeError catch (e) {
      debugPrint('No friends: $e');
    }
  }

  Future<void>? _fetchingFaces;

  /// One at a time, because a sync and a page may ask at once.
  Future<void> _fetchFaces(AccessLogin login, SyncServer server) =>
      _fetchingFaces ??= _facesNow(
        login,
        server,
      ).whenComplete(() => _fetchingFaces = null);

  Future<void> _facesNow(AccessLogin login, SyncServer server) async {
    for (final (id, rev) in friends.missingFaces) {
      if (_login != login) return;
      try {
        await friends.keepFace(id, rev, await server.face(id));
      } on ItemRefused catch (e) {
        // Removed just now.
        debugPrint('No picture: $e');
      } on FileSystemException catch (e) {
        debugPrint('No picture: $e');
      }
    }
  }

  /// For the page about friends, which cannot wait for the next sync. Without a
  /// word when it does not work.
  Future<void> refreshFriends() async {
    final login = _login;
    if (login == null || isRecording()) return;
    try {
      await _updateFriends(login);
    } catch (e) {
      debugPrint('No friends: $e');
    }
  }

  /// Looks up the code of a person. The other half of the result is what went
  /// wrong.
  Future<(FoundPerson?, String?)> findPerson(String code) async {
    FoundPerson? found;
    final problem = await _ask(
      (server) async =>
          found = FoundPerson.fromJson(await server.personByCode(code)),
      refused: 'Nobody has this code. Check it with your friend.',
    );
    return (found, problem);
  }

  Future<String?> _changeFriends(
    String method,
    String path, {
    required String refused,
  }) async {
    final problem = await _ask(
      (server) => server.changeFriends(method, path),
      refused: refused,
      explain: true,
    );
    await refreshFriends();
    return problem;
  }

  /// Sends the person with this [code] a friend request, or accepts theirs.
  Future<String?> askFriend(String code) => _changeFriends(
    'POST',
    'code/$code',
    refused: 'Nobody has this code any more.',
  );

  Future<String?> answerFriend(Person person, {required bool accept}) =>
      _changeFriends(
        'POST',
        '${person.id}/${accept ? 'accept' : 'decline'}',
        refused: '${person.name} took this request back.',
      );

  /// Ends a friendship, or takes back a request.
  Future<String?> removeFriend(String id) =>
      _changeFriends('DELETE', id, refused: 'The server could not do this.');

  /// Sends offers to friends and finds out what became of earlier ones.
  /// Returns whether something has to be tried again.
  Future<bool> _transfer(AccessLogin login) async {
    final server = SyncServer(login, _client);
    var again = false;
    try {
      await transfers.update(await server.transfers());
      for (final t in transfers.queued) {
        if (_login != login) return false;
        if (t.state == TransferState.failed) continue;
        try {
          await _offer(server, t);
        } on ServerFull catch (e) {
          // It goes once there is room.
          debugPrint('Not offered: $e');
        } on ItemRefused catch (e) {
          debugPrint('Not offered: $e');
          await transfers.move(t.id, TransferState.failed);
        } on FileSystemException catch (e) {
          debugPrint('Not offered: $e');
          again = true;
        }
      }
      for (final t in transfers.sent) {
        if (_login != login) return false;
        if (t.state != TransferState.accepted) continue;
        try {
          await local.handOver(t);
          await server.endTransfer(t.id, handedOver: true);
          await transfers.remove(t.id);
        } on FileSystemException catch (e) {
          debugPrint('Not handed over: $e');
          again = true;
        }
      }
    } on ItemRefused catch (e) {
      debugPrint('No transfers: $e');
      transfers.serverTooOld = e.status == 404;
    } on FormatException catch (e) {
      debugPrint('No transfers: $e');
    } on TypeError catch (e) {
      debugPrint('No transfers: $e');
    }
    return again;
  }

  Future<void> _offer(SyncServer server, Transfer t) async {
    final part = await local.partFor(t);
    if (part == null) return transfers.remove(t.id);
    await server.offer(t.id, {
      'to': t.to.id,
      'session': t.session,
      'fromUs': t.fromUs,
      'toUs': t.toUs,
      'info': part.info.toJson(),
    });
    await server.offerData(t.id, part.recording);
    await transfers.move(t.id, TransferState.waiting);
  }

  /// Accepts or declines what a friend offers.
  Future<String?> answer(OfferedSession offer, {required bool accept}) async {
    final problem = await _ask(
      (server) async {
        await server.answer(offer.id, accept: accept);
        await transfers.answered(offer.id);
      },
      refused: '${offer.from.name} took this session back.',
      explain: true,
    );
    if (accept || problem != null) unawaited(syncNow());
    return problem;
  }

  /// Takes an offer back, or keeps what a friend declined.
  Future<String?> takeBack(Transfer t) async {
    // An upload that is under way would bring it back.
    await _running;
    final problem = await _ask((server) async {
      await server.endTransfer(t.id);
      await transfers.remove(t.id);
    }, refused: '${t.to.name} already accepted it.');
    if (problem == null) return null;
    // It did not get to the server, or not completely, so nobody can accept it.
    if (transfers.queued.any((q) => q.id == t.id)) {
      await transfers.remove(t.id);
      return null;
    }
    unawaited(syncNow());
    return problem;
  }

  /// Fetches the recording of a session of the user's own that is only in the
  /// cloud. Returns what went wrong, for the user.
  Future<String?> fetchOwn(SessionInfo session) => _ask((server) async {
    await local.saveData(session.id, await server.data(session.id));
    _state.elsewhere.remove(session.id);
    await _save();
  }, refused: 'This session is not in the cloud any more.');

  /// To be called before this phone deletes a recording that stays in the cloud.
  /// Makes sure that it is really there. Returns what went wrong, for the user.
  Future<String?> leaveInCloud(SessionInfo session) => _ask((server) async {
    final cloud = await server.storage();
    if (cloud == null || !cloud.sizes.containsKey(session.id)) {
      throw ItemRefused('session/${session.id}', HttpStatus.notFound);
    }
    _state
      ..cloud = cloud
      ..elsewhere.add(session.id);
    await _save();
  }, refused: 'It is not in the cloud any more, so it stays on this phone.');

  /// Fetches a friend's recording. Returns what went wrong, for the user.
  Future<String?> download(Friend friend, SessionInfo session) => _ask(
    (server) async => friends.keep(
      friend,
      session,
      await server.sharedData(friend.id, session.id),
    ),
    refused: '${friend.name} no longer shares this session.',
  );

  /// Fetches the published laps of a layout. Returns what went wrong, for the
  /// user.
  Future<String?> refreshBoards(String track) => _ask((server) async {
    _retryPictures();
    await boards.update(track, await server.lapBoards(track));
  }, refused: 'Your server needs an update before it can show leaderboards.');

  /// Puts the recording of a lap on this phone.
  Future<String?> downloadLap(String track, BoardLap lap) async {
    if (await store.boardLap(lap.key).exists()) return null;
    return _ask(
      (server) async => store.saveBoardLap(
        lap.key,
        await server.boardLap(track, lap.person, lap.session, lap.from),
      ),
      refused: 'This lap is no longer on the leaderboard.',
    );
  }

  /// Which version the server runs, such as "1.25.0 (089ac77)". Null when it
  /// does not say. The other half of the result is what went wrong.
  Future<(String?, String?)> serverVersion() async {
    String? version;
    final problem = await _ask(
      (server) async => version = (await server.me()).version,
      refused: 'Your server did not tell its version.',
    );
    return (version, problem);
  }

  /// Changes the name that friends see.
  Future<String?> rename(String name) => _ask(
    (server) async => friends.renamed(await server.rename(name)),
    refused: 'The server did not accept this name.',
  );

  /// The pictures of others, by person and revision, for as long as the app is
  /// open. Null while one is on its way, and when it could not be fetched.
  final _others = <(String, int), Uint8List?>{};
  Future<void> _lastPicture = Future.value();

  /// The picture of anyone whose profile the user may see. When it is not here
  /// yet it is fetched, and then this tells its listeners. [rev] is what the
  /// server said about it last.
  ImageProvider? picture(String id, [int? rev]) {
    if (friends.faceOf(id) case final file?) return FileImage(file);
    if (rev == null || _login == null) return null;
    final key = (id, rev);
    if (!_others.containsKey(key)) {
      _others[key] = null;
      // One at a time, because a leaderboard asks for many.
      _lastPicture = _lastPicture.then((_) => _fetchPicture(key));
    }
    return switch (_others[key]) {
      final bytes? => MemoryImage(bytes),
      null => null,
    };
  }

  Future<void> _fetchPicture((String, int) key) async {
    final login = _login;
    if (login == null || _disposed) return;
    try {
      final bytes = BytesBuilder(copy: false);
      await (await SyncServer(login, _client).face(key.$1)).forEach(bytes.add);
      if (_login != login || _disposed) return;
      _others[key] = bytes.takeBytes();
      notifyListeners();
    } catch (e) {
      debugPrint('No picture: $e');
    }
  }

  /// Tries again what could not be fetched.
  void _retryPictures() => _others.removeWhere((_, bytes) => bytes == null);

  /// Somebody's profile. The other half of the result is what went wrong, which
  /// is null too when they show it only to friends.
  Future<(Driver?, String?)> driver(String id) async {
    const private = '';
    Driver? found;
    _retryPictures();
    final problem = await _ask(
      (server) async => found = Driver.fromJson(await server.person(id)),
      refused: private,
    );
    return (found, problem == private ? null : problem);
  }

  /// Changes what others see. The picture stays as it is unless
  /// [changesPhoto]; then [photo] takes its place, or nothing when it is null.
  Future<String?> saveProfile(
    String name,
    DriverProfile profile, {
    bool changesPhoto = false,
    List<int>? photo,
  }) => _ask(
    (server) async => friends.profileSaved(
      await server.setProfile({
        'name': name,
        ...profile.toJson()..remove('photo'),
        if (changesPhoto) 'photo': photo == null ? null : base64Encode(photo),
      }),
      photo: photo,
    ),
    refused: 'Your server needs an update before it can keep a profile.',
    explain: true,
  );

  /// With [explain] the reason of the server is told instead of [refused], and
  /// what a [guest] may ask needs no account.
  Future<String?> _ask(
    Future<void> Function(SyncServer) request, {
    required String refused,
    bool explain = false,
    bool guest = false,
  }) async {
    final login = _login;
    if (login == null && !guest) return 'Sign in to your server first.';
    try {
      await request(
        login == null
            ? SyncServer.guest(_guestServer, _client)
            : SyncServer(login, _client),
      );
      return null;
    } on ItemRefused catch (e) {
      return explain && e.status != 404 ? e.reason ?? refused : refused;
    } on SignInNeeded catch (e) {
      needsSignIn = true;
      notifyListeners();
      return _explain(e);
    } catch (e) {
      return _explain(e);
    }
  }

  static String _explain(Object e) {
    if (e is SyncProblem) return e.message;
    if (e is ServerFull) return 'The server has no room for more right now.';
    debugPrint('Sync: $e');
    return switch (e) {
      HandshakeException() => 'The server\'s certificate is not trusted.',
      SocketException() || TimeoutException() || HttpException() =>
        'No connection to the server. Everything is safe on this phone.',
      FileSystemException() => 'This phone could not save. Is it full?',
      _ => 'Syncing did not work. Everything is safe on this phone.',
    };
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _client.close(force: true);
    friends.dispose();
    transfers.dispose();
    events.dispose();
    boards.dispose();
    review.dispose();
    super.dispose();
  }
}
