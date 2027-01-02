import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:kartommy_recording/recording.dart';

import 'access_login.dart';

/// What the server has under one key.
class RemoteItem {
  const RemoteItem(
    this.rev, {
    this.deleted = false,
    this.hasData = false,
    this.removed = false,
  });

  final int rev;
  final bool deleted, hasData;

  /// The user took the recording off the server, and keeps it on their phones.
  final bool removed;
}

/// The room that the user's tracks and sessions take on the server.
class CloudStorage {
  CloudStorage({
    required this.used,
    this.limit,
    Map<String, int>? sizes,
    this.canRemove = false,
    this.left,
    this.support,
  }) : sizes = sizes ?? {};

  /// In bytes.
  int used;

  /// Null when there is none.
  final int? limit;

  /// By session. A recording is packed there, so it takes less than here.
  final Map<String, int> sizes;

  /// Whether it can keep a session without its recording. Not before 1.46.
  final bool canRemove;

  /// What everyone together can still put on the server, in bytes. Null when it
  /// has no limit, or does not tell. Not before 1.57.
  int? left;

  /// Where people can help to pay for the server.
  final Uri? support;

  /// Not even a short session fits any more.
  bool get serverFull => left != null && left! < 500 * 1000;

  bool fitsUser(int size) => limit == null || used + size <= limit!;
  bool fits(int size) => fitsUser(size) && (left == null || size <= left!);

  void add(String session, int size) {
    remove(session);
    sizes[session] = size;
    used += size;
    if (left case final room?) left = max(0, room - size);
  }

  void remove(String session) {
    final size = sizes.remove(session) ?? 0;
    used -= size;
    if (left case final room?) left = room + size;
  }

  Map<String, dynamic> toJson() => {
    'used': used,
    'limit': limit,
    'sizes': sizes,
    'canRemove': canRemove,
    'left': ?left,
    'support': ?support?.toString(),
  };

  factory CloudStorage.fromJson(Map<String, dynamic> j) => CloudStorage(
    used: j['used'] as int,
    limit: j['limit'] as int?,
    canRemove: j['canRemove'] == true,
    left: j['left'] as int?,
    support: switch (Uri.tryParse(j['support'] as String? ?? '')) {
      final uri? when uri.isScheme('https') && uri.host.isNotEmpty => uri,
      _ => null,
    },
    sizes: {
      for (final MapEntry(:key, :value) in (j['sizes'] as Map).entries)
        key as String: value as int,
    },
  );
}

/// The server did not want one particular item. The others can still go on.
class ItemRefused implements Exception {
  const ItemRefused(this.key, this.status, [this.reason]);

  final String key;
  final int status;

  /// Why, in the words of the server.
  final String? reason;

  @override
  String toString() => '$key: status $status';
}

/// The whole server has no room, whatever the user deletes.
class ServerFull extends ItemRefused {
  const ServerFull(super.key, super.status, [super.reason]);
}

/// Talks to the server. The addresses are listed in server/lib/server.dart.
class SyncServer {
  SyncServer(AccessLogin this.login, this.client, {HttpClient? tokens})
    : address = login.server,
      _tokens = tokens ?? client;

  /// Without an account, for what the server gives to everyone.
  SyncServer.guest(this.address, this.client) : login = null, _tokens = client;

  final Uri address;
  final AccessLogin? login;
  final HttpClient client;

  /// Renews the login. Its own when [client] may be closed at any moment: an
  /// answer with new tokens must not get lost, because the old ones may not work
  /// any more.
  final HttpClient _tokens;

  /// Who is signed in, and which version the server runs. Servers from before
  /// 1.25.0 do not tell their version.
  Future<({String email, String? version})> me() async {
    final json = await _json(await _open('GET', '/api/me'));
    final version = json['version'];
    return (
      email: json['email'] as String,
      version: version is String && version.isNotEmpty ? version : null,
    );
  }

  /// Deletes the account with everything in it.
  Future<void> deleteAccount() async =>
      (await _open('DELETE', '/api/me', item: 'account')).drain<void>();

