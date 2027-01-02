import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart'
    show Argon2BytesGenerator, Argon2Parameters;

/// 32 random bytes as text, which nobody can guess.
String randomText([int bytes = 32]) {
  final random = Random.secure();
  return base64Url
      .encode([for (var i = 0; i < bytes; i++) random.nextInt(256)])
      .replaceAll('=', '');
}

/// Passwords are only kept in a form from which they cannot be read back.
abstract final class Password {
  static const minLength = 10, maxLength = 200;

  // Argon2id as OWASP advises it: 19 MB of memory and two rounds. They are
  // saved with each password, so that they can go up later.
  static const _memory = 19456, _rounds = 2;

  static Future<void> _last = Future.value();
  static int _waiting = 0;

  static Future<Map<String, Object>> protect(String password) async {
    final salt = randomText(16);
    return {
      'salt': salt,
      'memory': _memory,
      'rounds': _rounds,
      'hash': await _hash(password, salt, _memory, _rounds),
    };
  }

  /// Takes as long when there is no such account, so that the time does not
  /// tell who has one.
  static Future<bool> matches(String password, Object? saved) async {
    if (saved case {
      'salt': final String salt,
      'memory': final int memory,
      'rounds': final int rounds,
      'hash': final String hash,
    }) {
      return sameText(await _hash(password, salt, memory, rounds), hash);
    }
    await _hash(password, 'nobody', _memory, _rounds);
    return false;
  }

  /// One at a time and beside everything else, because it is heavy on purpose.
  static Future<String> _hash(
    String password,
    String salt,
    int memory,
    int rounds,
  ) {
    if (_waiting >= 20) throw const TooBusy();
    _waiting++;
    final result = _last
        .then(
          (_) => Isolate.run(() {
            final out = Uint8List(32);
            final text = utf8.encode(password);
            (Argon2BytesGenerator()..init(
                  Argon2Parameters(
                    Argon2Parameters.ARGON2_id,
                    utf8.encode(salt),
                    desiredKeyLength: out.length,
                    iterations: rounds,
                    memory: memory,
                    lanes: 1,
                  ),
                ))
                .deriveKey(text, 0, out, 0);
            return base64Url.encode(out);
          }),
        )
        .whenComplete(() => _waiting--);
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}

/// Too many passwords are being checked.
class TooBusy implements Exception {
  const TooBusy();
}

/// Compares in the same time, wherever the difference is.
bool sameText(String a, String b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return difference == 0;
}

class _Phone {
  _Phone(this.who, this.since, this.used);

  final String who;
  final DateTime since;
  DateTime used;
}

/// How people sign in at this server itself, in account.json in the folder of
/// each person, and the phones that are signed in, in phones.json.
///
/// A person's folder is called after the email address when it is known to be
/// theirs. Others get a name that can never be an email address: NAME@password,
/// or a number at "microsoft".
class Accounts {
  Accounts._(this.root);

  final Directory root;

  /// Google's own number for a person, which never changes, unlike the address.
  final Map<String, String> _google = {};

  /// By the fingerprint of the key that the phone has. The key itself is not
  /// kept, so a copy of this file lets nobody in.
  final Map<String, _Phone> _phones = {};
  Future<void> _last = Future.value();

  /// A phone that was not used for so long has to sign in again.
  static const maxUnused = Duration(days: 400);

  static final _username = RegExp(r'^[a-z0-9][a-z0-9_-]{2,29}$');

  static final _email = RegExp(
    r'^[a-z0-9._+-]{1,100}@[a-z0-9-]+(\.[a-z0-9-]+)+$',
  );

  /// Whether an address can be the name of a folder, and is a real one: the
  /// other accounts here have no dot after the @.
  static bool validEmail(String email) =>
      email.length <= 200 && _email.hasMatch(email);

  static bool validUsername(String name) => _username.hasMatch(name);
  static String passwordFolder(String username) => '$username@password';
  static String microsoftFolder(String subject) =>
      '${sha256.convert(utf8.encode(subject)).toString().substring(0, 32)}'
      '@microsoft';

  static Future<Accounts> open(Directory root, List<String> people) async {
    final all = Accounts._(root);
    for (final who in people) {
      try {
        final google = (await all._read(who))['google'];
        if (google is String) all._google[google] = who;
      } catch (e) {
        // One damaged file must not stop the rest.
        stderr.writeln('Could not read the account of $who: $e');
      }
    }
    final file = all._phonesFile;
    if (await file.exists()) {
      final json = jsonDecode(await file.readAsString()) as Map;
      for (final MapEntry(:key, :value) in json.entries) {
        // Whose folder was deleted is not let in any more.
        if (!people.contains(value['who'])) continue;
        all._phones[key as String] = _Phone(
          value['who'] as String,
          DateTime.parse(value['since'] as String),
          DateTime.parse(value['used'] as String),
        );
      }
    }
    return all;
  }

  File get _phonesFile => File('${root.path}/phones.json');
  File _file(String who) => File('${root.path}/$who/account.json');

  Future<Map<String, Object?>> _read(String who) async {
    final file = _file(who);
    if (!await file.exists()) return {};
    return (jsonDecode(await file.readAsString()) as Map).cast();
  }

  /// Writes to a second file first, so that a crash leaves no half file.
  static Future<void> _write(File file, Object json) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(file.path);
  }

  Future<bool> exists(String who) => Directory('${root.path}/$who').exists();

  /// What the app shows as the account. Two accounts never have the same.
  Future<String> label(String who) async =>
      (await _read(who))['label'] as String? ?? who;

