import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

import 'accounts.dart';
import 'keys.dart';
import 'pages.dart';

/// Google or Microsoft: a service that knows who someone is.
class LoginService {
  LoginService({
    required this.name,
    required this.clientId,
    required this.page,
    required this.issuers,
    required Uri keys,
  }) : keys = PublicKeys(keys);

  LoginService.google(String clientId)
    : this(
        name: 'Google',
        clientId: clientId,
        page: Uri.parse('https://accounts.google.com/o/oauth2/v2/auth'),
        issuers: const {'https://accounts.google.com', 'accounts.google.com'},
        keys: Uri.parse('https://www.googleapis.com/oauth2/v3/certs'),
      );

  /// Only personal accounts. In those of a company, its administrator can fill
  /// in any email address.
  LoginService.microsoft(String clientId)
    : this(
        name: 'Microsoft',
        clientId: clientId,
        page: Uri.parse(
          'https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize',
        ),
        issuers: const {
          'https://login.microsoftonline.com/'
              '9188040d-6c67-4c5b-b112-36a304b66dad/v2.0',
        },
        keys: Uri.parse(
          'https://login.microsoftonline.com/consumers/discovery/v2.0/keys',
        ),
      );

  final String name;

  /// What the service calls this server. Not a secret.
  final String clientId;

  /// Where people sign in.
  final Uri page;
  final Set<String> issuers;
  final PublicKeys keys;

  /// What the service says about a person, in a note that was made for [nonce].
  Future<Map<dynamic, dynamic>> read(String token, String nonce) async {
    await keys.check(token, service: name);
    final claims = JWT.decode(token).payload as Map;
    if (!issuers.contains(claims['iss']) ||
        claims['aud'] != clientId ||
        claims['nonce'] != nonce ||
        claims['sub'] is! String ||
        !inTime(claims)) {
      throw NotAllowed('The answer from $name does not belong to this login.');
    }
    return claims;
  }
}

/// How people sign in at this server without Cloudflare Access.
class SignInSettings {
  const SignInSettings({
    required this.site,
    this.google,
    this.microsoft,
    this.passwords = false,
    this.open = true,
  });

  /// The address of this server, such as https://kart.example.com
  final Uri site;
  final LoginService? google, microsoft;

  /// Whether people can also have a username and password here.
  final bool passwords;

  /// Whether anyone can make an account. Otherwise it takes a friend's code.
  final bool open;
}

/// Someone whom a service knows, but who has no account here.
class _Newcomer {
  const _Newcomer(this.who, this.name, this.create);

  final String who;
  final String? name;
  final Future<void> Function() create;
}

/// A login that is under way in a browser.
class _Visit {
  _Visit(this.challenge, this.state, this.redirect);

  /// What the app has to prove later, its own mark, and the address it asked to
  /// be sent to.
  final String challenge, state, redirect;
  final started = DateTime.now();

  /// In a cookie, so that only the browser that began can go on.
  final cookie = randomText();

  /// In every form, and sent along to the services.
  final token = randomText();

  /// In the answer of a service, so that an old one is of no use.
  final nonce = randomText();
  _Newcomer? newcomer;
}

class _Ticket {
  _Ticket(this.who, this.challenge, this.redirect);

  final String who, challenge, redirect;
  final made = DateTime.now();
}

class _Wrong implements Exception {
  const _Wrong(this.status, this.message);

  final int status;
  final String message;
}

/// The login of this server itself. For the app it is the same as that of
/// Cloudflare Access (OAuth 2.1 with PKCE), so phones with an older app can use
/// it too. Google and Microsoft send a signed note by way of the browser, for
/// which the server needs no secret of its own.
class SignIn {
  SignIn(
    this.settings,
    this.accounts, {
    required this.admins,
    required this.personByCode,
    required this.welcome,
  });

  final SignInSettings settings;
  final Accounts accounts;

  /// They need no friend's code.
  final Set<String> admins;

  /// Whose friend code it is.
  final Future<String?> Function(String code) personByCode;

  /// Called for somebody new, with the name to begin with, who let them in, and
  /// whether everyone may open their profile.
  final Future<void> Function(
    String who,
    String? name,
    String? friend, {
    required bool public,
  })
  welcome;

  static const clientId = 'kartommy-app';

