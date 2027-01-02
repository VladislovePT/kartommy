import 'dart:convert';
import 'dart:io';

/// A page as a browser would have it.
class Page {
  Page(this.status, this.text, this.headers);

  final int status;
  final String text;
  final HttpHeaders headers;

  String? get location => headers.value('location');

  /// The mark in every form of a login.
  String get token => RegExp(
    r'(?:name="t" value="|\?t=)([A-Za-z0-9_-]+)',
  ).firstMatch(text)![1]!;

  /// Where "Open KarTommy" leads.
  Uri get app => Uri.parse(
    RegExp(
      'href="(pt[^"]+)"',
    ).firstMatch(text)![1]!.replaceAll('&#47;', '/').replaceAll('&amp;', '&'),
  );
}

/// Just enough of a browser to sign in with: it keeps one server's cookies.
class Browser {
  Browser(this.port);

  /// Where the server really is, whatever address it goes by.
  final int port;
  final cookies = <String, String>{};
  final _client = HttpClient();

  Future<Page> get(String path) => _open('GET', path, null);

  Future<Page> post(String path, Map<String, String> form) =>
      _open('POST', path, form);

  Future<Page> _open(String method, String path, Map<String, String>? f) async {
    final q = await _client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:$port$path'),
    );
    q.followRedirects = false;
    if (cookies.isNotEmpty) {
      q.headers.set(
        'cookie',
        [for (final c in cookies.entries) '${c.key}=${c.value}'].join('; '),
      );
    }
    if (f != null) {
      q.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      q.write(Uri(queryParameters: f).query);
    }
    final r = await q.close();
    for (final c in r.cookies) {
      cookies[c.name] = c.value;
    }
    return Page(r.statusCode, await utf8.decodeStream(r), r.headers);
  }

  void close() => _client.close(force: true);
}
