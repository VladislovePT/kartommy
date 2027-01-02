import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/ui/code_boxes.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/befriend.dart';
import 'support/fonts.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

void main() {
  setUpAll(loadFonts);

  test('a personal code is found in the message that was sent', () {
    expect(
      CodeFormatter.clean(
        'Be my friend in KarTommy: Friends, then Add a friend.\n'
        'My code: K7RT4MXQ',
        8,
      ),
      'K7RT4MXQ',
    );
  });

  testWidgets('from a code to a friend, and back', (tester) async {
    final phones = Phones();
    void size(Size size) {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = size * 2;
    }

    size(const Size(393, 852));
    addTearDown(tester.view.reset);
    TrackMap.testTiles = SavedTiles();
    addTearDown(() => TrackMap.testTiles = null);

    Future<void> shot(String name) async {
      if (!screenshots) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await tester.pump();
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('shots/$name.png'),
      );
    }

    Future<void> tap(Finder finder) async {
      // In the middle, where no bar covers it.
      await Scrollable.maybeOf(finder.evaluate().first)?.position
          .ensureVisible(tester.renderObject(finder), alignment: 0.5);
      await tester.pump();
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    late AppController vlad, ana;
    await tester.runAsync(() async {
      await phones.begin();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => phones.dir.path,
      );
      final bruno = await phones.phone('bruno', as: 'bruno@example.com');
      await bruno.sync!.rename('Bruno');
      final tiago = await phones.phone('tiago', as: 'tiago@example.com');
      await tiago.sync!.rename('Tiago');
      ana = await phones.phone('ana', as: 'ana@example.com');
      await ana.sync!.rename('Ana');
      vlad = await phones.phone('vlad');
      await vlad.sync!.rename('Vlad');
      for (final app in [ana, vlad]) {
        await app.selectTrack(batalha.layouts.first);
      }
      await befriend(ana.sync!, bruno.sync!);
      await ana.sync!.askFriend(tiago.sync!.friends.code!);
    });
    final code = ana.sync!.friends.code!;

    // Vlad asks Ana.
    await tester.pumpWidget(KarTommyApp(vlad));
    await tap(find.byTooltip('Friends'));
    expect(find.textContaining('Nobody here yet'), findsOneWidget);
    await tap(find.text('Add a friend'));
    final send = find.widgetWithText(FilledButton, 'Send friend request');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    expect(find.text(vlad.sync!.friends.code!), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'AAAAAAAA');
    await waitFor(tester, find.textContaining('Nobody has this code'));
    await tester.enterText(find.byType(TextField), 'My code: $code');
    await waitFor(tester, find.text('Ana'));
    await tester.pump(const Duration(milliseconds: 600));
    await shot('friend_add');
    size(const Size(320, 568));
    await tester.pump();
    await shot('friend_add_small');
    await tap(send);
    await waitFor(tester, find.text('Has not answered yet'));
    size(const Size(393, 852));
    await tester.pump();
    expect(find.textContaining('Sent. Ana finds it'), findsOneWidget);

    // Ana sees it as soon as she looks.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(KarTommyApp(ana));
    await tap(find.byTooltip('Friends'));
    await waitFor(tester, find.text('Vlad wants to be your friend'));
    await tester.pump(const Duration(seconds: 1));
    final live = find.widgetWithText(
      SwitchListTile,
      'Friends can watch me live',
    );
    expect(tester.widget<SwitchListTile>(live).value, isTrue);
    await shot('friend_request');
    size(const Size(320, 568));
    await tester.pump();
    await tap(find.text('Accept'));
    await waitFor(tester, find.textContaining('are friends now'));
    size(const Size(393, 852));
    await tester.pump();
    expect(find.textContaining('wants to be your friend'), findsNothing);
    expect(ana.sync!.friends.current.map((f) => f.name), ['Bruno', 'Vlad']);

    // And removes Bruno.
    await tap(find.text('Bruno'));
    await tap(find.byTooltip('Remove friend'));
    await shot('friend_remove');
    await tap(find.text('Remove'));
    await waitFor(tester, find.text('Add a friend'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Bruno'), findsNothing);
    expect(ana.sync!.friends.current.single.name, 'Vlad');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(phones.finish);
    await tester.pump(const Duration(minutes: 6));
  });
}
