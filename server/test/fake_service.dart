import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:kartommy_server/sign_in.dart';

import 'fake_access.dart';

/// Stands in for Google or Microsoft. Its keys are those of [FakeAccess].
class FakeService {
  FakeService(this.access, this.name);

  final FakeAccess access;
  final String name;

  late final service = LoginService(
    name: name,
    clientId: 'client-of-$name',
    page: Uri.parse('${access.url}/$name'),
    issuers: {'https://$name.example'},
    keys: Uri.parse('${access.url}/cdn-cgi/access/certs'),
  );

  String note(
    String nonce, {
    String? subject = '1',
    String email = 'vlad@example.com',
    bool? verified = true,
    String? person = 'Vlad A',
    String? audience,
    String? issuer,
    Duration life = const Duration(minutes: 5),
  }) => access.sign(
    JWT(
      {
        'sub': ?subject,
        'email': email,
        'email_verified': ?verified,
        'name': ?person,
        'nonce': nonce,
        'aud': audience ?? service.clientId,
      },
      issuer: issuer ?? 'https://$name.example',
      header: {'kid': 'k1'},
    ),
    life,
  );
}
