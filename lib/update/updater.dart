import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'release.dart';
import 'server_files.dart';

enum UpdateStep { idle, checking, upToDate, available, downloading, installing }

/// Finds a newer version on GitHub Releases, downloads it and hands it to
/// Android, which asks the user before it installs anything.
class Updater extends ChangeNotifier {
  Updater({
    required this.installed,
    required this.folder,
    bool? canInstall,
    HttpClient Function()? http,
  }) : canInstall = canInstall ?? Platform.isAndroid,
       _http = http ?? HttpClient.new;

  /// The version of this app.
  final String installed;

  /// Only holds the download, and is emptied for each new one.
  final Directory folder;

  /// An iPhone does not let an app install anything.
  final bool canInstall;
  final HttpClient Function() _http;

  static const _android = MethodChannel('kartommy/update');
  static const _patience = Duration(seconds: 20);

  UpdateStep _step = UpdateStep.idle;
  UpdateStep get step => _step;

  /// The newer version, once there is one.
  AppRelease? _release;
  AppRelease? get release => _release;

  /// How much of the download is done, from 0 to 1. Null when not known.
  double? _progress;
  double? get progress => _progress;

  String? _problem;
  String? get problem => _problem;

  bool get busy =>
      _step == UpdateStep.checking || _step == UpdateStep.downloading;

  void _show(UpdateStep step, {String? problem}) {
    _step = step;
    _problem = problem;
    notifyListeners();
  }

  /// Deletes the download once it is installed.
  Future<void> tidy() async {
    try {
      if (!await folder.exists()) return;
      await for (final file in folder.list()) {
        final version = file.uri.pathSegments.last;
        if (!AppRelease(version: version).isNewerThan(installed)) {
          await file.delete(recursive: true);
        }
      }
    } on FileSystemException {
      // Android empties this folder itself when space runs out.
    }
  }

  /// [quiet] keeps trouble to itself, for a check that nobody asked for.
  Future<void> check({bool quiet = false}) async {
    if (busy) return;
    _show(UpdateStep.checking);
    void fail(String problem) =>
        _show(UpdateStep.idle, problem: quiet ? null : problem);
    final http = _http()..connectionTimeout = _patience;
    try {
      final (status, text) = await _get(http, AppRelease.latest);
      if (status != 200) {
        return fail(
          const {403, 429}.contains(status)
              ? 'GitHub gets too many questions from this connection. Try '
                    'again in an hour.'
              : 'GitHub did not answer as expected '
                    '($status). Try again later.',
        );
      }
      final found = AppRelease.parse(text);
      _release = found.isNewerThan(installed) ? found : null;
      _show(_release == null ? UpdateStep.upToDate : UpdateStep.available);
    } on FormatException {
      fail('GitHub sent something the app does not understand.');
    } catch (_) {
      // No network, a lost connection or no answer in time.
      fail('Could not reach GitHub. Check your connection.');
    } finally {
      http.close(force: true);
    }
  }

  static Future<(int, String)> _get(HttpClient http, Uri address) async {
    final request = await http.getUrl(address).timeout(_patience);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/vnd.github+json',
    );
    final response = await request.close().timeout(_patience);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(_patience);
    return (response.statusCode, text);
  }

  /// Whether a server of this [version], such as "1.25.0 (089ac77)", is what
  /// "Update server" on GitHub would install now. The app may be newer without
  /// a change to the server. Null when that is not known.
  Future<bool?> serverIsLatest(String version) async {
    final commit = ServerFiles.commitOf(version);
    if (commit == null) return null;
    final http = _http()..connectionTimeout = _patience;
    try {
      final answers = await Future.wait([
        for (final at in [commit, 'main']) _get(http, ServerFiles.at(at)),
      ]);
      if (answers.any((a) => a.$1 != 200)) return null;
      final [running, latest] = [
        for (final (_, text) in answers) ServerFiles.parse(text),
      ];
      return mapEquals(running, latest);
    } catch (_) {
      // No network, or an answer that makes no sense.
      return null;
    } finally {
      http.close(force: true);
    }
  }

  /// Downloads the new version, unless that was done before, and lets Android
  /// ask to install it. After the install Android closes the app.
  Future<void> update() async {
    final release = _release;
    if (busy || !canInstall || release?.file == null) return;
    _progress = 0;
    _show(UpdateStep.downloading);
    final File app;
    try {
      app = await _download(release!);
    } on _Broken {
      return _show(
        UpdateStep.available,
        problem: 'The download was damaged. Try again.',
      );
    } on FileSystemException {
      return _show(
        UpdateStep.available,
        problem: 'Could not save the download. Is there enough space?',
      );
    } catch (_) {
      return _show(
        UpdateStep.available,
        problem: 'The download stopped. Check your connection and try again.',
      );
    }
    final attempt = ++_attempt;
    _show(UpdateStep.installing);
    try {
      await _android.invokeMethod<void>('install', app.path);
    } on PlatformException catch (e) {
      // Pressed again since: this answer is about the earlier question.
      if (attempt != _attempt) return;
      final problem = _refusals[e.code] ?? _refused;
      final reason = e.message;
      _show(
        UpdateStep.available,
        problem: reason == null ? problem : '$problem\n\nReason: $reason',
      );
    } on MissingPluginException {
      _show(UpdateStep.available, problem: _refused);
    }
  }

  int _attempt = 0;

  static const _refused = 'Android could not install the update.';

  /// By the codes from UpdateInstaller.kt.
  static const _refusals = {
    'cancelled': 'The update was not installed.',
    'storage': 'There is not enough space to install the update.',
    'blocked': 'This phone does not allow installing the update.',
    'signature':
        'This update is signed with another key than your app, so Android '
        'would refuse it. Do not remove the app to get around that: it would '
        'delete your sessions.',
    'wrong': 'The file on GitHub is not a newer KarTommy.',
  };

  Future<File> _download(AppRelease release) async {
    final done = File('${folder.path}/KarTommy-${release.version}.apk');
    if (release.sha256 != null &&
        await done.exists() &&
        await _hash(done) == release.sha256) {
      return done;
    }
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final part = File('${done.path}.part');
    final http = _http()..connectionTimeout = _patience;
    try {
      final request = await http.getUrl(release.file!).timeout(_patience);
      final response = await request.close().timeout(_patience);
      if (response.statusCode != 200) {
        throw HttpException('Status ${response.statusCode}');
      }
      final size = release.size;
      var received = 0, shown = 0;
      final sink = part.openWrite();
      try {
        await sink.addStream(
          response.timeout(_patience).map((bytes) {
            received += bytes.length;
            final percent = size == null ? 0 : received * 100 ~/ size;
            if (percent != shown) {
              shown = percent;
              _progress = (received / size!).clamp(0, 1);
              notifyListeners();
            }
            return bytes;
          }),
        );
      } finally {
        await sink.close();
      }
      if (size != null && received != size ||
          release.sha256 != null && await _hash(part) != release.sha256) {
        await part.delete();
        throw const _Broken();
      }
    } finally {
      http.close(force: true);
    }
    return part.rename(done.path);
  }

  static Future<String> _hash(File file) async =>
      '${await sha256.bind(file.openRead()).first}';
}

class _Broken implements Exception {
  const _Broken();
}
