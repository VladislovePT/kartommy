import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

/// Why someone is not let in.
class NotAllowed implements Exception {
  const NotAllowed(this.reason);

  final String reason;
}

/// Checks the signed note that Cloudflare Access adds to every request it lets
/// through. Without a valid one nobody gets in, so reaching the server around
/// Cloudflare is no use.
class AccessGuard {
  AccessGuard({required this.team, required this.audience, Uri? certs})
    : certs = certs ?? Uri.parse('$team/cdn-cgi/access/certs');

  /// For example https://example.cloudflareaccess.com
  final String team;

  /// The application's "AUD tag".
  final String audience;

  /// Cloudflare's public keys.
  final Uri certs;

  static const header = 'cf-access-jwt-assertion';
  static const _retry = Duration(minutes: 1);

  Map<String, JWTKey> _keys = {};
  DateTime? _fetched;
  Future<void>? _fetching;

  /// Clocks are never exactly the same.
  static const _leeway = Duration(minutes: 1);

  /// The email address of the person signed in. Throws [NotAllowed] with the
  /// reason, which helps the owner to find a wrong setting. What it tells is in
  /// the visitor's own note, or no secret.
  Future<String> email(String? token) async {
    if (token == null) {
      throw const NotAllowed(
        'The request did not come through Cloudflare Access. Is there an Access '
        'application for exactly this address?',
      );
    }
    const unreadable = NotAllowed('The note from Cloudflare is not readable.');
    final JWT note;
    final Map claims;
    try {
      note = JWT.decode(token);
      claims = note.payload as Map;
    } catch (_) {
      throw unreadable;
    }
    final issuer = claims['iss'];
    if (issuer is! String) throw unreadable;
    if (issuer != team) {
      throw NotAllowed(
        'The login is from the team $issuer, but ACCESS_TEAM is $team.',
      );
    }
    // Only the kind of signature that Cloudflare uses. The note must not be
    // able to pick its own.
    if (note.header?['alg'] != 'RS256') throw unreadable;
    final kid = note.header?['kid'];
    if (!_keys.containsKey(kid)) await _load();
    final key = _keys[kid];
    if (key == null) {
      throw NotAllowed('$team does not know the key of this login.');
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

    // From here on the note is known to be Cloudflare's.
    final aud = claims['aud'];
    if (aud is List ? !aud.contains(audience) : aud != audience) {
      throw NotAllowed(
        'The login is for the Access application with the AUD tag '
        '${aud is List ? aud.join(', ') : aud}, but ACCESS_AUD is $audience.',
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch / 1000;
    final until = claims['exp'], from = claims['nbf'] ?? 0;
    if (until is! num || from is! num) throw unreadable;
    if (now > until + _leeway.inSeconds || now < from - _leeway.inSeconds) {
      throw NotAllowed(
        'The login is not valid at this time. The clock of the server says '
        '${DateTime.now().toUtc().toIso8601String()}.',
      );
    }
    final email = claims['email'];
    if (email is! String || !email.contains('@')) {
      throw const NotAllowed('The login has no email address.');
    }
    return email.trim().toLowerCase();
  }

  /// Cloudflare changes its keys now and then, so an unknown one is looked up,
  /// but not more than once a minute.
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
      final response = await (await client.getUrl(certs)).close();
      final text = await utf8.decodeStream(response);
      if (response.statusCode != 200) {
        throw HttpException('Status ${response.statusCode}', uri: certs);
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
