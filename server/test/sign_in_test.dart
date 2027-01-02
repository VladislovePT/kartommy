import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/server.dart';
import 'package:kartommy_server/sign_in.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'fake_access.dart';
import 'fake_service.dart';

const verifier = 'a-secret-that-only-the-phone-has-0123456789';
final challenge = base64Url
    .encode(sha256.convert(utf8.encode(verifier)).bytes)
    .replaceAll('=', '');

void main() {
  late FakeAccess access;
  late FakeService google, microsoft;
  late Directory dir;
  late HttpServer http;
  final client = HttpClient();
  var open = false, alsoAccess = false;

  setUpAll(() async {
    access = await FakeAccess.start();
    google = FakeService(access, 'google');
    microsoft = FakeService(access, 'microsoft');
  });
  tearDownAll(() async {
    client.close(force: true);
    await access.stop();
  });

  Future<void> start() async => http = await KartommyServer(
    alsoAccess
        ? AccessGuard(team: access.url, audience: FakeAccess.audience)
        : null,
    dir,
    admins: const {'boss@example.com'},
    signIn: SignInSettings(
      site: Uri.parse('https://kart.example.com'),
      google: google.service,
      microsoft: microsoft.service,
      open: open,
    ),
  ).start(InternetAddress.loopbackIPv4, 0);

  Future<void> restart() async {
    await http.close(force: true);
    await start();
  }

  setUp(() async {
    open = alsoAccess = false;
    dir = await Directory.systemTemp.createTemp('kartommy_sign_in');
    // Vlad was here before, through Cloudflare Access.
    await Directory('${dir.path}/vlad@example.com').create();
    await start();
  });
  tearDown(() async {
    await http.close(force: true);
    // The server may still be looking through the folders after its start.
    for (var tries = 0; ; tries++) {
      try {
        await dir.delete(recursive: true);
        return;
      } on FileSystemException {
        if (tries == 50) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  });

  Future<(int, dynamic)> call(
    String method,
    String path, {
    String? key,
    String? note,
    Object? json,
    Map<String, String>? form,
  }) async {
    final q = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${http.port}$path'),
    );
    if (key != null) q.headers.set('authorization', 'Bearer $key');
    if (note != null) q.headers.set(AccessGuard.header, note);
    if (json != null) q.write(jsonEncode(json));
    if (form != null) q.write(Uri(queryParameters: form).query);
    final r = await q.close();
    return (r.statusCode, jsonDecode(await utf8.decodeStream(r)));
  }

  String authorize([Map<String, String> change = const {}]) => Uri(
    path: '/oauth/authorize',
    queryParameters: {
      'response_type': 'code',
      'client_id': 'kartommy-app',
      'redirect_uri': SignIn.app,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': 'mark',
      ...change,
    },
  ).toString();

  Future<(Browser, Page)> begin() async {
    final browser = Browser(http.port);
    addTearDown(browser.close);
    final page = await browser.get(authorize());
    expect(page.status, 200);
    return (browser, page);
  }

  Map<String, String> exchange(Page done, [String secret = verifier]) => {
    'grant_type': 'authorization_code',
    'code': done.app.queryParameters['code']!,
    'redirect_uri': SignIn.app,
    'client_id': 'kartommy-app',
    'code_verifier': secret,
  };

  /// What the app does with the last page. Returns the key of the phone.
  Future<String> finish(Page done) async {
    expect(done.text, contains('You are signed in'));
    expect(done.app.queryParameters['state'], 'mark');
    final (status, answer) = await call(
      'POST',
      '/oauth/token',
      form: exchange(done),
    );
    expect(status, 200);
    return answer['access_token'] as String;
  }

  /// Goes to a service and comes back with the note that [sign] makes.
  Future<Page> via(
    FakeService service,
    Browser browser,
    Page page,
    String Function(String nonce) sign,
  ) async {
    final sent = await browser.get('/oauth/${service.name}?t=${page.token}');
    expect(sent.status, 303);
    final p = Uri.parse(sent.location!).queryParameters;
    expect(p['redirect_uri'], 'https://kart.example.com/oauth/${service.name}');
    expect(p['response_type'], 'id_token');
    expect(p['response_mode'], 'form_post');
    return browser.post('/oauth/${service.name}', {
      'id_token': sign(p['nonce']!),
      'state': p['state']!,
    });
  }

  Future<String> vlad() async {
    final (browser, page) = await begin();
    return finish(await via(google, browser, page, google.note));
  }

  Future<String> codeOf(String key) async =>
      (await call('GET', '/api/people', key: key)).$2['code'] as String;

  test('tells the app where to sign in, and refuses other apps', () async {
    final (_, about) = await call(
      'GET',
      '/.well-known/oauth-authorization-server',
    );
    expect(
      about['authorization_endpoint'],
      'https://kart.example.com/oauth/authorize',
    );
    Future<int> register(String uri) async => (await call(
      'POST',
      '/oauth/register',
      json: {
        'redirect_uris': [uri],
      },
    )).$1;
    expect(await register(SignIn.app), 201);
    expect(await register('https://kart.example.com/signin'), 201);
    expect(await register('https://evil.example/'), 400);

    final browser = Browser(http.port);
    addTearDown(browser.close);
    for (final wrong in [
      {'redirect_uri': 'https://evil.example/'},
      {'code_challenge_method': 'plain'},
      {'code_challenge': ''},
      {'client_id': 'other'},
    ]) {
      expect((await browser.get(authorize(wrong))).status, 400);
    }
    for (final key in [null, 'nonsense']) {
      expect((await call('GET', '/api/items', key: key)).$1, 401);
    }
    // Without Cloudflare Access its note is worth nothing.
    final note = access.note(email: 'vlad@example.com');
    expect((await call('GET', '/api/items', note: note)).$1, 401);
  });

  test(
    'with Google, people keep what they had, also after a restart',
    () async {
      final key = await vlad();
      expect(
        (await call('GET', '/api/me', key: key)).$2['email'],
        'vlad@example.com',
      );
      await restart();
      expect((await call('GET', '/api/items', key: key)).$1, 200);
      // The key itself is nowhere on the server.
      for (final file in dir.listSync(recursive: true).whereType<File>()) {
        expect(file.readAsStringSync(), isNot(contains(key)));
      }
      // Another address at Google is still the same person.
      final (browser, page) = await begin();
      final again = await finish(
        await via(
          google,
          browser,
          page,
          (n) => google.note(n, email: 'new@example.com'),
        ),
      );
      expect(
        (await call('GET', '/api/me', key: again)).$2['email'],
        'vlad@example.com',
      );
      // And another person with the old address is not.
      final (other, start) = await begin();
      final refused = await via(
        google,
        other,
        start,
        (n) => google.note(n, subject: '2'),
      );
      expect(refused.status, 403);

      await call('POST', '/oauth/revoke', form: {'token': key});
      expect((await call('GET', '/api/items', key: key)).$1, 401);
      expect((await call('GET', '/api/items', key: again)).$1, 200);
    },
  );

  test('deleting the folder of somebody keeps their phone out', () async {
    final key = await vlad();
    await http.close(force: true);
    await Directory('${dir.path}/vlad@example.com').delete(recursive: true);
    await start();
    expect((await call('GET', '/api/items', key: key)).$1, 401);
  });

  test('refuses notes that are not for this login', () async {
    final bad = <String, String Function(String)>{
      'an earlier login': (n) => google.note('other'),
      'another application': (n) => google.note(n, audience: 'x'),
      'another service': (n) => google.note(n, issuer: 'https://x.example'),
      'too old': (n) => google.note(n, life: const Duration(minutes: -5)),
      'nobody': (n) => google.note(n, subject: null),
      'not checked': (n) => google.note(n, verified: false),
      'never checked': (n) => google.note(n, verified: null),
      'a path': (n) => google.note(n, email: '../vlad@example.com'),
      'a folder of ours': (n) => google.note(n, email: 'vlad@microsoft'),
      'nonsense': (n) => 'a.b.c',
      'own signature': (n) => JWT(
        {
          'sub': '1',
          'email': 'vlad@example.com',
          'email_verified': true,
          'nonce': n,
          'aud': google.service.clientId,
        },
        issuer: 'https://google.example',
        header: {'kid': 'k1'},
      ).sign(SecretKey('guess')),
    };
    for (final MapEntry(:key, :value) in bad.entries) {
      final (browser, page) = await begin();
      final answer = await via(google, browser, page, value);
      expect(answer.status, 403, reason: key);
    }
    // Another browser cannot finish it either.
    final (_, page) = await begin();
    final (thief, _) = await begin();
    final sent = await thief.get('/oauth/google?t=${page.token}');
    expect(sent.status, 400);
    // Nor can one without the cookie.
    final (browser, mine) = await begin();
    browser.cookies.clear();
    expect((await browser.get('/oauth/google?t=${mine.token}')).status, 400);
  });

  test('what the app gets works once, and only for that phone', () async {
    Future<Page> done() async {
      final (browser, page) = await begin();
      return via(google, browser, page, google.note);
    }

    final a = await done();
    final wrong = exchange(a, 'something else');
    expect((await call('POST', '/oauth/token', form: wrong)).$1, 400);
    // Whoever tried does not get a second chance.
    final right = exchange(a);
    expect((await call('POST', '/oauth/token', form: right)).$1, 400);
    final b = exchange(await done());
    expect((await call('POST', '/oauth/token', form: b)).$1, 200);
    expect((await call('POST', '/oauth/token', form: b)).$1, 400);
  });

  test('somebody new needs the code of a friend', () async {
    final key = await vlad();
    final (browser, page) = await begin();
    final asked = await via(
      google,
      browser,
      page,
      (n) => google.note(
        n,
        subject: '3',
        email: 'ana@example.com',
        person: 'Ana B',
      ),
    );
    expect(asked.text, contains('code of a friend'));
    expect(Directory('${dir.path}/ana@example.com').existsSync(), isFalse);
    final wrong = await browser.post('/oauth/code', {
      't': page.token,
      'code': 'AAAAAAAA',
    });
    expect(wrong.text, contains('Nobody here has this code'));
    final code = await codeOf(key);
    final ana = await finish(
      await browser.post('/oauth/code', {
        't': page.token,
        'code': ' ${code.substring(0, 4).toLowerCase()} ${code.substring(4)}',
      }),
    );
    // Vlad sees who came.
    final people = (await call('GET', '/api/people', key: key)).$2;
    expect(people['received'].single['name'], 'Ana');
    expect((await call('GET', '/api/people', key: ana)).$2['people'], isEmpty);
  });

  test('tracks need no account, everything else does', () async {
    final (status, list) = await call('GET', '/api/tracks');
    expect(status, 200);
    expect(list['tracks'], isNotEmpty);
    expect((await call('GET', '/api/tracks/nowhere')).$1, 404);
    for (final (method, path) in [
      ('DELETE', '/api/tracks/batalha'),
      ('POST', '/api/tracks/batalha/back'),
      ('GET', '/api/submissions'),
      ('GET', '/api/people'),
      ('GET', '/api/laps/batalha'),
    ]) {
      expect((await call(method, path)).$1, 401, reason: path);
    }
  });

  test('every page to sign in says whose server it is', () async {
    final (browser, page) = await begin();
    final again = await browser.get('/oauth/start?t=${page.token}');
    for (final text in [page.text, again.text]) {
      expect(text, contains('KarTommy server kart.example.com'));
      expect(text, contains('host your own'));
    }
  });

  test('admins need no code, and nobody does when it is open', () async {
    final (browser, page) = await begin();
    await finish(
      await via(
        google,
        browser,
        page,
        (n) => google.note(n, subject: '4', email: 'boss@example.com'),
      ),
    );
    await http.close(force: true);
    open = true;
    await start();
    final (other, begun) = await begin();
    await finish(
      await via(
        google,
        other,
        begun,
        (n) => google.note(n, subject: '5', email: 'bea@example.com'),
      ),
    );
  });

  test('Microsoft never opens the account of somebody else', () async {
    final code = await codeOf(await vlad());
    final (browser, page) = await begin();
    // The same address as Vlad's, which Microsoft does not vouch for.
    final asked = await via(
      microsoft,
      browser,
      page,
      (n) => microsoft.note(n, verified: null),
    );
    final key = await finish(
      await browser.post('/oauth/code', {'t': asked.token, 'code': code}),
    );
    final me = (await call('GET', '/api/me', key: key)).$2;
    expect(me['email'], 'vlad@example.com (Microsoft)');
    expect((await call('GET', '/api/people', key: key)).$2['name'], 'Vlad');
    // The second time it is known.
    final (again, start) = await begin();
    await finish(
      await via(
        microsoft,
        again,
        start,
        (n) => microsoft.note(n, verified: null),
      ),
    );
  });

  test('nobody can keep guessing codes', () async {
    final code = await codeOf(await vlad());
    final (browser, page) = await begin();
    await via(
      google,
      browser,
      page,
      (n) => google.note(n, subject: '6', email: 'eve@example.com'),
    );
    Future<Page> enter(String code) =>
        browser.post('/oauth/code', {'t': page.token, 'code': code});
    for (var i = 0; i < 30; i++) {
      expect((await enter('WRONG$i')).status, 200);
    }
    expect((await enter(code)).status, 429);
  });

  test('there is no way in with a password', () async {
    final (browser, page) = await begin();
    expect(page.text, isNot(contains('assword')));
    for (final path in ['password', 'new', 'change']) {
      final answer = await browser.post('/oauth/$path', {'t': page.token});
      expect(answer.status, 404, reason: path);
    }
  });

  test('the pages are closed to scripts and other sites', () async {
    final (browser, page) = await begin();
    final policy = page.headers.value('content-security-policy')!;
    expect(policy, contains("default-src 'none'"));
    expect(policy, contains("frame-ancestors 'none'"));
    expect(
      page.headers.value('set-cookie'),
      allOf(contains('HttpOnly'), contains('Secure')),
    );
    expect((await browser.get('/oauth/other')).status, 404);
  });

  test('during the move both logins lead to the same person', () async {
    await http.close(force: true);
    alsoAccess = true;
    await start();
    final key = await vlad();
    await call('PUT', '/api/items/track/home', key: key, json: {'name': 'H'});
    final note = access.note(email: 'vlad@example.com');
    expect((await call('GET', '/api/items/track/home', note: note)).$2, {
      'name': 'H',
    });
    final bad = access.note(email: 'vlad@example.com', audience: 'x');
    expect((await call('GET', '/api/items', note: bad, key: key)).$1, 403);
  });
}
