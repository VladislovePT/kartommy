# KarTommy

A kart lap timer for iPhone and Android that reads a RaceBox Mini or Mini S over
Bluetooth. Made for personal use.

## What it does now

- Finds the RaceBox, connects, and reconnects by itself when the link drops.
- Tracks with a start/finish line and any number of sector lines, placed on a
  map, at the kart's position, or on a drive you already recorded.
- Live screen with a large delta and predicted lap time, against the best lap of
  the session or the best ever at that track, plus lap times, sectors and speed.
- Saves every session on the phone, with lap table and driven line.
- Included tracks with details, layout and satellite view: Euroindy Batalha, in
  both directions.
- Lap comparison on the satellite photo: time lost, speed and driven lines, plus
  a list of the corners that cost time and what was different there.
- A simulated kart and an example session, to try it all without a RaceBox.

Next: ideal lap and export (2), phone-free recording (3), video, heart rate and sharing (4).

## Run it

Install [Flutter](https://docs.flutter.dev/get-started/install), then:

    flutter pub get
    flutter test
    flutter run --release

**iPhone:** needs a Mac with Xcode. Open `ios/Runner.xcworkspace` once, and under
Runner > Signing & Capabilities choose your Apple ID as the team. With a free
Apple account the app stops opening after 7 days; run the last command again.

**Android:** turn on USB debugging and run the last command, or build a file to
share with `flutter build apk --release`.

## At the track

Keep the app open while you drive. The screen stays on by itself. Android can cut
the connection when you switch to another app.

## How it is built

| Folder | What is in it |
| --- | --- |
| `lib/core` | RaceBox protocol, timing, tracks, simulator. No Flutter or phone code. |
| `lib/device` | Bluetooth connection and the simulated kart |
| `lib/data` | Files on the phone |
| `lib/ui` | Screens |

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
- To add a track, add a `Venue` to `lib/core/venues.dart`: outline, corners,
  timing lines and where the facts come from.