  /// The folder of someone who signed in with Google, which may have to be made
  /// still. Null when the address belongs to another Google account by now.
  Future<String?> google(String subject, String email) async {
    if (_google[subject] case final who?) return who;
    final known = (await _read(email))['google'];
    return known == null || known == subject ? email : null;
  }

  Future<void> linkGoogle(String who, String subject) => _inOrder(() async {
    if (_google[subject] == who) return;
    await _write(_file(who), {...await _read(who), 'google': subject});
    _google[subject] = who;
  });

  Future<void> addMicrosoft(String who, String email) => _inOrder(() async {
    if (await exists(who)) return;
    await _write(_file(who), {'label': '$email (Microsoft)'});
  });

  /// Returns false when the name is taken.
  Future<bool> addPassword(String username, String password) async {
    final who = passwordFolder(username);
    if (await exists(who)) return false;
    final saved = await Password.protect(password);
    return _inOrder(() async {
      if (await exists(who)) return false;
      await _write(_file(who), {'label': username, 'password': saved});
      return true;
    });
  }

  Future<bool> checkPassword(String username, String password) async {
    final saved = validUsername(username)
        ? (await _read(passwordFolder(username)))['password']
        : null;
    return Password.matches(password, saved);
  }

  /// The same from outside the server while it runs, which reads a password each
  /// time. The phones stay signed in.
  static Future<bool> replacePassword(
    Directory root,
    String username,
    String password,
  ) async {
    final all = Accounts._(root), who = passwordFolder(username);
    if (!validUsername(username) || !await all._file(who).exists()) {
      return false;
    }
    await _write(all._file(who), {
      ...await all._read(who),
      'password': await Password.protect(password),
    });
    return true;
  }

  /// Returns false when there is no such account. All its phones have to sign
  /// in again.
  Future<bool> setPassword(String username, String password) async {
    final who = passwordFolder(username);
    if (!validUsername(username) || !await exists(who)) return false;
    final saved = await Password.protect(password);
    return _inOrder(() async {
      if (!await exists(who)) return false;
      await _write(_file(who), {...await _read(who), 'password': saved});
      _phones.removeWhere((_, phone) => phone.who == who);
      await _savePhones();
      return true;
    });
  }

  static String _fingerprint(String key) =>
      sha256.convert(utf8.encode(key)).toString();

  /// Deletes the folder of [who] with everything in it, and signs all their
  /// phones out. It first gets a name that is nobody's, so that it is gone at
  /// once, also when the server stops in between.
  Future<void> delete(String who) async {
    final gone = Directory('${root.path}/$_deleted${randomText(9)}');
    await _inOrder(() async {
      await Directory('${root.path}/$who').rename(gone.path);
      _google.removeWhere((_, person) => person == who);
      _phones.removeWhere((_, phone) => phone.who == who);
      await _savePhones();
    });
    try {
      await gone.delete(recursive: true);
    } on FileSystemException catch (e) {
      // For example when an upload was still writing there.
      stderr.writeln('Could not delete all of ${gone.path} yet: $e');
    }
  }

  static const _deleted = 'deleted-';

  /// Finishes what [delete] could not. For when the server starts.
  static Future<void> cleanUp(Directory root) async {
    if (!await root.exists()) return;
    await for (final dir in root.list()) {
      if (dir is! Directory) continue;
      final name = dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (name.startsWith(_deleted) && !name.contains('@')) {
        await dir.delete(recursive: true);
      }
    }
  }

  /// Signs a phone in and returns its key. Null when the account was deleted in
  /// the meantime.
  Future<String?> addPhone(String who) async {
    final key = randomText(), now = DateTime.now().toUtc();
    return _inOrder(() async {
      if (!await exists(who)) return null;
      _phones.removeWhere((_, p) => now.difference(p.used) > maxUnused);
      _phones[_fingerprint(key)] = _Phone(who, now, now);
      await _savePhones();
      return key;
    });
  }

  /// Whose phone has this key, or null.
  String? byKey(String key) {
    final phone = _phones[_fingerprint(key)];
    if (phone == null) return null;
    final now = DateTime.now().toUtc();
    final unused = now.difference(phone.used);
    if (unused > maxUnused) return null;
    if (unused > const Duration(days: 7)) {
      phone.used = now;
      _inOrder(_savePhones).ignore();
    }
    return phone.who;
  }

  Future<void> removePhone(String key) => _inOrder(() async {
    if (_phones.remove(_fingerprint(key)) != null) await _savePhones();
  });

  Future<void> _savePhones() => _write(_phonesFile, {
    for (final MapEntry(:key, value: p) in _phones.entries)
      key: {
        'who': p.who,
        'since': p.since.toIso8601String(),
        'used': p.used.toIso8601String(),
      },
  });

  /// One change at a time.
  Future<T> _inOrder<T>(Future<T> Function() change) {
    final result = _last.then((_) => change());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}

/// Counts what goes wrong, so that nobody can keep guessing.
class Attempts {
  Attempts(this.most, {this.within = const Duration(minutes: 15)});

  final int most;
  final Duration within;
  final _all = <String, (int, DateTime)>{};

  /// So that this cannot grow without end.
  static const _room = 20000;

  bool tooMany(String who) {
    final seen = _all[who];
    if (seen == null) return false;
    if (DateTime.now().difference(seen.$2) > within) {
      _all.remove(who);
      return false;
    }
    return seen.$1 >= most;
  }

  void add(String who) {
    // Forgets what is too long ago.
    tooMany(who);
    final first = _all[who];
    _all[who] = first == null ? (1, DateTime.now()) : (first.$1 + 1, first.$2);
    if (_all.length > _room) _all.remove(_all.keys.first);
  }
}