  /// Opens the app on the phone.
  static const app = 'pt.kartommy.kartommy://signin';
  static const _cookie = 'kartommy_signin';
  static const _patience = Duration(minutes: 30);
  static const _most = 5000;
  static const _maxForm = 64 * 1024;

  final _visits = <String, _Visit>{};
  final _tickets = <String, _Ticket>{};
  final _begun = Attempts(100);
  final _failed = Attempts(30);
  final _failedFor = Attempts(10);
  final _made = Attempts(10, within: const Duration(hours: 1));

  String get _site => '${settings.site}'.replaceFirst(RegExp(r'/+$'), '');

  String get _server => settings.site.host;

  /// Answers what has to do with signing in. Returns false for the rest.
  Future<bool> handle(HttpRequest q) async {
    final path = q.uri.path;
    if (path != '/.well-known/oauth-authorization-server' &&
        !path.startsWith('/oauth/')) {
      return false;
    }
    try {
      await _route(q, path);
    } on _Wrong catch (e) {
      _page(q, e.status, messagePage(e.message));
    } on NotAllowed catch (e) {
      stderr.writeln('Refused: ${e.reason}');
      _page(q, 403, messagePage(e.reason));
    } on TooBusy {
      _page(q, 503, messagePage('The server is busy. Try again in a minute.'));
    }
    return true;
  }

  Future<void> _route(HttpRequest q, String path) async {
    switch ((q.method, path)) {
      case ('GET', '/.well-known/oauth-authorization-server'):
        _json(q, 200, {
          'issuer': _site,
          'authorization_endpoint': '$_site/oauth/authorize',
          'token_endpoint': '$_site/oauth/token',
          'registration_endpoint': '$_site/oauth/register',
          'revocation_endpoint': '$_site/oauth/revoke',
          'response_types_supported': ['code'],
          'grant_types_supported': ['authorization_code'],
          'token_endpoint_auth_methods_supported': ['none'],
          'code_challenge_methods_supported': ['S256'],
        });
      case ('POST', '/oauth/register'):
        await _register(q);
      case ('POST', '/oauth/token'):
        await _token(q);
      case ('POST', '/oauth/revoke'):
        if ((await _form(q))['token'] case final key?) {
          await accounts.removePhone(key);
        }
        _json(q, 200, const {});
      case ('GET', '/oauth/logo'):
        sendLogo(q.response);
      case ('GET', '/oauth/authorize'):
        _begin(q);
      case ('GET', '/oauth/start'):
        _page(q, 200, _choose(_visit(q, q.uri.queryParameters['t'])));
      case ('GET', '/oauth/google') when settings.google != null:
        _leave(q, settings.google!, 'google');
      case ('GET', '/oauth/microsoft') when settings.microsoft != null:
        _leave(q, settings.microsoft!, 'microsoft');
      case ('POST', '/oauth/google') when settings.google != null:
        await _return(q, settings.google!);
      case ('POST', '/oauth/microsoft') when settings.microsoft != null:
        await _return(q, settings.microsoft!);
      case ('POST', '/oauth/join'):
        await _newcomer(q);
      case ('POST', '/oauth/password') when settings.passwords:
        await _password(q);
      case ('GET', '/oauth/new') when settings.passwords:
        final visit = _visit(q, q.uri.queryParameters['t']);
        _page(
          q,
          200,
          newAccountPage(
            visit.token,
            server: _server,
            asksCode: !settings.open,
          ),
        );
      case ('POST', '/oauth/new') when settings.passwords:
        await _newAccount(q);
      case ('GET', '/oauth/change') when settings.passwords:
        final visit = _visit(q, q.uri.queryParameters['t']);
        _page(q, 200, changePasswordPage(visit.token));
      case ('POST', '/oauth/change') when settings.passwords:
        await _changePassword(q);
      default:
        throw const _Wrong(404, 'There is nothing here.');
    }
  }

  // What the app asks.

  bool _knownRedirect(Object? uri) => uri == app || uri == '$_site/signin';

  Future<void> _register(HttpRequest q) async {
    Object? body;
    try {
      body = jsonDecode(await _text(q));
    } on FormatException {
      body = null;
    }
    final uris = body is Map ? body['redirect_uris'] : null;
    if (uris is! List || uris.isEmpty || !uris.every(_knownRedirect)) {
      return _json(q, 400, {'error': 'invalid_redirect_uri'});
    }
    // There is one app, so nothing has to be kept.
    _json(q, 201, {
      'client_id': clientId,
      'redirect_uris': uris,
      'grant_types': ['authorization_code'],
      'response_types': ['code'],
      'token_endpoint_auth_method': 'none',
    });
  }

