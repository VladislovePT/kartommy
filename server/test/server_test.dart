import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/archive.dart';
import 'package:kartommy_server/server.dart';
import 'package:test/test.dart';

import 'fake_access.dart';

void main() {
  late FakeAccess access;
  late Directory dir;
  late HttpServer http;
  final client = HttpClient();

  setUpAll(() async => access = await FakeAccess.start());
  tearDownAll(() async {
    client.close(force: true);
    await access.stop();
  });

  Future<void> start() async => http = await KartommyServer(
    AccessGuard(team: access.url, audience: FakeAccess.audience),
    dir,
  ).start(InternetAddress.loopbackIPv4, 0);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kartommy_server');
    await start();
  });
  tearDown(() async {
    await http.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<(int, List<int>)> raw(
    String method,
    String path, {
    String? note,
    List<int>? body,
  }) async {
    final q = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${http.port}$path'),
    );
    if (note != null) q.headers.set(AccessGuard.header, note);
    if (body != null) q.add(body);
    final r = await q.close();
    return (r.statusCode, await r.fold(<int>[], (a, b) => a..addAll(b)));
  }

  Future<(int, dynamic)> call(
    String method,
    String path, {
    String? as = 'vlad@example.com',
    Object? body,
  }) async {
    final (status, bytes) = await raw(
      method,
      path,
      note: as == null ? null : access.note(email: as),
      body: body == null ? null : utf8.encode(jsonEncode(body)),
    );
    return (status, jsonDecode(utf8.decode(bytes)));
  }

  test('lets nobody in without a valid note from Cloudflare', () async {
    expect((await call('GET', '/healthz', as: null)).$1, 200);
    expect((await call('GET', '/api/items', as: null)).$1, 403);
    const who = 'vlad@example.com';
    // The owner has to be able to find out which setting is wrong.
    Future<String> reason(String note) async => jsonDecode(
      utf8.decode((await raw('GET', '/api/me', note: note)).$2),
    )['error'];
    expect(
      await reason(access.note(email: who, audience: 'other')),
      allOf(contains('AUD tag other'), contains(FakeAccess.audience)),
    );
    expect(
      await reason(access.note(email: who, issuer: 'https://x.example')),
      allOf(contains('https://x.example'), contains(access.url)),
    );
    // A clock that is half a minute off is no reason to refuse.
    for (final seconds in [30, -30]) {
      final note = access.note(
        email: who,
        life: Duration(seconds: 40 + seconds),
        from: DateTime.now().add(Duration(seconds: seconds)),
      );
      expect((await raw('GET', '/api/me', note: note)).$1, 200);
    }
    final early = access.note(
      email: who,
      from: DateTime.now().add(const Duration(minutes: 5)),
    );
    expect(await reason(early), contains('clock'));
    final bad = {
      'other application': access.note(email: who, audience: 'other'),
      'other team': access.note(email: who, issuer: 'https://x.example'),
      'expired': access.note(email: who, life: const Duration(minutes: -5)),
      'no person': access.note(),
      'nonsense': 'a.b.c',
      'own secret': JWT(
        {
          'email': who,
          'aud': [FakeAccess.audience],
        },
        issuer: access.url,
        header: {'kid': 'k1'},
      ).sign(SecretKey('guess')),
    };
    // Someone else's address, without a new signature.
    final parts = access.note(email: 'friend@example.com').split('.');
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    claims['email'] = who;
    parts[1] = base64Url
        .encode(utf8.encode(jsonEncode(claims)))
        .replaceAll('=', '');
    bad['changed'] = parts.join('.');
    for (final MapEntry(:key, :value) in bad.entries) {
      expect((await raw('GET', '/api/me', note: value)).$1, 403, reason: key);
    }
    final me = await call('GET', '/api/me', as: 'Vlad@Example.com');
    expect(me.$2, {'email': who});
  });

  test('keeps items, also after a restart, and apart per person', () async {
    final (_, first) = await call(
      'PUT',
      '/api/items/track/home',
      body: {'name': 'Home'},
    );
    final (_, second) = await call(
      'PUT',
      '/api/items/track/home',
      body: {'name': 'Home 2'},
    );
    expect(second['rev'], greaterThan(first['rev'] as int));
    await http.close(force: true);
    await start();
    final kept = await call('GET', '/api/items/track/home');
    expect(kept.$2, {'name': 'Home 2'});
    expect((await call('GET', '/api/items')).$2, {
      'track/home': {'rev': second['rev'], 'deleted': false},
    });
    const friend = 'friend@example.com';
    expect((await call('GET', '/api/items', as: friend)).$2, isEmpty);
    expect((await call('GET', '/api/items/track/home', as: friend)).$1, 404);
  });

  test('recordings: saved unchanged, gone with their session', () async {
    final note = access.note(email: 'vlad@example.com');
    final bytes = [for (var i = 0; i < 300000; i++) i * 7 % 256];
    expect((await raw('GET', '/api/data/1', note: note)).$1, 404);
    expect((await raw('PUT', '/api/data/1', note: note, body: bytes)).$1, 200);
    await call('PUT', '/api/items/session/1', body: {'id': '1'});
    expect((await raw('GET', '/api/data/1', note: note)).$2, bytes);
    expect(
      (await call('GET', '/api/items')).$2['session/1'],
      containsPair('data', true),
    );
    await call('DELETE', '/api/items/session/1');
    final left = (await call('GET', '/api/items')).$2['session/1'];
    expect(left, containsPair('deleted', true));
    expect(left, containsPair('data', false));
    expect((await raw('GET', '/api/data/1', note: note)).$1, 404);
  });

  test('friends see only what is shared, and no email or serial', () async {
    const ana = 'ana@example.com';
    final anas = access.note(email: ana),
        vlads = access.note(email: 'vlad@example.com');
    for (final id in ['1', '2', '3']) {
      await call(
        'PUT',
        '/api/items/session/$id',
        as: ana,
        body: {
          'id': id,
          'device': 'RaceBox Mini S 123',
          if (id != '1') 'shared': true,
        },
      );
      // The recording of 3 did not arrive yet.
      if (id == '3') continue;
      await raw('PUT', '/api/data/$id', note: anas, body: [1, 2, 3]);
    }
    await call('GET', '/api/items');

    Future<Map> people() async => (await call('GET', '/api/people')).$2;
    var seen = await people();
    expect(seen['name'], 'vlad');
    final friend = (seen['people'] as List).single as Map;
    expect(friend['name'], 'ana');
    expect(friend['sessions'], [
      {'id': '2', 'device': '', 'shared': true},
    ]);
    expect(jsonEncode(seen), isNot(contains('example.com')));
    final base = '/api/people/${friend['id']}/data';
    expect((await raw('GET', '$base/2', note: vlads)).$2, [1, 2, 3]);
    expect((await raw('GET', '$base/1', note: vlads)).$1, 404);
    expect((await raw('GET', '$base/3', note: vlads)).$1, 404);
    expect((await raw('GET', '/api/people/x/data/2', note: vlads)).$1, 404);
    expect((await raw('GET', '$base/2')).$1, 403);
    // Looking is all a friend can do.
    expect((await raw('PUT', '$base/2', note: vlads, body: [9])).$1, 404);

    // A name of her own, also after a restart.
    final (_, renamed) = await call(
      'PUT',
      '/api/name',
      as: ana,
      body: {'name': ' Ana\n Kart '},
    );
    expect(renamed, {'name': 'Ana Kart'});
    for (final bad in ['', '  ', 'x' * 41, 7]) {
      expect((await call('PUT', '/api/name', body: {'name': bad})).$1, 400);
    }
    await http.close(force: true);
    await start();
    seen = await people();
    expect((seen['people'] as List).single['name'], 'Ana Kart');

    // No longer shared, or deleted: gone at once.
    await call('PUT', '/api/items/session/2', as: ana, body: {'id': '2'});
    expect((await raw('GET', '$base/2', note: vlads)).$1, 404);
    expect((await people())['people'].single['sessions'], isEmpty);
  });

  test('hands a session to a friend, who has to accept it', () async {
    const vlad = 'vlad@example.com', ana = 'ana@example.com';
    const eve = 'eve@example.com';
    for (final who in [vlad, ana, eve]) {
      await call('GET', '/api/me', as: who);
    }
    final people = (await call('GET', '/api/people')).$2['people'] as List;
    final to = people.firstWhere((p) => p['name'] == 'ana')['id'];
    Map<String, Object?> offer(String id) => {
      'to': to,
      'session': '1',
      'fromUs': 5,
      'toUs': null,
      'info': {'id': id, 'device': 'RaceBox 123', 'shared': true, 'laps': 3},
    };
    Future<Map> list(String who) async =>
        (await call('GET', '/api/transfers', as: who)).$2 as Map;
    Future<int> send(String id, {bool data = true}) async {
      final (status, _) = await call(
        'PUT',
        '/api/transfers/$id',
        body: offer(id),
      );
      if (!data) return status;
      return (await raw(
        'PUT',
        '/api/transfers/$id/data',
        note: access.note(email: vlad),
        body: [1, 2, 3],
      )).$1;
    }

    // Not offered before the recording is there.
    expect(await send('t1', data: false), 200);
    expect((await list(vlad))['sent'].single['complete'], isFalse);
    expect((await list(ana))['received'], isEmpty);
    expect((await call('POST', '/api/transfers/t1/accept', as: ana)).$1, 404);
    expect(await send('t1'), 200);
    final waiting = (await list(ana))['received'].single as Map;
    expect(waiting['from']['name'], 'vlad');
    expect(waiting['info'], {'id': 't1', 'device': '', 'laps': 3});
    expect(jsonEncode(waiting), isNot(contains('example.com')));
    expect((await list(eve))['received'], isEmpty);

    // Nobody else can answer, take it back or put something in its place.
    for (final who in [vlad, eve]) {
      for (final answer in ['accept', 'decline']) {
        expect(
          (await call('POST', '/api/transfers/t1/$answer', as: who)).$1,
          404,
        );
      }
    }
    await call('DELETE', '/api/transfers/t1', as: ana);
    expect(
      (await call('PUT', '/api/transfers/t1', as: eve, body: offer('t1'))).$1,
      409,
    );
    expect(
      (await raw(
        'PUT',
        '/api/transfers/t1/data',
        note: access.note(email: eve),
        body: [9],
      )).$1,
      404,
    );
    // Also after a restart.
    await http.close(force: true);
    await start();
    expect((await call('POST', '/api/transfers/t1/accept', as: ana)).$1, 200);
    expect((await call('POST', '/api/transfers/t1/accept', as: ana)).$1, 200);
    expect((await call('GET', '/api/items/session/t1', as: ana)).$2, {
      'id': 't1',
      'device': '',
      'laps': 3,
      'from': 'vlad',
    });
    expect(
      (await raw('GET', '/api/data/t1', note: access.note(email: ana))).$2,
      [1, 2, 3],
    );
    expect((await list(ana))['received'], isEmpty);
    expect((await list(vlad))['sent'].single, containsPair('fromUs', 5));
    // Too late to take back; the sender's phone has to know.
    expect((await call('DELETE', '/api/transfers/t1')).$1, 409);
    expect((await list(vlad))['sent'].single['state'], 'accepted');
    expect((await call('DELETE', '/api/transfers/t1?state=accepted')).$1, 200);
    expect((await list(vlad))['sent'], isEmpty);
    expect((await call('GET', '/api/items/session/t1', as: ana)).$1, 200);

    // Declined, and taken back in time.
    await send('t2');
    await send('t3');
    expect((await call('POST', '/api/transfers/t2/decline', as: ana)).$1, 200);
    expect((await call('POST', '/api/transfers/t2/accept', as: ana)).$1, 404);
    expect((await call('DELETE', '/api/transfers/t3')).$1, 200);
    expect((await call('POST', '/api/transfers/t3/accept', as: ana)).$1, 404);
    expect((await list(vlad))['sent'].single['state'], 'declined');
    expect((await call('GET', '/api/items/session/t2', as: ana)).$1, 404);
    await call('DELETE', '/api/transfers/t2');
    expect(Directory('${dir.path}/transfers').listSync(), isEmpty);

    // Not to oneself, a stranger, or with nonsense in it.
    for (final (change, status) in [
      ({'to': 'nobody'}, 404),
      ({'session': '../x'}, 400),
      ({'fromUs': 'x'}, 400),
      (
        {
          'info': {'id': 'other'},
        },
        400,
      ),
    ]) {
      expect(
        (await call(
          'PUT',
          '/api/transfers/t4',
          body: {...offer('t4'), ...change},
        )).$1,
        status,
        reason: '$change',
      );
    }
    expect((await call('GET', '/api/people')).$2['people'], hasLength(2));
  });

  test('refuses strange names, kinds, contents and sizes', () async {
    for (final path in [
      '/api/items/track/..%2F..%2Fx',
      '/api/items/track/.hidden',
      '/api/items/other/1',
      '/api/data/..%2Fsession%2F1',
      '/',
    ]) {
      expect((await call('GET', path)).$1, 404, reason: path);
    }
    expect((await call('PUT', '/api/items/track/a', body: [1])).$1, 400);
    expect((await call('POST', '/api/items/track/a', body: {})).$1, 405);
    final note = access.note(email: 'vlad@example.com');
    final big = List.filled(KartommyServer.maxItem + 1, 32);
    expect(
      (await raw('PUT', '/api/items/track/a', note: note, body: big)).$1,
      413,
    );
    expect(Archive.validId('batalha-reverse'), isTrue);
  });

  group('live', () {
    const ana = 'ana@example.com';

    test('passes on what the kart sends, in the order it came', () async {
      expect((await call('GET', '/api/live')).$2, {'streams': isEmpty});
      expect((await call('GET', '/api/live/d1')).$1, 404);
      // As after a restart of the server: the kart has told it already.
      expect((await call('POST', '/api/live/d1', body: {'points': 'AA'})).$2, {
        'watching': 0,
        'needInfo': true,
      });
      expect((await call('GET', '/api/live')).$2, {'streams': isEmpty});
      await call(
        'POST',
        '/api/live/d1',
        body: {
          'info': {'kart': '390 cc'},
          'now': {'quietMs': 20},
          'points': 'BB',
        },
      );
      final list = (await call('GET', '/api/live', as: ana)).$2['streams'];
      expect(list, hasLength(1));
      expect(list[0], containsPair('name', 'vlad'));
      expect(list[0], containsPair('mine', false));

      final (_, first) = await call('GET', '/api/live/d1?by=x', as: ana);
      expect(first['points'], ['AA', 'BB']);
      expect(first['info'], {'kart': '390 cc'});
      expect(first['ended'], isFalse);

      // Waits until there is news, and only gets the news.
      final waiting = call(
        'GET',
        '/api/live/d1?after=${first['rev']}&wait=30&by=x',
        as: ana,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final (_, sent) = await call(
        'POST',
        '/api/live/d1',
        body: {'points': 'CC', 'ended': true},
      );
      expect(sent, {'watching': 1, 'needInfo': false});
      final (_, next) = await waiting;
      expect(next['points'], ['CC']);
      expect(next.containsKey('info'), isFalse);
      expect(next['ended'], isTrue);
      // Over, so there is nothing to choose any more.
      expect((await call('GET', '/api/live')).$2, {'streams': isEmpty});
    });

    test('answers without news after the wait', () async {
      await call('POST', '/api/live/d1', body: {'info': <String, int>{}});
      final rev = (await call('GET', '/api/live/d1')).$2['rev'];
      final watch = Stopwatch()..start();
      final (_, answer) = await call('GET', '/api/live/d1?after=$rev&wait=1');
      expect(watch.elapsedMilliseconds, greaterThan(900));
      expect(answer['points'], isEmpty);
      expect(answer['ageMs'], greaterThan(900));
    });

    test('nobody can send for someone else, or without a login', () async {
      await call('POST', '/api/live/d1', body: {'info': <String, int>{}});
      expect(
        (await call('POST', '/api/live/d1', as: ana, body: {'ended': true})).$1,
        409,
      );
      for (final (method, path) in [
        ('GET', '/api/live'),
        ('GET', '/api/live/d1'),
        ('POST', '/api/live/d1'),
      ]) {
        expect((await call(method, path, as: null)).$1, 403);
      }
      expect((await call('GET', '/api/live')).$2['streams'], hasLength(1));
    });
  });
}
