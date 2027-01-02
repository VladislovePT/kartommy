import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Something the user can be told as it is.
class SyncProblem implements Exception {
  const SyncProblem(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The server is down or has too much to do. The phone itself is online, or
/// nobody would have answered.
class ServerDown extends SyncProblem {
  const ServerDown(super.message);
}

/// The login was withdrawn or has run out.
class SignInNeeded extends SyncProblem {
  const SignInNeeded() : super('Sign in again to continue syncing.');
}

/// Opens [url] in the browser and returns the address it is sent to at the end.
typedef OpenBrowser = Future<String> Function(Uri url);

/// A login at a server, which does it itself or leaves it to Cloudflare Access
/// in front of it. To the app both are the same: it registers itself and the
/// browser does the login (OAuth 2.1 with PKCE), so there is no secret in the app
/// and it never sees a password or the Google account.
class AccessLogin {
  AccessLogin._({
    required this.server,
    required this.clientId,
    required this.tokenEndpoint,
    required this._access,
    required this._refresh,
    required this._expires,
    this.email = '',
  });

  final Uri server;
  final String clientId;
  final Uri tokenEndpoint;
  String email;

  String _access;
  String? _refresh;
  DateTime _expires;
  Future<void>? _refreshing;

  /// Called with new tokens, which have to be kept: the old ones stop working.
  Future<void> Function(AccessLogin)? onChanged;

  static const scheme = 'pt.kartommy.kartommy';
  static const redirect = '$scheme://signin';

  /// For servers behind Cloudflare Access: the name on Cloudflare's page "Authorize Client", the only text there that
  /// an app can choose.
  static const name = 'KarTommy, kart lap timer';

  /// Told to Cloudflare as well, which does not show them (December 2026).
  /// Installed apps keep using this address, so the picture has to stay where it
  /// is on `main`.
  static const page = 'https://github.com/VladislovePT/kartommy';
  static const logo =
      'https://raw.githubusercontent.com/VladislovePT/kartommy/main/'
      'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png';

  Map<String, dynamic> toJson() => {
    'server': '$server',
    'clientId': clientId,
    'tokenEndpoint': '$tokenEndpoint',
    'access': _access,
    'refresh': _refresh,
    'expires': _expires.toUtc().toIso8601String(),
    'email': email,
  };

  factory AccessLogin.fromJson(Map<String, dynamic> j) => AccessLogin._(
    server: Uri.parse(j['server'] as String),
    clientId: j['clientId'] as String,
    tokenEndpoint: Uri.parse(j['tokenEndpoint'] as String),
    access: j['access'] as String,
    refresh: j['refresh'] as String?,
    expires: DateTime.parse(j['expires'] as String),
    email: j['email'] as String,
  );

  /// Turns what the user typed into an address, or null.
  static Uri? parseServer(String text) {
    var t = text.trim();
    if (t.isEmpty) return null;
    if (!t.contains('://')) t = 'https://$t';
    final uri = Uri.tryParse(t);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    if (!_secure(uri)) return null;
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
    );
  }

  /// Tokens only travel encrypted. This phone itself is fine, for the tests.
  static bool _secure(Uri uri) =>
      uri.scheme == 'https' ||
      (uri.scheme == 'http' &&
          (InternetAddress.tryParse(uri.host)?.isLoopback ?? false));

  static Future<AccessLogin> signIn(
    Uri server,
    HttpClient client,
    OpenBrowser browser,
  ) async {
    final about = await _discover(server, client);
    Uri endpoint(String name) {
      final uri = Uri.tryParse(about[name] as String? ?? '');
      if (uri == null || !_secure(uri)) {
        throw SyncProblem('The login service does not offer "$name".');
      }
      return uri;
    }

    final tokenEndpoint = endpoint('token_endpoint');
    // Cloudflare's page shows the site that the browser goes to afterwards, and
    // "null" for an app. So go by way of the server, which sends it on to the
    // app, where the owner allowed that address in Cloudflare.
    var back = '${server.resolve('/signin')}';
    Future<(int, Map<String, dynamic>)> register() => _send(
      client,
      endpoint('registration_endpoint'),
      json: {
        'client_name': name,
        'client_uri': page,
        'logo_uri': logo,
        'redirect_uris': [back],
        'grant_types': ['authorization_code', 'refresh_token'],
        'response_types': ['code'],
        'token_endpoint_auth_method': 'none',
      },
    );
    var (status, registered) = await register();
    if (status == 400) {
      back = redirect;
      (status, registered) = await register();
    }
    final clientId = registered['client_id'];
    if (status >= 300 || clientId is! String) {
      throw SyncProblem(
        'The server did not accept the app${_reason(registered)}. If it is '
        'behind Cloudflare Access, check that $redirect is in the allowed '
        'redirect URIs there.',
      );
    }

    final verifier = _random(), state = _random();
    final authorize = endpoint('authorization_endpoint');
    final answer = Uri.parse(
      await browser(
        authorize.replace(
          queryParameters: {
            ...authorize.queryParameters,
            'response_type': 'code',
            'client_id': clientId,
            'redirect_uri': back,
            'code_challenge': _base64(
              sha256.convert(ascii.encode(verifier)).bytes,
            ),
            'code_challenge_method': 'S256',
            'state': state,
            'resource': '$server',
          },
        ),
      ),
    ).queryParameters;
    // Another app could send something here. Only the answer to this very
    // question counts.
    if (answer['state'] != state) {
      throw const SyncProblem('The sign-in was interrupted. Try again.');
    }
    final code = answer['code'];
    if (code == null) {
      throw SyncProblem('Sign-in refused${_reason(answer)}.');
    }
    final (tokenStatus, tokens) = await _send(
      client,
      tokenEndpoint,
      form: {
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': back,
        'client_id': clientId,
        'code_verifier': verifier,
        'resource': '$server',
      },
    );
    if (tokenStatus != 200 || tokens['access_token'] is! String) {
      throw SyncProblem('Sign-in failed${_reason(tokens)}.');
    }
    return AccessLogin._(
      server: server,
      clientId: clientId,
      tokenEndpoint: tokenEndpoint,
      access: tokens['access_token'] as String,
      refresh: tokens['refresh_token'] as String?,
      expires: _expiry(tokens),
    );
  }

  /// A token that still works for a while.
  Future<String> token(HttpClient client, {bool renew = false}) async {
    if (renew ||
        DateTime.now().isAfter(_expires.subtract(const Duration(minutes: 1)))) {
      // A refresh token may work only once, so never two at the same time.
      await (_refreshing ??= _renew(client)
          .whenComplete(() => _refreshing = null));
    }
    return _access;
  }

  Future<void> _renew(HttpClient client) async {
    final refresh = _refresh;
    if (refresh == null) throw const SignInNeeded();
    final (status, tokens) = await _send(
      client,
      tokenEndpoint,
      form: {
        'grant_type': 'refresh_token',
        'refresh_token': refresh,
        'client_id': clientId,
        'resource': '$server',
      },
    );
    // Also when the login service is not there any more, as after the move of a
    // server from Cloudflare Access to a login of its own.
    if (status < 500 && status != 429 && tokens['access_token'] is! String) {
      throw const SignInNeeded();
    }
    if (status != 200 || tokens['access_token'] is! String) {
      throw SyncProblem('The login service answered with error $status.');
    }
    _access = tokens['access_token'] as String;
    _refresh = tokens['refresh_token'] as String? ?? refresh;
    _expires = _expiry(tokens);
    await onChanged?.call(this);
  }

  /// Tells the server to forget this phone. Cloudflare Access has no such thing.
  Future<void> revoke(HttpClient client) =>
      _send(client, server.resolve('/oauth/revoke'), form: {'token': _access});

  static DateTime _expiry(Map<String, dynamic> tokens) => DateTime.now().add(
    Duration(seconds: (tokens['expires_in'] as num?)?.toInt() ?? 300),
  );

  /// Finds the addresses to log in with.
  static Future<Map<String, dynamic>> _discover(
    Uri server,
    HttpClient client,
  ) async {
    final (status, about) = await _send(
      client,
      server.resolve('/.well-known/oauth-authorization-server'),
    );
    if (status == 200 && about['authorization_endpoint'] != null) return about;
    throw const SyncProblem(
      'This server does not offer a login for apps. Check the address. If it is '
      'behind Cloudflare Access, turn on Managed OAuth there.',
    );
  }

  static Future<(int, Map<String, dynamic>)> _send(
    HttpClient client,
    Uri uri, {
    Object? json,
    Map<String, String>? form,
  }) async {
    final post = json != null || form != null;
    final request = await client.openUrl(post ? 'POST' : 'GET', uri);
    request
      ..followRedirects = false
      ..headers.set('accept', 'application/json');
    if (json != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(json));
    } else if (form != null) {
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(Uri(queryParameters: form).query);
    }
    final response = await request.close().timeout(const Duration(seconds: 30));
    final text = await utf8
        .decodeStream(response)
        .timeout(const Duration(seconds: 30));
    try {
      return (response.statusCode, jsonDecode(text) as Map<String, dynamic>);
    } catch (_) {
      return (response.statusCode, <String, dynamic>{});
    }
  }

  static String _reason(Map<String, dynamic> answer) {
    final why = answer['error_description'] ?? answer['error'];
    return why is String && why.isNotEmpty ? ' ($why)' : '';
  }

  static String _random() {
    final random = Random.secure();
    return _base64([for (var i = 0; i < 32; i++) random.nextInt(256)]);
  }

  static String _base64(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');
}