  void _begin(HttpRequest q) {
    final p = q.uri.queryParameters;
    final challenge = p['code_challenge'] ?? '', state = p['state'] ?? '';
    if (p['response_type'] != 'code' ||
        p['client_id'] != clientId ||
        !_knownRedirect(p['redirect_uri']) ||
        p['code_challenge_method'] != 'S256' ||
        challenge.length != 43 ||
        state.isEmpty ||
        state.length > 200) {
      throw const _Wrong(400, 'Open this page with "Sign in" in the app.');
    }
    final from = _address(q);
    if (_begun.tooMany(from)) throw _tooOften;
    _begun.add(from);
    _tidy();
    final visit = _Visit(challenge, state, p['redirect_uri']!);
    _visits[visit.cookie] = visit;
    q.response.headers.add(
      'set-cookie',
      // "None", because the services send the browser back with a form.
      '$_cookie=${visit.cookie}; Path=/oauth; HttpOnly; Secure; SameSite=None',
    );
    _page(q, 200, _choose(visit));
  }

  String _choose(_Visit visit, {String? problem, String username = ''}) =>
      signInPage(
        visit.token,
        server: _server,
        google: settings.google != null,
        microsoft: settings.microsoft != null,
        passwords: settings.passwords,
        problem: problem,
        username: username,
      );

  Future<void> _token(HttpRequest q) async {
    final form = await _form(q);
    final ticket = _tickets.remove(form['code']);
    final proof = base64Url
        .encode(sha256.convert(utf8.encode(form['code_verifier'] ?? '')).bytes)
        .replaceAll('=', '');
    if (form['grant_type'] != 'authorization_code' ||
        form['client_id'] != clientId ||
        ticket == null ||
        form['redirect_uri'] != ticket.redirect ||
        DateTime.now().difference(ticket.made) > _patience ||
        !sameText(ticket.challenge, proof)) {
      return _json(q, 400, {'error': 'invalid_grant'});
    }
    final key = await accounts.addPhone(ticket.who);
    if (key == null) return _json(q, 400, {'error': 'invalid_grant'});
    _json(q, 200, {
      'access_token': key,
      'token_type': 'bearer',
      // It works until the phone signs out, or is not used for over a year.
      'expires_in': const Duration(days: 3650).inSeconds,
    });
  }

  // Google and Microsoft.

  void _leave(HttpRequest q, LoginService service, String path) {
    final visit = _visit(q, q.uri.queryParameters['t']);
    final next = service.page.replace(
      queryParameters: {
        'client_id': service.clientId,
        'redirect_uri': '$_site/oauth/$path',
        'response_type': 'id_token',
        'response_mode': 'form_post',
        'scope': 'openid email profile',
        'nonce': visit.nonce,
        'state': visit.token,
        'prompt': 'select_account',
      },
    );
    _plain(q.response);
    q.response
      ..statusCode = HttpStatus.seeOther
      ..headers.set('location', '$next');
  }

  Future<void> _return(HttpRequest q, LoginService service) async {
    final form = await _form(q);
    final visit = _visit(q, form['state']);
    final token = form['id_token'];
    if (token == null) {
      return _page(
        q,
        200,
        _choose(visit, problem: 'The login with ${service.name} was stopped.'),
      );
    }
    final claims = await service.read(token, visit.nonce);
    final subject = claims['sub'] as String;
    final said = claims['email'];
    final email = said is String ? said.trim().toLowerCase() : '';
    // It becomes the name of a folder.
    if (!Accounts.validEmail(email)) {
      throw NotAllowed('The email address from ${service.name} is not usable.');
    }
    // Only the first name: others on the server get to see it.
    final name = claims['name'] is String
        ? (claims['name'] as String).trim().split(RegExp(r'\s+')).first
        : null;
    final _Newcomer person;
    if (service == settings.google) {
      if (claims['email_verified'] != true) {
        throw const NotAllowed('Google did not check this email address.');
      }
      final who = await accounts.google(subject, email);
      if (who == null) {
        throw const NotAllowed(
          'Another Google account used this address here before.',
        );
      }
      person = _Newcomer(who, name, () => accounts.linkGoogle(who, subject));
    } else {
      // Never the account of whoever has this address elsewhere: Microsoft does
      // not promise that it is theirs.
      final who = Accounts.microsoftFolder(subject);
      person = _Newcomer(
        who,
        name ?? email.split('@').first,
        () => accounts.addMicrosoft(who, email),
      );
    }
    if (await accounts.exists(person.who)) {
      await person.create();
      return _done(q, visit, person.who);
    }
    visit.newcomer = person;
    _page(
      q,
      200,
      welcomePage(visit.token, server: _server, asksCode: _asksCode(person)),
    );
  }

