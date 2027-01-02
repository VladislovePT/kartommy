import 'dart:async';
import 'dart:io';

import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/privacy.dart';
import 'package:kartommy_server/server.dart';
import 'package:kartommy_server/sign_in.dart';

Future<void> main() async {
  final env = Platform.environment;
  final folder = Directory(env['DATA_DIR'] ?? '/data');
  var team = (env['ACCESS_TEAM'] ?? '').trim();
  final audience = (env['ACCESS_AUD'] ?? '').trim();
  final SignInSettings? signIn;
  try {
    signIn = _signIn(env);
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exit(64);
  }
  final throughAccess = team.isNotEmpty && audience.isNotEmpty;
  if (!throughAccess && signIn == null) {
    stderr.writeln(
      'Nobody can sign in. Set PUBLIC_URL and a way to sign in (see '
      '.env.example), or ACCESS_TEAM and ACCESS_AUD for Cloudflare Access.',
    );
    exit(64);
  }
  if (!team.startsWith('https://')) team = 'https://$team';
  team = team.toLowerCase().replaceFirst(RegExp(r'/+$'), '');

  Set<String> addresses(String name) => {
    for (final a in (env[name] ?? '').toLowerCase().split(RegExp(r'[\s,;]+')))
      if (a.isNotEmpty) a,
  };
  final admins = addresses('ADMINS');

  final help = (env['SUPPORT_URL'] ?? '').trim();
  final support = help.isEmpty ? null : Uri.tryParse(help);
  if (help.isNotEmpty &&
      (support == null || !support.isScheme('https') || support.host.isEmpty)) {
    stderr.writeln('SUPPORT_URL has to be like https://example.com/support');
    exit(64);
  }

  final StorageLimits storage;
  try {
    storage = StorageLimits.parse(
      env['STORAGE_MB'] ?? '',
      env['STORAGE_MB_FOR'] ?? '',
      env['SERVER_GB'] ?? '',
    );
  } on FormatException catch (e) {
    stderr.writeln('STORAGE_MB, STORAGE_MB_FOR or SERVER_GB is wrong: $e');
    exit(64);
  }

  final server = await KartommyServer(
    throughAccess ? AccessGuard(team: team, audience: audience) : null,
    folder,
    signIn: signIn,
    version: env['VERSION'] ?? '',
    admins: admins,
    storage: storage,
    blocked: addresses('BLOCKED'),
    support: support,
    tracks: Directory(env['TRACKS_DIR'] ?? '/tracks'),
  ).start(InternetAddress.anyIPv4, int.parse(env['PORT'] ?? '8080'));
  stdout.writeln(
    'KarTommy server on port ${server.port}, logins '
    '${[if (signIn != null) 'at ${signIn.site}', if (throughAccess) 'from $team'].join(' and ')}',
  );
  if (admins.isEmpty) {
    stdout.writeln('Nobody can approve tracks: ADMINS is not set.');
  }

  Future<void> stop(ProcessSignal _) async {
    await server.close();
    exit(0);
  }

  ProcessSignal.sigterm.watch().listen(stop);
  ProcessSignal.sigint.watch().listen(stop);
}

/// The login of the server itself, or null when it is not set up.
SignInSettings? _signIn(Map<String, String> env) {
  String value(String name) => (env[name] ?? '').trim();
  bool on(String name, String yes, String no) {
    final text = value(name).toLowerCase();
    if (text == yes) return true;
    if (text == no || text.isEmpty) return false;
    throw FormatException('$name has to be $yes or $no, not "$text".');
  }

  final address = value('PUBLIC_URL');
  if (address.isEmpty) return null;
  final site = Uri.tryParse(
    address.contains('://') ? address : 'https://$address',
  );
  if (site == null || !site.isScheme('https') || site.host.isEmpty) {
    throw const FormatException(
      'PUBLIC_URL has to be like https://kart.example.com',
    );
  }
  final google = value('GOOGLE_CLIENT_ID');
  final microsoft = value('MICROSOFT_CLIENT_ID');
  if (google.isEmpty && microsoft.isEmpty) {
    throw const FormatException(
      'With PUBLIC_URL, set GOOGLE_CLIENT_ID, MICROSOFT_CLIENT_ID or both.',
    );
  }
  return SignInSettings(
    site: Uri.parse(site.origin),
    google: google.isEmpty ? null : LoginService.google(google),
    microsoft: microsoft.isEmpty ? null : LoginService.microsoft(microsoft),
    open: !on('SIGN_UP', 'code', 'open'),
    privacy: PrivacySettings.parse(
      value('PRIVACY_NAME'),
      value('PRIVACY_EMAIL'),
      value('PRIVACY_BACKUP_DAYS'),
    ),
  );
}
