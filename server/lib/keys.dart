import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

/// Why someone is not let in.
class NotAllowed implements Exception {
  const NotAllowed(this.reason);

  final String reason;
}

/// Clocks are never exactly the same.
const leeway = Duration(minutes: 1);

/// Whether a note with these claims is valid now.
bool inTime(Map<dynamic, dynamic> claims) {
  final now = DateTime.now().millisecondsSinceEpoch / 1000;
  final until = claims['exp'], from = claims['nbf'] ?? 0;
  return until is num &&
      from is num &&
      now <= until + leeway.inSeconds &&
      now >= from - leeway.inSeconds;
}

/// The public keys of a login service, with which it signs its notes.
class PublicKeys {
  PublicKeys(this.source);

  final Uri source;

  static const _retry = Duration(minutes: 1);

  Map<String, JWTKey> _keys = {};
  DateTime? _fetched;
  Future<void>? _fetching;

  /// Throws [NotAllowed] unless one of these keys signed [token]. Says nothing
  /// about what is in it.
  Future<void> check(String token, {required String service}) async {
    const unreadable = NotAllowed('The login is not readable.');
    final JWT note;
    try {
      note = JWT.decode(token);
    } catch (_) {
      throw unreadable;
    }
    // Only the kind of signature that the services use. The note must not be
    // able to pick its own.
    if (note.header?['alg'] != 'RS256') throw unreadable;
    final kid = note.header?['kid'];
    if (!_keys.containsKey(kid)) await _load();
    final key = _keys[kid];
    if (key == null) {
      throw NotAllowed('$service does not know the key of this login.');
    }
    try {
      JWT.verify(
        token,
        key,
        checkHeaderType: false,
        checkExpiresIn: false,
        checkNotBefore: false,
      );
    } on JWTException {
      throw const NotAllowed('The signature of the login is wrong.');
    }
  }

  /// The keys change now and then, so an unknown one is looked up, but not more
  /// than once a minute.
  Future<void> _load() {
    final last = _fetched;
    if (_fetching == null &&
        last != null &&
        DateTime.now().difference(last) < _retry) {
      return Future.value();
    }
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  Future<void> _fetch() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final response = await (await client.getUrl(source)).close();
      final text = await utf8.decodeStream(response);
      if (response.statusCode != 200) {
        throw HttpException('Status ${response.statusCode}', uri: source);
      }
      _keys = {
        for (final k in (jsonDecode(text) as Map)['keys'] as List)
          if (k['kty'] == 'RSA')
            k['kid'] as String: JWTKey.fromJWK((k as Map).cast()),
      };
      _fetched = DateTime.now();
    } finally {
      client.close(force: true);
    }
  }
}
