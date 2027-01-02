import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/racebox_protocol.dart';
import 'package:kartommy/core/simulated_drive.dart';
import 'package:kartommy/core/race_simulator.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/store.dart';
import 'package:kartommy/sync/sync_controller.dart';
import 'package:kartommy/ui/delete_dialog.dart';
import 'package:kartommy/ui/session_screen.dart';
import 'package:kartommy/ui/storage.dart';
import 'package:kartommy/ui/sync_screen.dart';
import 'package:kartommy/ui/theme.dart';
import 'package:kartommy/ui/track_detail_screen.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fonts.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// Somebody is signed in, to a server that does not answer.
class _Vault implements LoginVault {
  @override
  Future<String?> read() async =>
      '{"server":"https://127.0.0.1:9","clientId":"c",'
      '"tokenEndpoint":"https://127.0.0.1:9/token","access":"a",'
      '"refresh":null,"expires":"2099-01-01T00:00:00Z",'
      '"email":"kart.driver@example.com"}';

  @override
  Future<void> write(String? v) async {}
}

void main() {
  late Directory dir;
  late AppController app;

  setUpAll(loadFonts);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kartommy');
    TrackMap.testTiles = SavedTiles();
  });
  tearDown(() {
    TrackMap.testTiles = null;
    dir.deleteSync(recursive: true);
  });

  /// Three drives, of which the server had no room for the last one.
  Future<void> open(
    WidgetTester tester, {
    int? limit = 20000000,
    int? left,
    String? support,
  }) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final store = Store(dir);
      for (final (i, laps) in [6, 9, 12].indexed) {
        final start = DateTime.utc(2026, 12, 20 + i, 15);
        final sim = RaceSimulator(
          batalha.outline,
          startUs: start.microsecondsSinceEpoch,
          laps: laps,
          mistakes: exampleMistakes,
        );
        final drive = SimulatedDrive(sim);
        final info = SessionInfo(
          id: 's$i',
          startedAt: start,
          deviceName: 'RaceBox',
          track: batalha.layouts.first,
          kart: '390 cc',
          lapCount: laps,
          bestLapUs: 48123000 - i * 311000,
        );
        final recorder = await store.record(info);
        for (var k = 0; k / 25 < sim.duration; k++) {
          recorder.add(
            RaceBoxProtocol.frame(
              0xFF,
              0x01,
              encodeLiveData(drive.sampleAt(k / 25)),
            ),
          );
        }
        await recorder.close();
      }
      await File('${dir.path}/sync.json').writeAsString(
        jsonEncode({
          'account': 'https://127.0.0.1:9 kart.driver@example.com',
          'cloud': {
            'canRemove': true,
            'used': 151000 + 226000 + 17 * 1104000,
            'limit': limit,
            'left': left,
            'support': support,
            'sizes': {
              's0': 151000,
              's1': 226000,
              // From another phone.
              for (var i = 0; i < 17; i++) 'x$i': 1104000,
            },
          },
          'noRoom': {'s2': 301000},
        }),
      );
      app = AppController(store);
      await app.load();
      app.sync = SyncController(app, store, vault: _Vault());
      await app.sync!.load();
    });
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: karTommyTheme(),
        home: page,
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    app.sync!.dispose();
  }

  Future<void> shot(String name) async {
    if (!screenshots) return;
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('shots/$name.png'),
    );
  }

  testWidgets('a session shows its size here and in the cloud', (tester) async {
    await open(tester);
    await show(tester, TrackDetailScreen(app, batalha));
    await tester.dragUntilVisible(
      find.byIcon(Icons.cloud_off_outlined),
      find.byType(Scrollable).first,
      const Offset(0, -200),
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 500));
    final first = app.sessions.firstWhere((s) => s.id == 's0');
    expect(find.text(formatSize(app.sizeHere(first)!)), findsOneWidget);
    expect(find.text('151 kB'), findsOneWidget);
    expect(find.text('226 kB'), findsOneWidget);
    expect(find.byIcon(Icons.smartphone), findsNWidgets(3));
    expect(find.byIcon(Icons.cloud_outlined), findsNWidgets(2));
    expect(
      find.bySemanticsLabel(RegExp('Not in the cloud, which is full')),
      findsWidgets,
    );
    await shot('storage_sessions');
    await close(tester);
  });

  testWidgets('takes a session out of the cloud and puts it back', (
    tester,
  ) async {
    await open(tester);
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    SessionInfo first() => app.sessions.firstWhere((s) => s.id == 's0');
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await settle();
    }

    /// The page knows about a change once it is saved, which takes a while on a
    /// busy computer. Until then the menu is the old one.
    Future<void> menu(String action) async {
      for (var i = 0; i < 50; i++) {
        await tester.tap(find.byTooltip('Show menu'));
        await settle();
        if (find.text(action).evaluate().isNotEmpty) break;
        await tester.tapAt(const Offset(5, 400));
        await settle();
      }
      await tap(action);
    }

    await show(tester, SessionScreen(app, first()));
    await settle();
    await menu('Delete');
    for (final choice in ['From the cloud', 'From this phone', 'Everywhere']) {
      expect(find.text(choice), findsOneWidget);
    }
    await shot('storage_delete');
    await tap('Cancel');
    expect(first().inCloud, isTrue);

    // The server does not answer, so nobody knows if the cloud has it.
    await menu('Delete');
    await tap('From this phone');
    await waitFor(tester, find.byType(SnackBar));
    expect(app.isHere(first()), isTrue);
    expect(find.byType(SnackBar), findsOneWidget);

    await menu('Delete');
    await tap('From the cloud');
    expect(first().inCloud, isFalse);
    await menu('Put in the cloud');
    expect(first().inCloud, isTrue);
    // The test deletes the folder, so not before this is saved too.
    final saved = File('${app.store.dataFile('s0').parent.path}/session.json');
    bool inCloud() =>
        (jsonDecode(saved.readAsStringSync()) as Map)['cloud'] != false;
    await waitUntil(tester, inCloud);
    expect(inCloud(), isTrue);
    await close(tester);
  });

  testWidgets('a session without a cloud can only go for good', (tester) async {
    await open(tester);
    final last = app.sessions.firstWhere((s) => s.id == 's2');
    await show(tester, const Scaffold());
    unawaited(
      DeleteDialog.show(tester.element(find.byType(Scaffold)), app, last),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Everywhere'), findsOneWidget);
    expect(find.text('From this phone'), findsNothing);
    await close(tester);
  });

  testWidgets('a session that is only in the cloud can be downloaded', (
    tester,
  ) async {
    await open(tester);
    await tester.runAsync(() => app.store.deleteData('s0'));
    await show(tester, TrackDetailScreen(app, batalha));
    await tester.dragUntilVisible(
      find.byIcon(Icons.download),
      find.byType(Scrollable).first,
      const Offset(0, -200),
    );
    expect(find.text('151 kB'), findsOneWidget);
    expect(find.byIcon(Icons.smartphone), findsNWidgets(2));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 500));
    await shot('storage_cloud_only');
    await close(tester);
  });

  testWidgets('the sync page shows how full the cloud is', (tester) async {
    await open(tester);
    await show(tester, SyncScreen(app.sync!));
    expect(find.text('19.1 of 20 MB used'), findsOneWidget);
    expect(find.text('19 sessions'), findsOneWidget);
    expect(find.textContaining('From the cloud'), findsOneWidget);
    await shot('storage_sync');
    await close(tester);
  });

  testWidgets('a full server asks for support, and only then', (tester) async {
    await open(
      tester,
      limit: 100000000,
      left: 0,
      support: 'https://example.com/help',
    );
    await show(tester, SyncScreen(app.sync!));
    expect(find.text('The server is full'), findsOneWidget);
    expect(find.text('Support KarTommy'), findsOneWidget);
    // Deleting sessions would not help much.
    expect(find.textContaining('From the cloud'), findsNothing);
    await shot('server_full');
    await close(tester);
    await open(tester, left: 5000000, support: 'https://example.com/help');
    await show(tester, SyncScreen(app.sync!));
    expect(find.text('Support KarTommy'), findsNothing);
    await close(tester);
  });

  testWidgets('a server without a page for support has no button', (
    tester,
  ) async {
    await open(tester, left: 0);
    await show(tester, SyncScreen(app.sync!));
    expect(find.text('The server is full'), findsOneWidget);
    expect(find.text('Support KarTommy'), findsNothing);
    await close(tester);
  });

  testWidgets('says what goes and what stays before an account is deleted', (
    tester,
  ) async {
    await open(tester);
    await tester.runAsync(() async {
      await app.store.deleteData('s0');
      await app.load();
    });
    await show(tester, SyncScreen(app.sync!));
    await tester.scrollUntilVisible(find.text('Delete account'), 200);
    await shot('account_page');
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    expect(find.text('One session is only in the cloud'), findsOneWidget);
    await shot('delete_account');
    await tester.scrollUntilVisible(
      find.text('Delete my account'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Delete my account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This cannot be undone.'), findsOneWidget);
    await shot('delete_account_sure');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(app.sync!.signedIn, isTrue);

    // It fits a small phone with large text too.
    tester.view.physicalSize = const Size(320, 568) * 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('without a limit there is no bar', (tester) async {
    await open(tester, limit: null);
    await show(tester, SyncScreen(app.sync!));
    expect(find.text('19.1 MB used'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await close(tester);
  });

  test('sizes are short', () {
    expect(formatSize(0), '0 kB');
    expect(formatSize(1), '1 kB');
    expect(formatSize(280651), '281 kB');
    expect(formatSize(999499), '1.0 MB');
    expect(formatSize(6017704), '6.0 MB');
    expect(formatSize(123456789), '123 MB');
  });
}