  Future<Map<String, RemoteItem>> items() async => {
    for (final MapEntry(:key, :value) in (await _json(
      await _open('GET', '/api/items'),
    )).entries)
      key: RemoteItem(
        value['rev'] as int,
        deleted: value['deleted'] as bool,
        hasData: value['data'] == true && value['removed'] != true,
        removed: value['removed'] == true,
      ),
  };

  Future<Map<String, dynamic>> get(String key) async =>
      _json(await _open('GET', '/api/items/$key', item: key));

  Future<int> put(String key, String json) async =>
      (await _json(
            await _open(
              'PUT',
              '/api/items/$key',
              item: key,
              length: utf8.encode(json).length,
              body: () => Stream.value(utf8.encode(json)),
            ),
          ))['rev']
          as int;

  Future<void> delete(String key) async =>
      (await _open('DELETE', '/api/items/$key', item: key)).drain<void>();

  /// Null when the server is from before 1.45. It also cannot take packed
  /// recordings then.
  Future<CloudStorage?> storage() async {
    try {
      return CloudStorage.fromJson(
        await _json(
          await _open('GET', '/api/storage?server=1', item: 'storage'),
        ),
      );
    } on ItemRefused catch (e) {
      if (e.status != HttpStatus.notFound) rethrow;
      return null;
    }
  }

  Future<Stream<List<int>>> data(String id) async => _unpacked(
    await _open('GET', '/api/data/$id?as=packed', item: 'session/$id'),
  );

  /// Sends the recording as it is on the phone.
  Future<void> putData(String id, File file) async =>
      _putData(id, await file.length(), file.openRead);

  Future<void> putPacked(String id, Uint8List packed) =>
      _putData(id, packed.length, () => Stream.value(packed));

  Future<void> _putData(
    String id,
    int length,
    Stream<List<int>> Function() body,
  ) async => (await _open(
    'PUT',
    '/api/data/$id',
    item: 'session/$id',
    length: length,
    body: body,
  )).drain<void>();

  /// An older server sends the recording as it was.
  static Future<Stream<List<int>>> _unpacked(HttpClientResponse r) async {
    if (r.headers.contentType?.mimeType != 'application/x-kartommy-packed') {
      return r;
    }
    final packed = BytesBuilder(copy: false);
    await r.forEach(packed.add);
    return Stream.value(await _unpack(packed.takeBytes()));
  }

  /// Beside the app, because a long session takes a moment.
  static Future<Uint8List> _unpack(Uint8List packed) =>
      Isolate.run(() => unpack(packed));

  /// The friends with what they share, open requests, and the user's own name
  /// and code.
  Future<Map<String, dynamic>> people() async =>
      _json(await _open('GET', '/api/people', item: 'people'));

  /// Whose code it is, and how they stand to the user.
  Future<Map<String, dynamic>> personByCode(String code) async =>
      _json(await _open('GET', '/api/friends/code/$code', item: 'code'));

  /// Changes something about friends, see server/lib/server.dart.
  Future<void> changeFriends(String method, String path) async => (await _open(
    method,
    '/api/friends/$path',
    item: 'friends',
  )).drain<void>();

  Future<Stream<List<int>>> sharedData(String person, String id) async =>
      _unpacked(
        await _open(
          'GET',
          '/api/people/$person/data/$id?as=packed',
          item: 'session/$id',
        ),
      );

  /// The leaderboards of published laps for one layout of a track.
  Future<Map<String, dynamic>> lapBoards(String track) async => _json(
    await _open('GET', '/api/laps/${Uri.encodeComponent(track)}', item: 'laps'),
  );

  Future<Stream<List<int>>> boardLap(
    String track,
    String person,
    String session,
    int from,
  ) => _open(
    'GET',
    '/api/laps/${Uri.encodeComponent(track)}/$person/$session/$from',
    item: 'laps',
  );

  /// The officially supported tracks, in short.
  Future<Map<String, dynamic>> tracks() async =>
      _json(await _open('GET', '/api/tracks', item: 'tracks'));