  bool _asksCode(_Newcomer person) =>
      !settings.open && !admins.contains(person.who);

  Future<void> _newcomer(HttpRequest q) async {
    final form = await _form(q);
    final visit = _visit(q, form['t']);
    final person = visit.newcomer;
    if (person == null) return _page(q, 200, _choose(visit));
    final asksCode = _asksCode(person), public = _public(form);
    void again(String problem) => _page(
      q,
      200,
      welcomePage(
        visit.token,
        server: _server,
        asksCode: asksCode,
        problem: problem,
        code: form['code'] ?? '',
        public: public,
      ),
    );

    if (public == null) return again(_noChoice);
    final friend = asksCode ? await _friend(q, form['code']) : null;
    if (asksCode && friend == null) return again(_noCode);
    // Perhaps in another window, a moment ago.
    if (!await accounts.exists(person.who)) {
      _mayJoin(q);
      await person.create();
      await welcome(person.who, person.name, friend, public: public);
    }
    _done(q, visit, person.who);
  }

  /// Who may open the profile. Null when nothing was chosen.
  static bool? _public(Map<String, String> form) => switch (form['profile']) {
    'public' => true,
    'private' => false,
    _ => null,
  };

  // Username and password.

  Future<void> _password(HttpRequest q) async {
    final form = await _form(q);
    final visit = _visit(q, form['t']);
    final username = _username(form);
    if (!await _rightPassword(q, username, form['password'])) {
      return _page(
        q,
        200,
        _choose(visit, problem: _wrongPassword, username: username),
      );
    }
    _done(q, visit, Accounts.passwordFolder(username));
  }

  Future<void> _newAccount(HttpRequest q) async {
    final form = await _form(q);
    final visit = _visit(q, form['t']);
    final username = _username(form), password = form['password'] ?? '';
    final public = _public(form);
    void again(String problem) => _page(
      q,
      200,
      newAccountPage(
        visit.token,
        server: _server,
        asksCode: !settings.open,
        problem: problem,
        username: username,
        code: form['code'] ?? '',
        public: public,
      ),
    );

    if (!Accounts.validUsername(username)) {
      return again(
        'A username has 3 to 30 letters or digits. It can also have - and _, '
        'but not at the start.',
      );
    }
    if (_weak(password, username) case final problem?) return again(problem);
    if (public == null) return again(_noChoice);
    final friend = settings.open ? null : await _friend(q, form['code']);
    if (!settings.open && friend == null) return again(_noCode);
    _mayJoin(q);
    if (!await accounts.addPassword(username, password)) {
      return again('Somebody already has this username. Choose another one.');
    }
    final who = Accounts.passwordFolder(username);
    await welcome(who, null, friend, public: public);
    _done(q, visit, who);
  }

  Future<void> _changePassword(HttpRequest q) async {
    final form = await _form(q);
    final visit = _visit(q, form['t']);
    final username = _username(form), password = form['new'] ?? '';
    void again(String problem) => _page(
      q,
      200,
      changePasswordPage(visit.token, problem: problem, username: username),
    );

    if (_weak(password, username) case final problem?) return again(problem);
    if (!await _rightPassword(q, username, form['password'])) {
      return again(_wrongPassword);
    }
    await accounts.setPassword(username, password);
    _done(q, visit, Accounts.passwordFolder(username));
  }

  static const _wrongPassword = 'The username or the password is wrong.';
  static const _noChoice = 'Choose who can open your driver profile.';
  static const _noCode =
      'Nobody here has this code. Your friend finds theirs in the app under '
      'Friends > Add a friend.';
  static const _tooOften = _Wrong(
    429,
    'Too many attempts. Wait a quarter of an hour and try again.',
  );

  static String _username(Map<String, String> form) =>
      (form['username'] ?? '').trim().toLowerCase();

