import 'dart:async';
import 'dart:io';

/// The internet between a phone and the server, which can go away.
class BadLine {
  BadLine._(this._door, this._to);

  final ServerSocket _door;
  final int _to;
  final Set<Socket> _open = {};

  /// Like a hotspot out of reach: nothing arrives and nobody says so.
  bool silent = false;

  /// Bytes in both directions, with everything that HTTP adds.
  int up = 0, down = 0;

  int get port => _door.port;

  static Future<BadLine> start(int to) async {
    final line = BadLine._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      to,
    );
    line._door.listen(line._connect);
    return line;
  }

  Future<void> _connect(Socket phone) async {
    final Socket server;
    try {
      server = await Socket.connect(InternetAddress.loopbackIPv4, _to);
    } on SocketException {
      return phone.destroy();
    }
    _open.addAll([phone, server]);
    var lost = false;
    void pass(Socket from, Socket to, void Function(int) count) {
      from.listen(
        (data) {
          // What was lost on the way does not come back later.
          lost |= silent;
          if (lost) return;
          count(data.length);
          to.add(data);
        },
        onError: (Object _) => to.destroy(),
        onDone: to.destroy,
        cancelOnError: true,
      );
      unawaited(to.done.then((_) {}, onError: (Object _) {}));
    }

    pass(phone, server, (n) => up += n);
    pass(server, phone, (n) => down += n);
  }

  Future<void> stop() async {
    await _door.close();
    for (final s in _open) {
      s.destroy();
    }
  }
}