  Future<Map<String, dynamic>> track(String id) async =>
      _json(await _open('GET', '/api/tracks/$id', item: 'tracks'));

  /// The tracks that were sent in: the user's own, and for an admin those that
  /// wait for a review.
  Future<Map<String, dynamic>> submissions() async =>
      _json(await _open('GET', '/api/submissions', item: 'submissions'));

  /// Sends a track in, answers one or changes the list, see
  /// server/lib/server.dart.
  Future<void> changeTracks(
    String method,
    String path, [
    Object value = const <String, Object>{},
  ]) async => (await _send(method, '/api/$path', value)).drain<void>();

  /// What the user offers to friends, and what friends offer to the user.
  Future<Map<String, dynamic>> transfers() async =>
      _json(await _open('GET', '/api/transfers', item: 'transfers'));

  Future<void> offer(String id, Map<String, dynamic> transfer) async {
    final body = utf8.encode(jsonEncode(transfer));
    await (await _open(
      'PUT',
      '/api/transfers/$id',
      item: 'transfer/$id',
      length: body.length,
      body: () => Stream.value(body),
    )).drain<void>();
  }

  Future<void> offerData(String id, List<int> recording) async => (await _open(
    'PUT',
    '/api/transfers/$id/data',
    item: 'transfer/$id',
    length: recording.length,
    body: () => Stream.value(recording),
  )).drain<void>();

  Future<void> answer(String id, {required bool accept}) async => (await _open(
    'POST',
    '/api/transfers/$id/${accept ? 'accept' : 'decline'}',
    item: 'transfer/$id',
  )).drain<void>();

  /// Takes an offer back, or tells that the part was [handedOver].
  Future<void> endTransfer(String id, {bool handedOver = false}) async =>
      (await _open(
        'DELETE',
        '/api/transfers/$id${handedOver ? '?state=accepted' : ''}',
        item: 'transfer/$id',
      )).drain<void>();

  /// The profile of a friend, or of anyone who made it public.
  Future<Map<String, dynamic>> person(String id) async =>
      _json(await _open('GET', '/api/people/$id', item: 'person'));

  /// The picture in such a profile.
  Future<Stream<List<int>>> face(String person) =>
      _open('GET', '/api/people/$person/photo', item: 'face');

  /// Changes what friends see, and returns it as the server keeps it.
  Future<Map<String, dynamic>> setProfile(Map<String, Object?> profile) async =>
      _json(await _send('PUT', '/api/profile', profile));

  /// Returns the name as the server keeps it.
  Future<String> rename(String name) async {
    final body = utf8.encode(jsonEncode({'name': name}));
    return (await _json(
          await _open(
            'PUT',
            '/api/name',
            item: 'name',
            length: body.length,
            body: () => Stream.value(body),
          ),
        ))['name']
        as String;
  }

  /// Who can be watched right now.
  Future<Map<String, dynamic>> liveStreams() async =>
      _json(await _open('GET', '/api/live', item: 'live'));

  /// Sends news of a drive to those who watch.
  Future<Map<String, dynamic>> sendLive(
    String id,
    Map<String, dynamic> news,
  ) async {
    final body = utf8.encode(jsonEncode(news));
    return _json(
      await _open(
        'POST',
        '/api/live/$id',
        item: 'live/$id',
        length: body.length,
        body: () => Stream.value(body),
      ),
    );
  }

  /// News of a drive after revision [after]. The server waits for it for up to
  /// [wait].
  Future<Map<String, dynamic>> watchLive(
    String id, {
    required int after,
    required Duration wait,
    required String by,
  }) async => _json(
    await _open(
      'GET',
      '/api/live/$id?after=$after&wait=${wait.inSeconds}&by=$by',
      item: 'live/$id',
    ),
  );

  /// Tells the driver of a drive something. The same [id] again changes nothing.
  Future<void> message(
    String drive,
    String id,
    Map<String, dynamic> message,
  ) async => (await _send(
    'PUT',
    '/api/live/$drive/messages/$id',
    message,
  )).drain<void>();

