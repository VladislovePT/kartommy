import 'dart:convert';

/// The files on GitHub that the server is made of.
abstract final class ServerFiles {
  /// The commit in a version such as "1.25.0 (089ac77)".
  static String? commitOf(String version) =>
      RegExp(r'\(([0-9a-f]{7,64})\)$').firstMatch(version)?[1];

  /// Where GitHub lists them, as they were at [commit].
  static Uri at(String commit) => Uri.https(
    'api.github.com',
    '/repos/VladislovePT/kartommy/git/trees/$commit:server',
    {'recursive': '1'},
  );

  /// Each file with the hash of what is in it, without those that change
  /// nothing for a running server. Throws for something else than such a list.
  static Map<String, String> parse(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    if (json['truncated'] == true) throw const FormatException('Not all files');
    return {
      for (final file in (json['tree'] as List).cast<Map<String, dynamic>>())
        if (file['type'] == 'blob' && _matters(file['path'] as String))
          file['path'] as String: file['sha'] as String,
    };
  }

  static bool _matters(String path) =>
      !path.startsWith('test/') &&
      !path.endsWith('.md') &&
      !const {
        'analysis_options.yaml',
        'install.sh',
        '.env.example',
        '.dockerignore',
      }.contains(path);
}
