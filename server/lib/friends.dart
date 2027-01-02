import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// How someone stands to somebody else.
enum Tie { none, me, sent, received, friends }

class _Person {
  _Person(this.email, this.code, [Iterable? wants, Iterable? declined])
    : wants = {...?wants?.cast<String>()},
      declined = {...?declined?.cast<String>()};

  final String email, code;

  /// The email addresses of those they asked, or whose request they accepted.
  /// Two people are friends when each wants the other.
  final Set<String> wants;

  /// Whose requests they do not want to see.
  final Set<String> declined;

  _Person copy() => _Person(email, code, wants, declined);
}

/// Who is friends with whom, in EMAIL/friends.json of each person. Everything
/// is also in memory, so that no question looks through all the people.
class Friends {
  Friends._(this.root, this._personId);

  final Directory root;
  final String Function(String email) _personId;

  final Map<String, _Person> _all = {};
  final Map<String, String> _byId = {}, _byCode = {};

  /// Who wants whom, the other way round.
  final Map<String, Set<String>> _wantedBy = {};
  Future<void> _last = Future.value();
  final _random = Random.secure();

  static const maxFriends = 500, maxWaiting = 200, codeLength = 8;

  /// [emails] are all the people there are.
  static Future<Friends> open(
    Directory root,
    List<String> emails,
    String Function(String email) personId,
  ) async {
    final all = Friends._(root, personId);
    final known = emails.toSet();
    for (final email in emails) {
      final file = all._file(email);
      if (!await file.exists()) continue;
      try {
        final json = jsonDecode(await file.readAsString()) as Map;
        all._put(
          _Person(
            email,
            json['code'] as String,
            // Somebody's folder may have been deleted.
            (json['wants'] as List).where(known.contains),
            (json['declined'] as List).where(known.contains),
          ),
        );
      } catch (e) {
        // One damaged file must not stop the rest.
        stderr.writeln('Could not read ${file.path}: $e');
      }
    }
    // Before there were requests, everyone saw everyone. They stay friends.
    final mark = File('${root.path}/friends.json');
    if (!await mark.exists()) {
      for (final email in emails) {
        await all._save(
          _Person(
            email,
            all._all[email]?.code ?? all._newCode(),
            known.where((e) => e != email),
          ),
        );
      }
      await root.create(recursive: true);
      await _write(mark, const {'version': 1});
    }
    return all;
  }

  File _file(String email) => File('${root.path}/$email/friends.json');

  static Future<void> _write(File file, Object json) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(file.path);
  }

  Future<void> _save(_Person p) async {
    await _write(_file(p.email), {
      'code': p.code,
      'wants': p.wants.toList(),
      'declined': p.declined.toList(),
    });
    _put(p);
  }

  void _put(_Person p) {
    for (final old in _all[p.email]?.wants ?? const <String>{}) {
      _wantedBy[old]?.remove(p.email);
    }
    for (final other in p.wants) {
      (_wantedBy[other] ??= {}).add(p.email);
    }
    _all[p.email] = p;
    _byId[_personId(p.email)] = p.email;
    _byCode[p.code] = p.email;
  }

  String _newCode() {
    // Nothing that looks like something else.
    const letters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    while (true) {
      final code = [
        for (var i = 0; i < codeLength; i++)
          letters[_random.nextInt(letters.length)],
      ].join();
      if (!_byCode.containsKey(code)) return code;
    }
  }

  /// To be called when someone signs in, whose folder has to exist.
  Future<void> meet(String email) async {
    if (_all.containsKey(email)) return;
    await _inOrder(() async {
      if (!_all.containsKey(email)) await _save(_Person(email, _newCode()));
    });
  }

  /// What others type to send [email] a request.
  String codeOf(String email) => _all[email]!.code;

  String? byCode(String code) => _byCode[code.toUpperCase()];
  String? byId(String id) => _byId[id];

  bool _wants(String a, String b) => _all[a]?.wants.contains(b) ?? false;

  bool are(String a, String b) => _wants(a, b) && _wants(b, a);

  Iterable<String> of(String email) =>
      _all[email]?.wants.where((e) => _wants(e, email)) ?? const [];

  /// Those who did not answer yet. Nobody is told that they were declined.
  Iterable<String> sent(String email) =>
      _all[email]?.wants.where((e) => !_wants(e, email)) ?? const [];

  Iterable<String> received(String email) => (_wantedBy[email] ?? const {})
      .where((e) => tie(email, e) == Tie.received);

  /// How [other] stands to [email].
  Tie tie(String email, String other) {
    if (email == other) return Tie.me;
    final asked = _wants(email, other), wanted = _wants(other, email);
    if (asked) return wanted ? Tie.friends : Tie.sent;
    return wanted && !_all[email]!.declined.contains(other)
        ? Tie.received
        : Tie.none;
  }

  /// Asks [other], or accepts when they asked first. Returns what is wrong.
  Future<String?> ask(String email, String other) => _inOrder(() async {
    if (!_all.containsKey(other)) return 'This person is not here any more.';
    switch (tie(email, other)) {
      case Tie.me:
        return 'This is your own code.';
      case Tie.sent || Tie.friends:
        return null;
      case Tie.none || Tie.received:
    }
    final me = _all[email]!;
    if (me.wants.length >= maxFriends) {
      return 'You cannot have more than $maxFriends friends.';
    }
    if (!_wants(other, email) && received(other).length >= maxWaiting) {
      return 'Too many requests are waiting there. Try again later.';
    }
    await _save(
      me.copy()
        ..wants.add(other)
        ..declined.remove(other),
    );
    return null;
  });

  /// Returns false when there is no such request any more.
  Future<bool> decline(String email, String other) => _inOrder(() async {
    if (tie(email, other) != Tie.received) return false;
    await _save(_all[email]!.copy()..declined.add(other));
    return true;
  });

  /// Ends a friendship, or takes back a request.
  Future<void> remove(String email, String other) => _inOrder(() async {
    if (!_wants(email, other)) return;
    // The other side first: should the server stop in between, then what is
    // left is a request that [email] can take back.
    if (_wants(other, email)) {
      await _save(_all[other]!.copy()..wants.remove(email));
    }
    await _save(_all[email]!.copy()..wants.remove(other));
  });

  /// Somebody leaves, whose folder is gone already. Should the server stop in
  /// between, then [open] leaves them out.
  Future<void> forget(String email) => _inOrder(() async {
    final old = _all.remove(email);
    if (old == null) return;
    _byId.remove(_personId(email));
    _byCode.remove(old.code);
    for (final other in old.wants) {
      _wantedBy[other]?.remove(email);
    }
    for (final p in _all.values.toList()) {
      if (!p.wants.contains(email) && !p.declined.contains(email)) continue;
      await _save(
        p.copy()
          ..wants.remove(email)
          ..declined.remove(email),
      );
    }
    _wantedBy.remove(email);
  });

  /// One change at a time.
  Future<T> _inOrder<T>(Future<T> Function() change) {
    final result = _last.then((_) => change());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
