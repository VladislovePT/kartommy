import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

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

  /// The email address of the person signed in, or null.
  Future<String?> email(String? token) async {
    if (token == null) return null;
    try {
      final head = JWT.decode(token).header;
      // Only the kind of signature that Cloudflare uses. The note must not be
      // able to pick its own.
      if (head?['alg'] != 'RS256') return null;
      final kid = head?['kid'];
      if (!_keys.containsKey(kid)) await _load();
      final key = _keys[kid];
      if (key == null) return null;
      final jwt = JWT.verify(token, key, issuer: team);
      final claims = jwt.payload as Map;
      final aud = claims['aud'];
      if (aud is List ? !aud.contains(audience) : aud != audience) return null;
      if (claims['exp'] is! num) return null;
      final email = claims['email'];
      return email is String && email.contains('@')
          ? email.trim().toLowerCase()
          : null;
    } on JWTException {
      return null;
    } on FormatException {
      return null;
    }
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
