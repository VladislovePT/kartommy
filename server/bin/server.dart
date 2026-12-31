import 'dart:async';
import 'dart:io';

import 'package:kartommy_server/access.dart';
import 'package:kartommy_server/server.dart';

Future<void> main() async {
  final env = Platform.environment;
  var team = (env['ACCESS_TEAM'] ?? '').trim();
  final audience = (env['ACCESS_AUD'] ?? '').trim();
  if (team.isEmpty || audience.isEmpty) {
    stderr.writeln(
      'Set ACCESS_TEAM (for example https://example.cloudflareaccess.com) and '
      'ACCESS_AUD (the AUD tag of the application in Cloudflare Access).',
    );
    exit(64);
  }
  if (!team.startsWith('https://')) team = 'https://$team';
  team = team.toLowerCase().replaceFirst(RegExp(r'/+$'), '');

  final server = await KartommyServer(
    AccessGuard(team: team, audience: audience),
    Directory(env['DATA_DIR'] ?? '/data'),
    version: env['VERSION'] ?? '',
    tracks: Directory(env['TRACKS_DIR'] ?? '/tracks'),
  ).start(InternetAddress.anyIPv4, int.parse(env['PORT'] ?? '8080'));
  stdout.writeln('KarTommy server on port ${server.port}, logins from $team');

  Future<void> stop(ProcessSignal _) async {
    await server.close();
    exit(0);
  }

  ProcessSignal.sigterm.watch().listen(stop);
  ProcessSignal.sigint.watch().listen(stop);
}