  static String? _weak(String password, String username) {
    if (password.length < Password.minLength) {
      return 'A password has at least ${Password.minLength} characters.';
    }
    if (password.length > Password.maxLength) {
      return 'This password is too long.';
    }
    if (username.isNotEmpty && password.toLowerCase().contains(username) ||
        password.split('').toSet().length < 4) {
      return 'This password is too easy to guess.';
    }
    return null;
  }

  Future<bool> _rightPassword(
    HttpRequest q,
    String username,
    String? password,
  ) async {
    final from = _address(q);
    if (_failed.tooMany(from) || _failedFor.tooMany(username)) throw _tooOften;
    if (password != null &&
        password.length <= Password.maxLength &&
        await accounts.checkPassword(username, password)) {
      return true;
    }
    _failed.add(from);
    _failedFor.add(username);
    return false;
  }

  /// Whose code a newcomer typed.
  Future<String?> _friend(HttpRequest q, String? code) async {
    final from = _address(q);
    if (_failed.tooMany(from)) throw _tooOften;
    final friend = await personByCode(
      (code ?? '').replaceAll(RegExp(r'[\s-]+'), '').toUpperCase(),
    );
    if (friend == null) _failed.add(from);
    return friend;
  }

  void _mayJoin(HttpRequest q) {
    final from = _address(q);
    if (_made.tooMany(from)) throw _tooOften;
    _made.add(from);
  }

  // The browser.

  /// The login that this browser began. [token] shows that the request comes
  /// from one of our own pages.
  _Visit _visit(HttpRequest q, String? token) {
    _tidy();
    for (final c in q.cookies) {
      if (c.name != _cookie) continue;
      final visit = _visits[c.value];
      if (visit != null && token != null && sameText(visit.token, token)) {
        return visit;
      }
    }
    throw const _Wrong(
      400,
      'This login took too long or was replaced by another one. Go back to the '
      'app and press "Sign in" again.',
    );
  }

  void _tidy() {
    final now = DateTime.now();
    _visits.removeWhere((_, v) => now.difference(v.started) > _patience);
    _tickets.removeWhere((_, t) => now.difference(t.made) > _patience);
    while (_visits.length >= _most) {
      _visits.remove(_visits.keys.first);
    }
  }

  /// Sends the browser back to the app. With a button as well, because some
  /// browsers do not open an app by themselves.
  void _done(HttpRequest q, _Visit visit, String who) {
    _visits.remove(visit.cookie);
    final code = randomText();
    _tickets[code] = _Ticket(who, visit.challenge, visit.redirect);
    final back = Uri.parse(
      app,
    ).replace(queryParameters: {'code': code, 'state': visit.state});
    _page(q, 200, donePage('$back'));
  }

  /// Where a request comes from. Cloudflare says so for the tunnel.
  static String _address(HttpRequest q) {
    final said = q.headers.value('cf-connecting-ip');
    final address =
        InternetAddress.tryParse(said ?? '') ?? q.connectionInfo?.remoteAddress;
    if (address == null) return '?';
    // With IPv6 everyone has a whole range.
    return address.type == InternetAddressType.IPv6
        ? address.rawAddress.take(8).join('.')
        : address.address;
  }

  static Future<String> _text(HttpRequest q) async {
    final bytes = BytesBuilder(copy: false);
    await for (final part in q.timeout(const Duration(seconds: 15))) {
      bytes.add(part);
      if (bytes.length > _maxForm) throw const _Wrong(413, 'Too large.');
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  }

  static Future<Map<String, String>> _form(HttpRequest q) async {
    try {
      return Uri.splitQueryString(await _text(q));
    } on _Wrong {
      rethrow;
    } catch (_) {
      throw const _Wrong(400, 'This form is not readable.');
    }
  }

  static void _plain(HttpResponse r) => r.headers
    ..set('cache-control', 'no-store')
    ..set('referrer-policy', 'no-referrer')
    ..set('x-content-type-options', 'nosniff');

  static void _json(HttpRequest q, int status, Object value) {
    _plain(q.response);
    q.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(value));
  }

  static void _page(HttpRequest q, int status, String html) {
    _plain(q.response);
    q.response
      ..statusCode = status
      ..headers.contentType = ContentType.html
      // No scripts, nothing from elsewhere, and not inside another page.
      ..headers.set(
        'content-security-policy',
        "default-src 'none'; style-src 'unsafe-inline'; img-src 'self'; "
            "form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
      )
      ..write(html);
  }
}
