import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'access.dart';
import 'accounts.dart';
import 'archive.dart';
import 'disk.dart';
import 'events.dart';
import 'friends.dart';
import 'laps.dart';
import 'live.dart';
import 'profile.dart';
import 'sign_in.dart';
import 'tracks.dart';
import 'transfers.dart';

/// How many bytes each person can keep. Null is without a limit.
class StorageLimits {
  const StorageLimits([this.standard, this.others = const {}, this.server]);

  /// For everything that all people together keep.
  final int? server;

  final int? standard;

  /// For those with another limit, by email address in small letters.
  final Map<String, int?> others;

  int? of(String email) => others.containsKey(email) ? others[email] : standard;

  /// From the settings: [standard] is a number of MB, and [others] is like
  /// "a@example.com=500, b@example.com=0", where 0 is without a limit.
  /// [server] is for everyone together, in GB such as "6" or "7.5".
  static StorageLimits parse(
    String standard,
    String others, [
    String server = '',
  ]) {
    final gb = server.trim().isEmpty ? 0.0 : double.parse(server.trim());
    if (!gb.isFinite || gb < 0) throw FormatException('Not a size', server);

    int? bytes(String text) {
      final mb = int.parse(text.trim());
      if (mb < 0) throw FormatException('Not a size', text);
      return mb == 0 ? null : mb * 1000 * 1000;
    }

    final some = <String, int?>{};
    for (final part in others.toLowerCase().split(RegExp(r'[\s,;]+'))) {
      if (part.isEmpty) continue;
      if (part.split('=') case [final email, final size]) {
        some[email] = bytes(size);
      } else {
        throw FormatException('Not like a@example.com=500', part);
      }
    }
    return StorageLimits(
      standard.trim().isEmpty ? null : bytes(standard),
      some,
      gb == 0 ? null : (gb * 1e9).round(),
    );
  }
}

class _Refusal implements Exception {
  const _Refusal(this.status, this.message, [this.code]);

  final int status;
  final String message;

  /// For the app, which says more about some of them.
  final String? code;
}

/// The web service:
///   GET    /healthz                 no login, for update.sh: {ok, version, busy}
///   GET    /                        no login: what this is, for people
///   GET    /.well-known/microsoft-identity-association.json
///                                   no login: whose application it is there
///   GET    /signin                  no login: sends the browser on to the app
///   *      /oauth/..., /.well-known/oauth-authorization-server
///                                   no login: signing in, see sign_in.dart
///   GET    /api/me                  {email, version}
///   DELETE /api/me                  deletes the account with everything that
///                                   belongs to it, for good. Not when the person
///                                   came through Cloudflare Access
///   GET    /api/items               {KIND/ID: {rev, deleted, data}}
///   GET    /api/items/KIND/ID       the item
///   PUT    /api/items/KIND/ID       {rev}
///   DELETE /api/items/KIND/ID       {rev}
///   GET    /api/data/ID             the recording of a session
///   PUT    /api/data/ID             as it is, or packed (recording/), and 409
///                                   when the person has no room left
///   GET    /api/storage             {used, limit, sizes: {ID: bytes}}: the room
///                                   that everything of the person takes, and
///                                   each recording. No limit is null. With
///                                   ?server=1 also {left, support}: what still
///                                   fits on the whole server, or null, and
///                                   where people can support it, or null.
///                                   Without that the limit is lowered to what
///                                   fits, for phones from before 1.57.
///                                   "canRemove": a session with "cloud": false
///                                   keeps its summary here, not its recording
///   GET    /api/tracks              {tracks}: the officially supported ones, in short
///   GET    /api/tracks/ID           one of them. Both need no login, unless the
///                                   server leaves that to Cloudflare Access
///   DELETE /api/tracks/ID           an admin takes it off the list
///   POST   /api/tracks/ID/back      an admin brings the version before back
///   GET    /api/submissions         {admin, mine, waiting}: tracks that were sent
///                                   in. Only admins get those of others
///   PUT    /api/submissions/TRACK   sends one in, or again: {track, note}
///   DELETE /api/submissions/TRACK   takes it back
///   POST   /api/submissions/ID/approve    an admin puts it on the list: {rev,
///                                   track}, the track only when corrected
///   POST   /api/submissions/ID/return     or sends it back: {rev, reason}
///   GET    /api/people              {id, name, profile: {links, photo, track,
///                                   public}, code,
///                                   people: [{id, name, links, photo, sessions}],
///                                   received, sent}: friends and what they
///                                   share, and open requests: [{id, name}].
///                                   "photo" goes up with every other picture
///   PUT    /api/profile             {name, links: {SITE: address}, track: {id,
///                                   name}, public, photo}: the picture in
///                                   Base64, null to remove it, or left out to
///                                   keep it
///   GET    /api/people/ID           the profile of a friend, or of anyone who
///                                   made it public: {id, name, tie, links,
///                                   photo, track}
///   GET    /api/people/ID/photo     its picture
///   GET    /api/friends/code/CODE   whose code it is: {id, name, tie}
///   POST   /api/friends/code/CODE   sends that person a friend request
///   POST   /api/friends/ID/accept, /api/friends/ID/decline
///   DELETE /api/friends/ID          ends it, or takes a request back
///   PUT    /api/name                {name}, for phones from before 1.50
///   GET    /api/people/ID/data/ID   the recording of a friend's shared session
///   GET    /api/laps/TRACK          {boards: [{kart, weather, laps}]}: the fastest
///                                   published laps of a layout, up to 20 each
///   GET    /api/laps/TRACK/PERSON/SESSION/FROM  the recording of one of them
///   GET    /api/transfers           {sent, received}
///   PUT    /api/transfers/ID        offers a session to a friend or a teammate:
///                                   {to, session, fromUs, toUs, info}
///   DELETE /api/transfers/ID        takes it back; with ?state=accepted the
///                                   sender confirms that it was accepted
///   PUT    /api/transfers/ID/data   its recording
///   POST   /api/transfers/ID/accept, /api/transfers/ID/decline
///   GET    /api/live                {streams}: the friends and teammates who
///                                   can be watched right now
///   POST   /api/live/ID             the phone in the kart sends news of a drive:
///                                   {info, event, now, points, shown, ended}.
///                                   The answer has messages for the driver
///   PUT    /api/live/ID/messages/ID the team tells the driver something:
///                                   {title, text, urgent}
///   GET    /api/live/ID             news after ?after=REV, which it waits for up
///                                   to ?wait=SECONDS. ?by= tells viewers apart
///   GET    /api/events              {events}: those whose team the person is in
///   PUT    /api/events/ID           makes or changes one: {name, kind, track, kart,
///                                   at, qualifying: {ms, breakMs} or null}
///   DELETE /api/events/ID           for its captain
///   GET    /api/events/code/CODE    what someone sees before joining
///   POST   /api/events/ID/join      {code, shares}
///   PUT    /api/events/ID/beat      whose lap to compare with: {person}
///   PUT    /api/events/ID/shares    whether the team gets the best lap: {on}
///   PUT    /api/events/ID/lap       that lap: {us, at, simulated, data}
///   GET    /api/events/ID/laps/PERSON     its recording
///   POST   /api/events/ID/ask/PERSON      asks for a best lap
///   PUT    /api/events/ID/members/PERSON  {role}
///   PUT    /api/events/ID/members/PERSON/board  who that is on the track's own
///                                   leaderboard: {name, row}, or name null
///   DELETE /api/events/ID/members/PERSON  leaves, or takes someone out
///   GET    /api/events/ID/plan      the pit plan: {rev, change, plan, photos}. With
///                                   ?after=REV&wait=SECONDS it waits for news
///   PUT    /api/events/ID/plan      {after, change, plan}. Refused when it is not
///                                   based on the latest revision
///   GET    /api/events/ID/photos/ID a picture of a driver or the team
///   PUT    /api/events/ID/photos/ID {data}
///   DELETE /api/events/ID/photos/ID
///   PUT    /api/events/ID/results/ID      a drive: {driver, laps, bestUs, at,
///                                   qualifying}
///
/// With ?as=packed a recording may come packed, which its content type says.
/// Phones from before 1.45 do not ask for that and get it as it was.
///
/// An answer that refuses is {error, code}. The code is "server_full" when the
/// whole server has no room left (409), "busy" when there are too many requests
/// (429 for one person, 503 for everybody), or missing.
///
/// Those in BLOCKED can only delete their account.
///
/// Admins are the email addresses in ADMINS. For anyone else their addresses do
/// not exist.
///
/// Everything belongs to the person who is logged in, except what friends share
/// under /api/people, what is offered to that person under /api/transfers, live
/// drives of friends, and the events of their teams. A session is shared when it
/// says so itself: "shared". Its fastest laps are on the leaderboard while it says
/// "published", with where they are in the recording. A live drive that belongs to an event is only for its
/// team, and only that team can send its driver messages.
class KartommyServer {
  KartommyServer(
    this.guard,
    this.folder, {
    this.version = '',
    this.tracks,
    this.admins = const {},
    this.storage = const StorageLimits(),
    this.signIn,
    this.blocked = const {},
    this.support,
    Pace? pace,
    this.maxAtOnce = 300,
  }) : pace = pace ?? Pace(),
       _disk = Disk(folder, storage.server),
       assert(guard != null || signIn != null);

