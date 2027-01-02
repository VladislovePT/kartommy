import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:kartommy_recording/recording.dart';
import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/archive.dart';
import 'package:kartommy_server/disk.dart';
import 'package:kartommy_server/server.dart';
import 'package:test/test.dart';

import 'fake_access.dart';
import 'recordings.dart';

void main() {
  late FakeAccess access;
  late Directory dir;
  late HttpServer http;
  final client = HttpClient();
  var storage = const StorageLimits();
  var blocked = const <String>{};
  Uri? support;
  Pace? pace;

  setUpAll(() async => access = await FakeAccess.start());
  tearDownAll(() async {
    client.close(force: true);
    await access.stop();
  });

  Future<void> start() async => http = await KartommyServer(
    AccessGuard(team: access.url, audience: FakeAccess.audience),
    dir,
    version: '1.2.3 (abcdef0)',
    tracks: Directory('${dir.path}/tracks'),
    admins: const {'boss@example.com'},
    storage: storage,
    blocked: blocked,
    support: support,
    pace: pace,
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

  Future<String> codeOf(String who) async =>
      (await call('GET', '/api/people', as: who)).$2['code'] as String;

  Future<int> ask(String who, String whom) async => (await call(
    'POST',
    '/api/friends/code/${await codeOf(whom)}',
    as: who,
  )).$1;

  Future<void> befriend(String a, String b) async =>
      expect([await ask(a, b), await ask(b, a)], [200, 200]);

  test('sends the browser on to the app after a sign-in', () async {
    Future<HttpClientResponse> get(String path) async {
      final q = await client.getUrl(
        Uri.parse('http://127.0.0.1:${http.port}$path'),
      );
      q.followRedirects = false;
      final answer = await q.close();
      await answer.drain<void>();
      return answer;
    }

    final sent = await get('/signin?code=a%2Bb&state=c');
    expect(sent.statusCode, 302);
    expect(
      sent.headers.value('location'),
      'pt.kartommy.kartommy://signin?code=a%2Bb&state=c',
    );
  });

  test('leaderboards leave out what does not fit', () async {
    Future<void> put(
      String id,
      Map<String, Object?> change, {
      String as = 'vlad@example.com',
    }) async {
      await call(
        'PUT',
        '/api/items/session/$id',
        as: as,
        body: {
          'id': id,
          'startedAt': '2026-12-31T10:00:00Z',
          'track': {'id': 'batalha'},
          'kart': '390 cc',
          'weather': 'clear',
          'simulated': false,
          'published': {
            'laps': [
              [1, 50000000, 0, 4],
            ],
          },
          ...change,
        },
      );
      await raw(
        'PUT',
        '/api/data/$id',
        note: access.note(email: as),
        body: [1, 2, 3, 4, 5, 6, 7, 8],
      );
    }

    Future<List<dynamic>> boards() async =>
        (await call('GET', '/api/laps/batalha')).$2['boards'] as List;

    await put('a', {'simulated': true});
    await put('b', {'weather': 'fog'});
    await put('c', {'kart': null});
    await put('d', {'published': 'yes'});
    await put('e', {'track': null});
    await put('f', {
      'published': {
        'laps': [
          [1, 50000000, 0, 9],
          [2, 50000000, 4, 4],
          [3, 50000000, -1, 4],
          [4, 1000, 0, 4],
          ['x'],
          null,
        ],
      },
    });
    expect(await boards(), isEmpty);
    // The same recording on two accounts counts once, for who drove it.
    final shared = {
      'laps': [
        [1, 49000000, 2, 6],
      ],
    };
    await put('g', {
      'published': {...shared, 'driver': 'Ana'},
    });
    await put('g', {'published': shared}, as: 'ana@example.com');
    final board = (await boards()).single as Map;
    final lap = (board['laps'] as List).single as Map;
    expect(lap['name'], 'ana');
    expect(lap['mine'], false);
    final path = '/api/laps/batalha/${lap['person']}/g';
    final note = access.note(email: 'vlad@example.com');
    final (status, bytes) = await raw('GET', '$path/2', note: note);
    expect(status, 200);
    expect(bytes, [3, 4, 5, 6]);
    expect((await call('GET', '$path/0')).$1, 404);
    expect((await call('GET', '$path/x')).$1, 404);
    // Twenty places.
    for (var s = 0; s < 3; s++) {
      await put('many$s', {
        'published': {
          'laps': [
            for (var i = 0; i < 7; i++) [i + 1, 60000000 + i, i, i + 2],
          ],
        },
      });
    }
    final many = ((await boards()).single as Map)['laps'] as List;
    expect(many, hasLength(20));
    expect((many.first as Map)['us'], 49000000);
  });

  group('tracks that people send in', () {
    late Map<String, dynamic> batalha;
    const boss = 'boss@example.com';

    setUp(() async {
      final folder = await Directory('${dir.path}/tracks').create();
      final file = await File(
        'tracks/batalha.json',
      ).copy('${folder.path}/batalha.json');
      batalha = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    });

    Map<String, dynamic> copy(Map<String, dynamic> track) =>
        jsonDecode(jsonEncode(track)) as Map<String, dynamic>;

    /// A new track at the same place.
    Map<String, dynamic> another(String id) {
      final track = copy(batalha)..['id'] = id;
      for (final (i, l) in (track['layouts'] as List).indexed) {
        l['id'] = '$id$i';
      }
      return track..['name'] = 'Another';
    }

    Future<List<dynamic>> waiting() async =>
        (await call('GET', '/api/submissions', as: boss)).$2['waiting'] as List;

    Future<int> send(Map<String, dynamic> track, {String? as}) async =>
        (await call(
          'PUT',
          '/api/submissions/${track['id']}',
          as: as ?? 'vlad@example.com',
          body: {'track': track, 'note': 'Look'},
        )).$1;

    test('an admin approves one and everybody gets it', () async {
      final track = another('mine');
      expect(await send(track), 200);
      expect((await call('GET', '/api/tracks/mine')).$1, 404);
      final mine = (await call('GET', '/api/submissions')).$2;
      expect(mine['admin'], isFalse);
      expect(mine.containsKey('waiting'), isFalse);
      expect(mine['mine'].single['state'], 'waiting');
      final other = await call('GET', '/api/submissions', as: 'a@example.com');
      expect(other.$2, {'admin': false, 'mine': <Object>[]});

      final s = (await waiting()).single;
      expect(s['by'], 'vlad');
      expect(jsonEncode(s), isNot(contains('vlad@example.com')));
      expect(s['note'], 'Look');
      expect(s['now'], isNull);
      expect(s['near'], ['Euroindy Batalha']);
      // Links to other websites do not come from people.
      expect(s['track'].containsKey('timing'), isFalse);

      final approve = '/api/submissions/${s['id']}/approve';
      expect((await call('POST', approve, body: {'rev': s['rev']})).$1, 404);
      expect((await call('POST', approve, as: boss, body: {'rev': 1})).$1, 409);
      final body = {'rev': s['rev']};
      expect((await call('POST', approve, as: boss, body: body)).$1, 200);
      expect((await call('POST', approve, as: boss, body: body)).$1, 409);
      expect(await waiting(), isEmpty);

      await http.close(force: true);
      await start();
      expect((await call('GET', '/api/tracks/mine')).$2['name'], 'Another');
      final after = (await call('GET', '/api/submissions')).$2['mine'];
      expect(after.single['state'], 'approved');
      expect((await call('DELETE', '/api/submissions/mine')).$1, 200);
      expect((await call('GET', '/api/submissions')).$2['mine'], isEmpty);
    });

    test('an update can be corrected, undone and taken off', () async {
      final change = copy(batalha)..['name'] = 'Euroindy';
      change['timing'] = {'system': 'racefacer', 'address': 'x', 'owner': 'x'};
      expect(await send(change), 200);
      final s = (await waiting()).single;
      expect(s['now']['name'], 'Euroindy Batalha');
      expect(s['near'], isEmpty);
      expect(s['track']['timing'], batalha['timing']);
      final (status, _) = await call(
        'POST',
        '/api/submissions/${s['id']}/approve',
        as: boss,
        body: {
          'rev': s['rev'],
          'track': copy(batalha)..['name'] = 'Euroindy Kartódromo',
        },
      );
      expect(status, 200);
      Future<Map<String, dynamic>> now() async =>
          (await call('GET', '/api/tracks/batalha')).$2 as Map<String, dynamic>;
      expect((await now())['name'], 'Euroindy Kartódromo');
      expect((await now())['version'], 2);

      const back = '/api/tracks/batalha/back';
      expect((await call('POST', back)).$1, 404);
      expect((await call('POST', back, as: boss)).$1, 200);
      expect((await now())['name'], 'Euroindy Batalha');
      expect((await now())['version'], 3);

      expect((await call('DELETE', '/api/tracks/batalha')).$1, 404);
      expect((await call('DELETE', '/api/tracks/batalha', as: boss)).$1, 200);
      await http.close(force: true);
      await start();
      expect((await call('GET', '/api/tracks')).$2['tracks'], isEmpty);
      expect((await call('POST', back, as: boss)).$1, 200);
      expect((await now())['version'], 4);
    });

    test('one is sent back with a reason, and sent again', () async {
      expect(await send(another('mine')), 200);
      final first = (await waiting()).single;
      final path = '/api/submissions/${first['id']}';
      // Sent again before the admin was done with the first.
      expect(await send(another('mine')..['name'] = 'Better'), 200);
      final body = {'rev': first['rev'], 'reason': 'The outline is off'};
      expect((await call('POST', '$path/return', body: body)).$1, 404);
      expect(
        (await call('POST', '$path/return', as: boss, body: body)).$1,
        409,
      );
      body['rev'] = (await waiting()).single['rev'];
      expect(
        (await call('POST', '$path/return', as: boss, body: body)).$1,
        200,
      );
      final mine = (await call('GET', '/api/submissions')).$2['mine'].single;
      expect(mine['state'], 'returned');
      expect(mine['reason'], 'The outline is off');
      expect(await send(another('mine')), 200);
      expect(await waiting(), hasLength(1));
      // Someone else can send the same one.
      expect(await send(another('mine'), as: 'a@example.com'), 200);
      expect(await waiting(), hasLength(2));
    });

    test('nothing gets in that a phone cannot show', () async {
      Future<void> refused(void Function(Map<String, dynamic>) spoil) async {
        final track = another('mine');
        spoil(track);
        final (status, answer) = await call(
          'PUT',
          '/api/submissions/mine',
          body: {'track': track},
        );
        expect(status, anyOf(400, 409));
        expect(answer['error'], isNotEmpty);
      }

      await refused((t) => t['format'] = 2);
      await refused((t) => t['id'] = 'other');
      await refused((t) => t['name'] = ' ');
      await refused((t) => t['place'] = '');
      await refused((t) => t['description'] = 'x' * 4000);
      await refused((t) => t['outline'] = (t['outline'] as List).sublist(0, 5));
      await refused((t) => t['outline'][3] = [10.0, 10.0]);
      await refused((t) => t['outline'][3] = ['a', 'b']);
      await refused((t) => t['layouts'][0]['finish']['lat'] = 39.5);
      await refused((t) => t['layouts'][0]['finish'].remove('width'));
      await refused((t) => t['layouts'] = <Object>[]);
      await refused((t) => t['facts'] = [1]);
      await refused((t) => t.remove('corners'));
      // The layout of another track.
      await refused((t) => t['layouts'][0]['id'] = 'batalha');
      expect((await call('PUT', '/api/submissions/mine', body: {})).$1, 400);
      expect(await waiting(), isEmpty);
    });
  });

  test('offers the supported tracks, without damaged ones', () async {
    await http.close(force: true);
    final folder = await Directory('${dir.path}/tracks').create();
    final own = await File('tracks/batalha.json').readAsString();
    await File('${folder.path}/batalha.json').writeAsString(own);
    await File('${folder.path}/other.json').writeAsString(own);
    await File('${folder.path}/broken.json').writeAsString('{"id": "bro');
    await start();
    final (status, list) = await call('GET', '/api/tracks');
    expect(status, 200);
    expect(list['tracks'], [
      {
        'id': 'batalha',
        'version': 1,
        'format': 1,
        'name': 'Euroindy Batalha',
        'place': 'Batalha, Leiria, Portugal',
        'layouts': ['batalha', 'batalha-reverse'],
      },
    ]);
    expect((await call('GET', '/api/tracks/batalha')).$2, jsonDecode(own));
    expect((await call('GET', '/api/tracks/other')).$1, 404);
    expect((await call('GET', '/api/tracks/..%2Fbatalha')).$1, 404);
    expect((await call('GET', '/api/tracks', as: null)).$1, 403);
  });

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
    expect(me.$2, {'email': who, 'version': '1.2.3 (abcdef0)'});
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

  test('recordings take little room, and old phones do not notice', () async {
    final note = access.note(email: 'vlad@example.com');
    final bytes = drive(3000);
    Future<HttpClientResponse> get(String path) async {
      final q = await client.getUrl(
        Uri.parse('http://127.0.0.1:${http.port}$path'),
      );
      q.headers.set(AccessGuard.header, note);
      return q.close();
    }

    Future<Uint8List> body(HttpClientResponse r) async =>
        Uint8List.fromList(await r.fold(<int>[], (a, b) => a..addAll(b)));

    // One phone packs it, another is from before that.
    final packed = pack(bytes);
    expect((await raw('PUT', '/api/data/a', note: note, body: packed)).$1, 200);
    expect((await raw('PUT', '/api/data/b', note: note, body: bytes)).$1, 200);
    for (final id in ['a', 'b']) {
      final old = await get('/api/data/$id');
      expect(old.contentLength, bytes.length);
      expect(await body(old), bytes);
      final now = await get('/api/data/$id?as=packed');
      expect(
        now.headers.contentType?.mimeType,
        'application/x-kartommy-packed',
      );
      expect(await body(now), packed);
    }
    final storage = (await call('GET', '/api/storage')).$2;
    expect(storage['sizes'], {'a': packed.length, 'b': packed.length});
    expect(storage['used'], 2 * packed.length);
    expect(storage['limit'], isNull);

    final damaged = Uint8List.fromList(packed)..[packed.length ~/ 2] ^= 1;
    expect(
      (await raw('PUT', '/api/data/a', note: note, body: damaged)).$1,
      400,
    );
    expect((await raw('GET', '/api/data/a', note: note)).$2, bytes);
  });

  test('packs what an older server left, without losing any', () async {
    const vlad = 'vlad@example.com';
    final data = Directory('${dir.path}/$vlad/data');
    final bytes = drive(3000), note = access.note(email: vlad);
    await call('PUT', '/api/items/session/a', body: {'id': 'a'});
    await http.close(force: true);
    File('${data.path}/a.rbx').writeAsBytesSync(bytes);
    // The server stopped just before it deleted the first one.
    File('${data.path}/b.rbx').writeAsBytesSync(bytes);
    File('${data.path}/b.ktr').writeAsBytesSync(pack(bytes));
    await start();
    for (var i = 0; File('${data.path}/a.rbx').existsSync(); i++) {
      expect(i, lessThan(500), reason: 'It is not packed');
      expect((await raw('GET', '/api/data/a', note: note)).$2, bytes);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect((await raw('GET', '/api/data/a', note: note)).$2, bytes);
    expect((await raw('GET', '/api/data/b', note: note)).$2, bytes);
    expect((await call('GET', '/api/storage')).$2['sizes'], {
      'a': pack(bytes).length,
      'b': pack(bytes).length,
    });
    await call('DELETE', '/api/items/session/b');
    expect((await raw('GET', '/api/data/b', note: note)).$1, 404);
    expect(File('${data.path}/b.rbx').existsSync(), isFalse);
  });

  test('a full storage takes no more, and loses nothing', () async {
    const vlad = 'vlad@example.com', ana = 'ana@example.com';
    final bytes = drive(3000), size = pack(bytes).length;
    storage = StorageLimits(size * 2 + 200, const {ana: null});
    addTearDown(() => storage = const StorageLimits());
    await http.close(force: true);
    await start();
    Future<int> put(String id, {String as = vlad}) async => (await raw(
      'PUT',
      '/api/data/$id',
      note: access.note(email: as),
      body: bytes,
    )).$1;
    expect([await put('a'), await put('b'), await put('c')], [200, 200, 409]);
    // The same one again takes no more room.
    expect(await put('b'), 200);
    expect((await call('GET', '/api/storage')).$2, {
      'used': 2 * size,
      'limit': 2 * size + 200,
      'sizes': {'a': size, 'b': size},
      'canRemove': true,
    });
    for (final id in ['a', 'b', 'c']) {
      expect(await put(id, as: ana), 200);
    }
    expect((await call('GET', '/api/storage', as: ana)).$2['limit'], isNull);

    // What a friend hands over does not fit either, and stays with them.
    await befriend(ana, vlad);
    final people = (await call('GET', '/api/people', as: ana)).$2['people'];
    final offer = {
      'to': (people as List).single['id'],
      'session': 'a',
      'info': {'id': 't'},
    };
    await call('PUT', '/api/transfers/t', as: ana, body: offer);
    await raw(
      'PUT',
      '/api/transfers/t/data',
      note: access.note(email: ana),
      body: bytes,
    );
    final (status, answer) = await call('POST', '/api/transfers/t/accept');
    expect(status, 409);
    expect(answer['error'], contains('full'));
    // Once there is room it does.
    await call('PUT', '/api/items/session/a', body: {'id': 'a'});
    await call('DELETE', '/api/items/session/a');
    expect((await call('POST', '/api/transfers/t/accept')).$1, 200);
    expect(
      (await raw('GET', '/api/data/t', note: access.note(email: vlad))).$2,
      bytes,
    );
  });

  test('tracks, summaries and offers count too', () async {
    const ana = 'ana@example.com';
    final bytes = drive(3000), size = pack(bytes).length;
    storage = StorageLimits(size + 1000);
    addTearDown(() => storage = const StorageLimits());
    await http.close(force: true);
    await start();
    final big = {'text': 'x' * 900000};
    Future<int> track(int i, [Object? body]) async =>
        (await call('PUT', '/api/items/track/t$i', body: body ?? big)).$1;
    expect([await track(0), await track(1), await track(2)], [200, 200, 409]);
    expect(
      (await call('GET', '/api/storage')).$2['used'],
      greaterThan(1800000),
    );
    // Making one smaller is always possible, and so is deleting.
    expect(await track(1, {'text': 'x'}), 200);
    expect((await call('DELETE', '/api/items/track/t0')).$1, 200);
    expect(await track(2), 200);

    await befriend('vlad@example.com', ana);
    final people = (await call('GET', '/api/people')).$2['people'] as List;
    Future<(int, int)> offer(String id) async => (
      (await call(
        'PUT',
        '/api/transfers/$id',
        body: {
          'to': people.single['id'],
          'session': 'a',
          'info': {'id': id},
        },
      )).$1,
      (await raw(
        'PUT',
        '/api/transfers/$id/data',
        note: access.note(email: 'vlad@example.com'),
        body: bytes,
      )).$1,
    );
    expect(await offer('x'), (200, 200));
    expect(await offer('y'), (200, 409));
    // Once it was answered there is room again.
    await call('POST', '/api/transfers/x/decline', as: ana);
    expect((await offer('y')).$2, 200);
  });

  test('a full server keeps what it has, and says so', () async {
    const ana = 'ana@example.com';
    final bytes = drive(3000), size = pack(bytes).length;
    Future<int> put(String id, {String as = ana}) async => (await raw(
      'PUT',
      '/api/data/$id',
      note: access.note(email: as),
      body: pack(bytes),
    )).$1;
    expect(await put('a'), 200);
    storage = StorageLimits(size * 10, const {}, size * 3);
    support = Uri.parse('https://example.com/help');
    addTearDown(() {
      storage = const StorageLimits();
      support = null;
    });
    await http.close(force: true);
    await start();
    expect(await put('b'), 200);
    final (status, answer) = await call('PUT', '/api/data/c', body: 'x' * size);
    expect(status, 409);
    expect(answer['code'], 'server_full');
    // Something small still fits, and nothing was lost.
    expect(
      (await call(
        'PUT',
        '/api/items/session/b',
        as: ana,
        body: {'id': 'b'},
      )).$1,
      200,
    );
    expect(
      (await raw('GET', '/api/data/a', note: access.note(email: ana))).$2,
      bytes,
    );
    final told = (await call('GET', '/api/storage?server=1', as: ana)).$2;
    expect(told['limit'], size * 10);
    expect(told['left'], lessThan(size));
    expect(told['support'], 'https://example.com/help');
    // An older app reads only this, and then does not try again and again.
    final old = (await call('GET', '/api/storage', as: ana)).$2;
    expect(old['limit'] - old['used'], told['left']);
    expect(old, isNot(contains('left')));
  });

  test('measures again before it refuses', () async {
    final folder = await Directory('${dir.path}/disk').create();
    final file = File('${folder.path}/a')..writeAsBytesSync(Uint8List(900));
    final disk = Disk(folder, 1000, again: Duration.zero);
    expect(await disk.left(), 100);
    expect(await disk.take(101), isFalse);
    // What is kept apart for small things.
    expect(await disk.take(101, small: true), isTrue);
    disk.back(101);
    file.deleteSync();
    expect(await disk.take(900), isTrue);
  });

  test('slows down who asks too much, and nobody else', () async {
    pace = Pace(most: 5, perSecond: 0);
    addTearDown(() => pace = null);
    await http.close(force: true);
    await start();
    for (var i = 0; i < 5; i++) {
      expect((await call('GET', '/api/me')).$1, 200);
    }
    final (status, answer) = await call('GET', '/api/me');
    expect((status, answer['code']), (429, 'busy'));
    expect((await call('GET', '/api/me', as: 'ana@example.com')).$1, 200);
    expect((await raw('GET', '/healthz')).$1, 200);
  });

  test('who is blocked gets nothing and is on no leaderboard', () async {
    final bytes = drive(500);
    await raw(
      'PUT',
      '/api/data/a',
      note: access.note(email: 'vlad@example.com'),
      body: bytes,
    );
    await call(
      'PUT',
      '/api/items/session/a',
      body: {
        'id': 'a',
        'startedAt': '2026-12-31T10:00:00Z',
        'track': {'id': 'batalha'},
        'kart': '390 cc',
        'weather': 'clear',
        'simulated': false,
        'published': {
          'laps': [
            [1, 50000000, 0, 100],
          ],
        },
      },
    );
    Future<List> boards() async =>
        (await call(
              'GET',
              '/api/laps/batalha',
              as: 'ana@example.com',
            )).$2['boards']
            as List;
    expect(await boards(), hasLength(1));
    blocked = const {'vlad@example.com'};
    addTearDown(() => blocked = const {});
    await http.close(force: true);
    await start();
    final (status, answer) = await call('GET', '/api/items');
    expect(status, 403);
    expect(answer['error'], contains('blocked'));
    expect(await boards(), isEmpty);
  });

  test('a recording can go while the session stays', () async {
    const vlad = 'vlad@example.com';
    final note = access.note(email: vlad), bytes = drive(500);
    Future<Map> index() async =>
        (await call('GET', '/api/items')).$2['session/a'] as Map;
    await raw('PUT', '/api/data/a', note: note, body: bytes);
    await call('PUT', '/api/items/session/a', body: {'id': 'a'});
    expect(await index(), isNot(contains('removed')));

    await call(
      'PUT',
      '/api/items/session/a',
      body: {'id': 'a', 'cloud': false},
    );
    // Older phones look at data only, and must not send it again.
    expect(await index(), containsPair('data', true));
    expect(await index(), containsPair('removed', true));
    expect(await index(), containsPair('deleted', false));
    expect((await raw('GET', '/api/data/a', note: note)).$1, 404);
    expect(Directory('${dir.path}/$vlad/data').listSync(), isEmpty);
    // Only the summary.
    expect((await call('GET', '/api/storage')).$2['used'], lessThan(100));

    // An older phone changed something and does not know about it.
    await call('PUT', '/api/items/session/a', body: {'id': 'a'});
    expect(await index(), containsPair('data', false));
    await raw('PUT', '/api/data/a', note: note, body: bytes);
    expect((await raw('GET', '/api/data/a', note: note)).$2, bytes);
  });

  test('reads the storage limits from the settings', () {
    final limits = StorageLimits.parse('100', 'Ana@example.com=500, b@x.y=0');
    expect(limits.of('vlad@example.com'), 100000000);
    expect(limits.of('ana@example.com'), 500000000);
    expect(limits.of('b@x.y'), isNull);
    expect(StorageLimits.parse('', '').of('b@x.y'), isNull);
    expect(StorageLimits.parse('', '').server, isNull);
    expect(StorageLimits.parse('', '', '0').server, isNull);
    expect(StorageLimits.parse('', '', '6.5').server, 6500000000);
    expect(() => StorageLimits.parse('', '', '-1'), throwsFormatException);
    expect(StorageLimits.parse('0', '').of('b@x.y'), isNull);
    for (final (a, b) in [('x', ''), ('-1', ''), ('1', 'ana'), ('1', 'a=b')]) {
      expect(() => StorageLimits.parse(a, b), throwsFormatException);
    }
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
    await befriend(ana, 'vlad@example.com');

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

  test('a profile is for everyone, or only for friends', () async {
    const ana = 'ana@example.com', eve = 'eve@example.com';
    const jpeg = [0xff, 0xd8, 0xff, 1, 2, 3];
    const links = {
      'sws': 'https://www.sodiwseries.com/en-gb/drivers/ana-1.html',
      'instagram': 'https://www.instagram.com/ana',
    };
    await befriend(ana, 'vlad@example.com');
    Future<(int, dynamic)> put(Object? body) =>
        call('PUT', '/api/profile', as: ana, body: body);
    Future<(int, List<int>)> photo(String id, String who) =>
        raw('GET', '/api/people/$id/photo', note: access.note(email: who));

    final before = (await call('GET', '/api/people', as: ana)).$2;
    expect(before['profile'], {'links': <String, String>{}, 'public': true});
    final id = before['id'] as String;
    expect((await photo(id, ana)).$1, 404);

    final (status, saved) = await put({
      'name': ' Ana  K ',
      'links': links,
      'track': {'id': 'batalha', 'name': 'Euroindy Batalha'},
      'public': false,
      'photo': base64Encode(jpeg),
    });
    expect((status, saved['name']), (200, 'Ana K'));
    final rev = saved['profile']['photo'] as int;
    expect(saved['profile']['links'], links);

    Future<Map> seen() async =>
        ((await call('GET', '/api/people')).$2['people'] as List).single as Map;
    expect((await seen())['links'], links);
    expect((await seen())['photo'], rev);
    expect((await photo(id, 'vlad@example.com')).$2, jpeg);
    expect((await photo(id, ana)).$1, 200);
    // Eve has asked, but is no friend. Nor does the code tell her more.
    await ask(eve, ana);
    Future<(int, dynamic)> page(String who) =>
        call('GET', '/api/people/$id', as: who);
    expect((await photo(id, eve)).$1, 404);
    final (gone, answer) = await call('GET', '/api/people/x', as: eve);
    expect((await page(eve)).$1, gone);
    expect((await page(eve)).$2, answer);
    final friends = (await page('vlad@example.com')).$2;
    expect(friends['tie'], 'friends');
    expect(friends['links'], links);
    expect(friends['track'], {'id': 'batalha', 'name': 'Euroindy Batalha'});

    // A lap and an event tell only what this person may see.
    Future<Map> lap() async {
      final (_, all) = await call('GET', '/api/laps/t', as: eve);
      return ((all['boards'] as List).single['laps'] as List).single as Map;
    }

    await call(
      'PUT',
      '/api/items/session/s',
      as: ana,
      body: {
        'id': 's',
        'track': {'id': 't'},
        'kart': '390 cc',
        'simulated': false,
        'weather': 'clear',
        'startedAt': '2027-01-01T10:00:00Z',
        'published': {
          'laps': [
            [1, 60000000, 0, 3],
          ],
        },
      },
    );
    await raw(
      'PUT',
      '/api/data/s',
      note: access.note(email: ana),
      body: [1, 2, 3],
    );
    expect(await lap(), isNot(contains('profile')));
    await put({'name': 'Ana', 'links': links, 'public': true});
    expect((await lap())['photo'], rev);
    expect((await page(eve)).$2['tie'], 'sent');
    expect((await photo(id, eve)).$2, jpeg);
    await put({'name': 'Ana', 'links': links, 'public': false});
    expect((await page(eve)).$1, 404);
    final code = await codeOf(ana);
    final (_, found) = await call('GET', '/api/friends/code/$code', as: eve);
    expect((found as Map).keys, unorderedEquals(['id', 'name', 'tie']));

    // An app from before there were profiles changes only the name.
    await call('PUT', '/api/name', as: ana, body: {'name': 'Ana'});
    await http.close(force: true);
    await start();
    expect((await seen())['name'], 'Ana');
    expect((await seen())['links'], links);
    expect((await seen())['photo'], rev);

    for (final bad in [
      {'instagram': 'https://instagram.com.example.com/ana'},
      {'instagram': 'https://notinstagram.com/ana'},
      {'instagram': 'http://instagram.com/ana'},
      {'instagram': 'https://instagram.com@example.com/ana'},
      {'instagram': 'https://www.facebook.com/ana'},
      {'instagram': 'https://instagram.com/${'a' * 300}'},
      {'instagram': 7},
      {'other': 'https://example.com/ana'},
      null,
    ]) {
      expect(
        (await put({'name': 'Ana', 'links': bad})).$1,
        400,
        reason: '$bad',
      );
    }
    const none = <String, String>{};
    for (final (bad, status) in [
      ('?', 400),
      (7, 400),
      (base64Encode([1, 2, 3, 4]), 400),
      (base64Encode([...jpeg, ...List.filled(400 * 1000, 0)]), 413),
    ]) {
      expect(
        (await put({'name': 'Ana', 'links': none, 'photo': bad})).$1,
        status,
      );
    }
    expect((await seen())['links'], links);

    // Another picture, one that stays, and none.
    final next = [...jpeg, 4];
    await put({'name': 'Ana', 'links': none, 'photo': base64Encode(next)});
    expect((await seen())['photo'], greaterThan(rev));
    await put({'name': 'Ana', 'links': none});
    expect((await photo(id, 'vlad@example.com')).$2, next);
    await put({'name': 'Ana', 'links': none, 'photo': null});
    expect(await seen(), isNot(contains('photo')));
    expect((await photo(id, 'vlad@example.com')).$1, 404);
    expect(File('${dir.path}/$ana/photo.jpg').existsSync(), isFalse);
  });

  group('friends', () {
    const vlad = 'vlad@example.com', ana = 'ana@example.com';
    const eve = 'eve@example.com';

    Future<Map> list(String who) async =>
        (await call('GET', '/api/people', as: who)).$2 as Map;
    List<String> names(Map list, String key) => [
      for (final p in list[key] as List) p['name'] as String,
    ];
    Future<void> restart() async {
      await http.close(force: true);
      await start();
    }

    test('a request has to be accepted', () async {
      final code = await codeOf(ana);
      expect(code, matches(RegExp(r'^[A-HJKMNP-Z2-9]{8}$')));
      Future<dynamic> look(String who) async =>
          (await call('GET', '/api/friends/code/$code', as: who)).$2;
      final seen = await look(vlad);
      expect(seen, {'id': isNotEmpty, 'name': 'ana', 'tie': 'none'});
      expect((await look(ana))['tie'], 'me');
      expect(await ask(ana, ana), 409);
      expect((await call('POST', '/api/friends/code/AAAAAAAA')).$1, 404);

      // Twice is the same as once.
      expect([await ask(vlad, ana), await ask(vlad, ana)], [200, 200]);
      expect((await look(vlad))['tie'], 'sent');
      await restart();
      expect(names(await list(vlad), 'sent'), ['ana']);
      expect(names(await list(vlad), 'people'), isEmpty);
      final asked = await list(ana);
      expect(names(asked, 'received'), ['vlad']);
      expect(jsonEncode(asked), isNot(contains('example.com')));
      // Nobody else can accept it, and the one who asked cannot either.
      final id = (asked['received'] as List).single['id'];
      for (final (who, whom) in [(eve, id), (vlad, seen['id'])]) {
        for (final answer in ['accept', 'decline']) {
          expect(
            (await call('POST', '/api/friends/$whom/$answer', as: who)).$1,
            404,
          );
        }
      }
      expect((await call('POST', '/api/friends/$id/accept', as: ana)).$1, 200);
      expect((await call('POST', '/api/friends/$id/accept', as: ana)).$1, 200);
      await restart();
      for (final (who, other) in [(vlad, 'ana'), (ana, 'vlad')]) {
        final now = await list(who);
        expect(names(now, 'people'), [other]);
        expect(names(now, 'sent') + names(now, 'received'), isEmpty);
      }
      expect(names(await list(eve), 'people'), isEmpty);

      // Ended by one of them, for both, and asked again.
      expect((await call('DELETE', '/api/friends/$id', as: ana)).$1, 200);
      for (final who in [vlad, ana]) {
        final now = await list(who);
        for (final key in ['people', 'sent', 'received']) {
          expect(names(now, key), isEmpty);
        }
      }
      expect(await ask(vlad, ana), 200);
      expect(names(await list(ana), 'received'), ['vlad']);
    });

    test('someone who was declined cannot go on asking', () async {
      await ask(eve, ana);
      final id = ((await list(ana))['received'] as List).single['id'];
      expect((await call('POST', '/api/friends/$id/decline', as: ana)).$1, 200);
      // Not told, and asking again changes nothing.
      final anas = ((await list(eve))['sent'] as List).single['id'];
      await call('DELETE', '/api/friends/$anas', as: eve);
      await ask(eve, ana);
      await restart();
      expect(names(await list(eve), 'sent'), ['ana']);
      expect(names(await list(ana), 'received'), isEmpty);
      // Until Ana wants to.
      await ask(ana, eve);
      expect(names(await list(ana), 'people'), ['eve']);
    });

    test('stops a viewer who is no longer a friend', () async {
      await befriend(vlad, ana);
      await call('POST', '/api/live/d1', body: {'info': <String, int>{}});
      final (_, first) = await call('GET', '/api/live/d1', as: ana);
      final waiting = call(
        'GET',
        '/api/live/d1?after=${first['rev']}&wait=30',
        as: ana,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final id = ((await list(vlad))['people'] as List).single['id'];
      await call('DELETE', '/api/friends/$id');
      await call('POST', '/api/live/d1', body: {'points': 'AA'});
      expect((await waiting).$1, 404);
    });

    test('those from before there were requests stay friends', () async {
      for (final who in [vlad, ana]) {
        await call('GET', '/api/me', as: who);
      }
      await http.close(force: true);
      for (final path in ['', '/$vlad', '/$ana']) {
        await File('${dir.path}$path/friends.json').delete();
      }
      await start();
      expect(names(await list(vlad), 'people'), ['ana']);
      expect(names(await list(ana), 'people'), ['vlad']);
      // Only once: who comes later has to ask.
      expect(names(await list(eve), 'people'), isEmpty);
      await restart();
      expect(names(await list(eve), 'people'), isEmpty);
      expect(names(await list(vlad), 'people'), ['ana']);

      // Without the folder of a person they are gone.
      await http.close(force: true);
      await Directory('${dir.path}/$ana').delete(recursive: true);
      await start();
      expect(names(await list(vlad), 'people'), isEmpty);
      expect(Directory('${dir.path}/$ana').existsSync(), isFalse);
    });
  });

  test('a teammate can get a session too', () async {
    const ana = 'ana@example.com', eve = 'eve@example.com';
    final (_, event) = await call(
      'PUT',
      '/api/events/e1',
      body: {
        'name': 'Race',
        'track': {'id': 't'},
        'at': '2027-01-23T20:00:00Z',
      },
    );
    await call(
      'POST',
      '/api/events/e1/join',
      as: ana,
      body: {'code': event['code']},
    );
    Future<int> offer(String who, String id) async {
      final (_, whose) = await call(
        'GET',
        '/api/friends/code/${await codeOf(who)}',
      );
      return (await call(
        'PUT',
        '/api/transfers/$id',
        body: {
          'to': whose['id'],
          'session': '1',
          'info': {'id': id},
        },
      )).$1;
    }

    expect(await offer(ana, 't1'), 200);
    expect(await offer(eve, 't2'), 404);
  });

  test('hands a session to a friend, who has to accept it', () async {
    const vlad = 'vlad@example.com', ana = 'ana@example.com';
    const eve = 'eve@example.com';
    await befriend(vlad, ana);
    await befriend(vlad, eve);
    await befriend(ana, eve);
    final people = (await call('GET', '/api/people')).$2['people'] as List;
    final to = people.firstWhere((p) => p['name'] == 'ana')['id'];
    Map<String, Object?> offer(String id) => {
      'to': to,
      'session': '1',
      'fromUs': 5,
      'toUs': null,
      'info': {
        'id': id,
        'device': 'RaceBox 123',
        'shared': true,
        'cloud': false,
        'laps': 3,
      },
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

    test('holds up an update while someone drives', () async {
      Future<dynamic> health() async =>
          (await call('GET', '/healthz', as: null)).$2;
      expect(await health(), {
        'ok': true,
        'version': '1.2.3 (abcdef0)',
        'busy': false,
      });
      await call('POST', '/api/live/d1', body: {'info': <String, int>{}});
      expect((await health())['busy'], isTrue);
      await call('POST', '/api/live/d1', body: {'ended': true});
      expect((await health())['busy'], isFalse);
    });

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
      expect((await call('GET', '/api/live', as: ana)).$2['streams'], isEmpty);
      expect((await call('GET', '/api/live/d1', as: ana)).$1, 404);
      await befriend(ana, 'vlad@example.com');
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

  group('events', () {
    const ana = 'ana@example.com', eve = 'eve@example.com';
    const details = {
      'name': 'Leiria night race',
      'track': {'id': 'leiria'},
      'kart': '390 cc',
      'at': '2027-01-23T21:00:00.000Z',
    };
    late String code;

    Future<dynamic> make() async {
      final (status, e) = await call('PUT', '/api/events/e1', body: details);
      expect(status, 200);
      code = e['code'] as String;
      return e;
    }

    Future<(int, dynamic)> join(String who, {bool shares = false}) => call(
      'POST',
      '/api/events/e1/join',
      as: who,
      body: {'code': code, 'shares': shares},
    );

    Future<(int, dynamic)> lap(String who, int us) => call(
      'PUT',
      '/api/events/e1/lap',
      as: who,
      body: {
        'us': us,
        'at': '2026-12-14T10:00:00.000Z',
        'data': base64Encode([1, 2, us % 256]),
      },
    );

    String idOf(dynamic event, String name) =>
        (event['members'] as List).firstWhere((m) => m['name'] == name)['id'];

    test('a pit plan is shared, nobody overwrites another change', () async {
      expect((await make())['pit'], containsPair('rev', 0));
      await join(ana);
      const path = '/api/events/e1/plan';
      Future<(int, dynamic)> put(int after, String name, {String? as}) => call(
        'PUT',
        path,
        as: as ?? 'vlad@example.com',
        body: {
          'after': after,
          'change': name,
          'plan': {'team': name},
        },
      );
      final waiting = call('GET', '$path?after=0&wait=20', as: ana);
      final (status, first) = await put(0, 'a');
      expect(status, 200);
      expect((await waiting).$2, first);
      expect(first['plan'], {'team': 'a'});
      // Ana did not see that one yet.
      expect((await put(0, 'b', as: ana)).$1, 409);
      final (_, second) = await put(first['rev'], 'b', as: ana);
      expect(second['rev'], greaterThan(first['rev']));
      expect(second['change'], 'b');

      expect((await call('GET', path, as: eve)).$1, 404);
      expect((await call('PUT', path, as: eve, body: {'a': 1})).$1, 404);
      expect((await call('PUT', path, body: {'after': 0})).$1, 400);
      final huge = {
        'after': second['rev'],
        'plan': {'team': 'x' * 200000},
      };
      expect((await call('PUT', path, body: huge)).$1, 400);
      expect((await call('GET', path)).$2, second);
    });

    test('pictures of the pit plan', () async {
      await make();
      await join(ana);
      const path = '/api/events/e1/photos/team';
      expect((await call('GET', path)).$1, 404);
      final (status, pit) = await call(
        'PUT',
        path,
        as: ana,
        body: {
          'data': base64Encode([1, 2, 3]),
        },
      );
      expect(status, 200);
      expect(pit['photos'], contains('team'));
      final file = File('${dir.path}/events/e1/team.jpg');
      expect(file.readAsBytesSync(), [1, 2, 3]);
      expect((await call('GET', path, as: eve)).$1, 404);
      final large = {'data': base64Encode(List.filled(500000, 1))};
      expect((await call('PUT', path, body: large)).$1, 413);
      expect((await call('DELETE', path)).$2['photos'], isEmpty);
      expect(file.existsSync(), isFalse);
    });

    test('only the team knows about one', () async {
      final e = await make();
      expect(code, matches(RegExp(r'^[A-Z2-9]{6}$')));
      expect(jsonEncode(e), isNot(contains('@')));
      expect(e['members'].single, containsPair('role', 'first'));

      expect((await call('GET', '/api/events', as: eve)).$2['events'], isEmpty);
      for (final (method, path, body) in [
        ('GET', '', null),
        ('PUT', '/beat', {'person': null}),
        ('PUT', '/shares', {'on': true}),
        ('GET', '/laps/x', null),
        ('POST', '/join', {'code': 'WRONG1'}),
        ('PUT', '/results/s1', {'laps': 1, 'at': '2027-01-23'}),
        ('DELETE', '', null),
      ]) {
        final (status, _) = await call(
          method,
          '/api/events/e1$path',
          as: eve,
          body: body,
        );
        expect(status, 404, reason: '$method $path');
      }
      expect(
        (await call('PUT', '/api/events/e1', as: eve, body: details)).$1,
        409,
      );
      expect((await call('GET', '/api/events')).$2['events'], hasLength(1));
    });

    test('joining with the code', () async {
      await make();
      final (_, seen) = await call(
        'GET',
        '/api/events/code/${code.toLowerCase()}',
        as: ana,
      );
      expect(seen, containsPair('name', 'Leiria night race'));
      expect(seen, containsPair('captain', 'vlad'));
      expect(seen, containsPair('people', 1));
      expect(seen, containsPair('joined', false));
      expect(seen, isNot(contains('code')));
      expect((await call('GET', '/api/events/code/AAAAAA')).$1, 404);
      expect((await join(ana)).$1, 200);
      final (_, again) = await join(ana);
      expect(again['members'], hasLength(2));

      // Kept across a restart.
      await http.close(force: true);
      await start();
      final (_, list) = await call('GET', '/api/events', as: ana);
      expect(list['events'][0]['members'], hasLength(2));
    });

    test('best laps are for the team, while they are shared', () async {
      await make();
      final (_, e) = await join(ana);
      final id = idOf(e, 'ana');
      expect((await lap(ana, 55000000)).$1, 409);
      expect(
        (await call('PUT', '/api/events/e1/beat', body: {'person': id})).$1,
        409,
      );

      await call('POST', '/api/events/e1/ask/$id');
      Future<dynamic> me() async =>
          ((await call('GET', '/api/events/e1', as: ana)).$2['members'] as List)
              .firstWhere((m) => m['me'] == true);
      expect((await me())['asked'], 'vlad');
      await call('PUT', '/api/events/e1/shares', as: ana, body: {'on': true});
      expect((await me())['asked'], isNull);
      expect((await lap(ana, 55000000)).$1, 200);
      final (_, chosen) = await call(
        'PUT',
        '/api/events/e1/beat',
        body: {'person': id},
      );
      expect(chosen['beat'], id);
      final note = access.note(email: 'vlad@example.com');
      final path = '/api/events/e1/laps/$id';
      expect((await raw('GET', path, note: note)).$2, [1, 2, 55000000 % 256]);
      expect((await call('GET', path, as: eve)).$1, 404);

      final (_, off) = await call(
        'PUT',
        '/api/events/e1/shares',
        as: ana,
        body: {'on': false},
      );
      expect(off['beat'], isNull);
      expect((await call('GET', path)).$1, 404);
      expect(File('${dir.path}/events/e1/$id.rbx').existsSync(), isFalse);
    });

    test('another track makes the laps useless', () async {
      await make();
      await call('PUT', '/api/events/e1/shares', body: {'on': true});
      await lap('vlad@example.com', 55000000);
      final (_, later) = await call(
        'PUT',
        '/api/events/e1',
        body: {...details, 'at': '2027-01-24T21:00:00.000Z'},
      );
      expect(later['members'][0]['lap'], isNotNull);
      expect(later['code'], code);
      final (_, moved) = await call(
        'PUT',
        '/api/events/e1',
        body: {...details, 'kart': '270 cc'},
      );
      expect(moved['members'][0]['lap'], isNull);
      expect(moved['members'][0]['shares'], isTrue);
    });

    test(
      'keeps the kind of event, also when an older app changes it',
      () async {
        expect((await make())['kind'], isNull);
        Future<(int, dynamic)> put(Map<String, Object?> more) =>
            call('PUT', '/api/events/e1', body: {...details, ...more});
        expect((await put({'kind': 'endurance'})).$2['kind'], 'endurance');
        expect((await put({'name': 'Day race'})).$2['kind'], 'endurance');
        expect((await put({'kind': 'race'})).$2['kind'], 'race');
        expect((await put({'kind': 'rally'})).$1, 400);
      },
    );

    test(
      'keeps the qualifying, also when an older app changes the event',
      () async {
        await make();
        Future<(int, dynamic)> put(Map<String, Object?> more) =>
            call('PUT', '/api/events/e1', body: {...details, ...more});
        const fifteen = {'ms': 900000, 'breakMs': 600000};
        expect((await put({'qualifying': fifteen})).$2['qualifying'], fifteen);
        expect((await put({'name': 'Day race'})).$2['qualifying'], fifteen);
        for (final wrong in [
          15,
          {'ms': 900000},
          {'ms': 0, 'breakMs': 0},
          {'ms': 900000, 'breakMs': -1},
        ]) {
          expect((await put({'qualifying': wrong})).$1, 400);
        }
        expect((await put({'qualifying': null})).$2['qualifying'], isNull);
      },
    );

    test('says who someone is on the leaderboard', () async {
      await make();
      final (_, e) = await join(ana);
      final id = idOf(e, 'ana');
      final path = '/api/events/e1/members/$id/board';
      Future<dynamic> board() async =>
          ((await call('GET', '/api/events/e1')).$2['members'] as List)
              .firstWhere((m) => m['id'] == id)['board'];
      const link = {'name': 'ANA S.', 'row': '12'};
      // Anyone in the team can, because Ana may be driving already.
      expect((await call('PUT', path, body: link)).$1, 200);
      expect(await board(), link);
      expect((await call('PUT', path, as: eve, body: link)).$1, 404);
      expect((await call('PUT', path, body: {'name': 5})).$1, 400);
      expect(
        (await call('PUT', path, body: {'name': 'x' * 81, 'row': ''})).$1,
        400,
      );

      await http.close(force: true);
      await start();
      expect(await board(), link);
      // Another kart is still the same leaderboard, another track is not.
      await call('PUT', '/api/events/e1', body: {...details, 'kart': null});
      expect(await board(), link);
      await call('PUT', path, body: {'name': null});
      expect(await board(), isNull);
      await call('PUT', path, body: link);
      await call(
        'PUT',
        '/api/events/e1',
        body: {
          ...details,
          'track': {'id': 'batalha'},
        },
      );
      expect(await board(), isNull);
    });

    test('roles, leaving and the end', () async {
      await make();
      final (_, e) = await join(ana);
      final id = idOf(e, 'ana'), captain = idOf(e, 'vlad');
      final (_, roles) = await call(
        'PUT',
        '/api/events/e1/members/$id',
        body: {'role': 'first'},
      );
      expect(
        [for (final m in roles['members']) m['role']],
        ['drives', 'first'],
      );
      expect(
        (await call('DELETE', '/api/events/e1/members/$captain', as: ana)).$1,
        409,
      );
      expect(
        (await call('DELETE', '/api/events/e1/members/$id', as: ana)).$1,
        200,
      );
      expect((await call('GET', '/api/events', as: ana)).$2['events'], isEmpty);
      await join(ana);
      expect((await call('DELETE', '/api/events/e1', as: ana)).$1, 404);
      expect((await call('DELETE', '/api/events/e1')).$1, 200);
      expect((await call('GET', '/api/events')).$2['events'], isEmpty);
    });

    test('results count once', () async {
      await make();
      await join(ana);
      final body = {
        'driver': null,
        'laps': 12,
        'bestUs': 55000000,
        'at': '2027-01-23T21:05:00.000Z',
      };
      await call('PUT', '/api/events/e1/results/s1', body: body);
      final (_, e) = await call(
        'PUT',
        '/api/events/e1/results/s1',
        body: {...body, 'laps': 13},
      );
      expect(e['results'].single, containsPair('laps', 13));
      expect(e['results'].single, containsPair('driver', 'vlad'));
      expect(e['results'].single, isNot(contains('qualifying')));
      final (_, q) = await call(
        'PUT',
        '/api/events/e1/results/s1',
        body: {...body, 'qualifying': true},
      );
      expect(q['results'].single, containsPair('qualifying', true));
      expect(
        (await call(
          'PUT',
          '/api/events/e1/results/s1',
          as: ana,
          body: body,
        )).$1,
        409,
      );
    });

    test('only the team can watch its drives', () async {
      await make();
      await join(ana);
      await call(
        'POST',
        '/api/live/d1',
        body: {
          'event': 'e1',
          'info': {'kart': '390 cc'},
          'now': {'quietMs': 0},
        },
      );
      Future<List<dynamic>> seenBy(String who) async =>
          (await call('GET', '/api/live', as: who)).$2['streams'] as List;
      expect((await seenBy(ana)).single, containsPair('event', 'e1'));
      expect(await seenBy(eve), isEmpty);
      expect((await call('GET', '/api/live/d1', as: ana)).$1, 200);
      expect((await call('GET', '/api/live/d1', as: eve)).$1, 404);
      // Nobody else once the event is gone.
      await call('DELETE', '/api/events/e1');
      expect(await seenBy(ana), isEmpty);
      expect(await seenBy('vlad@example.com'), hasLength(1));
    });

    test('only the team can tell its driver something', () async {
      await make();
      await join(ana);
      Future<Map<dynamic, dynamic>> kart([
        Map<String, Object> more = const {},
      ]) async =>
          (await call(
                'POST',
                '/api/live/d1',
                body: {
                  'event': 'e1',
                  'info': {'kart': '390 cc'},
                  ...more,
                },
              )).$2
              as Map;
      const box = {'title': ' Box ', 'text': 'Next lap', 'urgent': true};
      Future<int> say(String id, String? who, [Object body = box]) async =>
          (await call(
            'PUT',
            '/api/live/d1/messages/$id',
            as: who,
            body: body,
          )).$1;

      expect((await kart()).containsKey('messages'), isFalse);
      final rev = (await call('GET', '/api/live/d1', as: ana)).$2['rev'];
      expect(await say('m1', eve), 404);
      expect(await say('m1', null), 403);
      expect(await say('m1', ana, {'title': ' '}), 400);
      expect(await say('m1', ana, {'title': 'x' * 21}), 400);
      expect(await say('m1', ana, {'title': 'Box', 'text': 'x' * 81}), 400);
      expect((await kart()).containsKey('messages'), isFalse);

      expect(await say('m1', ana), 200);
      // The answer got lost, so the phone sends it again.
      expect(await say('m1', ana), 200);
      // The kart gets it until it says that it was on the screen.
      for (var i = 0; i < 2; i++) {
        final message = ((await kart())['messages'] as List).single as Map;
        expect(message.remove('ageMs'), lessThan(5000));
        expect(message, {
          'id': 'm1',
          'title': 'Box',
          'text': 'Next lap',
          'urgent': true,
        });
      }
      Future<Map<dynamic, dynamic>> seen(Object? after) async =>
          (await call('GET', '/api/live/d1?after=$after', as: ana)).$2 as Map;
      var news = await seen(rev);
      expect((news['messages'] as List).single['shown'], isFalse);
      expect((news['messages'] as List).single['by'], 'ana');
      expect(
        (await kart({
          'shown': ['m1', 'other'],
        })).containsKey('messages'),
        isFalse,
      );
      news = await seen(news['rev']);
      expect((news['messages'] as List).single['shown'], isTrue);
      // Nothing new about messages.
      await kart();
      expect((await seen(news['rev'])).containsKey('messages'), isFalse);

      await kart({'ended': true});
      expect(await say('m2', ana), 404);
    });

    test('nobody can write to a drive outside an event', () async {
      await call('POST', '/api/live/d1', body: {'info': <String, int>{}});
      for (final who in ['vlad@example.com', ana]) {
        expect(
          (await call(
            'PUT',
            '/api/live/d1/messages/m1',
            as: who,
            body: {'title': 'Box'},
          )).$1,
          404,
        );
      }
    });
  });
}
