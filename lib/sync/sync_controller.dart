import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

import '../data/store.dart';
import 'access_login.dart';
import 'friends.dart';
import 'sync_run.dart';
import 'sync_server.dart';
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
  }) : _vault = vault ?? PhoneVault(),
       _browser = browser ?? _openBrowser;

  /// Used unless the user types another one.
  static const standardServer = 'kartommy.vladislove.win';

  final SyncLocal local;
  final Store store;
  late final friends = FriendList(store);
  late final transfers = TransferList(store);
  final LoginVault _vault;
  final OpenBrowser _browser;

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

  bool _signingIn = false;
  bool get signingIn => _signingIn;
  bool get syncing => _running != null;

  /// When phone and server last matched completely.
  DateTime? lastSync;

  /// Why the last attempt did not work, for the user.
  String? problem;
  bool needsSignIn = false;

  static bool _never() => false;

  static Future<String> _openBrowser(Uri url) => FlutterWebAuth2.authenticate(
    url: '$url',
    callbackUrlScheme: AccessLogin.scheme,
  );

  Future<void> load() async {
    _state = SyncState.fromJson(await store.loadSync());
    await friends.load();
    await transfers.load();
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
      login.email = await SyncServer(login, _client).me();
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
    _login?.onChanged = null;
    _login = null;
    lastSync = null;
    problem = null;
    needsSignIn = false;
    notifyListeners();
    await _vault.write(null);
    await friends.forget();
    await transfers.forget();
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
    if (_login == null || isRecording()) return Future.value();
    if (_running case final running?) {
      _again = true;
      return running;
    }
    _timer?.cancel();
    final run = _sync().whenComplete(() {
      _running = null;
      notifyListeners();
      if (_again) {
        _again = false;
        changed();
      } else if (problem != null) {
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
    try {
      // First, so that what was handed over does not go up any more, and what
      // was accepted comes down.
      final late = await _transfer(login);
      if (_login != login) return;
      final run = SyncRun(local, SyncServer(login, _client), _state, _save);
      await run.run();
      if (_login != login) return;
      await _updateFriends(login);
      if (_login != login) return;
      needsSignIn = false;
      if (run.failed.isEmpty && !late) {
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
      problem = _explain(e);
    }
  }

  Future<void> _updateFriends(AccessLogin login) async {
    try {
      final people = await SyncServer(login, _client).people();
      if (_login == login) await friends.update(people);
    } on ItemRefused catch (e) {
      debugPrint('No friends: $e');
      friends.serverTooOld = e.status == 404;
    } on FormatException catch (e) {
      debugPrint('No friends: $e');
    } on TypeError catch (e) {
      debugPrint('No friends: $e');
    }
  }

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
    final problem = await _ask((server) async {
      await server.answer(offer.id, accept: accept);
      await transfers.answered(offer.id);
    }, refused: '${offer.from.name} took this session back.');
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

  /// Fetches a friend's recording. Returns what went wrong, for the user.
  Future<String?> download(Friend friend, SessionInfo session) => _ask(
    (server) async => friends.keep(
      friend,
      session,
      await server.sharedData(friend.id, session.id),
    ),
    refused: '${friend.name} no longer shares this session.',
  );

  /// Changes the name that friends see.
  Future<String?> rename(String name) => _ask(
    (server) async => friends.renamed(await server.rename(name)),
    refused: 'The server did not accept this name.',
  );

  Future<String?> _ask(
    Future<void> Function(SyncServer) request, {
    required String refused,
  }) async {
    final login = _login;
    if (login == null) return 'Sign in to your server first.';
    try {
      await request(SyncServer(login, _client));
      return null;
    } on ItemRefused {
      return refused;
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
    debugPrint('Sync: $e');
    return switch (e) {
      HandshakeException() => 'The server\'s certificate is not trusted.',
      SocketException() || TimeoutException() || HttpException() =>
        'No connection to the server. Everything is safe on this phone.',
      FileSystemException() => 'This phone could not save. Is it full?',
      _ => 'Syncing did not work. Everything is safe on this phone.',
    };
  }

  @override
  void dispose() {
    _timer?.cancel();
    _client.close(force: true);
    friends.dispose();
    transfers.dispose();
    super.dispose();
  }
}
