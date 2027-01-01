// Prints, because it is a command.
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:kartommy/core/lap_timer.dart';
import 'package:kartommy/core/pit_zone.dart';
import 'package:kartommy/core/race_start.dart';
import 'package:kartommy/core/sample.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/backup.dart';
import 'package:kartommy/data/store.dart';

/// Puts the sessions of an exported file through the lap timer, the pit stop
/// detection and the race start detection of this code, and prints what they find:
///   dart run tool/replay.dart FILE.zip
Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run tool/replay.dart FILE.zip');
    exit(64);
  }
  final folder = await Directory.systemTemp.createTemp('kartommy_replay');
  try {
    final backup = await Backup.read(File(args.single));
    final store = Store(folder);
    final ids = await backup.unpack(store, backup.sessions.map((s) => s.id));
    for (final info in backup.sessions) {
      if (ids.contains(info.id)) {
        _print(info, await store.loadSamples(info.id), backup);
      } else {
        print('\n${info.id}: damaged recording');
      }
    }
  } on BackupProblem catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  } finally {
    await folder.delete(recursive: true);
  }
}

void _print(SessionInfo info, List<Sample> samples, Backup backup) {
  final track = info.track;
  print(
    '\n${info.id}: ${info.startedAt.toUtc()}, ${track?.name ?? 'no track'}, '
    '${info.kart ?? 'kart not set'}, ${info.deviceName}',
  );
  final usable = [
    for (final s in samples)
      if (s.usable) s,
  ];
  print('${samples.length} readings, ${usable.length} usable');
  if (usable.isEmpty) return;
  final start = usable.first.timeUs;
  String at(int us) => '${((us - start) / 1e6).toStringAsFixed(2)} s';
  print('Lasts ${at(usable.last.timeUs)}');
  for (var i = 1; i < usable.length; i++) {
    final gap = usable[i].timeUs - usable[i - 1].timeUs;
    if (gap > 1000000) {
      print('No GPS for ${gap / 1e6} s from ${at(usable[i - 1].timeUs)}');
    }
  }
  if (track == null) return;
  for (final lap in LapTimer.replay(track, samples).laps) {
    print(
      'Lap ${lap.number}: ${(lap.durationUs / 1e6).toStringAsFixed(3)} s from '
      '${at(lap.startUs)}${lap.approximate ? ', approximate' : ''}',
    );
  }
  final venue = venueAt(track.finish.latitude, track.finish.longitude);
  final zone = backup.pitZones[venue?.id ?? track.id] ?? venue?.pit;
  if (zone == null) return print('No pit zone known');
  final pit = PitDetector(zone), grid = GridWatch(track.finish, zone);
  for (final s in samples) {
    if (grid.add(s) case final move?) {
      print(
        move == GridMove.launched
            ? 'Left the grid at ${at(grid.lastStillUs)}, noticed at '
                  '${at(s.timeUs)}'
            : 'Stands on the grid, noticed at ${at(s.timeUs)}',
      );
    }
    if (pit.add(s) case final event?) {
      print(
        'Pit ${event.move.name} at ${at(event.atUs)}'
        '${event.approximate ? ', approximate' : ''}, noticed at '
        '${at(s.timeUs)}',
      );
    }
  }
}
