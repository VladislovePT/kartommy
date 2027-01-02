import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/sync/sync_controller.dart';

/// One asks the other, who accepts.
Future<void> befriend(SyncController a, SyncController b) async {
  expect(await a.askFriend(b.friends.code!), isNull);
  expect(await b.askFriend(a.friends.code!), isNull);
  await a.refreshFriends();
  expect(a.friends.current, isNotEmpty);
  expect(b.friends.current, isNotEmpty);
}