  /// The address that opens the app on the phone, at the end of a sign-in.
  static const appSignIn = SignIn.app;

  /// Lets in who comes through Cloudflare Access, where that is used.
  final AccessGuard? guard;

  /// The login of the server itself. Both at once is fine, for the move from
  /// one to the other.
  final SignInSettings? signIn;
  final Directory folder;

  /// Such as "1.25.0 (ea8d819)", empty when it was built by hand.
  final String version;

  /// The officially supported tracks. They come with the server.
  final Directory? tracks;

  /// The email addresses, in small letters, of those who approve tracks.
  final Set<String> admins;

  /// How much room each person has, and all of them together.
  final StorageLimits storage;
  final Disk _disk;

  /// Who is kept out: email addresses, or the names of folders.
  final Set<String> blocked;

  /// Where people can help to pay for the server. The app then has a button.
  final Uri? support;

  final Pace pace;

  /// How many requests are answered at the same time, without those that wait
  /// for news, and how many of them can be of one person.
  final int maxAtOnce;
  static const _maxOfOne = 20;
  int _atOnce = 0;
  final _ofOne = <String, int>{};

  // Never mistaken for a person's folder, because these have no @.
  late final Future<SupportedTracks> _tracks = SupportedTracks.load(
    tracks ?? Directory('tracks'),
    Directory('${folder.path}/supported'),
  );
  late final Future<Submissions> _submissions = _tracks.then(
    (tracks) => Submissions.open(
      Directory('${folder.path}/submissions'),
      tracks,
      _personId,
    ),
  );

  static const maxName = 40;
  static const maxItem = 1024 * 1024;

  /// About twelve hours of driving when it is not packed, and the most that
  /// Cloudflare lets through.
  static const maxData = Archive.maxLength;

  final Map<String, Future<Archive>> _archives = {};
  final _live = LiveStreams();

  late final Future<Accounts> _accounts = _emails().then(
    (people) => Accounts.open(folder, people),
  );
  late final Future<SignIn> _signIn = _accounts.then(
    (accounts) => SignIn(
      signIn!,
      accounts,
      admins: admins,
      blocked: blocked,
      personByCode: (code) async => (await _friends).byCode(code),
      welcome: _welcome,
    ),
  );

  /// Gives somebody new a name, and asks the friend who let them in.
  Future<void> _welcome(
    String who,
    String? name,
    String? friend, {
    required bool public,
  }) async {
    final archive = await _open(who);
    // Before anybody can look.
    await archive.setPublic(public);
    if (name != null && archive.name == null) {
      final clean = name.replaceAll(RegExp(r'[\x00-\x1f\x7f\s]+'), ' ').trim();
      if (clean.isNotEmpty) {
        await archive.rename(String.fromCharCodes(clean.runes.take(maxName)));
      }
    }
    final friends = await _friends;
    await friends.meet(who);
    if (friend != null) await friends.ask(who, friend);
  }

  Future<HttpServer> start(Object address, int port) async {
    await Accounts.cleanUp(folder);
    // Before the first new person comes in.
    await _friends;
    if (signIn != null) await _signIn;
    final server = await HttpServer.bind(address, port);
    server.idleTimeout = const Duration(minutes: 2);
    server.listen((request) => unawaited(_handle(request)));
    unawaited(_packAll());
    return server;
  }

