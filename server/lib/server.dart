import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'access.dart';
import 'archive.dart';

class _Refusal implements Exception {
  const _Refusal(this.status, this.message);

  final int status;
  final String message;
}

/// The web service:
///   GET    /healthz                 no login, for Docker
///   GET    /api/me                  {email}
///   GET    /api/items               {KIND/ID: {rev, deleted, data}}
///   GET    /api/items/KIND/ID       the item
///   PUT    /api/items/KIND/ID       {rev}
///   DELETE /api/items/KIND/ID       {rev}
///   GET    /api/data/ID             the recording of a session
///   PUT    /api/data/ID
class KartommyServer {
  KartommyServer(this.guard, this.folder);

  final AccessGuard guard;
  final Directory folder;

  static const maxItem = 1024 * 1024;

  /// About twelve hours of driving, and the most Cloudflare lets through.
  static const maxData = 100 * 1000 * 1000;

  final Map<String, Future<Archive>> _archives = {};

  Future<HttpServer> start(Object address, int port) async {
    final server = await HttpServer.bind(address, port);
    server.idleTimeout = const Duration(minutes: 2);
    server.listen((request) => unawaited(_handle(request)));
    return server;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      await _route(request);
    } on _Refusal catch (e) {
      response.statusCode = e.status;
      _json(response, {'error': e.message});
    } catch (e, stack) {
      stderr.writeln('${request.method} ${request.uri.path}: $e\n$stack');
      try {
        response.statusCode = HttpStatus.internalServerError;
        _json(response, {'error': 'The server could not do this'});
      } catch (_) {
        // Part of the answer was already on its way.
      }
    }
    try {
      await response.close();
    } catch (_) {
      // The phone went away.
    }
  }

  static void _json(HttpResponse response, Object value) {
    response.headers
      ..contentType = ContentType.json
      ..set('cache-control', 'no-store')
      ..set('x-content-type-options', 'nosniff');
    response.write(jsonEncode(value));
  }

  Future<void> _route(HttpRequest request) async {
    final path = request.uri.pathSegments;
    final response = request.response;
    if (path.length == 1 && path[0] == 'healthz') {
      return _json(response, {'ok': true});
    }
    final String email;
    try {
      email = await guard.email(request.headers.value(AccessGuard.header));
    } on NotAllowed catch (e) {
      stderr.writeln('Refused: ${e.reason}');
      throw _Refusal(403, e.reason);
    }
    final archive = await _open(email);
    switch ((request.method, path)) {
      case ('GET', ['api', 'me']):
        _json(response, {'email': email});
      case ('GET', ['api', 'items']):
        _json(response, archive.index());
      case (final method, ['api', 'items', final kind, final id])
          when Archive.kinds.contains(kind) && Archive.validId(id):
        await _item(method, archive, '$kind/$id', request);
      case (final method, ['api', 'data', final id]) when Archive.validId(id):
        await _data(method, archive, id, request);
      default:
        throw const _Refusal(404, 'No such address');
    }
  }

  Future<void> _item(
    String method,
    Archive archive,
    String key,
    HttpRequest request,
  ) async {
    switch (method) {
      case 'GET':
        final value = archive[key]?.value;
        if (value == null) throw const _Refusal(404, 'Not here');
        _json(request.response, value);
      case 'PUT':
        final bytes = BytesBuilder(copy: false);
        await _limited(request, maxItem).forEach(bytes.add);
        final Object? value;
        try {
          value = jsonDecode(utf8.decode(bytes.takeBytes()));
        } on FormatException {
          throw const _Refusal(400, 'Not JSON');
        }
        if (value is! Map) throw const _Refusal(400, 'Not an object');
        _json(request.response, {'rev': await archive.put(key, value)});
      case 'DELETE':
        _json(request.response, {'rev': await archive.put(key, null)});
      default:
        throw const _Refusal(405, 'Not possible here');
    }
  }

  Future<void> _data(
    String method,
    Archive archive,
    String id,
    HttpRequest request,
  ) async {
    switch (method) {
      case 'GET':
        final file = archive.data(id);
        if (!await file.exists()) throw const _Refusal(404, 'Not here');
        request.response.headers
          ..contentType = ContentType.binary
          ..contentLength = await file.length();
        await request.response.addStream(file.openRead());
      case 'PUT':
        await archive.putData(id, _limited(request, maxData));
        _json(request.response, {'ok': true});
      default:
        throw const _Refusal(405, 'Not possible here');
    }
  }

  static Stream<List<int>> _limited(HttpRequest request, int most) async* {
    if (request.contentLength > most) throw const _Refusal(413, 'Too large');
    var total = 0;
    await for (final part in request) {
      total += part.length;
      if (total > most) throw const _Refusal(413, 'Too large');
      yield part;
    }
  }

  Future<Archive> _open(String email) {
    // The address is used as the folder name, so that you can tell whose it is.
    if (!RegExp(r'^[a-z0-9._+-]{1,100}@[a-z0-9.-]{1,100}$').hasMatch(email)) {
      throw const _Refusal(403, 'This email address is not supported');
    }
    return _archives[email] ??= Archive.open(Directory('${folder.path}/$email'))
        .onError((Object e, StackTrace s) {
          _archives.remove(email);
          Error.throwWithStackTrace(e, s);
        });
  }
}
