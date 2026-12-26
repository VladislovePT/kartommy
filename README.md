# KarTommy

A kart lap timer for iPhone and Android that reads a RaceBox Mini or Mini S over
Bluetooth. Made for personal use.

**[Download the latest version](https://github.com/VladislovePT/kartommy/releases/latest)**

<p>
  <img src="docs/screenshots/home.png" width="230" alt="Home screen: a glass pane with the track and the RaceBox over Batalha at night, its layout glowing red">
  <img src="docs/screenshots/live.png" width="230" alt="Live screen: 0.45 seconds ahead of the best lap, predicted lap 46.4">
  <img src="docs/screenshots/compare_time.png" width="230" alt="Two laps compared on the satellite photo of Batalha, coloured by time lost">
  <img src="docs/screenshots/compare_corner.png" width="230" alt="Zoomed in on corner T6, with the reasons it cost 0.74 seconds">
  <img src="docs/screenshots/compare_lights.png" width="230" alt="The same laps as lights on black">
  <img src="docs/screenshots/compare_lens.png" width="230" alt="The magnifying lens on corner T6, with both karts">
  <img src="docs/screenshots/all_laps.png" width="230" alt="Six laps together, with a chart of where each one lost time">
  <img src="docs/screenshots/all_laps_lights.png" width="230" alt="Six laps together as lights, glowing where they differ most">
  <img src="docs/screenshots/compare_friend.png" width="230" alt="Your lap against a friend's on the satellite photo of Batalha">
  <img src="docs/screenshots/connect.png" width="230" alt="Three RaceBoxes nearby with signal bars, the last used one first with a helmet">
  <img src="docs/screenshots/settings.png" width="230" alt="Settings: live timing with its screen rotation, and the pages Visual and About">
  <img src="docs/screenshots/visual.png" width="230" alt="Visual settings for line width, opacity and triangle size, with a preview">
  <img src="docs/screenshots/about.png" width="230" alt="About page with the version and a button that checks for updates">
  <img src="docs/screenshots/track_page.png" width="230" alt="Track page of Euroindy Batalha with its layout and numbered corners">
  <img src="docs/screenshots/track_leiria.png" width="230" alt="Track page of Kartódromo de Leiria with its layout and thirteen numbered corners">
  <img src="docs/screenshots/leaderboard.png" width="230" alt="The leaderboard of the track, with your row marked">
  <img src="docs/screenshots/board_numbers.png" width="230" alt="A live dashboard with your leaderboard position">
  <img src="docs/screenshots/transfer.png" width="230" alt="Handing the laps between two pit stops to the friend who drove them">
  <img src="docs/screenshots/offer.png" width="230" alt="A session offered by a friend, with buttons to accept or decline">
  <img src="docs/screenshots/watch.png" width="230" alt="Watching a friend's kart live on the satellite photo of Batalha, with speed, delta and laps">
</p>

Sideways, for a phone on the steering wheel:

<img src="docs/screenshots/live_wide.png" width="560" alt="Live screen in landscape">

Plain dashboards without a map, two of them bright for the sun:

<p>
  <img src="docs/screenshots/plain_white.png" width="410" alt="Black figures on white: 0.45 seconds ahead, with a list of lap times">
  <img src="docs/screenshots/plain_colour.png" width="410" alt="The whole screen in orange while 0.11 seconds behind">
  <img src="docs/screenshots/plain_numbers.png" width="410" alt="Large figures on black">
  <img src="docs/screenshots/plain_lights.png" width="410" alt="A row of lights that fills from the middle, and sector times">
</p>

With the ghost kart, 300 ms in front:

<img src="docs/screenshots/ghost_batalha_wide.png" width="560" alt="Live screen with the track close by, turning with the kart, and the best lap driving ahead as a purple ghost">

The laps in these pictures are simulated.

## What it does now

- Finds the RaceBox, connects, and reconnects by itself when the link drops. The one
  you used last is first in the list, with a helmet.
- Tracks with a start/finish line and any number of sector lines, placed on a
  map, at the kart's position, or on a drive you already recorded.
- Live screen, upright or sideways, with a large delta and predicted lap time, against the best lap of
  the session or the best ever at that track, plus lap times and speed. Beside
  them the track close by, turning with you.
- Live timing starts in landscape, or in portrait if you choose that in the settings.
  The rotate button at the top right turns it while you drive.
- Ghost kart, switched on with a button on the live screen: your best lap driving
  in front. Its head start is 300 ms and can be changed in the settings.
- Four plain dashboards without a map, chosen at the top right of the live screen:
  big numbers, dash lights with sectors, white for daytime, and full colour, which
  turns the whole screen green when ahead and orange when behind.
- Best laps per track and kart: choose the kart, such as 270 or 390 cc, before you
  start, or set it on a saved session. The best lap ever, the ghost and the list of
  sessions keep every kart apart.
- Tracks page: every track with your sessions there, by kart.
- Euroindy's own live timing (from Racefacer), opened from the track page. It looks
  for you by your best lap, by a name you confirmed, or by your name on the server.
  Drivers stay on the board after they finish. "Leaderboard position" in the
  dashboard menu shows your place, the driver in front and the gap while you
  drive.
- Saves every session on the phone, with lap table and driven line.
- Included tracks with details, layout and satellite view: Euroindy Batalha,
  Kartódromo de Leiria, Kartódromo de Alcanede and Funpark Fátima, in both
  directions where the track allows it.
- Lap comparison on the satellite photo: time lost, speed and driven lines, plus
  a list of the corners that cost time and what was different there.
- Three styles for comparing laps, chosen at the top right: satellite photo,
  street map, or lights on black. The lights have a magnifier button: the lens
  follows the kart or enlarges a corner. Drag it away, or pinch it to resize.
- Replay of both laps at once, from a quarter to double speed. Triangles show
  the direction each kart is moving, with the gap in seconds and metres. Tap a
  corner to replay only that corner.
- All laps of a session on the map at once, with every kart replaying together,
  and the corners you drive least consistently. Choose which laps count.
- Updates from within the app (Android): Settings > About > Check for updates looks
  at the releases here, downloads a newer one and lets Android ask to install it.
  The app also looks by itself each time it is opened, and asks if you want it.
- Visual settings for the look of the map: width and opacity of the track line and the
  lap lines, and the size of the kart triangles and the magnifier.
- Sync with your own server, if you want one: see [`server`](server/README.md).
  The Sync button on the first page signs in with Google. It uses Vlad's server unless
  you type another address in the settings.
  Everything is saved on the phone first and works without a connection.
- Share sessions with friends on the same server. Everyone has a profile with
  their tracks and the sessions they share. Download one to look at it, or to put
  your lap against theirs. Sessions stay private until you share them.
- Share a RaceBox and phone in an endurance race: "Change driver" in live timing
  starts a new session for the friend who gets in, without a gap. Or cut a stint out
  of a saved session afterwards, from one pit stop to the next. Your friend accepts or
  declines it in their own app, and until then it stays with you.
- Watch a friend live, as a first test: turn on "Friends can watch me live" on the
  Friends tab of the phone in the kart, and the others see the kart on the map, speed,
  delta and laps, about two seconds later. The phone in the kart needs internet, such
  as another phone's hotspot. When it drops, driving and recording go on as always,
  and the live picture catches up by itself.
- A simulated kart and an example session, to try it all without a RaceBox. You can
  share at most two simulated sessions.

Next: ideal lap and export, phone-free recording on the Mini S, then video and
heart rate.

## Install it

**Android:** open the `.apk` file from the
[latest release](https://github.com/VladislovePT/kartommy/releases/latest) on the
phone and allow the install. New versions install over the old one and keep your
sessions. From 1.20.0 on, get them in the app under Settings > About.

**iPhone:** there is no file to download, so build it from a Mac as below.

## Build it

Install [Flutter](https://docs.flutter.dev/get-started/install), then:

    flutter pub get
    flutter test
    flutter run --release

**iPhone:** needs a Mac with Xcode. Open `ios/Runner.xcworkspace` once, and under
Runner > Signing & Capabilities choose your Apple ID as the team. With a free
Apple account the app stops opening after 7 days; run the last command again.

**Android:** turn on USB debugging and run the last command, or build a file to
share with `flutter build apk --release`. An app you build yourself is signed with
a different key than the release, so Android asks you to remove one before
installing the other. That deletes its sessions.

## Publish a version

1. Raise `version` in `pubspec.yaml` and merge it to `main`.
2. On GitHub, open
   [Actions > Release](https://github.com/VladislovePT/kartommy/actions/workflows/release.yml)
   and press "Run workflow". It tests, builds, signs and publishes in about ten
   minutes. Without notes it lists the pull requests since the last version.

It needs two repository secrets (Settings > Secrets and variables > Actions):
`KARTOMMY_KEY`, the signing key as Base64, and `KARTOMMY_KEY_PASSWORD`. Never commit
the key. The `app-release.apk` that the "Android app" workflow leaves behind is not
signed with it, so do not publish that one.

## At the track

Keep the app open while you drive. The screen stays on by itself. Android can cut
the connection when you switch to another app.

## How it is built

| Folder | What is in it |
| --- | --- |
| `lib/core` | RaceBox protocol, timing, tracks, simulator. No Flutter or phone code. |
| `lib/device` | Bluetooth connection and the simulated kart |
| `lib/data` | Files on the phone |
| `lib/sync` | Signing in to your own server and syncing with it |
| `lib/update` | Finding and downloading new versions |
| `lib/ui` | Screens |
| `shaders` | The glass: it blurs what is behind it and bends it at the edges |
| `server` | The sync server, for Docker |

- Sessions store the RaceBox messages unchanged. Laps are worked out from them
  each time, so moving a line re-times old sessions.
- A crossing between two readings (25 per second) is interpolated. Laps where
  the GPS dropped out at a line are marked ≈ and never count as best.
- Protocol: [RaceBox documentation](https://www.racebox.pro/products/mini-micro-protocol-documentation?k=67c166d0bda80de96505efba),
  revision 9. Its example message is a test.
- Map pictures come from Esri and OpenStreetMap, whose terms fit light personal
  use only. Check them before giving the app to more people.
- Lap comparison (`lib/core/analysis.dart`) matches two laps by position, so the
  delta is between the same places on the track. Differences below 1.5 m sideways
  or 5 m in slowing down are left out, because GPS cannot show them reliably.
- Consistency (`lib/core/consistency.dart`) is the standard deviation of the time
  through each corner. Laps more than 7% off the best start switched off.
- The live ghost fills in the movement between two GPS readings from speed and
  turning (`lib/core/motion.dart`), so it runs smoothly but is an estimate.
- The glass (`lib/ui/glass.dart`) is a plain see-through pane. "Full glass effect" in
  the visual settings also blurs and bends what is behind it, with Flutter's Impeller
  renderer. That is off at first, because it made phones stutter.
- The app offers the latest release whose tag, such as `v1.20.0`, is above its own
  version. Android refuses an update that is signed with another key, so always
  publish with the workflow below.
- Racefacer has no published interface. `lib/leaderboard/racefacer.dart` reads what
  its web page reads, so it can stop working when they change that.
- To add a track, add a `Venue` to `lib/core/venues.dart`: outline, corners,
  timing lines and where the facts come from.
- The pictures above come from the tests: `flutter test --update-goldens
  --dart-define=SCREENSHOTS=true` writes them to `test/shots`. Add
  `--enable-impeller` (needs Vulkan) for the real glass. The satellite photo
  needs a folder of saved map pictures, passed as `--dart-define=TILES=folder`.