  /// What came in before the server could pack.
  Future<void> _packAll() async {
    try {
      for (final email in await _emails()) {
        await (await _open(email)).packAll();
      }
    } catch (e) {
      stderr.writeln('Not everything could be packed: $e');
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    // The update script asks for /healthz, and must get an answer.
    final counts =
        request.uri.path != '/healthz' &&
        !request.uri.queryParameters.containsKey('wait');
    if (counts) _atOnce++;
    try {
      if (counts && _atOnce > maxAtOnce) throw _busy(503);
      await _route(request);
    } on _Refusal catch (e) {
      response.statusCode = e.status;
      if (e.code == 'busy') response.headers.set('retry-after', '60');
      _json(response, {'error': e.message, 'code': ?e.code});
    } catch (e, stack) {
      stderr.writeln('${request.method} ${request.uri.path}: $e\n$stack');
      try {
        response.statusCode = HttpStatus.internalServerError;
        _json(response, {'error': 'The server could not do this'});
      } catch (_) {
        // Part of the answer was already on its way.
      }
    } finally {
      if (counts) _atOnce--;
    }
    try {
      await response.close();
    } catch (_) {
      // The phone went away.
    }
  }

  static _Refusal _busy(int status) => _Refusal(
    status,
    status == 429
        ? 'Too many requests from this account. Try again in a minute.'
        : 'The server is too busy right now. Try again in a minute.',
    'busy',
  );

  static const _serverFull = _Refusal(
    409,
    'The server has no room for more right now.',
    'server_full',
  );

  /// Whose accounts are kept out. Those from Microsoft have a folder that is not
  /// called after their address.
  late final Future<Set<String>> _blockedPeople = () async {
    if (blocked.isEmpty) return const <String>{};
    final accounts = await _accounts;
    return {
      for (final who in await _emails())
        if (blocked.contains(who) ||
            blocked.contains((await accounts.label(who)).split(' ').first))
          who,
    };
  }();

  /// Whether a request keeps something here. Null when not, and true when it is
  /// small, so that it is still fine when nothing big fits any more.
  static bool? _keepsSmall(String method, List<String> path) =>
      switch ((method, path)) {
        ('PUT', ['api', 'data', _]) ||
        ('PUT', ['api', 'transfers', _, 'data']) ||
        ('PUT', ['api', 'submissions', _]) ||
        ('PUT', ['api', 'events', _, 'lap' || 'photos', ...]) => false,
        ('PUT', ['api', 'items' || 'transfers' || 'profile', ...]) => true,
        ('PUT' || 'POST', ['api', 'events', ...]) => true,
        _ => null,
      };

  /// Runs [answer] when what comes with the request still fits on the server.
  Future<void> _ifItFits(
    HttpRequest request,
    List<String> path,
    Future<void> Function() answer,
  ) async {
    final small = _keepsSmall(request.method, path);
    if (small == null) return answer();
    final bytes = max(0, request.contentLength);
    if (!await _disk.take(bytes, small: small)) throw _serverFull;
    try {
      await answer();
    } catch (_) {
      _disk.back(bytes);
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _track(String id) async =>
      (await _tracks)[id] ?? (throw const _Refusal(404, 'Not supported'));

  /// Those whose account is being deleted right now.
  final _leaving = <String>{};

  /// Deletes an account. First what is elsewhere, so that the person can try
  /// again when something goes wrong.
  Future<void> _delete(String who) async {
    if (!_leaving.add(who)) throw const _Refusal(409, 'Already under way');
    try {
      await (await _events).forget(who);
      await (await _transfers).forget(who);
      await (await _submissions).forget(who);
      _live.forget(who);
      await (await _accounts).delete(who);
    } finally {
      if (!await Directory('${folder.path}/$who').exists()) {
        _archives.remove(who);
        await (await _friends).forget(who);
      }
      _leaving.remove(who);
    }
  }

  /// Whose request it is, and whether Cloudflare Access said so.
  Future<(String, bool)> _who(HttpRequest request) async {
    final note = request.headers.value(AccessGuard.header);
    if (signIn != null && (guard == null || note == null)) {
      final key = request.headers.value('authorization') ?? '';
      final who = key.startsWith('Bearer ')
          ? (await _accounts).byKey(key.substring(7))
          : null;
      if (who == null) throw const _Refusal(401, 'Sign in first');
      if (_leaving.contains(who)) {
        throw const _Refusal(409, 'This account is being deleted.');
      }
      return (who, false);
    }
    try {
      return (await guard!.email(note), true);
    } on NotAllowed catch (e) {
      stderr.writeln('Refused: ${e.reason}');
      throw _Refusal(403, e.reason);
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
      return _json(response, {
        'ok': true,
        'version': version,
        'busy': _live.busy,
      });
    }
    if (request.method == 'GET' && path.length == 1 && path[0] == 'signin') {
      // Cloudflare's page "Authorize Client" shows the site it goes to next.
      // An app has none, so it goes here first. What it brings along is of no
      // use without the secret that the app kept.
      response
        ..statusCode = HttpStatus.found
        ..headers.set('cache-control', 'no-store')
        ..headers.set('referrer-policy', 'no-referrer')
        ..headers.set('location', '$appSignIn?${request.uri.query}');
      return;
    }
    if (signIn != null && await (await _signIn).handle(request)) return;
    if (signIn != null && request.method == 'GET') {
      // No account is needed for these. Cloudflare Access would stop such a
      // request, and whoever uses only that wants it so.
      if (path case [
        'api',
        'tracks',
        ...,
      ] when !pace.allows(SignIn.addressOf(request))) {
        throw _busy(429);
      }
      switch (path) {
        case ['api', 'tracks']:
          return _json(response, {'tracks': (await _tracks).list});
        case ['api', 'tracks', final id]:
          return _json(response, await _track(id));
      }
    }
    final (email, throughAccess) = await _who(request);
    if (!pace.allows(email)) throw _busy(429);
    if ((await _blockedPeople).contains(email) || blocked.contains(email)) {
      if (request.method != 'DELETE' || request.uri.path != '/api/me') {
        throw const _Refusal(403, 'This account is blocked on this server.');
      }
    }
    final waits = request.uri.queryParameters.containsKey('wait');
    final open = _ofOne[email] ?? 0;
    if (!waits && open >= _maxOfOne) throw _busy(429);
    if (!waits) _ofOne[email] = open + 1;
    try {
      await _ifItFits(
        request,
        path,
        () => _answer(request, path, email, throughAccess: throughAccess),
      );
    } finally {
      if (!waits) {
        final left = _ofOne[email]! - 1;
        left == 0 ? _ofOne.remove(email) : _ofOne[email] = left;
      }
    }
  }

  /// What the person [email] asks for.
  Future<void> _answer(
    HttpRequest request,
    List<String> path,
    String email, {
    required bool throughAccess,
  }) async {
    final response = request.response;
    // Cloudflare Access lets in people who have nothing here yet.
    final archive = await _open(email, create: throughAccess);
    final friends = await _friends;
    await friends.meet(email);
    switch ((request.method, path)) {
      case ('GET', ['api', 'me']):
        _json(response, {
          'email': signIn == null
              ? email
              : await (await _accounts).label(email),
          'version': version,
        });
      case ('DELETE', ['api', 'me']):
        // Their other phones would stay signed in there, and send everything
        // again.
        if (throughAccess) {
          throw const _Refusal(
            409,
            'This server leaves the login to Cloudflare Access, so the app '
            'cannot delete your account. Ask the owner of the server to do it.',
          );
        }
        await _delete(email);
        _json(response, {'ok': true});
      case ('GET', ['api', 'items']):
        _json(response, archive.index());
      case (final method, ['api', 'items', final kind, final id])
          when Archive.kinds.contains(kind) && Archive.validId(id):
        await _item(method, archive, '$kind/$id', email, request);
      case (final method, ['api', 'data', final id]) when Archive.validId(id):
        await _data(method, archive, id, email, request);
      case ('GET', ['api', 'storage']):
        final left = await _disk.left(), limit = storage.of(email);
        final told = request.uri.queryParameters.containsKey('server');
        final most = left == null ? null : archive.used + left;
        _json(response, {
          'used': archive.used,
          'limit': told || most == null ? limit : min(limit ?? most, most),
          'sizes': archive.sizes,
          'canRemove': true,
          if (told) ...{
            'left': left,
            'support': support == null ? null : '$support',
          },
        });
      case ('GET', ['api', 'tracks']):
        _json(response, {'tracks': (await _tracks).list});
      case ('GET', ['api', 'tracks', final id]):
        _json(response, await _track(id));
      case (final method, ['api', 'tracks', final id, ...final rest])
          when admins.contains(email) && Archive.validId(id):
        final all = await _submissions;
        final done = switch ((method, rest)) {
          ('DELETE', []) => await all.takeOff(id),
          ('POST', ['back']) => await all.goBack(id),
          _ => throw const _Refusal(405, 'Not possible here'),
        };
        if (!done) throw const _Refusal(409, 'Not possible');
        _json(response, {'ok': true});
      case ('GET', ['api', 'submissions']):
        _json(response, await _submissionList(email));
      case (final method, ['api', 'submissions', final id, ...final rest])
          when rest.length <= 1:
        await _submission(method, id, rest.firstOrNull, email, request);
      case ('GET', ['api', 'people']):
        _json(response, {
          'id': _personId(email),
          'name': _name(email, archive),
          'profile': archive.profile.toJson(),
          'code': friends.codeOf(email),
          'people': await _people(friends.of(email).toList()),
          'received': await _named(friends.received(email).toList()),
          'sent': await _named(friends.sent(email).toList()),
        });
      case (final method, ['api', 'friends', 'code', final code]):
        final who = friends.byCode(code);
        if (who == null) throw const _Refusal(404, 'No such code');
        switch (method) {
          case 'GET':
            _json(response, {
              'id': _personId(who),
              'name': await _nameOf(who),
              'tie': friends.tie(email, who).name,
            });
          case 'POST':
            await _ask(friends, email, who, response);
          default:
            throw const _Refusal(405, 'Not possible here');
        }
      case ('POST', ['api', 'friends', final id, 'accept']):
        final who = friends.byId(id);
        // Again is fine, when the first answer got lost.
        if (who == null ||
            !const [
              Tie.received,
              Tie.friends,
            ].contains(friends.tie(email, who))) {
          throw const _Refusal(404, 'No such request');
        }
        await _ask(friends, email, who, response);
      case ('POST', ['api', 'friends', final id, 'decline']):
        final who = friends.byId(id);
        if (who == null || !await friends.decline(email, who)) {
          throw const _Refusal(404, 'No such request');
        }
        _json(response, {'ok': true});
      case ('DELETE', ['api', 'friends', final id]):
        if (friends.byId(id) case final who?) await friends.remove(email, who);
        _json(response, {'ok': true});
      case ('PUT', ['api', 'name']):
        await archive.rename(_cleanName((await _object(request))['name']));
        _json(response, {'name': archive.name!});
      case ('PUT', ['api', 'profile']):
        await _setProfile(archive, request);
      case ('GET', ['api', 'people', final person, 'photo']):
        final who = friends.byId(person);
        if (who != null && await _visible(friends, email, who) != null) {
          final owner = await _open(who);
          if (owner.profile.photo != null && await owner.photo.exists()) {
            return _send(owner.photo, response);
          }
        }
        throw const _Refusal(404, 'No picture');
      case ('GET', ['api', 'people', final person]):
        final who = friends.byId(person);
        final profile = who == null
            ? null
            : await _visible(friends, email, who);
        // The same for somebody who is not there.
        if (profile == null) throw const _Refusal(404, 'Not public');
        _json(response, {
          'id': person,
          'name': await _nameOf(who!),
          'tie': friends.tie(email, who).name,
          ...profile.toJson(),
        });
      case ('GET', ['api', 'people', final person, 'data', final id])
          when Archive.validId(id):
        await _sharedData(friends, email, person, id, request);
      case ('GET', ['api', 'laps', final track]):
        _json(response, await _lapBoards(track, email));
      case (
            'GET',
            ['api', 'laps', final track, final person, final id, final from],
          )
          when Archive.validId(id):
        await _publishedLap(track, person, id, int.tryParse(from), response);
      case ('GET', ['api', 'transfers']):
        _json(response, await _transferList(email));
      case (final method, ['api', 'transfers', final id, ...final rest])
          when Archive.validId(id) && rest.length <= 1:
        await _transfer(method, id, rest.firstOrNull, email, archive, request);
      case ('GET', ['api', 'live']):
        final events = await _events;
        _json(response, {
          'streams': [
            for (final s in _live.all)
              if (!s.ended &&
                  s.info != null &&
                  _mayWatch(events, friends, s, email))
                {
                  'id': s.id,
                  'name': await _nameOf(s.email),
                  'mine': s.email == email,
                  'person': _personId(s.email),
                  'event': s.event,
                  'info': s.info,
                  'now': s.now,
                  'ageMs': s.age.inMilliseconds,
                },
          ],
        });
      case ('POST', ['api', 'live', final id]) when Archive.validId(id):
        final json = await _object(request);
        final stream = _live.of(email, id);
        if (stream == null) throw const _Refusal(409, 'In use');
        stream.add(json);
        _json(response, {
          'watching': stream.watching,
          // After a restart of the server.
          'needInfo': stream.info == null,
          if (stream.waiting case final messages when messages.isNotEmpty)
            'messages': messages,
        });
      case ('PUT', ['api', 'live', final id, 'messages', final message])
          when Archive.validId(id) && Archive.validId(message):
        final stream = _live[id];
        // Friends may watch other drives, but only a team can say something.
        if (stream == null ||
            stream.ended ||
            stream.event == null ||
            !(await _events).isMember(stream.event!, email) ||
            !_mayWatch(await _events, friends, stream, email)) {
          throw const _Refusal(404, 'Not live');
        }
        final said = LiveMessage.parse(
          message,
          _name(email, archive),
          await _object(request),
        );
        if (said == null) throw const _Refusal(400, 'Not a message');
        stream.say(said);
        _json(response, {'ok': true});
      case ('GET', ['api', 'live', final id]) when Archive.validId(id):
        final stream = _live[id];
        if (stream == null ||
            !_mayWatch(await _events, friends, stream, email)) {
          throw const _Refusal(404, 'Not live');
        }
        final ask = request.uri.queryParameters;
        final wait = (int.tryParse(ask['wait'] ?? '') ?? 0).clamp(0, 60);
        final news = await stream.read(
          int.tryParse(ask['after'] ?? '') ?? 0,
          Duration(seconds: wait),
          '$email ${ask['by'] ?? ''}',
        );
        // They may have stopped being friends meanwhile.
        if (!_mayWatch(await _events, friends, stream, email)) {
          throw const _Refusal(404, 'Not live');
        }
        _json(response, news);
      case ('GET', ['api', 'events']):
        final events = await _events;
        _json(response, {
          'events': [
            for (final e in events.of(email).toList())
              await _eventFor(e, email),
          ],
        });
      case ('GET', ['api', 'events', 'code', final code]):
        final event = (await _events).byCode(code.toUpperCase());
        if (event == null) throw const _Refusal(404, 'No such code');
        _json(response, {
          'id': event.id,
          ...event.details,
          'captain': await _nameOf(event.captain),
          'people': event.members.length,
          'joined': event.members.containsKey(email),
        });
      case (final method, ['api', 'events', final id, ...final rest])
          when Events.validId(id) && rest.length <= 3:
        await _event(method, id, rest, email, request);
      default:
        throw const _Refusal(404, 'No such address');
    }
  }

  Future<Map<String, Object>> _submissionList(String email) async {
    final all = await _submissions, tracks = await _tracks;
    final admin = admins.contains(email);
    return {
      'admin': admin,
      'mine': [
        for (final s in all.of(email).toList())
          {
            'track': s.track,
            'note': s.note,
            'at': s.at,
            'state': s.state.name,
            'reason': s.reason,
          },
      ],
      if (admin)
        'waiting': [
          for (final MapEntry(:key, value: s) in all.waiting.toList())
            {
              'id': key,
              'rev': s.rev,
              'by': await _nameOf(s.by),
              'track': s.track,
              'note': s.note,
              'at': s.at,
              // What it would replace.
              'now': tracks[s.trackId],
              'near': tracks.near(s.track),
              'main': ?tracks[s.track['layoutOf']]?['name'],
            },
        ],
    };
  }

  Future<void> _submission(
    String method,
    String id,
    String? what,
    String email,
    HttpRequest request,
  ) async {
    final all = await _submissions;
    String text(Object? value) {
      final text = value is String ? value.trim() : '';
      if (text.length > TrackCheck.maxNote) {
        throw const _Refusal(400, 'The text is too long.');
      }
      return text;
    }

    Map<String, dynamic> checked(Object? json) {
      final (track, problem) = TrackCheck.check(json);
      return track ?? (throw _Refusal(400, problem!));
    }

    switch ((method, what)) {
      case ('PUT', null):
        final json = await _object(request);
        final track = checked(json['track']);
        if (track['id'] != id) throw const _Refusal(400, 'Another track');
        final problem = await all.send(
          '${_personId(email)}-$id',
          email,
          track,
          text(json['note']),
        );
        if (problem != null) throw _Refusal(409, problem);
      case ('DELETE', null) when Archive.validId(id):
        await all.remove('${_personId(email)}-$id');
      case ('POST', 'approve') when admins.contains(email):
        final json = await _object(request);
        final track = json['track'];
        if (!await all.approve(
          id,
          json['rev'],
          track == null ? null : checked(track),
        )) {
          throw const _Refusal(409, 'It changed just now.');
        }
      case ('POST', 'return') when admins.contains(email):
        final json = await _object(request);
        if (!await all.sendBack(id, json['rev'], text(json['reason']))) {
          throw const _Refusal(409, 'It changed just now.');
        }
      default:
        throw const _Refusal(404, 'No such address');
    }
    _json(request.response, {'ok': true});
  }

  late final Future<Events> _events = Events.open(
    // Never mistaken for a person's folder, because it has no @.
    Directory('${folder.path}/events'),
    _personId,
  );

  late final Future<Friends> _friends = _emails().then(
    (emails) => Friends.open(folder, emails, _personId),
  );

  Future<void> _ask(
    Friends friends,
    String email,
    String who,
    HttpResponse response,
  ) async {
    final problem = await friends.ask(email, who);
    if (problem != null) throw _Refusal(409, problem);
    _json(response, {'tie': friends.tie(email, who).name});
  }

  static bool _mayWatch(
    Events events,
    Friends friends,
    LiveStream s,
    String email,
  ) =>
      s.email == email ||
      switch (s.event) {
        // Nobody from outside can show a team something either.
        final event? =>
          events.isMember(event, email) && events.isMember(event, s.email),
        null => friends.are(email, s.email),
      };

  Future<Map<String, Object?>> _eventFor(TeamEvent e, String email) async {
    return {
      'id': e.id,
      'code': e.code,
      ...e.details,
      'captain': _personId(e.captain),
      'beat': e.beat == null ? null : _personId(e.beat!),
      'members': [
        for (final MapEntry(key: who, value: m) in e.members.entries.toList())
          {
            'id': _personId(who),
            'name': await _nameOf(who),
            'photo': ?(await _visible(await _friends, email, who))?.photo,
            'me': who == email,
            'role': m.role.name,
            'shares': m.shares,
            'lap': m.lap?.toJson(),
            'board': m.board,
            // Nobody else's business.
            'asked': who == email && m.asked != null
                ? await _nameOf(m.asked!)
                : null,
          },
      ],
      'results': [
        for (final MapEntry(:key, :value) in e.results.entries.toList())
          {
            'id': key,
            'driver': value['driver'] ?? await _nameOf(value['by'] as String),
            'laps': value['laps'],
            'bestUs': value['bestUs'],
            'qualifying': ?value['qualifying'],
            'at': value['at'],
          },
      ],
      'pit': e.planJson,
    };
  }

  Future<void> _event(
    String method,
    String id,
    List<String> rest,
    String email,
    HttpRequest request,
  ) async {
    const gone = _Refusal(404, 'No such event');
    final events = await _events;
    var event = events[id];
    switch ((method, rest)) {
      case ('PUT', []):
        final details = TeamEvent.parseDetails(await _object(request));
        if (details == null) throw const _Refusal(400, 'Not an event');
        if (!await events.put(id, email, details)) {
          throw const _Refusal(409, 'Not yours to change');
        }
      case ('DELETE', []):
        if (!await events.delete(id, email)) throw gone;
        return _json(request.response, {'ok': true});
      case ('POST', ['join']):
        final json = await _object(request);
        if (event == null || json['code'] != event.code) throw gone;
        if (!await events.join(id, email)) {
          throw const _Refusal(409, 'The team is full');
        }
        await events.setShares(id, email, json['shares'] == true);
      default:
        // Someone outside the team cannot tell whether the event exists.
        if (event == null || !event.members.containsKey(email)) throw gone;
        try {
          if (await _inEvent(method, rest, event, email, events, request)) {
            return;
          }
        } on StorageFull {
          throw const _Refusal(
            409,
            'The events of this captain have no room for more laps and pictures.',
          );
        }
    }
    event = events[id];
    if (event == null) throw gone;
    _json(
      request.response,
      event.members.containsKey(email)
          ? await _eventFor(event, email)
          : {'ok': true},
    );
  }

  /// What members do. Returns whether the answer was already given.
  Future<bool> _inEvent(
    String method,
    List<String> rest,
    TeamEvent event,
    String email,
    Events events,
    HttpRequest request,
  ) async {
    final id = event.id;
    String member(Object? person) =>
        event.members.keys.where((e) => _personId(e) == person).firstOrNull ??
        (throw const _Refusal(404, 'Not in the team'));
    final bool done;
    switch ((method, rest)) {
      case ('GET', []):
        done = true;
      case ('PUT', ['beat']):
        final person = (await _object(request))['person'];
        final who = person == null ? null : member(person);
        done = await events.change(id, (e) async {
          if (who != null && e.members[who]?.lap == null) return false;
          e.beat = who;
          return true;
        });
      case ('PUT', ['shares']):
        final on = (await _object(request))['on'] == true;
        done = await events.setShares(id, email, on);
      case ('PUT', ['lap']):
        final json = await _object(request);
        final lap = SharedLap.parse(
          json,
          DateTime.now().millisecondsSinceEpoch,
        );
        final List<int> recording;
        try {
          recording = base64Decode(json['data'] as String);
        } catch (_) {
          throw const _Refusal(400, 'No recording');
        }
        if (lap == null || recording.isEmpty) {
          throw const _Refusal(400, 'Not a lap');
        }
        if (recording.length > Events.maxLapBytes) {
          throw const _Refusal(413, 'Too large');
        }
        done = await events.setLap(id, email, lap, recording);
      case ('GET', ['laps', final person]):
        final who = member(person);
        final file = events.lapFile(id, who);
        if (event.members[who]?.lap == null || !await file.exists()) {
          throw const _Refusal(404, 'Not shared');
        }
        await _send(file, request.response);
        return true;
      case ('POST', ['ask', final person]):
        final who = member(person);
        done = await events.change(id, (e) async {
          final m = e.members[who];
          if (m == null) return false;
          if (!m.shares) m.asked = email;
          return true;
        });
      case ('PUT', ['members', final person]):
        final role = Role.values.asNameMap()[(await _object(request))['role']];
        if (role == null) throw const _Refusal(400, 'No such role');
        done = await events.setRole(id, member(person), role);
      case ('PUT', ['members', final person, 'board']):
        final json = await _object(request);
        final board = Member.parseBoard(json);
        if (board == null && json['name'] != null) {
          throw const _Refusal(400, 'Not on a leaderboard');
        }
        done = await events.setBoard(id, member(person), board);
      case ('DELETE', ['members', final person]):
        final who = member(person);
        // Only the captain can take out someone else.
        done =
            (who == email || email == event.captain) &&
            await events.removeMember(id, who);
      case ('PUT', ['results', final session]) when Archive.validId(session):
        final result = TeamEvent.parseResult(email, await _object(request));
        if (result == null) throw const _Refusal(400, 'Not a result');
        done = await events.change(id, (e) async {
          final old = e.results[session];
          if (old == null && e.results.length >= Events.maxResults ||
              old != null && old['by'] != email) {
            return false;
          }
          e.results[session] = result;
          return true;
        });
      case ('GET', ['plan']):
        final ask = request.uri.queryParameters;
        final wait = (int.tryParse(ask['wait'] ?? '') ?? 0).clamp(0, 60);
        await events.planNews(
          id,
          int.tryParse(ask['after'] ?? '') ?? -1,
          Duration(seconds: wait),
        );
        // It may have been deleted, or the person taken out, meanwhile.
        if (!events.isMember(id, email)) {
          throw const _Refusal(404, 'No such event');
        }
        _json(request.response, events[id]!.planJson);
        return true;
      case ('PUT', ['plan']):
        final json = await _object(request);
        final plan = json['plan'], change = json['change'];
        if (plan is! Map ||
            change is! String? ||
            (change?.length ?? 0) > 40 ||
            jsonEncode(plan).length > Events.maxPlan) {
          throw const _Refusal(400, 'Not a plan');
        }
        final after = json['after'];
        if (!await events.setPlan(id, after is int ? after : 0, change, plan)) {
          throw const _Refusal(409, 'Changed by someone else');
        }
        _json(request.response, event.planJson);
        return true;
      case (final method, ['photos', final photo]) when Archive.validId(photo):
        switch (method) {
          case 'GET':
            final file = events.photoFile(id, photo);
            if (!event.photos.containsKey(photo) || !await file.exists()) {
              throw const _Refusal(404, 'No such picture');
            }
            await _send(file, request.response);
            return true;
          case 'DELETE':
            await events.setPhoto(id, photo, null);
          case 'PUT':
            final List<int> bytes;
            try {
              bytes = base64Decode((await _object(request))['data'] as String);
            } on _Refusal {
              rethrow;
            } catch (_) {
              throw const _Refusal(400, 'No picture');
            }
            if (bytes.isEmpty || bytes.length > Events.maxPhotoBytes) {
              throw const _Refusal(413, 'Too large');
            }
            if (!await events.setPhoto(id, photo, bytes)) {
              throw const _Refusal(409, 'Too many pictures');
            }
          default:
            throw const _Refusal(405, 'Not possible here');
        }
        _json(request.response, event.planJson);
        return true;
      default:
        throw const _Refusal(404, 'No such address');
    }
    if (!done) throw const _Refusal(409, 'Not possible');
    return false;
  }

  Future<void> _item(
    String method,
    Archive archive,
    String key,
    String email,
    HttpRequest request,
  ) async {
    switch (method) {
      case 'GET':
        final value = archive[key]?.value;
        if (value == null) throw const _Refusal(404, 'Not here');
        _json(request.response, value);
      case 'PUT':
        final value = await _object(request);
        try {
          _json(request.response, {
            'rev': await archive.put(key, value, limit: storage.of(email)),
          });
        } on StorageFull {
          throw _full;
        } on TooManyItems {
          throw const _Refusal(
            409,
            'You have more tracks and sessions than fit here.',
          );
        }
      case 'DELETE':
        _json(request.response, {'rev': await archive.put(key, null)});
      default:
        throw const _Refusal(405, 'Not possible here');
    }
  }

  Future<Map<dynamic, dynamic>> _object(HttpRequest request) async {
    final bytes = BytesBuilder(copy: false);
    await _limited(request, maxItem).forEach(bytes.add);
    final Object? value;
    try {
      value = jsonDecode(utf8.decode(bytes.takeBytes()));
    } on FormatException {
      throw const _Refusal(400, 'Not JSON');
    }
    if (value is! Map) throw const _Refusal(400, 'Not an object');
    return value;
  }

  /// Friends get to see this instead of the email address.
  static String _personId(String email) =>
      sha256.convert(utf8.encode(email)).toString().substring(0, 20);

  static String _name(String email, Archive archive) =>
      archive.name ?? email.split('@').first;

  /// The same for anybody. The owner may have deleted the folder of somebody who
  /// is still in an event.
  Future<String> _nameOf(String email) async => await _isHere(email)
      ? _name(email, await _open(email))
      : 'Deleted account';

  Future<bool> _isHere(String email) =>
      Directory('${folder.path}/$email').exists();

  /// Everyone who has an account.
  Future<List<String>> _emails() async => [
    if (await folder.exists())
      await for (final dir in folder.list())
        if (dir is Directory)
          if (dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty)
              case final name when _email.hasMatch(name))
            name,
  ];

  Future<List<Object>> _named(List<String> emails) async => [
    for (final email in emails)
      {'id': _personId(email), 'name': await _nameOf(email)},
  ];

  Future<List<Object>> _people(List<String> emails) async {
    final people = <Object>[];
    for (final email in emails) {
      try {
        final archive = await _open(email);
        people.add({
          'id': _personId(email),
          'name': _name(email, archive),
          ...archive.profile.toJson(),
          'sessions': [
            // The device name holds the serial number of the RaceBox.
            for (final s in archive.shared)
              {...s, 'device': ''}..remove('published'),
          ],
        });
      } catch (e) {
        // One damaged folder must not hide everyone else.
        stderr.writeln('Could not read $email: $e');
      }
    }
    return people;
  }

  /// What [email] may see of [who]. Null when that is only the name.
  Future<Profile?> _visible(Friends friends, String email, String who) async {
    if (!await _isHere(who)) return null;
    final profile = (await _open(who)).profile;
    return profile.public || who == email || friends.are(email, who)
        ? profile
        : null;
  }

  static String _cleanName(Object? name) {
    final clean = name is! String
        ? ''
        : name.replaceAll(RegExp(r'[\x00-\x1f\x7f\s]+'), ' ').trim();
    if (clean.isEmpty || clean.length > maxName) {
      throw const _Refusal(400, 'A name has 1 to $maxName characters');
    }
    return clean;
  }

  Future<void> _setProfile(Archive archive, HttpRequest request) async {
    final json = await _object(request);
    final name = _cleanName(json['name']);
    final links = Profile.parseLinks(json['links']);
    if (links == null) {
      throw const _Refusal(400, 'One of the links is not right.');
    }
    final track = Profile.parseTrack(json['track']);
    if (track == null && json['track'] != null) {
      throw const _Refusal(400, 'Not a track');
    }
    final List<int>? photo;
    try {
      final data = json['photo'] as String?;
      photo = data == null ? null : base64Decode(data);
    } catch (_) {
      throw const _Refusal(400, 'Not a picture');
    }
    if (photo != null) {
      if (photo.length > Profile.maxPhotoBytes) {
        throw const _Refusal(413, 'The picture is too large.');
      }
      if (!Profile.isJpeg(photo)) throw const _Refusal(400, 'Not a picture');
    }
    await archive.setProfile(
      name,
      links: links,
      track: track,
      public: json['public'] != false,
      changesPhoto: json.containsKey('photo'),
      newPhoto: photo,
    );
    _json(request.response, {
      'name': name,
      'profile': archive.profile.toJson(),
    });
  }

  Future<void> _sharedData(
    Friends friends,
    String email,
    String person,
    String id,
    HttpRequest request,
  ) async {
    final owner = friends.byId(person);
    if (owner != null && friends.are(email, owner)) {
      final recording = (await _open(owner)).sharedData(id);
      if (recording != null) return _sendRecording(recording, request);
    }
    throw const _Refusal(404, 'Not shared');
  }

  Future<List<LapBoard>> _boardsOf(String track) async {
    final all = <PublishedLap>[];
    final blocked = await _blockedPeople;
    for (final email in await _emails()) {
      if (blocked.contains(email)) continue;
      try {
        all.addAll(PublishedLap.of(email, await _open(email)));
      } catch (e) {
        // One damaged folder must not hide everyone else.
        stderr.writeln('Could not read the laps of $email: $e');
      }
    }
    return LapBoard.build(all.where((l) => l.track == track));
  }

  Future<Map<String, Object>> _lapBoards(String track, String me) async => {
    'boards': [
      for (final b in await _boardsOf(track))
        {
          'kart': b.kart,
          'weather': b.weather,
          'laps': [
            for (final l in b.laps)
              {
                'person': _personId(l.email),
                'name': l.driver ?? await _nameOf(l.email),
                'mine': l.email == me && l.driver == null,
                // Someone else who drove has no profile here.
                if (l.driver == null)
                  if (await _visible(await _friends, me, l.email)
                      case final profile?) ...{
                    'profile': true,
                    'photo': ?profile.photo,
                  },
                'session': l.session,
                'from': l.from,
                'us': l.us,
                'at': l.at,
              },
          ],
        },
    ],
  };

  /// Only what is on a leaderboard, so the rest of the session stays private.
  Future<void> _publishedLap(
    String track,
    String person,
    String session,
    int? from,
    HttpResponse response,
  ) async {
    for (final board in await _boardsOf(track)) {
      for (final l in board.laps) {
        if (l.session != session ||
            l.from != from ||
            _personId(l.email) != person) {
          continue;
        }
        final recording = (await _open(l.email)).data(l.session);
        if (recording == null) break;
        response.headers
          ..contentType = ContentType.binary
          ..contentLength = l.to - l.from;
        return response.addStream(l.read(recording));
      }
    }
    throw const _Refusal(404, 'Not on the leaderboard');
  }

  late final Future<Transfers> _transfers = Transfers.open(
    // Never mistaken for a person's folder, because it has no @.
    Directory('${folder.path}/transfers'),
  );

  Future<Map<String, Object>> _transferList(String email) async {
    final all = await _transfers;
    Future<Map<String, String>> who(String email) async => {
      'id': _personId(email),
      'name': await _nameOf(email),
    };
    return {
      'sent': [
        for (final t in all.from(email).toList())
          {
            'id': t.id,
            'to': await who(t.to),
            'session': t.session,
            'fromUs': t.fromUs,
            'toUs': t.toUs,
            'state': t.state.name,
            // Otherwise the upload was cut off.
            'complete': t.state != TransferState.waiting || all.hasData(t.id),
          },
      ],
      'received': [
        for (final t in all.waitingFor(email).toList())
          {'id': t.id, 'from': await who(t.from), 'info': t.info},
      ],
    };
  }

  /// Those who share a kart in an event need not be friends.
  Future<bool> _mayOffer(String email, String to) async =>
      to != email &&
      ((await _friends).are(email, to) ||
          (await _events).of(email).any((e) => e.members.containsKey(to)));

  Future<void> _transfer(
    String method,
    String id,
    String? what,
    String email,
    Archive archive,
    HttpRequest request,
  ) async {
    const gone = _Refusal(404, 'No longer offered');
    final all = await _transfers;
    switch ((method, what)) {
      case ('PUT', null):
        final json = await _object(request);
        final person = json['to'];
        final to = person is String ? (await _friends).byId(person) : null;
        if (to == null || !await _mayOffer(email, to)) {
          throw const _Refusal(404, 'No such person');
        }
        final transfer = Transfer.parse(id, email, to, json);
        if (transfer == null) throw const _Refusal(400, 'Not a transfer');
        try {
          if (!await all.add(transfer, limit: storage.of(email))) {
            throw const _Refusal(409, 'In use');
          }
        } on StorageFull {
          throw _offersFull;
        }
      case ('PUT', 'data'):
        if (all[id]?.from != email) throw gone;
        try {
          await all.putData(
            id,
            _limited(request, maxData),
            limit: storage.of(email),
          );
        } on StorageFull {
          throw _offersFull;
        } on FormatException {
          throw const _Refusal(400, 'The recording is damaged');
        }
      case ('POST', 'accept'):
        final from = all[id]?.from;
        if (from == null) throw gone;
        final sender = await _nameOf(from);
        final bool done;
        try {
          done = await all.accept(
            id,
            email,
            archive,
            sender,
            limit: storage.of(email),
          );
        } on StorageFull {
          throw _full;
        }
        if (!done) throw gone;
      case ('POST', 'decline'):
        if (!await all.decline(id, email)) throw gone;
      case ('DELETE', null):
        final knows = request.uri.queryParameters['state'] == 'accepted';
        if (!await all.remove(id, email, knows: knows)) {
          throw const _Refusal(409, 'Already accepted');
        }
      default:
        throw const _Refusal(405, 'Not possible here');
    }
    _json(request.response, {'ok': true});
  }

  static Future<void> _send(File file, HttpResponse response) async {
    response.headers
      ..contentType = ContentType.binary
      ..contentLength = await file.length();
    await response.addStream(file.openRead());
  }

  /// What it says when a packed recording comes.
  static final packedType = ContentType('application', 'x-kartommy-packed');

  static Future<void> _sendRecording(
    Recording recording,
    HttpRequest request,
  ) async {
    final asIs =
        !recording.packed || request.uri.queryParameters['as'] == 'packed';
    request.response.headers
      ..contentType = recording.packed && asIs ? packedType : ContentType.binary
      ..contentLength = asIs ? recording.size : recording.length;
    await request.response.addStream(
      asIs ? recording.file.openRead() : recording.read(),
    );
  }

  static const _offersFull = _Refusal(
    409,
    'The sessions that you offer take too much room. Wait until they are '
    'accepted, or take one back.',
  );

  static const _full = _Refusal(
    409,
    'Your cloud storage is full. Delete sessions to make room.',
  );

  Future<void> _data(
    String method,
    Archive archive,
    String id,
    String email,
    HttpRequest request,
  ) async {
    switch (method) {
      case 'GET':
        final recording = archive.data(id);
        if (recording == null) throw const _Refusal(404, 'Not here');
        await _sendRecording(recording, request);
      case 'PUT':
        try {
          await archive.putData(
            id,
            _limited(request, maxData),
            limit: storage.of(email),
          );
        } on StorageFull {
          throw _full;
        } on FormatException {
          throw const _Refusal(400, 'The recording is damaged');
        }
        _json(request.response, {'ok': true});
      default:
        throw const _Refusal(405, 'Not possible here');
    }
  }

  Stream<List<int>> _limited(HttpRequest request, int most) async* {
    if (request.contentLength > most) throw const _Refusal(413, 'Too large');
    final small = _keepsSmall(request.method, request.uri.pathSegments);
    var total = 0;
    // Whoever stops sending must not hold a place for long.
    await for (final part in request.timeout(const Duration(minutes: 1))) {
      total += part.length;
      if (total > most) throw const _Refusal(413, 'Too large');
      // Otherwise it was counted before it came, see [_ifItFits].
      if (small != null &&
          request.contentLength < 0 &&
          !await _disk.take(part.length, small: small)) {
        throw _serverFull;
      }
      yield part;
    }
  }

  static final _email = RegExp(r'^[a-z0-9._+-]{1,100}@[a-z0-9.-]{1,100}$');

  /// Only with [create] for somebody who has no folder yet, so that nobody comes
  /// back after their account was deleted.
  Future<Archive> _open(String email, {bool create = false}) async {
    // The address is used as the folder name, so that you can tell whose it is.
    if (!_email.hasMatch(email)) {
      throw const _Refusal(403, 'This email address is not supported');
    }
    if (_archives[email] case final known?) return known;
    if (!create && !await _isHere(email)) {
      throw const _Refusal(404, 'This account was deleted');
    }
    return _archives[email] ??= Archive.open(Directory('${folder.path}/$email'))
        .onError((Object e, StackTrace s) {
          _archives.remove(email);
          Error.throwWithStackTrace(e, s);
        });
  }
}
