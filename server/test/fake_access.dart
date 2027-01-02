import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

/// Stands in for Cloudflare: a login service and the gate in front of the
/// server. Approves whoever [email] is at the moment.
class FakeAccess {
  FakeAccess._(this._http, this._private, this._public);

  final HttpServer _http;
  final RSAPrivateKey _private;
  final RSAPublicKey _public;

  static const audience = 'test-audience';

  String? email = 'vlad@example.com';

  /// Where allowed requests go.
  int origin = 0;

  /// Runs between the server's answer and passing it on, to hold that up.
  Future<void> Function(HttpRequest request)? onAnswer;

  /// Off, like an application that only knows browsers.
  bool managedOAuth = true;

  /// The redirect URIs that the owner allowed, and those of the app.
  final Set<String> allowed = {'pt.kartommy.kartommy://signin'};
  final Set<String> redirects = {};

  /// What the app last said about itself.
  Map<String, dynamic> registered = {};
  final Map<String, Map<String, String>> _codes = {};
  final Map<String, String> access = {}, refresh = {};
  int refreshes = 0;

  String get url => 'http://127.0.0.1:${_http.port}';

  static Future<FakeAccess> start() async {
    // A new key every time, so that no private key is kept in the repository.
    final dir = await Directory.systemTemp.createTemp('fake_access');
    try {
      final key = '${dir.path}/key.pem', public = '${dir.path}/public.pem';
      for (final args in [
        ['genpkey', '-algorithm', 'RSA', '-out', key],
        ['pkey', '-in', key, '-pubout', '-out', public],
      ]) {
        final r = await Process.run('openssl', args);
        if (r.exitCode != 0) throw StateError('openssl: ${r.stderr}');
      }
      final fake = FakeAccess._(
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        RSAPrivateKey(await File(key).readAsString()),
        RSAPublicKey(await File(public).readAsString()),
      );
      fake._http.listen(fake._handle);
      return fake;
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<void> stop() => _http.close(force: true);

  /// The note for the server behind the gate.
  String note({
    String? email,
    String audience = audience,
    String? issuer,
    Duration life = const Duration(minutes: 1),
    DateTime? from,
  }) => JWT(
    {
      'email': ?email,
      'aud': [audience],
      'type': 'app',
      'nbf': (from ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000,
    },
    issuer: issuer ?? url,
    header: {'kid': 'k1'},
  ).sign(_private, algorithm: JWTAlgorithm.RS256, expiresIn: life);

  /// Signs something else with the same key.
  String sign(JWT note, Duration life) =>
      note.sign(_private, algorithm: JWTAlgorithm.RS256, expiresIn: life);

  /// Signs in like the browser does and returns where it is sent afterwards.
  Future<String> approve(Uri login) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(login);
      request.followRedirects = false;
      final response = await request.close();
      final text = await utf8.decodeStream(response);
      if (response.statusCode != 302) throw StateError('Login page: $text');
      final next = response.headers.value('location')!;
      if (!next.startsWith(url)) return next;
      // The server sends the browser on.
      final hop = await client.getUrl(Uri.parse(next).replace(port: origin));
      hop.followRedirects = false;
      final sent = await hop.close();
      await sent.drain<void>();
      if (sent.statusCode != 302) throw StateError('Not sent to the app');
      return sent.headers.value('location')!;
    } finally {
      client.close();
    }
  }

  static String _random() =>
      base64UrlEncode([for (var i = 0; i < 24; i++) Random().nextInt(256)]);

  Future<void> _handle(HttpRequest q) async {
    final r = q.response;
    void json(Object value, [int status = 200]) {
      r.statusCode = status;
      r.headers.contentType = ContentType.json;
      r.write(jsonEncode(value));
    }

    Map<String, dynamic> tokens(String who) {
      final a = 'oauth:${_random()}', f = _random();
      access[a] = who;
      refresh[f] = who;
      return {
        'access_token': a,
        'refresh_token': f,
        'token_type': 'bearer',
        'expires_in': 900,
      };
    }

    switch (q.uri.path) {
      case '/cdn-cgi/access/certs':
        json({
          'keys': [
            {..._public.toJWK(keyID: 'k1'), 'kty': 'RSA'},
          ],
        });
      case '/.well-known/oauth-authorization-server' when managedOAuth:
        json({
          'issuer': url,
          'authorization_endpoint': '$url/authorize',
          'token_endpoint': '$url/token',
          'registration_endpoint': '$url/register',
          'code_challenge_methods_supported': ['S256'],
        });
      case '/register' when managedOAuth:
        final body =
            jsonDecode(await utf8.decodeStream(q)) as Map<String, dynamic>;
        registered = body;
        final wanted = (body['redirect_uris'] as List).cast<String>();
        if (!allowed.containsAll(wanted)) {
          json({'error': 'invalid_redirect_uri'}, 400);
        } else {
          redirects.addAll(wanted);
          json({'client_id': 'client-1'}, 201);
        }
      case '/authorize' when managedOAuth:
        final p = q.uri.queryParameters;
        if (p['client_id'] != 'client-1' ||
            !redirects.contains(p['redirect_uri']) ||
            p['code_challenge_method'] != 'S256' ||
            p['resource'] != url) {
          json({'error': 'invalid_request'}, 400);
        } else {
          final code = _random();
          if (email != null) _codes[code] = {...p, 'email': email!};
          r.statusCode = 302;
          r.headers.set(
            'location',
            Uri.parse(p['redirect_uri']!)
                .replace(
                  queryParameters: {
                    if (email == null)
                      'error': 'access_denied'
                    else
                      'code': code,
                    'state': p['state'],
                  },
                )
                .toString(),
          );
        }
      case '/token' when managedOAuth:
        final p = Uri.splitQueryString(await utf8.decodeStream(q));
        if (p['grant_type'] == 'refresh_token') {
          refreshes++;
          // Each refresh token works once.
          final who = refresh.remove(p['refresh_token']);
          who == null || who != email
              ? json({'error': 'invalid_grant'}, 400)
              : json(tokens(who));
        } else {
          final code = _codes.remove(p['code']);
          final challenge = base64UrlEncode(
            sha256.convert(ascii.encode(p['code_verifier'] ?? '')).bytes,
          ).replaceAll('=', '');
          code == null ||
                  code['code_challenge'] != challenge ||
                  code['redirect_uri'] != p['redirect_uri']
              ? json({'error': 'invalid_grant'}, 400)
              : json(tokens(code['email']!));
        }
      default:
        final auth = q.headers.value('authorization') ?? '';
        final who = access[auth.replaceFirst('Bearer ', '')];
        if (who != null) {
          await _forward(q, who);
        } else if (managedOAuth) {
          r.headers.set(
            'www-authenticate',
            'Bearer resource_metadata='
                '"$url/.well-known/oauth-protected-resource"',
          );
          json({'error': 'invalid_token'}, 401);
        } else {
          r.statusCode = 302;
          r.headers.set('location', '$url/cdn-cgi/access/login');
        }
    }
    await r.close();
  }

  Future<void> _forward(HttpRequest q, String who) async {
    final client = HttpClient();
    try {
      final out = await client.openUrl(
        q.method,
        q.uri.replace(scheme: 'http', host: '127.0.0.1', port: origin),
      );
      out.headers.set('cf-access-jwt-assertion', note(email: who));
      out.contentLength = q.contentLength;
      await out.addStream(q);
      final back = await out.close();
      await onAnswer?.call(q);
      q.response.statusCode = back.statusCode;
      q.response.headers.contentType = back.headers.contentType;
      await q.response.addStream(back);
    } on IOException {
      q.response.statusCode = 502;
    } on OSError {
      // Dart sometimes passes on a reset connection without wrapping it.
      q.response.statusCode = 502;
    } finally {
      client.close();
    }
  }
}
