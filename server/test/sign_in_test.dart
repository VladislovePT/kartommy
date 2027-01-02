import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/privacy.dart';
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
  var site = 'https://kart.example.com';
  PrivacySettings? privacy;
  var blocked = const <String>{};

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
    blocked: blocked,
    signIn: SignInSettings(
      site: Uri.parse(site),
      google: google.service,
      microsoft: microsoft.service,
      open: open,
      privacy: privacy,
    ),
  ).start(InternetAddress.loopbackIPv4, 0);

  Future<void> restart() async {
    await http.close(force: true);
    await start();
  }

  setUp(() async {
    open = alsoAccess = false;
    site = 'https://kart.example.com';
    privacy = null;
    blocked = const {};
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

  /// Fills in the page for somebody new.
  Future<Page> join(
    Browser browser,
    Page page, {
    String code = '',
    String? profile = 'public',
  }) => browser.post('/oauth/join', {
    't': page.token,
    'code': code,
    'profile': ?profile,
  });

  Future<String> codeOf(String key) async =>
      (await call('GET', '/api/people', key: key)).$2['code'] as String;

  String noteFor(String nonce, String name) => google.note(
    nonce,
    subject: 'of $name',
    email: '$name@example.com',
    person: name,
  );

  /// Somebody new with Google, up to the page after the one for newcomers.
  Future<Page> create(
    String name,
    String code, {
    String? profile = 'public',
  }) async {
    final (browser, page) = await begin();
    final asked = await via(google, browser, page, (n) => noteFor(n, name));
    return join(browser, asked, code: code, profile: profile);
  }

  /// The same person again.
  Future<Page> enter(String name) async {
    final (browser, page) = await begin();
    return via(google, browser, page, (n) => noteFor(n, name));
  }

  test('who is blocked can delete the account, and not come back', () async {
    open = true;
    await restart();
    final (browser, page) = await begin();
    String note(String nonce) => microsoft.note(nonce, email: 'x@example.com');
    final key = await finish(
      await join(browser, await via(microsoft, browser, page, note)),
    );
    expect((await call('GET', '/api/me', key: key)).$1, 200);

    // By the address, although the folder has another name.
    blocked = const {'x@example.com', 'dora@example.com'};
    await restart();
    expect((await call('GET', '/api/items', key: key)).$1, 403);
    expect((await call('DELETE', '/api/me', key: key)).$1, 200);
    final (again, first) = await begin();
    final refused = await via(microsoft, again, first, note);
    expect(refused.status, 403);
    expect(refused.text, contains('blocked'));
    expect((await enter('dora')).status, 403);
  });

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
    final wrong = await join(browser, page, code: 'AAAAAAAA');
    expect(wrong.text, contains('Nobody here has this code'));
    final code = await codeOf(key);
    final ana = await finish(
      await join(
        browser,
        page,
        code: ' ${code.substring(0, 4).toLowerCase()} ${code.substring(4)}',
      ),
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
    final boss = await via(
      google,
      browser,
      page,
      (n) => google.note(n, subject: '4', email: 'boss@example.com'),
    );
    expect(boss.text, isNot(contains('code of a friend')));
    await finish(await join(browser, boss));
    await http.close(force: true);
    open = true;
    await start();
    final (other, begun) = await begin();
    final bea = await via(
      google,
      other,
      begun,
      (n) => google.note(n, subject: '5', email: 'bea@example.com'),
    );
    await finish(await join(other, bea));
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
    final key = await finish(await join(browser, asked, code: code));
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
    Future<Page> enter(String code) => join(browser, page, code: code);
    for (var i = 0; i < 30; i++) {
      expect((await enter('WRONG$i')).status, 200);
    }
    expect((await enter(code)).status, 429);
  });

  test('somebody new chooses who can open the profile', () async {
    final key = await vlad();
    final code = await codeOf(key);
    final none = await create('dora', code, profile: null);
    expect(none.text, allOf(contains('Choose who can open'), contains(code)));
    expect(none.text, isNot(contains(' checked')));
    expect(Directory('${dir.path}/dora@example.com').existsSync(), isFalse);

    Future<bool> public(String key) async =>
        (await call('GET', '/api/people', key: key)).$2['profile']['public']
            as bool;
    final dora = await finish(await create('dora', code, profile: 'private'));
    expect(await public(dora), isFalse);
    expect(await public(await finish(await create('carl', code))), isTrue);
    final id = (await call('GET', '/api/people', key: dora)).$2['id'];
    expect((await call('GET', '/api/people/$id', key: key)).$1, 404);

    // The choice and the name both stay.
    await restart();
    expect(await public(dora), isFalse);
    expect((await call('GET', '/api/people', key: dora)).$2['name'], 'dora');
    await call('PUT', '/api/name', key: dora, json: {'name': 'Dora'});
    expect(await public(dora), isFalse);
  });

  test('deleting an account leaves nothing of it', () async {
    final key = await vlad();
    final code = await codeOf(key);
    final ana = await finish(await create('ana', code));
    final bob = await finish(await create('bob', code));
    final phone2 = await finish(await enter('ana'));
    for (final k in [ana, bob]) {
      final id = (await call('GET', '/api/people', key: k)).$2['id'];
      await call('POST', '/api/friends/$id/accept', key: key);
    }
    final anaId = (await call('GET', '/api/people', key: ana)).$2['id'];
    final vladId = (await call('GET', '/api/people', key: key)).$2['id'];
    await call('POST', '/api/friends/code/${await codeOf(ana)}', key: bob);
    await call(
      'PUT',
      '/api/items/session/s1',
      key: ana,
      json: {'id': 's1', 'shared': true},
    );

    final info = {
      'name': 'Race',
      'kind': 'endurance',
      'track': {'id': 'x'},
      'at': '2027-01-02T10:00:00Z',
    };
    // One of hers alone, one that she began, and one where she drives.
    await call('PUT', '/api/events/alone', key: ana, json: info);
    final hers = (await call(
      'PUT',
      '/api/events/hers',
      key: ana,
      json: info,
    )).$2;
    await call('PUT', '/api/events/his', key: key, json: info);
    final join = {'code': hers['code'], 'shares': true};
    await call('POST', '/api/events/hers/join', key: key, json: join);
    await call(
      'PUT',
      '/api/events/hers/lap',
      key: ana,
      json: {
        'us': 50000000,
        'at': '2027-01-02T10:00:00Z',
        'data': base64Encode([1, 2, 3]),
      },
    );
    for (final (k, id) in [(ana, 'r1'), (key, 'r2')]) {
      final result = {'laps': 3, 'bestUs': 5, 'at': '2027-01-02T10:00:00Z'};
      await call('PUT', '/api/events/hers/results/$id', key: k, json: result);
    }
    final photo = await call(
      'PUT',
      '/api/events/hers/photos/$anaId',
      key: key,
      json: {
        'data': base64Encode([1, 2, 3]),
      },
    );
    final planned = await call(
      'PUT',
      '/api/events/hers/plan',
      key: key,
      json: {
        'after': photo.$2['rev'],
        'plan': {
          'drivers': [
            {'id': anaId, 'name': 'Ana', 'member': anaId},
            {'id': 'd2', 'name': 'Vlad', 'member': vladId},
          ],
          'stints': [
            {'driver': anaId, 'ms': 1000},
            {'driver': 'd2', 'ms': 1000},
          ],
        },
      },
    );
    expect(planned.$1, 200);

    Future<void> offer(String id, String from, Object? to) async {
      final json = {
        'to': to,
        'session': 's1',
        'info': {'id': id},
      };
      final put = await call(
        'PUT',
        '/api/transfers/$id',
        key: from,
        json: json,
      );
      expect(put.$1, 200);
      await call('PUT', '/api/transfers/$id/data', key: from, json: 'abc');
    }

    await offer('t1', ana, vladId);
    await offer('t2', key, anaId);
    await call('POST', '/api/live/drive', key: ana, json: {'info': {}});
    expect(
      (await call('GET', '/api/live', key: key)).$2['streams'],
      hasLength(1),
    );

    expect((await call('DELETE', '/api/me')).$1, 401);
    expect((await call('DELETE', '/api/me', key: ana)).$1, 200);

    Future<void> check() async {
      for (final k in [ana, phone2]) {
        expect((await call('GET', '/api/items', key: k)).$1, 401);
      }
      final people = (await call('GET', '/api/people', key: key)).$2;
      expect([for (final p in people['people']) p['name']], ['bob']);
      expect((await call('GET', '/api/people', key: bob)).$2['sent'], isEmpty);
      expect((await call('GET', '/api/people/$anaId', key: key)).$1, 404);
      expect((await call('GET', '/api/live', key: key)).$2['streams'], isEmpty);
      final transfers = (await call('GET', '/api/transfers', key: key)).$2;
      expect(transfers, {'sent': [], 'received': []});
      final events = (await call('GET', '/api/events', key: key)).$2['events'];
      expect({for (final e in events) e['id']}, {'hers', 'his'});
      final left = events.firstWhere((e) => e['id'] == 'hers');
      expect(left['captain'], vladId);
      expect(left['members'], hasLength(1));
      expect([for (final r in left['results']) r['id']], ['r2']);
      expect(left['pit']['photos'], isEmpty);
      expect(left['pit']['rev'], greaterThan(planned.$2['rev'] as int));
      final plan = left['pit']['plan'];
      expect(plan['drivers'][0]['name'], 'Former driver');
      expect(plan['stints'][0]['driver'], plan['drivers'][0]['id']);
      expect(plan['drivers'][1]['name'], 'Vlad');
      // Nothing on the disk names her, or has the mark made from her account.
      for (final f in dir.listSync(recursive: true)) {
        expect(f.path, isNot(anyOf(contains('ana@'), contains(anaId))));
        if (f is! File) continue;
        final text = latin1.decode(f.readAsBytesSync());
        expect(text, isNot(contains('ana@example.com')), reason: f.path);
        expect(text, isNot(contains(anaId as String)), reason: f.path);
      }
    }

    await check();
    await restart();
    await check();

    // Whoever comes back starts with nothing.
    final next = await finish(await create('ana', code));
    expect((await call('GET', '/api/items', key: next)).$2, isEmpty);
    expect((await call('GET', '/api/people', key: next)).$2['people'], isEmpty);
    expect((await call('GET', '/api/events', key: next)).$2['events'], isEmpty);
  });

  test('finishes a deletion that was cut off', () async {
    await http.close(force: true);
    final rest = File('${dir.path}/deleted-abc/session/s1.json');
    await rest.create(recursive: true);
    await start();
    expect(rest.parent.parent.existsSync(), isFalse);
  });

  test('a login that was under way does not bring an account back', () async {
    final code = await codeOf(await vlad());
    final key = await finish(await create('dora', code));
    final late = await enter('dora');
    expect((await call('DELETE', '/api/me', key: key)).$1, 200);
    expect((await call('POST', '/oauth/token', form: exchange(late))).$1, 400);
    expect(Directory('${dir.path}/dora@example.com').existsSync(), isFalse);
  });

  test('the home page tells what it is, without a login', () async {
    final browser = Browser(http.port);
    addTearDown(browser.close);
    final home = await browser.get('/');
    expect(home.status, 200);
    expect(home.text, contains('kart lap timer'));
    expect(home.text, contains('This is the KarTommy server kart.example.com'));
    expect(home.text, isNot(contains('noindex')));
  });

  test('the privacy policy is only on the default server', () async {
    // The server has another port after each restart.
    Future<Page> get(String path) async {
      final browser = Browser(http.port);
      addTearDown(browser.close);
      return browser.get(path);
    }

    const who = PrivacySettings(
      name: 'Ana <b>',
      email: 'ana@example.com',
      backupDays: 7,
    );

    privacy = who;
    await restart();
    expect((await get('/privacy')).status, 404);
    expect((await get('/')).text, isNot(contains('/privacy')));

    site = 'https://kartommy.vladislove.win';
    await restart();
    final page = await get('/privacy');
    expect(page.status, 200);
    expect(page.text, contains('Ana &lt;b&gt;, Portugal'));
    expect(page.text, contains('mailto:ana@example.com'));
    expect(page.text, contains('7 days'));
    expect(page.text, contains('Limited Use'));
    expect(page.text, isNot(contains('noindex')));
    for (final path in ['/', authorize()]) {
      expect((await get(path)).text, contains('href="/privacy"'));
    }

    privacy = null;
    await restart();
    expect((await get('/privacy')).status, 404);
    expect((await get('/')).text, isNot(contains('/privacy')));
  });

  test('a privacy policy with a gap is refused', () {
    expect(PrivacySettings.parse('', ' ', ''), isNull);
    expect(PrivacySettings.parse('Ana', 'ana@example.com', '0')?.backupDays, 0);
    for (final (name, email, days) in [
      ('', 'ana@example.com', '0'),
      ('Ana', 'ana', '0'),
      ('Ana', 'ana@example.com', ''),
      ('Ana', 'ana@example.com', '-1'),
    ]) {
      expect(
        () => PrivacySettings.parse(name, email, days),
        throwsFormatException,
      );
    }
  });

  test('Microsoft can see whose application it is', () async {
    final browser = Browser(http.port);
    addTearDown(browser.close);
    final file = await browser.get(
      '/.well-known/microsoft-identity-association.json',
    );
    expect(file.status, 200);
    // Microsoft refuses any other kind.
    expect(
      file.headers.value('content-type'),
      'application/json; charset=utf-8',
    );
    expect(jsonDecode(file.text), {
      'associatedApplications': [
        {'applicationId': microsoft.service.clientId},
      ],
    });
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
    // His other phones could send everything again.
    final (status, answer) = await call('DELETE', '/api/me', note: note);
    expect(status, 409);
    expect(answer['error'], contains('Cloudflare Access'));
    final bad = access.note(email: 'vlad@example.com', audience: 'x');
    expect((await call('GET', '/api/items', note: bad, key: key)).$1, 403);
  });
}
