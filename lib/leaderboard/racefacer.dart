import 'dart:convert';
import 'dart:io';

import 'board_source.dart';
import 'leaderboard.dart';

/// Reads the public live timing at live.racefacer.com. There is no published
/// description of it; this is what its own web page uses. So anything may be
/// missing or change.
class Racefacer implements BoardSource {
  Racefacer(this.track, {Future<String> Function(Uri)? get})
    : _get = get ?? _download;

  /// The name of the track in the address of its page.
  final String track;
  final Future<String> Function(Uri) _get;

  @override
  Future<Leaderboard> fetch() async => parse(
    await _get(
      Uri.https('live.racefacer.com', '/ajax/live-data', {'slug': track}),
    ),
  );

  static const _patience = Duration(seconds: 10);

  static Future<String> _download(Uri address) async {
    final http = HttpClient()..connectionTimeout = _patience;
    try {
      final request = await http.getUrl(address).timeout(_patience);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(_patience);
      if (response.statusCode != 200) {
        throw HttpException('Status ${response.statusCode}', uri: address);
      }
      return await response.transform(utf8.decoder).join().timeout(_patience);
    } finally {
      http.close(force: true);
    }
  }

  /// Throws a [FormatException] for something else than live timing.
  static Leaderboard parse(String text) {
    final json = jsonDecode(text);
    final data = json is Map ? json['data'] : null;
    if (data is! Map) throw const FormatException('Not live timing');
    // Without a race on, there is no list at all.
    final runs = data['runs'];
    return Leaderboard(
      title: [
        for (final key in ['event_name', 'stage_label'])
          if (_text(data[key]) case final part when part.isNotEmpty) part,
      ].join(', '),
      secondsLeft: _whole(data['time_left_in_seconds']),
      byTime: data['ranking_key'] == 'by_time',
      rows: [
        for (final r in runs is List ? runs : const <Object?>[])
          if (r is Map) _row(r),
      ],
    );
  }

  static BoardRow _row(Map<dynamic, dynamic> r) {
    final name = _text(r['name']), team = _text(r['team']);
    return BoardRow(
      id: _text(r['uuid'] ?? r['id']),
      name: name.isEmpty ? team : name,
      kart: _text(r['kart']),
      interval: _text(r['int']),
      position: _whole(r['pos']),
      laps: _whole(r['total_laps']),
      lastUs: _lap(r['last_time'], r['last_time_raw']),
      bestUs: _lap(r['best_time'], r['best_time_raw']),
    );
  }

  static String _text(Object? v) => v is String || v is num ? '$v'.trim() : '';

  static int? _whole(Object? v) =>
      v is num ? v.toInt() : num.tryParse(_text(v))?.toInt();

  /// The time as shown, "55.458" or "1:02.345", or else the raw one in
  /// milliseconds.
  static int? _lap(Object? shown, Object? raw) {
    final text = _text(shown);
    int? us;
    if (RegExp(r'^(\d+:){0,2}\d+\.\d{1,3}$').hasMatch(text)) {
      final parts = text.split(RegExp('[:.]'));
      final millis = int.parse(parts.removeLast().padRight(3, '0'));
      final seconds = parts.fold(0, (sum, p) => sum * 60 + int.parse(p));
      us = (seconds * 1000 + millis) * 1000;
    } else if (num.tryParse(_text(raw)) case final ms?) {
      us = (ms * 1000).round();
    }
    // Zero stands for no lap yet.
    return us == null || us <= 0 ? null : us;
  }
}
