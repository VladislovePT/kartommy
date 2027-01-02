import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kartommy/app_controller.dart';
import 'package:kartommy/core/venues.dart';
import 'package:kartommy/data/face.dart';
import 'package:kartommy/main.dart';
import 'package:kartommy/sync/driver_profile.dart';
import 'package:kartommy/ui/crop_screen.dart';
import 'package:kartommy/ui/driver_profile_screen.dart';
import 'package:kartommy/ui/event_parts.dart';
import 'package:kartommy/ui/lap_boards_screen.dart';
import 'package:kartommy/ui/track_map.dart';
import 'package:kartommy_server/profile.dart';
import 'package:material_ui/material_ui.dart';

import 'support/befriend.dart';
import 'support/fonts.dart';
import 'support/phones.dart';
import 'support/saved_tiles.dart';
import 'support/wait.dart';

const screenshots = bool.fromEnvironment('SCREENSHOTS');

/// A driver with a helmet, drawn here because nobody's photo belongs in the
/// repository.
Future<Uint8List> helmet() async {
  const w = 600.0, h = 800.0;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  void fill(ui.Path path, int color) =>
      canvas.drawPath(path, ui.Paint()..color = ui.Color(color));
  ui.Path oval(double x, double y, double rx, double ry) => ui.Path()
    ..addOval(
      ui.Rect.fromCenter(center: ui.Offset(x, y), width: rx, height: ry),
    );
  canvas.drawColor(const ui.Color(0xFF7FB2D9), ui.BlendMode.src);
  fill(ui.Path()..addRect(const ui.Rect.fromLTWH(0, 430, w, h)), 0xFF5D6B5A);
  fill(oval(300, 760, 560, 420), 0xFF23272E);
  fill(oval(300, 760, 130, 420), 0xFFE23B3B);
  fill(oval(300, 350, 340, 380), 0xFFF4F6F8);
  fill(
    ui.Path.combine(
      ui.PathOperation.intersect,
      oval(300, 350, 340, 380),
      ui.Path()..addRect(const ui.Rect.fromLTWH(0, 200, w, 40)),
    ),
    0xFFE23B3B,
  );
  fill(
    ui.Path()..addRRect(
      ui.RRect.fromRectAndRadius(
        const ui.Rect.fromLTWH(160, 285, 280, 110),
        const ui.Radius.circular(50),
      ),
    ),
    0xFF14181D,
  );
  final image = await recorder.endRecording().toImage(w.toInt(), h.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

void main() {
  setUpAll(loadFonts);

  test('links from names and from what sites share', () {
    String? of(LinkSite site, String typed) => site.parse(typed)?.toString();
    const insta = 'https://www.instagram.com/vlad.karts';
    expect(of(LinkSite.instagram, ' @vlad.karts '), insta);
    expect(of(LinkSite.instagram, 'vlad.karts'), insta);
    expect(
      of(LinkSite.instagram, 'http://www.instagram.com/vlad.karts'),
      insta,
    );
    expect(of(LinkSite.instagram, '$insta?igsh=abc'), insta);
    expect(of(LinkSite.tiktok, 'vlad'), 'https://www.tiktok.com/@vlad');
    expect(
      of(LinkSite.facebook, 'facebook.com/profile.php?id=7'),
      'https://facebook.com/profile.php?id=7',
    );
    expect(
      of(LinkSite.sws, 'www.sodiwseries.com/en-gb/drivers/vlad-1.html'),
      'https://www.sodiwseries.com/en-gb/drivers/vlad-1.html',
    );
    for (final (site, bad) in [
      // A name does not lead anywhere there.
      (LinkSite.sws, 'Vlad'),
      (LinkSite.racefacer, 'https://www.racefacer.com/'),
      (LinkSite.racefacer, 'https://racefacer.com.example.com/vlad'),
      (LinkSite.instagram, 'https://example.com/vlad'),
      (LinkSite.instagram, 'instagram.com'),
      (LinkSite.instagram, 'javascript:alert(1)'),
      (LinkSite.instagram, 'two words'),
    ]) {
      expect(of(site, bad), isNull, reason: bad);
    }
    expect(LinkSite.instagram.nameIn(Uri.parse(insta)), 'vlad.karts');
    expect(
      LinkSite.youtube.nameIn(Uri.parse('https://youtube.com/@vlad')),
      'vlad',
    );
    expect(
      LinkSite.tiktok.nameIn(Uri.parse('https://vm.tiktok.com/Zab')),
      isNull,
    );
  });

  test('the server takes the links that the app makes', () {
    expect(Profile.sites, {for (final s in LinkSite.values) s.name: s.hosts});
    final links = {
      for (final s in LinkSite.values)
        s: s.parse(s.handle == null ? '${s.hosts.first}/en/vlad' : 'João_1')!,
    };
    final json = DriverProfile(
      links: links,
      track: (id: 'batalha', name: 'Euroindy Batalha'),
      public: false,
    ).toJson();
    expect(Profile.parseTrack(json['track']), json['track']);
    expect(Profile.fromJson(json).public, isFalse);
    expect(Profile.parseLinks(json['links']), isNotNull);
    expect(DriverProfile.fromJson(json).toJson(), json);
    expect(DriverProfile.fromJson(const {}).public, isTrue);
  });

  testWidgets('a picture becomes a small square without its details', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final wide = img.Image(width: 900, height: 300);
      img.fill(wide, color: img.ColorRgb8(200, 30, 30));
      wide.exif.imageIfd['Make'] = 'SecretCamera';
      final jpeg = img.encodeJpg(wide);
      expect(String.fromCharCodes(jpeg), contains('SecretCamera'));
      final picture = await readPicture(jpeg);
      final face = await makeFace(picture, guessFace(picture));
      picture.dispose();
      expect(String.fromCharCodes(face), isNot(contains('SecretCamera')));
      expect(Profile.isJpeg(face), isTrue);
      expect(face.length, lessThan(Profile.maxPhotoBytes));
      final small = img.decodeJpg(face)!;
      expect((small.width, small.height), (480, 480));
      expect(small.getPixel(240, 240).r, closeTo(200, 8));
    });
  });

  testWidgets('moving and zooming a picture chooses the part', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(432, 900);
    addTearDown(tester.view.reset);
    final image = (await tester.runAsync(
      () async => readPicture(await helmet()),
    ))!;
    addTearDown(image.dispose);
    Rect? part;
    Future<void> open() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => part = await Navigator.push<Rect>(
                context,
                MaterialPageRoute(builder: (_) => CropScreen(image)),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    Future<Rect> use() async {
      await tester.tap(find.text('Use picture'));
      await tester.pumpAndSettle();
      return part!;
    }

    final crop = find.descendant(
      of: find.byType(CropScreen),
      matching: find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onScaleUpdate != null,
      ),
    );

    // The picture is 600 x 800, and the circle 400 wide.
    await open();
    expect(await use(), const Rect.fromLTWH(0, 50, 600, 600));
    // It cannot be dragged away from the circle.
    await open();
    await tester.drag(crop, const Offset(300, -700));
    expect(await use(), const Rect.fromLTWH(0, 200, 600, 600));
    // Two fingers in the middle, twice as far apart.
    await open();
    final middle = tester.getCenter(crop);
    final a = await tester.startGesture(middle - const Offset(50, 0));
    final b = await tester.startGesture(middle + const Offset(50, 0));
    for (var i = 0; i < 20; i++) {
      await a.moveBy(const Offset(-5, 0));
      await b.moveBy(const Offset(5, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    final zoomed = await use();
    expect(zoomed.width, inInclusiveRange(190, 330));
    expect(zoomed.center.dx, closeTo(300, 12));
    expect(zoomed.center.dy, closeTo(350, 12));
    // The slider goes as far as it can.
    await open();
    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pump();
    expect((await use()).width, closeTo(120, 0.1));
    // What comes out is that part and nothing else.
    await tester.runAsync(() async {
      final face = await makeFace(image, const Rect.fromLTWH(0, 680, 20, 20));
      final pixel = img.decodeJpg(face)!.getPixel(240, 240);
      expect(pixel.r, closeTo(0x5D, 6));
      expect(pixel.g, closeTo(0x6B, 6));
    });
  });

  testWidgets('from the own page to the phone of a friend', (tester) async {
    final phones = Phones();
    void size(Size size) {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = size * 2;
    }

    const normal = Size(393, 852);
    size(normal);
    addTearDown(tester.view.reset);
    TrackMap.testTiles = SavedTiles();
    addTearDown(() => TrackMap.testTiles = null);
    final pick = DriverProfileScreen.pick, open = DriverCard.open;
    addTearDown(() {
      DriverProfileScreen.pick = pick;
      DriverCard.open = open;
    });
    final opened = <Uri>[];
    DriverCard.open = (link) async {
      opened.add(link);
      return true;
    };

    Future<void> shot(String name) async {
      if (!screenshots) return;
      // Pictures load in small steps, some of them in the time of the test.
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('shots/$name.png'),
      );
    }

    Future<void> tap(Finder finder) async {
      await Scrollable.maybeOf(finder.evaluate().first)?.position
          .ensureVisible(tester.renderObject(finder), alignment: 0.5);
      await tester.pump();
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    late AppController vlad, ana, eve;
    await tester.runAsync(() async {
      await phones.begin();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => phones.dir.path,
      );
      vlad = await phones.phone('vlad');
      await vlad.sync!.rename('Vlad');
      ana = await phones.phone('ana', as: 'ana@example.com');
      for (final app in [ana, vlad]) {
        await app.selectTrack(batalha.layouts.first);
      }
      await befriend(ana.sync!, vlad.sync!);
      eve = await phones.phone('eve', as: 'eve@example.com');
      await eve.sync!.askFriend(ana.sync!.friends.code!);
      final picture = await helmet();
      DriverProfileScreen.pick = () async => picture;
    });

    Finder field(String label) => find.widgetWithText(TextField, label);

    await tester.pumpWidget(KarTommyApp(ana));
    await tap(find.byTooltip('Friends'));
    await tap(find.byTooltip('Your driver profile'));
    expect(find.text('Remove'), findsNothing);
    await tester.enterText(field('Name'), 'Ana');
    await tester.enterText(field('SWS'), 'Ana');
    await tester.enterText(field('Instagram'), '@ana.karts');
    await tap(find.text('Choose a track'));
    await tap(find.text('Euroindy Batalha'));
    // Going back from the crop page keeps things as they were.
    await tap(find.text('Add a picture'));
    await waitFor(tester, find.text('Use picture'));
    await tester.pump(const Duration(milliseconds: 600));
    await tap(find.byTooltip('Back'));
    expect(find.text('Remove'), findsNothing);
    await tap(find.text('Add a picture'));
    await waitFor(tester, find.text('Use picture'));
    await tester.pump(const Duration(milliseconds: 600));
    final crop = find.descendant(
      of: find.byType(CropScreen),
      matching: find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onScaleUpdate != null,
      ),
    );
    await tester.drag(crop, const Offset(0, -20));
    await tester.pump();
    await shot('crop');
    for (final (i, s) in const [Size(320, 568), Size(852, 393)].indexed) {
      size(s);
      await tester.pump();
      await shot('crop_$i');
    }
    size(normal);
    await tester.pump();
    await tap(find.text('Use picture'));
    await waitFor(tester, find.text('Remove'));
    await tap(find.text('Save'));
    expect(
      find.text('Paste the link of your page on sodiwseries.com.'),
      findsOneWidget,
    );
    const sws = 'https://www.sodiwseries.com/en-gb/drivers/ana-1.html';
    await tester.enterText(field('SWS'), sws);

    // Leaving would lose it.
    await tap(find.byTooltip('Back'));
    await tap(find.text('Keep editing'));
    await tap(find.text('Save'));
    await waitFor(tester, find.text('Add a friend'));
    final mine = ana.sync!.friends;
    expect(mine.myName, 'Ana');
    expect(mine.faceOf(mine.myId), isNotNull);

    // It is all there again, and nothing changed, so the page can be left.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('Saved.'), findsNothing);
    await tap(find.byTooltip('Your driver profile'));
    expect(find.text('ana.karts'), findsOneWidget);
    expect(find.text(sws), findsOneWidget);
    expect(find.text('Change picture'), findsOneWidget);
    await shot('profile_edit');
    size(const Size(320, 568));
    await tester.pump();
    await shot('profile_edit_small');
    size(normal);
    await tester.pump();
    await tap(find.byTooltip('Back'));
    expect(find.text('Add a friend'), findsOneWidget);

    // Vlad sees it.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(KarTommyApp(vlad));
    await tap(find.byTooltip('Friends'));
    await waitUntil(tester, () => vlad.sync!.friends.faceOf(mine.myId) != null);
    await tester.pump();
    await tap(find.text('Ana'));
    await tester.pump(const Duration(seconds: 1));
    final avatar = find.descendant(
      of: find.byType(DriverCard),
      matching: find.byType(Avatar),
    );
    expect(tester.widget<Avatar>(avatar).photo, isNotNull);
    await shot('profile_friend');
    await tap(find.widgetWithText(ActionChip, 'Instagram'));
    await tap(find.widgetWithText(ActionChip, 'SWS'));
    expect(opened.map((u) => '$u'), [
      'https://www.instagram.com/ana.karts',
      sws,
    ]);

    // So does Eve, who is no friend, until Ana turns that off.
    final laps = {
      'boards': [
        {
          'kart': '390 cc',
          'weather': 'clear',
          'laps': [
            {
              'person': mine.myId,
              'name': 'Ana',
              'mine': false,
              'session': 's',
              'from': 0,
              'us': 61234000,
              'at': '2027-01-01T10:00:00Z',
              'profile': true,
              'photo': mine.mine!.photo,
            },
            {
              'person': mine.myId,
              'name': 'Rui',
              'mine': false,
              'session': 't',
              'from': 0,
              'us': 62234000,
              'at': '2027-01-01T10:00:00Z',
            },
          ],
        },
      ],
    };
    final track = batalha.layouts.first;
    Future<void> lookAsEve() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(KarTommyApp(eve, key: UniqueKey()));
      Navigator.push<void>(
        tester.element(find.byTooltip('Friends')),
        MaterialPageRoute(builder: (_) => LapBoardsScreen(eve, track)),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      // Nobody drove on this server, which the page finds out first.
      await waitFor(tester, find.text('No laps yet.'));
      eve.sync!.boards.update(track.id, laps);
      await waitFor(tester, find.text('Rui'));
      expect(find.byTooltip('Profile of Rui'), findsNothing);
    }

    await lookAsEve();
    await waitUntil(
      tester,
      () => eve.sync!.picture(mine.myId!, mine.mine!.photo) != null,
    );
    await shot('profile_board');
    await tap(find.byTooltip('Profile of Ana'));
    await waitFor(tester, find.text('Favourite track'));
    await shot('profile_public');
    expect(find.text('Instagram'), findsOneWidget);
    expect(find.byTooltip('Remove friend'), findsNothing);

    // Without the friendship, nothing of it stays on his phone.
    final File face = vlad.sync!.friends.faceOf(mine.myId)!;
    Future<T> done<T>(Future<T> work) async {
      T? result;
      var over = false;
      work.then((r) {
        result = r;
        over = true;
      }).ignore();
      await waitUntil(tester, () => over);
      expect(over, isTrue);
      return result as T;
    }

    await done(ana.sync!.removeFriend(ana.sync!.friends.current.single.id));
    await done(vlad.sync!.refreshFriends());
    expect(vlad.sync!.friends.faceOf(mine.myId), isNull);
    expect(face.existsSync(), isFalse);

    // Ana takes the picture away, and finds the rest again after a restart.
    expect(
      await done(ana.sync!.saveProfile('Ana', mine.mine!, changesPhoto: true)),
      isNull,
    );
    expect(mine.faceOf(mine.myId), isNull);
    expect(
      await done(
        ana.sync!.saveProfile(
          'Ana',
          DriverProfile(links: mine.mine!.links, public: false),
        ),
      ),
      isNull,
    );
    expect(mine.mine!.track, isNull);
    await lookAsEve();
    await tap(find.byTooltip('Profile of Ana'));
    await waitFor(tester, find.textContaining('only to friends'));
    expect(find.text('Instagram'), findsNothing);
    await tester.runAsync(() async {
      final again = await phones.phone('ana');
      expect(again.sync!.friends.mine!.links, hasLength(2));
      expect(again.sync!.friends.mine!.photo, isNull);
    });

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(phones.finish);
    await tester.pump(const Duration(minutes: 6));
  });
}
