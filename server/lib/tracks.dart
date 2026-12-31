import 'dart:convert';
import 'dart:io';

import 'archive.dart';

/// The officially supported tracks, one file each: ID.json. The app defines
/// what is in them, in lib/core/venues.dart.
class SupportedTracks {
  SupportedTracks._(this._all);

  final Map<String, Map<String, dynamic>> _all;

  static Future<SupportedTracks> load(Directory folder) async {
    final all = <String, Map<String, dynamic>>{};
    if (await folder.exists()) {
      await for (final file in folder.list()) {
        if (file is! File || !file.path.endsWith('.json')) continue;
        try {
          final track = parse(await file.readAsString());
          if (file.uri.pathSegments.last != '${track['id']}.json') {
            throw const FormatException('Named after another track');
          }
          all[track['id'] as String] = track;
        } catch (e) {
          // One damaged file must not hide the others.
          stderr.writeln('Could not read ${file.path}: $e');
        }
      }
    }
    return SupportedTracks._(all);
  }

  /// Checks what the server itself needs to know about a track.
  static Map<String, dynamic> parse(String text) {
    final json = jsonDecode(text);
    if (json case {
      'format': int _,
      'id': final String id,
      'version': int _,
      'name': String _,
      'place': String _,
      'layouts': final List<dynamic> layouts,
    } when Archive.validId(id)) {
      if (layouts.isNotEmpty &&
          layouts.every((t) => t is Map && t['id'] is String)) {
        return json as Map<String, dynamic>;
      }
    }
    throw const FormatException('Not a track');
  }

  Map<String, dynamic>? operator [](String id) => _all[id];

  /// Enough to choose from, and for a phone to see what is new.
  late final List<Map<String, dynamic>> list = [
    for (final t in _all.values)
      {
        for (final key in const ['id', 'version', 'format', 'name', 'place'])
          key: t[key],
        'layouts': [for (final l in t['layouts'] as List) l['id']],
      },
  ]..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
}
