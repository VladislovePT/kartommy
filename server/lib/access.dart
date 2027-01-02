import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

import 'keys.dart';

export 'keys.dart' show NotAllowed;

/// Checks the signed note that Cloudflare Access adds to every request it lets
/// through. Without a valid one nobody gets in, so reaching the server around
/// Cloudflare is no use.
class AccessGuard {
  AccessGuard({required this.team, required this.audience, Uri? certs})
    : _keys = PublicKeys(certs ?? Uri.parse('$team/cdn-cgi/access/certs'));

  /// For example https://example.cloudflareaccess.com
  final String team;

  /// The application's "AUD tag".
  final String audience;

  final PublicKeys _keys;

  static const header = 'cf-access-jwt-assertion';

  /// The email address of the person signed in. Throws [NotAllowed] with the
  /// reason, which helps the owner to find a wrong setting. What it tells is in
  /// the visitor's own note, or no secret.
  Future<String> email(String? token) async {
    if (token == null) {
      throw const NotAllowed(
        'The request did not come through Cloudflare Access. Is there an Access '
        'application for exactly this address?',
      );
    }
    const unreadable = NotAllowed('The note from Cloudflare is not readable.');
    final Map claims;
    try {
      claims = JWT.decode(token).payload as Map;
    } catch (_) {
      throw unreadable;
    }
    final issuer = claims['iss'];
    if (issuer is! String) throw unreadable;
    if (issuer != team) {
      throw NotAllowed(
        'The login is from the team $issuer, but ACCESS_TEAM is $team.',
      );
    }
    await _keys.check(token, service: team);

    // From here on the note is known to be Cloudflare's.
    final aud = claims['aud'];
    if (aud is List ? !aud.contains(audience) : aud != audience) {
      throw NotAllowed(
        'The login is for the Access application with the AUD tag '
        '${aud is List ? aud.join(', ') : aud}, but ACCESS_AUD is $audience.',
      );
    }
    if (!inTime(claims)) {
      throw NotAllowed(
        'The login is not valid at this time. The clock of the server says '
        '${DateTime.now().toUtc().toIso8601String()}.',
      );
    }
    final email = claims['email'];
    if (email is! String || !email.contains('@')) {
      throw const NotAllowed('The login has no email address.');
    }
    return email.trim().toLowerCase();
  }
}
