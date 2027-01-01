import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Taps the text field, lets the keyboard slide in as on a phone, and types.
/// `enterText` alone also works when a phone would close the keyboard again.
Future<void> typeOnPhone(WidgetTester tester, String text) async {
  final field = find.byType(TextField).last;
  await tester.tap(field);
  await tester.pump();
  for (var height = 0; height <= 600; height += 100) {
    tester.view.viewInsets = FakeViewPadding(bottom: height.toDouble());
    await tester.pump(const Duration(milliseconds: 30));
  }
  await tester.pump(const Duration(milliseconds: 600));
  expect(tester.testTextInput.isVisible, isTrue, reason: 'the keyboard closed');
  await tester.enterText(field, text);
  tester.view.resetViewInsets();
  await tester.pump(const Duration(milliseconds: 300));
}
