# KarTommy

A kart lap timer for iPhone and Android that reads a RaceBox Mini or Mini S over
Bluetooth. Made for personal use.

## What it does now (step 1 of 4)

- Finds the RaceBox, connects, and reconnects by itself when the link drops.
- Tracks with a start/finish line and any number of sector lines, placed on a
  map, at the kart's position, or on a drive you already recorded.
- Live screen with current, last and best lap, sectors and speed.
- Saves every session on the phone, with lap table and driven line.
- A simulated kart, to try the app without a RaceBox.

Next: comparing laps (2), live predictive delta and phone-free recording (3),
video, heart rate and sharing (4).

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
