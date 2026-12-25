import 'dart:convert';

/// A version of the app on GitHub Releases.
class AppRelease {
  const AppRelease({
    required this.version,
    this.notes = '',
    this.file,
    this.size,
    this.sha256,
  });

  /// Such as "1.20.0".
  final String version;
  final String notes;

  /// The Android app. Null when the release came without one.
  final Uri? file;
  final int? size;

  /// What GitHub worked out for the file, to notice a broken download.
  final String? sha256;

  static final latest = Uri.https(
    'api.github.com',
    '/repos/VladislovePT/kartommy/releases/latest',
  );

  /// Where to go by hand.
  static const page = 'github.com/VladislovePT/kartommy/releases';

  /// Throws a [FormatException] for something else than a release.
  static AppRelease parse(String text) {
    final json = jsonDecode(text);
    final tag = json is Map ? json['tag_name'] : null;
    final version = _numbers.firstMatch(tag is String ? tag : '')?.group(0);
    if (json is! Map || version == null) {
      throw const FormatException('Not a release');
    }
    final assets = json['assets'];
    final app = (assets is List ? assets : const <Object?>[])
        .whereType<Map<dynamic, dynamic>>()
        .where((a) => '${a['name']}'.toLowerCase().endsWith('.apk'))
        .firstOrNull;
    final file = Uri.tryParse('${app?['browser_download_url']}');
    final digest = '${app?['digest']}';
    return AppRelease(
      version: version,
      notes: _plain('${json['body'] ?? ''}'),
      file: file != null && file.isScheme('https') ? file : null,
      size: switch (app?['size']) {
        final int size when size > 0 => size,
        _ => null,
      },
      sha256: digest.startsWith('sha256:')
          ? digest.substring(7).toLowerCase()
          : null,
    );
  }

  static final _numbers = RegExp(r'\d+(\.\d+)*');

  /// Release notes without the signs of Markdown.
  static String _plain(String text) => text
      .replaceAll('\r', '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (link) => link[1]!)
      .replaceAll(RegExp(r'^#+ *', multiLine: true), '')
      .replaceAll(RegExp(r'^[-*] +', multiLine: true), '• ')
      .replaceAll(RegExp(r'\*\*|`'), '')
      .trim();

  /// Compares number by number, so 1.10 comes after 1.9.
  bool isNewerThan(String installed) {
    final a = _split(version), b = _split(installed);
    for (var i = 0; i < a.length || i < b.length; i++) {
      final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  static List<int> _split(String version) => [
    for (final n in (_numbers.firstMatch(version)?[0] ?? '').split('.'))
      int.tryParse(n) ?? 0,
  ];
}
