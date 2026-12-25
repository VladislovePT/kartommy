import 'package:flutter_test/flutter_test.dart';

/// Lets files be read and written between the frames until [done], one step at
/// a time. Saving can take a while on a busy computer, so do not wait for a
/// fixed time instead.
Future<void> waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 1000 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Waits until [finder] finds something on the screen.
Future<void> waitFor(WidgetTester tester, Finder finder) =>
    waitUntil(tester, () => finder.evaluate().isNotEmpty);
