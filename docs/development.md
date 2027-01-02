# Working on KarTommy

How to build the app, publish a version, and find your way in the code. What the app
does is in the [readme](../README.md).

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
   and press "Run workflow". It tests, builds, signs and publishes in about four
   minutes, or six when it has nothing kept from an earlier release. Without notes it
   lists the pull requests since the last version.

It needs two secrets in the environment `release` (Settings > Environments), which
only the branch `main` may use: `KARTOMMY_KEY`, the signing key as Base64, and
`KARTOMMY_KEY_PASSWORD`. Never commit the key. The `app-release.apk` that the
"Android app" workflow leaves behind is not signed with it, so do not publish that
one.

**The server** has its own button,
[Actions > Update server](https://github.com/VladislovePT/kartommy/actions/workflows/server.yml).
Press it before publishing an app that needs something new from the server. See the
[server's readme](../server/README.md#update-it).

## How it is built

| Folder | What is in it |
| --- | --- |
| `lib/core` | RaceBox protocol, timing, tracks, simulator. No Flutter or phone code. |
| `lib/device` | Bluetooth connection and the simulated kart |
| `lib/data` | Files on the phone |
| `lib/sync` | Signing in to your own server and syncing with it |
| `lib/live` | Sending a drive while it goes on, and following one |
| `lib/competition` | Teams and their events, and following everyone in a race |
| `lib/leaderboard` | The live timing of the tracks themselves |
| `lib/update` | Finding and downloading new versions |
| `lib/ui` | Screens |
| `shaders` | The glass: it blurs what is behind it and bends it at the edges |
| `server` | The sync server, for Docker |
| `server/recording` | Makes recordings small for the server, used by both |

- Supported tracks are JSON files in `server/tracks`, in the form of `Venue` in
  `lib/core/venues.dart`. Four of them also come with the app, so that it works without a
  server. A phone uses whichever version is higher.
- A track that the user builds, or their version of a supported one, is saved and synced
  as `SavedTrack`: the lines in the old form, which older apps read, and the whole
  `Venue` beside them. Each layout of a place is a `Venue` of its own.
  `layoutOf` names the track it belongs to; without it, tracks whose start lines are less
  than 300 m apart belong together (`mainOf`, on the server too). The app lists only
  `mainVenues`.
- Tracks that people send in are checked in `server/lib/tracks.dart` (`TrackCheck`), so
  that every phone can read what an admin approves. A new field of `Venue` has to be
  added there too, or it gets lost. Admins are the addresses in `ADMINS` in the server's
  `.env`. An approved track replaces the user's own one at the next sync, unless they
  changed it after sending it in (`lib/sync/track_review.dart`).
- Sessions store the RaceBox messages unchanged. Laps are worked out from them
  each time, so moving a line re-times old sessions.
- On the server a recording is packed (`server/recording`). Each number of a reading is
  guessed from the ones before it, only the difference is kept, and that is written with as
  few bits as it needs. It comes back exactly the same. The phone packs before it uploads and
  unpacks what it downloads; the server packs what an older app sends, and sends such an app
  the recording as it was. The files on the phone and in a backup are not packed. A change to
  how it packs needs a new version of the format, and the old one has to stay readable.
- A session with `"cloud": false` keeps its summary on the server but not its recording. The
  list of items then says `removed`, and still `data`, because older apps would send the
  recording again without it.
- A crossing between two readings (25 per second) is interpolated. Laps where
  the GPS dropped out at a line are marked ≈ and never count as best.
- Protocol: [RaceBox documentation](https://www.racebox.pro/products/mini-micro-protocol-documentation?k=67c166d0bda80de96505efba),
  revision 9. Its example message is a test.
- Map pictures come from Esri and OpenStreetMap, whose terms fit light personal
  use only. Check them before giving the app to more people.
- Lap comparison (`lib/core/analysis.dart`) matches two laps by position, so the
  delta is between the same places on the track. Differences below 1.5 m sideways
  or 5 m in slowing down are left out, because GPS cannot show them reliably.
- The server signs people in itself (`server/lib/sign_in.dart`, pages in `pages.dart`,
  accounts in `accounts.dart`). It speaks the same OAuth as Cloudflare Access, so the app
  (`lib/sync/access_login.dart`) does not know which of the two it talks to. A person is
  their folder name everywhere: an email address only when Google or Cloudflare vouched for
  it, otherwise `NAME@password` or `NUMBER@microsoft`, which can never be an address.
- Deleting an account (`KartommyServer._delete`) goes through everything that holds somebody's
  folder name. Whatever new keeps one outside that folder needs a `forget` there too; the test
  "deleting an account leaves nothing of it" searches the whole data folder.
- Friends are kept on the server as who wants whom (`server/lib/friends.dart`). Two people are
  friends when each wants the other, and a request is half of that, so accepting one is a
  single write. The lists are in memory by person, and no request looks through all people.
  Only `/api/people` and live drives go by friends; an event goes by its team.
- A driver profile (`server/lib/profile.dart`, `lib/sync/driver_profile.dart`) comes with the
  list of friends. Its picture is fetched only when its revision changed. A new site for links
  goes in both files; the server refuses links that lead elsewhere.
- A new phone lets friends watch live. The app sends nothing when there are no friends, or
  when the server is from before there were requests, as that one shows a drive to everyone.
- Leaderboards of published laps are not stored anywhere. A published session says where
  its fastest laps are in its recording (`lib/core/published.dart`), and the server builds
  the boards from all sessions and gives out only those bytes (`server/lib/laps.dart`).
  `SyncController.refreshBoards` and `downloadLap` fetch them, and `LapBoards.read` gives
  the readings of a lap, with position and speed.
- Brake zones (`lib/core/brake_zones.dart`) come from the speed of the five fastest laps.
  Slowing with more than 0.4 g is braking, and less than 0.12 g is only cornering. A zone counts
  when more than half of the laps have it. `BrakeZones.of` takes any laps of one layout.
- The cue while driving (`lib/core/brake_cue.dart`) moves the brake point of the fast laps for a
  kart that arrives at another speed: the way to brake grows with the square of the speed.
- Consistency (`lib/core/consistency.dart`) is the standard deviation of the time
  through each corner. Laps more than 7% off the best start switched off.
- The grip circle (`lib/core/grip.dart`) works out g from speed and direction, not from
  the sensors, so that the way the RaceBox is mounted does not matter.
- The live ghost fills in the movement between two GPS readings from speed and
  turning (`lib/core/motion.dart`), so it runs smoothly but is an estimate.
- The glass (`lib/ui/glass.dart`) is a plain see-through pane. "Full glass effect" in
  the visual settings also blurs and bends what is behind it, with Flutter's Impeller
  renderer. That is off at first, because it made phones stutter.
- A drive is sent live once a second as an ordinary request, 22 bytes per reading. After
  a gap the newest readings go first and the rest follows. The viewer plays it back 1.4
  seconds later, so that the kart moves smoothly.
- The viewer works out the gap to the lap to beat itself (`lib/live/lap_against.dart`),
  because the driver may compare with another lap.
- In a normal race the viewer follows each drive separately (`lib/competition/race_watch.dart`)
  and shows all of them at the same moment of the GPS clock, the latest that everyone has
  readings for. Someone more than a few seconds behind does not hold up the rest.
- The pit plan (`lib/competition/pit_plan.dart`) is one document with the rules, drivers,
  stints and what was logged. Times in the log are those of the wall clock, and
  everything else is worked out from them. The server only takes a change that is based on
  the latest revision; otherwise the phone fetches that and makes the change again on top
  (`plan_room.dart`). So a change must not do harm when it runs twice.
- Pit stops are noticed on the phone in the kart (`lib/core/pit_zone.dart`), in the readings
  of the RaceBox. A stop is certain a second or two late, but counts from the moment the edge of
  the zone was crossed, on the GPS clock. `lib/competition/pit_watch.dart` puts it in the pit
  plan and follows what the team does there. Zones that a user draws stay on that phone; the
  others are in `lib/core/venues.dart`.
- The race start is noticed there too (`lib/core/race_start.dart`): a kart that stood for 5
  seconds more than 3 m outside the pit zone, within 150 m of the start line, and then drives off. It counts
  from when it last stood still, and only after the driver or the team said that the race comes next
  (`PitPlan.ready`, `RaceStage`). The planned times start nothing, because races are often late.
  A second launch from the same spot within 5 minutes moves
  the start, because the first was the formation lap. A rolling start is not noticed.
- What is automatic (`Automation`) is part of the pit plan, so the team shares it. An app from
  before 1.47 drops it when it changes the plan; then the phone's own "Detect pit stops" counts.
- All pages and the drive on one phone share one `PlanRoom.of` for an event.
- Messages to the driver come with the answer to that same request, so they need no
  other connection. The server repeats one until the phone says that it was on the
  screen, and for 15 seconds at most (`lib/live/team_message.dart`, `server/lib/live.dart`).
- The app offers the latest release whose tag, such as `v1.20.0`, is above its own
  version. Android refuses an update that is signed with another key, so always
  publish with the workflow above.
- The app installs an update in a session of Android's `PackageInstaller`. Xiaomi phones often
  refuse those, so there, and where a session fails, it opens the file in the normal
  installer instead (`UpdateInstaller.kt`).
- Racefacer has no published interface. `lib/leaderboard/racefacer.dart` reads what
  its web page reads, so it can stop working when they change that.
- To read another timing system, add it to `TimingSystem` in `lib/core/venues.dart` and write
  a `BoardSource` (`lib/leaderboard/board_source.dart`) that turns it into a `Leaderboard`.
  Everything else, such as positions in a race, then works there too.
- To add a track, add a `Venue` to `lib/core/venues.dart`: outline, corners,
  timing lines and where the facts come from.
- The pictures in the [readme](../README.md) come from the tests: `flutter test --update-goldens
  --dart-define=SCREENSHOTS=true` writes them to `test/shots`, and the ones in use are copied to
  `docs/screenshots`. Add
  `--enable-impeller` (needs Vulkan) for the real glass. The satellite photo
  needs a folder of saved map pictures, passed as `--dart-define=TILES=folder`.
- A backup (`lib/data/backup.dart`) is a zip with `kartommy.json`, and for each session
  `session.json` and `data.rbx`, the RaceBox messages unchanged. Raise `Backup.format` only
  when older apps could no longer read it.
- A RaceChrono drive (`lib/data/racechrono.dart`) comes in as NMEA text and is saved as if the
  RaceBox had sent it, so everything else treats it like any session. RaceChrono's own
  format, .rcz, is not public and changes, so the app does not read it.
- To see what the lap timer and the pit stop detection make of a real drive, export it in the
  app and run `dart run tool/replay.dart FILE.zip`. Do not commit such files: the repository
  is public, and they show where and when someone was.
- On Android the app copies files itself (`SessionFiles.kt`), because the usual plugin reads
  the whole file into memory.
