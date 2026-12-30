import 'dart:async';

import 'package:flutter/foundation.dart';

/// Something that the team tells the driver: one or two big words and a line
/// below them.
@immutable
class TeamMessage {
  const TeamMessage(this.title, this.text, {this.urgent = false});

  final String title, text;

  /// Flashes red instead of being yellow.
  final bool urgent;

  /// As in server/lib/live.dart.
  static const maxTitle = 20, maxText = 80;

  static const _box = 'Return to Pit on your next lap';

  /// What everyone starts with.
  static const standard = [
    TeamMessage('Box', _box),
    TeamMessage('Box', _box, urgent: true),
  ];

  /// How long the driver sees it.
  Duration get time => Duration(seconds: urgent ? 5 : 3);

  /// What is wrong with a title, for the user.
  static String? problemWith(String title) =>
      title.trim().split(RegExp(r'\s+')).length > 2
      ? 'One or two words, so that it can be large'
      : null;

  Map<String, dynamic> toJson() => {
    'title': title,
    'text': text,
    'urgent': urgent,
  };

  static TeamMessage? parse(Object? json) => switch (json) {
    {'title': final String title} when title.trim().isNotEmpty => TeamMessage(
      title,
      json['text'] is String ? json['text'] as String : '',
      urgent: json['urgent'] == true,
    ),
    _ => null,
  };

  /// The saved ones. Nothing saved is not the same as an empty list, which is
  /// what is left when the user deletes them all.
  static List<TeamMessage> listFrom(Object? json) =>
      json is List ? [for (final m in json) ?parse(m)] : standard;

  @override
  bool operator ==(Object other) =>
      other is TeamMessage &&
      other.title == title &&
      other.text == text &&
      other.urgent == urgent;

  @override
  int get hashCode => Object.hash(title, text, urgent);
}

enum MessageState { waiting, shown, missed }

/// A message as the team sees it afterwards.
class SentMessage {
  const SentMessage(this.message, this.by, this._shown, this._at);

  /// [now] is on a clock of the caller's own.
  factory SentMessage.fromJson(Map<String, dynamic> j, Duration now) =>
      SentMessage(
        TeamMessage.parse(j)!,
        j['by'] as String,
        j['shown'] == true,
        now - Duration(milliseconds: j['ageMs'] as int),
      );

  final TeamMessage message;

  /// The name of who sent it.
  final String by;
  final bool _shown;
  final Duration _at;

  /// A little longer than the phone in the kart may still show it, because it
  /// also has to say so.
  static const _missedAfter = Duration(seconds: 18);

  /// [over] is a drive that ended.
  MessageState stateAt(Duration now, {bool over = false}) => _shown
      ? MessageState.shown
      : over || now - _at > _missedAfter
      ? MessageState.missed
      : MessageState.waiting;

  Duration ageAt(Duration now) => now - _at;
}

/// The messages on the phone in the kart. Shows them one after another, urgent
/// ones first.
class TeamInbox extends ChangeNotifier {
  /// Counted from when the team sent it. An old "Box" would be wrong. The same
  /// as in server/lib/live.dart.
  static const life = Duration(seconds: 15);

  final _clock = Stopwatch()..start();
  final List<({String id, TeamMessage message, Duration until})> _queue = [];
  final Set<String> _known = {}, _unconfirmed = {};
  Timer? _timer;
  bool _open = false;

  TeamMessage? _current;

  /// What the driver sees now.
  TeamMessage? get current => _current;

  final _shown = Stopwatch();

  /// How much longer the driver sees it.
  Duration get left => (_current?.time ?? Duration.zero) - _shown.elapsed;

  /// The driver has read it.
  void dismiss() {
    _timer?.cancel();
    _current = null;
    _next();
    if (_current == null) notifyListeners();
  }

  bool _visible = false;

  /// Whether the driver can see live timing. Messages wait until then.
  set visible(bool visible) {
    if (visible == _visible) return;
    _visible = visible;
    _next();
  }

  /// Messages that were on the screen, which the server does not know yet.
  List<String> get unconfirmed => [..._unconfirmed];

  void confirmed(Iterable<String> ids) => _unconfirmed.removeAll(ids);

  /// A drive begins.
  void open() {
    close();
    _known.clear();
    _unconfirmed.clear();
    _open = true;
  }

  /// The drive is over.
  void close() {
    _open = false;
    _queue.clear();
    _timer?.cancel();
    _timer = null;
    if (_current == null) return;
    _current = null;
    notifyListeners();
  }

  /// Takes what the server sends, which repeats a message until it is
  /// confirmed.
  void receive(Object? json) {
    if (!_open || json is! List) return;
    for (final j in json) {
      final message = TeamMessage.parse(j);
      if (message == null) continue;
      if (j case {'id': final String id, 'ageMs': final int age}
          when _known.add(id)) {
        _queue.add((
          id: id,
          message: message,
          until: _clock.elapsed + life - Duration(milliseconds: age),
        ));
      }
    }
    _next();
  }

  void _next() {
    _queue.removeWhere((m) => m.until < _clock.elapsed);
    if (!_visible || !_open || _queue.isEmpty) return;
    var i = _queue.indexWhere((m) => m.message.urgent);
    // An urgent message takes the place of a normal one at once.
    if (_current != null && (_current!.urgent || i < 0)) return;
    if (i < 0) i = 0;
    final (:id, :message, until: _) = _queue.removeAt(i);
    _unconfirmed.add(id);
    _current = message;
    _shown
      ..reset()
      ..start();
    _timer?.cancel();
    _timer = Timer(message.time, dismiss);
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
