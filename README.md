<img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-83.5x83.5@2x.png" width="96" alt="KarTommy icon: a cat behind a steering wheel">

# KarTommy

A kart lap timer for iPhone and Android that reads a RaceBox Mini or Mini S over
Bluetooth. It shows how you are doing while you drive, and afterwards where on the
track you won or lost time. Made for personal use.

**[Download the latest version](https://github.com/VladislovePT/kartommy/releases/latest)**

<img src="docs/screenshots/live_wide.png" width="720" alt="Live timing in landscape: 0.45 seconds ahead of the best lap, predicted lap 46.4, with the track close by">

## Contents

1. [Install it](#install-it)
2. [Get ready to drive](#get-ready-to-drive)
3. [Live timing](#live-timing)
4. [Compare your laps](#compare-your-laps)
5. [Tracks and karts](#tracks-and-karts)
6. [Euroindy's leaderboard](#euroindys-leaderboard)
7. [Friends and sync](#friends-and-sync)
8. [Settings and updates](#settings-and-updates)
9. [What comes next](#what-comes-next)
10. [For developers](#for-developers)

The laps, drivers and friends in the pictures are made up.

## Install it

**Android:** open the `.apk` file from the
[latest release](https://github.com/VladislovePT/kartommy/releases/latest) on the
phone and allow the install. New versions install over the old one and keep your
sessions. From 1.20.0 on, you get them [in the app](#settings-and-updates).

**iPhone:** there is no file to download, so
[build it from a Mac](docs/development.md#build-it).

## Get ready to drive

Choose a track and your kart, connect the RaceBox, and start.

| 1. Start here | 2. Connect the RaceBox |
| :---: | :---: |
| <img src="docs/screenshots/home.png" width="260" alt="Home screen: the layout of Batalha glowing red at night, with buttons to choose a track and connect a RaceBox"> | <img src="docs/screenshots/connect.png" width="260" alt="Three RaceBoxes nearby with signal bars, the last used one first with a helmet"> |
| The Drive tab, where you choose the track and the RaceBox. | The one you used last comes first, with a helmet. The bars show the signal. |

- **The connection** comes back by itself when the link drops.
- **No RaceBox with you?** Try the simulated kart or open the example session.
- **At the track,** keep the app open while you drive. The screen stays on by itself.
  Android can cut the connection when you switch to another app.
- **Every session is saved on the phone,** with its lap table and driven line.

## Live timing

The large number is your delta: how far you are ahead of your best lap (green) or
behind it (red) at this point of the track. Next to it are the current lap, the lap time
you are heading for, and the best lap. You choose whether that is the best of this
session or your best ever at this track with this kart.

Live timing starts in landscape, for a phone on the steering wheel. You can choose
portrait in the settings, or turn it with the rotate button while you drive.

### With the track

| In portrait | With the ghost kart |
| :---: | :---: |
| <img src="docs/screenshots/live.png" width="230" alt="Live timing in portrait: 0.45 seconds ahead, with the track below"> | <img src="docs/screenshots/ghost_batalha_wide.png" width="520" alt="Live timing with a purple ghost kart just ahead of the white one in a corner"> |
| The track close by turns with you. | The purple kart is your best lap, driving in front of you. |

The ghost button switches the ghost on and off. It starts each lap 300 ms before you,
which you can change in the settings.

### Without the track

Four plain dashboards that are quicker to read. Choose one with the button at the top
right, or double tap the screen for the next one.

| Big numbers | Dash lights |
| :---: | :---: |
| <img src="docs/screenshots/plain_numbers.png" width="380" alt="Large green and white figures on black"> | <img src="docs/screenshots/plain_lights.png" width="380" alt="A row of lights that fills from the middle, with three sector times below"> |
| Only the times, as large as they fit. | The lights fill from the middle as the gap grows. Below them are your sector times. |
| **White** | **Full colour** |
| <img src="docs/screenshots/plain_white.png" width="380" alt="Black figures on white, with a list of lap times"> | <img src="docs/screenshots/plain_colour.png" width="380" alt="The whole screen in orange while 0.11 seconds behind"> |
| For bright sun. | The whole screen turns green when you are ahead and orange when you are behind. |

## Compare your laps

After the session, put laps next to each other to see where the time went.

### Two laps

Pick any two laps of a session. The track is coloured by where the first one loses time
(red and orange) or gains it (green), and the chart shows how the gap grows over the
lap. You can also colour it by speed, or look only at the driven lines.

| On the satellite photo | One corner | As lights | With the magnifier |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/compare_time.png" width="190" alt="Two laps on the satellite photo of Batalha, coloured by time lost"> | <img src="docs/screenshots/compare_corner.png" width="190" alt="The map zoomed in on corner T6, with both driven lines"> | <img src="docs/screenshots/compare_lights.png" width="190" alt="The same two laps as glowing lines on black"> | <img src="docs/screenshots/compare_lens.png" width="190" alt="A round lens over corner T6 with both karts, and the reasons it cost 0.740 seconds"> |
| The whole lap, with most time lost in T6. | Tap a corner to replay only that part. Both karts enter it together. | The same laps without the photo. The glow marks where time was won or lost. | T6 up close, and why it cost 0.740 s: slower in the corner, a wider line, slower on the way out. |

- **Replay** drives both laps at once, from a quarter to double speed. The triangles
  show where each kart is heading, with the gap in seconds and metres.
- **The corner list** names the corners that cost time and what was different there.
- **The style button** at the top right switches between satellite photo, street map
  and lights on black.
- **The magnifier,** in the lights style, follows the kart or enlarges a corner. Drag it
  away, or pinch it to resize.

### All laps of a session

This shows how consistent you are: which corners you drive differently every lap. All
karts replay together, and you choose which laps count.

| On the satellite photo | As lights |
| :---: | :---: |
| <img src="docs/screenshots/all_laps.png" width="230" alt="Six laps together on the satellite photo, with a chart of where each one lost time"> | <img src="docs/screenshots/all_laps_lights.png" width="230" alt="Six laps together as lights, glowing yellow where they differ most"> |
| Each line in the chart is a lap. Where they spread apart, your laps differ. | The yellow glow marks the corners you drive least consistently. |

## Tracks and karts

These tracks are included, with details, layout, numbered corners and satellite view:

| Track | Karts | Directions |
| --- | --- | --- |
| Euroindy Batalha | 270 and 390 cc | Both |
| Kartódromo de Leiria | 270 cc | One |
| Kartódromo de Alcanede | 160 and 270 cc | Both |
| Funpark Fátima | 270 cc | Both |

| Euroindy Batalha | Kartódromo de Leiria |
| :---: | :---: |
| <img src="docs/screenshots/track_page.png" width="230" alt="Track page of Euroindy Batalha with its layout, numbered corners and a choice of direction"> | <img src="docs/screenshots/track_leiria.png" width="230" alt="Track page of Kartódromo de Leiria with its layout and thirteen numbered corners"> |
| Green is the start line, yellow are the sector lines. Choose the direction above "Use this track". | Further down, every track page lists your own sessions there, by kart. |

- **Your own tracks:** place a start/finish line and any number of sector lines on a
  map, at the kart's position, or on a drive you already recorded.
- **Karts are kept apart:** choose the kart before you start, or set it on a saved
  session. The best lap ever, the ghost and the list of sessions are for that kart only.

## Euroindy's leaderboard

At Batalha the app can also show Euroindy's own live timing (from Racefacer). Open it
from the track page with "Sync with live timing".

| The leaderboard | Your position while you drive |
| :---: | :---: |
| <img src="docs/screenshots/leaderboard.png" width="230" alt="The leaderboard of a heat, with your row in purple"> | <img src="docs/screenshots/board_numbers.png" width="230" alt="The big numbers dashboard with third place of four and the gap to the driver in front at the top"> |
| Your row is purple. Drivers stay on the board after they finish. | At the top: your place, the driver in front, and the gap. |

- **Finding you:** the app looks for your best lap, a name you confirmed, or your name
  on the server.
- **Your position** appears in every dashboard once you turn on "Leaderboard position"
  in the dashboard menu.

## Friends and sync

All of this is optional, and everything is saved on the phone first and works without a
connection. The Sync button on the first page signs in with Google. It uses Vlad's
server unless you type another address in the settings. To run your own, see
[`server`](server/README.md).

| Against a friend's lap | Hand over a stint | Accept your laps |
| :---: | :---: | :---: |
| <img src="docs/screenshots/compare_friend.png" width="230" alt="Your lap against Ana's on the satellite photo of Batalha"> | <img src="docs/screenshots/transfer.png" width="230" alt="Choosing the friend who drove and the part between two pit stops"> | <img src="docs/screenshots/offer.png" width="230" alt="A session recorded by Ana, with buttons to accept or decline"> |
| Your lap and Ana's, compared like two of your own. | Ana drove laps on your phone, so you offer that part to them. | What your friend sees: laps that someone else recorded for them. |

- **Sharing:** everyone has a profile with their tracks and the sessions they share.
  Download one to look at it, or to put your lap against theirs. Sessions stay private
  until you share them. You can share at most two simulated sessions.
- **Endurance races:** when you share a RaceBox and phone, "Change driver" in live
  timing starts a new session for the friend who gets in, without a gap. Or cut a stint
  out of a saved session afterwards, from one pit stop to the next. Your friend accepts
  or declines it in their own app, and until then it stays with you.

## Settings and updates

| Settings | Visual | About |
| :---: | :---: | :---: |
| <img src="docs/screenshots/settings.png" width="230" alt="Settings for live timing, and the pages Visual and About"> | <img src="docs/screenshots/visual.png" width="230" alt="Sliders for line width, opacity, triangle size and magnifier, with a preview on the map"> | <img src="docs/screenshots/about.png" width="230" alt="About page with the version and a button that checks for updates"> |
| How live timing starts, which best lap it compares with, and the ghost's head start. | How the map looks: track and lap lines, kart triangles and the magnifier. The map above shows each change. | Your version, and the button that looks for a newer one. |

**Updates (Android):** the app looks for a new version each time you open it, and asks if
you want it. You can also look yourself under Settings > About > Check for updates. It
downloads the version from the releases here, and Android asks to install it.

## What comes next

Ideal lap and export, phone-free recording on the Mini S, then video and heart rate.

## For developers

[Working on KarTommy](docs/development.md) explains how to
[build the app](docs/development.md#build-it),
[publish a version](docs/development.md#publish-a-version) and
[find your way in the code](docs/development.md#how-it-is-built).
The sync server has [its own page](server/README.md).