  Future<HttpClientResponse> _send(String method, String path, Object value) {
    final body = utf8.encode(jsonEncode(value));
    return _open(
      method,
      path,
      item: 'event',
      length: body.length,
      body: () => Stream.value(body),
    );
  }

  Future<Map<String, dynamic>> events() async =>
      _json(await _open('GET', '/api/events', item: 'events'));

  /// What someone sees of an event before joining it.
  Future<Map<String, dynamic>> eventByCode(String code) async =>
      _json(await _open('GET', '/api/events/code/$code', item: 'event'));

  /// Changes something about an event and returns it as it is then.
  Future<Map<String, dynamic>> changeEvent(
    String method,
    String path, [
    Object value = const <String, Object>{},
  ]) async => _json(await _send(method, '/api/events/$path', value));

  Future<Stream<List<int>>> eventLap(String event, String person) =>
      _open('GET', '/api/events/$event/laps/$person', item: 'event');

  /// The pit plan. The server waits for one after revision [after] for up to
  /// [wait].
  Future<Map<String, dynamic>> pitPlan(
    String event, {
    int after = -1,
    Duration wait = Duration.zero,
  }) async => _json(
    await _open(
      'GET',
      '/api/events/$event/plan?after=$after&wait=${wait.inSeconds}',
      item: 'plan',
    ),
  );

  Future<Stream<List<int>>> eventPhoto(String event, String photo) =>
      _open('GET', '/api/events/$event/photos/$photo', item: 'photo');

  /// The server says why, Cloudflare in front of it with a page of its own.
  static String? _reason(String text) => _field(text, 'error');

  static String? _field(String text, String name) {
    try {
      final reason = (jsonDecode(text) as Map)[name];
      if (reason is String) return reason;
    } catch (_) {
      // Not from the server.
    }
    return null;
  }

  static Future<Map<String, dynamic>> _json(HttpClientResponse r) async =>
      jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;

  Future<HttpClientResponse> _open(
    String method,
    String path, {
    String? item,
    int length = 0,
    Stream<List<int>> Function()? body,
  }) async {
    for (var renew = false; ; renew = true) {
      final token = await login?.token(_tokens, renew: renew);
      final request = await client.openUrl(method, address.resolve(path));
      request
        ..followRedirects = false
        ..headers.set('accept', 'application/json')
        ..contentLength = length;
      if (token != null) {
        request.headers.set('authorization', 'Bearer $token');
      }
      if (body != null) {
        request.headers.contentType = ContentType.binary;
        await request.addStream(body());
      }
      final response = await request.close().timeout(
        const Duration(minutes: 2),
      );
      final status = response.statusCode;
      if (status == 200) return response;
      final text = await utf8.decodeStream(response).catchError((_) => '');
      if (login == null && const {302, 401, 403}.contains(status)) {
        throw const SyncProblem('This server asks you to sign in first.');
      }
      if (status == 401 && !renew) continue;
      if (status == 401 || status == 302) throw const SignInNeeded();
      if (status == 403) {
        throw SyncProblem(switch (_reason(text)) {
          final reason? => 'Your server refused the login. $reason',
          null => 'The server does not allow this account.',
        });
      }
      if (_field(text, 'code') == 'server_full') {
        throw ServerFull(item ?? path, status, _reason(text));
      }
      if (item != null && status >= 400 && status < 500 && status != 429) {
        throw ItemRefused(item, status, _reason(text));
      }
      if (status == 429 || _field(text, 'code') == 'busy') {
        throw const ServerDown(
          'The server is too busy right now. Everything is safe on this phone.',
        );
      }
      // Cloudflare answers with these when the server does not.
      if (const {502, 503, 504, 530}.contains(status) ||
          status >= 520 && status <= 524) {
        throw const ServerDown(
          'The server is down right now. Everything is safe on this phone.',
        );
      }
      throw SyncProblem('Your server answered with error $status.');
    }
  }
}
