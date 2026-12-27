import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/live/team_message.dart';
import 'package:kartommy/ui/message_view.dart';
import 'package:kartommy/ui/messages_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

void main() {
  setUpAll(loadFonts);

  group('on the phone in the kart', () {
    Map<String, Object> message(
      String id, {
      bool urgent = false,
      int ageMs = 0,
    }) => {'id': id, 'title': id, 'text': '', 'urgent': urgent, 'ageMs': ageMs};
    TeamInbox inbox() {
      final box = TeamInbox()..open();
      addTearDown(box.dispose);
      return box;
    }

    testWidgets('normal for 3 seconds, urgent for 5 and first', (t) async {
      final box = inbox()..visible = true;
      box.receive([message('a'), message('b'), message('c', urgent: true)]);
      expect(box.current!.title, 'c');
      // The server repeats them until it knows.
      box.receive([message('a'), message('c', urgent: true)]);
      await t.pump(const Duration(milliseconds: 4900));
      expect(box.current!.title, 'c');
      await t.pump(const Duration(milliseconds: 200));
      expect(box.current!.title, 'a');
      expect(box.unconfirmed, ['c', 'a']);
      box.confirmed(['c']);
      await t.pump(const Duration(milliseconds: 2900));
      expect(box.current!.title, 'b');
      box.receive([message('d', urgent: true)]);
      expect(box.current!.title, 'd');
      await t.pump(const Duration(milliseconds: 5000));
      expect(box.current, isNull);
      expect(box.unconfirmed, ['a', 'b', 'd']);
    });

    testWidgets('an old one never appears', (t) async {
      final box = inbox();
      box.receive([message('a', ageMs: 14800), message('b')]);
      expect(box.current, isNull);
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      box.visible = true;
      expect(box.current!.title, 'b');
      expect(box.unconfirmed, ['b']);
      box.close();
      expect(box.current, isNull);
    });

    test('nonsense from the server is left out', () {
      final box = inbox()..visible = true;
      box.receive(null);
      box.receive([
        1,
        <String, Object>{},
        {'title': 'x'},
      ]);
      expect(box.current, isNull);
    });
  });

  testWidgets('ready messages are kept, also when all are deleted', (t) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(393, 852) * 2;
    addTearDown(t.view.reset);
    final dir = (await t.runAsync(
      () => Directory.systemTemp.createTemp('kartommy_messages'),
    ))!;
    addTearDown(() => dir.deleteSync(recursive: true));
    final app = AppController(Store(dir));
    await t.runAsync(app.load);
    Future<void> step() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }

    Future<void> shot(String name) async {
      if (!screenshots) return;
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('shots/$name.png'),
      );
    }

    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: MessagesScreen(app),
      ),
    );
    expect(find.text('Box'), findsNWidgets(2));

    await t.tap(find.text('Add urgent message'));
    await step();
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(t.widget<FilledButton>(save).onPressed, isNull);
    await t.enterText(find.byType(TextField).first, 'one two three');
    await t.pump();
    expect(find.textContaining('One or two words, so'), findsOneWidget);
    expect(t.widget<FilledButton>(save).onPressed, isNull);
    await t.enterText(find.byType(TextField).first, ' Slow  down ');
    await t.enterText(find.byType(TextField).last, 'Yellow flag ahead');
    await t.pump();
    expect(
      t.widget<MessageView>(find.byType(MessageView)).message,
      const TeamMessage('Slow down', 'Yellow flag ahead', urgent: true),
    );
    await step();
    await shot('message_edit');
    await t.tap(save);
    await step();
    expect(find.text('Slow down'), findsOneWidget);
    await shot('messages');

    // The normal one becomes another normal one.
    await t.tap(find.text('Box').first);
    await step();
    await t.enterText(find.byType(TextField).first, 'Push');
    await t.pump();
    await t.tap(save);
    await step();
    expect(app.premade(urgent: false).single.title, 'Push');

    for (final title in ['Push', 'Box', 'Slow down']) {
      await t.tap(find.text(title));
      await step();
      await t.tap(find.byTooltip('Delete message'));
      await step();
    }
    expect(app.premade(urgent: true), isEmpty);
    // Saving goes on in the background.
    final settings = File('${dir.path}/settings.json');
    await waitUntil(
      t,
      () =>
          settings.existsSync() &&
          (jsonDecode(settings.readAsStringSync()) as Map)['messages']
              is List &&
          ((jsonDecode(settings.readAsStringSync()) as Map)['messages'] as List)
              .isEmpty,
    );
    final again = AppController(Store(dir));
    await t.runAsync(again.load);
    expect(again.premade(urgent: false), isEmpty);
  });

  testWidgets('the longest message fits, whichever way up', (t) async {
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    for (final size in const [Size(393, 852), Size(320, 568), Size(568, 320)]) {
      t.view.physicalSize = size * 2;
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: karTommyTheme(),
          home: Scaffold(
            body: MessageView(
              TeamMessage('Mechanical problems!', 'Come in now ' * 6),
            ),
          ),
        ),
      );
      final screen = Offset.zero & size;
      for (final text in find.byType(Text).evaluate()) {
        final rect = t.getRect(find.byWidget(text.widget));
        expect(screen.contains(rect.topLeft), isTrue);
        expect(screen.contains(rect.bottomRight), isTrue);
      }
      if (screenshots) {
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('shots/message_${size.width.round()}.png'),
        );
      }
    }
  });

  testWidgets('an urgent one flashes, but not three times a second', (t) async {
    Color colour() => t
        .widget<ColoredBox>(
          find
              .descendant(
                of: find.byType(MessageView),
                matching: find.byType(ColoredBox),
              )
              .first,
        )
        .color;
    Future<int> changes(TeamMessage message) async {
      await t.pumpWidget(MaterialApp(home: MessageView(message)));
      var count = 0, last = colour();
      for (var i = 0; i < 50; i++) {
        await t.pump(const Duration(milliseconds: 100));
        if (colour() != last) count++;
        last = colour();
      }
      return count;
    }

    expect(await changes(TeamMessage.standard.first), 0);
    // There and back is one flash.
    expect(await changes(TeamMessage.standard.last), inInclusiveRange(10, 15));
  });
}
