<img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-83.5x83.5@2x.png" width="96" alt="KarTommy icon: a cat with a racing helmet">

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
6. [Fastest laps](#fastest-laps)
7. [Euroindy's leaderboard](#euroindys-leaderboard)
8. [Friends and sync](#friends-and-sync)
9. [Sport](#sport)
10. [Settings and updates](#settings-and-updates)
11. [What comes next](#what-comes-next)
12. [For developers](#for-developers)
13. [License](#license)

The laps, drivers and friends in the pictures are made up.

## Install it

**Android:** open the `.apk` file from the
[latest release](https://github.com/VladislovePT/kartommy/releases/latest) on the
phone and allow the install. New versions install over the old one and keep your
sessions. From 1.20.0 on, you get them [in the app](#settings-and-updates).

**iPhone:** there is no file to download, so
[build it from a Mac](docs/development.md#build-it).

## Get ready to drive

Choose a track, your kart and the weather, connect the RaceBox, and start.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>1. Start here</b><br>
      <img src="docs/screenshots/home.png" width="260" alt="Home screen: the layout of Batalha glowing red at night, with buttons to choose a track and connect a RaceBox"><br>
      The Drive tab, where you choose the track and the RaceBox.
    </td>
    <td width="50%" align="center" valign="top">
      <b>2. Connect the RaceBox</b><br>
      <img src="docs/screenshots/connect.png" width="260" alt="Three RaceBoxes nearby with signal bars, the last used one first with a helmet"><br>
      The one you used last comes first, with a helmet. The bars show the signal.
    </td>
  </tr>
</table>

- **The connection** comes back by itself when the link drops.
- **No RaceBox with you?** Try the simulated kart or open the example session.
- **At the track,** keep the app open while you drive. The screen stays on by itself.
  Android can cut the connection when you switch to another app.
- **Every session is saved on the phone,** with its lap table and driven line.

## Live timing

The large number is your delta: how far you are ahead of your best lap (green) or
behind it (red) at this point of the track. Next to it are the current lap, the lap time
you are heading for, and the best lap. You choose whether that is the best of this
session or your best ever at this track with this kart. The simulated kart also compares
with your best real lap when you have one.

Live timing starts in landscape, for a phone on the steering wheel. You can choose
portrait in the settings, or turn it with the rotate button while you drive.

### With the track

<table>
  <tr>
    <td width="30%" align="center" valign="top">
      <b>In portrait</b><br>
      <img src="docs/screenshots/live.png" width="230" alt="Live timing in portrait: 0.45 seconds ahead, with the track below"><br>
      The track close by turns with you.
    </td>
    <td width="70%" align="center" valign="top">
      <b>With the ghost kart</b><br>
      <img src="docs/screenshots/ghost_batalha_wide.png" width="520" alt="Live timing with a purple ghost kart just ahead of the white one in a corner"><br>
      The purple kart is your best lap, driving in front of you.
    </td>
  </tr>
</table>

The ghost button switches the ghost on and off. It starts each lap 300 ms before you,
which you can change in the settings.

### Without the track

Plain dashboards that are quicker to read. Choose one with the button at the top
right, or double tap the screen for the next one. Both only offer
[the ones you picked](#settings-and-updates) under Settings > Dashboards, in your order.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Big numbers</b><br>
      <img src="docs/screenshots/plain_numbers.png" width="380" alt="Large green and white figures on black"><br>
      Only the times, as large as they fit.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Dash lights</b><br>
      <img src="docs/screenshots/plain_lights.png" width="380" alt="A row of lights that fills from the middle, with three sector times below"><br>
      The lights fill from the middle as the gap grows. Below them are your sector times.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>White</b><br>
      <img src="docs/screenshots/plain_white.png" width="380" alt="Black figures on white, with a list of lap times"><br>
      For bright sun.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Full colour</b><br>
      <img src="docs/screenshots/plain_colour.png" width="380" alt="The whole screen in orange while 0.11 seconds behind"><br>
      The whole screen turns green when you are ahead and orange when you are behind.
    </td>
  </tr>
</table>

### With a picture

Seven more wait in the gallery. Add them under Settings > Dashboards > Add dashboard.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Two needles</b><br>
      <img src="docs/screenshots/dash_dial.png" width="380" alt="A speedometer with a white needle at 40 and a purple one at 43 km/h"><br>
      The purple needle is the speed of your best lap at this place.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Painted track</b><br>
      <img src="docs/screenshots/dash_painted.png" width="380" alt="The whole track with green, red and grey parts, and the kart as a white dot"><br>
      Green where this lap gained time, red where it lost. The faint part is the lap before.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Arcade road</b><br>
      <img src="docs/screenshots/dash_arcade.png" width="380" alt="A kart from behind on a neon road at sunset, with a purple ghost kart in front and a mirror"><br>
      The real track with the line of your best lap, red where it braked. The ghost kart is in front, or in the mirror.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Timing tower</b><br>
      <img src="docs/screenshots/dash_tower.png" width="380" alt="The laps of the session in order, with the running lap third"><br>
      Your laps in order. The running one moves to where it would end up.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Grip circle</b><br>
      <img src="docs/screenshots/dash_grip.png" width="380" alt="A yellow ball in a circle over a purple shape"><br>
      The ball rolls where the kart throws you. The purple shape is the most you reached.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Tommy the cat</b><br>
      <img src="docs/screenshots/dash_tommy.png" width="380" alt="A worried cat with a drop of sweat, saying Hurry up"><br>
      He purrs when you are ahead, hisses when you are far behind, and looks into the corners.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Retro LCD</b><br>
      <img src="docs/screenshots/dash_lcd.png" width="380" alt="Black segment digits on grey green, below a rising bar for speed"><br>
      A digital dashboard of the eighties, also for bright sun.
    </td>
    <td width="50%"></td>
  </tr>
</table>

## Compare your laps

After the session, put laps next to each other to see where the time went.

### Two laps

Pick any two laps of a session. The track is coloured by where the first one loses time
(red and orange) or gains it (green), and the chart shows how the gap grows over the
lap. You can also colour it by speed, or look only at the driven lines.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>On the satellite photo</b><br>
      <img src="docs/screenshots/compare_time.png" width="260" alt="Two laps on the satellite photo of Batalha, coloured by time lost"><br>
      The whole lap, with most time lost in T6.
    </td>
    <td width="50%" align="center" valign="top">
      <b>One corner</b><br>
      <img src="docs/screenshots/compare_corner.png" width="260" alt="The map zoomed in on corner T6, with both driven lines"><br>
      Tap a corner to replay only that part. Both karts enter it together.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>As lights</b><br>
      <img src="docs/screenshots/compare_lights.png" width="260" alt="The same two laps as glowing lines on black"><br>
      The same laps without the photo. The glow marks where time was won or lost.
    </td>
    <td width="50%" align="center" valign="top">
      <b>With the magnifier</b><br>
      <img src="docs/screenshots/compare_lens.png" width="260" alt="A round lens over corner T6 with both karts, and the reasons it cost 0.740 seconds"><br>
      T6 up close, and why it cost 0.740 s: slower in the corner, a wider line, slower on the way out.
    </td>
  </tr>
</table>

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

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>On the satellite photo</b><br>
      <img src="docs/screenshots/all_laps.png" width="230" alt="Six laps together on the satellite photo, with a chart of where each one lost time"><br>
      Each line in the chart is a lap. Where they spread apart, your laps differ.
    </td>
    <td width="50%" align="center" valign="top">
      <b>As lights</b><br>
      <img src="docs/screenshots/all_laps_lights.png" width="230" alt="Six laps together as lights, glowing yellow where they differ most"><br>
      The yellow glow marks the corners you drive least consistently.
    </td>
  </tr>
</table>

## Tracks and karts

These tracks are included, with details, layout, numbered corners and satellite view:

| Track | Karts | Directions |
| --- | --- | --- |
| Euroindy Batalha | 270 and 390 cc | Both |
| Kartódromo de Leiria | 270 cc | One |
| Kartódromo de Alcanede | 160 and 270 cc | Both |
| Funpark Fátima | 270 cc | Both |

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Euroindy Batalha</b><br>
      <img src="docs/screenshots/track_page.png" width="230" alt="Track page of Euroindy Batalha with its layout, numbered corners and a choice of direction"><br>
      Green is the start line, yellow are the sector lines. Choose the direction above "Use this track".
    </td>
    <td width="50%" align="center" valign="top">
      <b>Kartódromo de Leiria</b><br>
      <img src="docs/screenshots/track_leiria.png" width="230" alt="Track page of Kartódromo de Leiria with its layout and thirteen numbered corners"><br>
      Further down, every track page lists your own sessions there, by kart.
    </td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" valign="top">
      <b>Your track list</b><br>
      <img src="docs/screenshots/track_list.png" width="230" alt="The track list with the layout of each track drawn small in green beside its name"><br>
      Each track has its own layout as its icon, with a white dot on the start line.
    </td>
  </tr>
</table>

- **More tracks:** "Find more tracks" lists the officially supported tracks on the server,
  with Bombarral, Palmela, Almeirim, Carregado, Lourinhã, the Algarve, Viana do Castelo, Braga,
  Baltar, Castelo Branco, Évora, Poiares, Abrantes and Vila Nova de Paiva besides these four.
  Download one before you go, and it is on your track list, also without a connection. This
  needs no account.
  Pull the list down to look for new ones.
  Corrections arrive with a sync. Needs a sign-in, see
  [server/README.md](server/README.md).
- **Your own tracks:** "New track" opens the track builder. Only a name and a start line
  are needed, placed on the map, at the kart's position, or on a drive you recorded.
  Everything else is optional:

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Outline</b><br>
      <img src="docs/screenshots/builder_outline.png" width="230" alt="The track builder with the outline of Batalha, taken from the best lap of a drive"><br>
      The best lap of a drive gives the shape. Pull it to the middle of the track where it is off, or draw it by hand.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Corners</b><br>
      <img src="docs/screenshots/builder_corners.png" width="230" alt="The track builder with ten numbered corners on the outline"><br>
      Found along the outline. Move, add or remove them, and they are numbered again.
    </td>
  </tr>
</table>

- **Change a supported track:** "Edit the track" in its menu makes a version of your own,
  and "Back to the official version" undoes it. "Add another layout" adds one to
  the same track, as a copy of an existing layout or from an empty map. The layouts are
  listed on the page of the track, and best laps of different layouts are kept apart.
- **Share a track with everyone:** "Send in for review" in the menu of a track you built or
  changed sends it to the admin of the server, who sees it on the map:

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Send it in</b><br>
      <img src="docs/screenshots/review_send.png" width="230" alt="Sending a changed track in for review, with a note about the new start line"><br>
      With a note about what you changed. You keep using your own version meanwhile.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Review</b><br>
      <img src="docs/screenshots/review_track.png" width="230" alt="The admin's page with the changed track on the satellite photo and a list of what is different"><br>
      The admin approves it, corrects it first, or sends it back with a reason. An approved track reaches the other phones at their next sync.
    </td>
  </tr>
</table>

- **Karts are kept apart:** choose the kart before you start, or set it on a saved
  session. The best lap ever, the ghost and the list of sessions are for that kart only.
- **Clear or wet:** say so before you start, or later on the page of the session. "Wet" goes
  back to clear by itself the next day. The list of sessions shows which were wet.
- **What kind of session:** a drive is practice, and in an [event](#sport) the app knows by
  itself whether it was the qualifying, a sprint race or an endurance stint. Each has its own
  icon in the list. Raced without an event? Change it on the page of the session.

<table>
  <tr>
    <td align="center" valign="top">
      <b>Your sessions at a track</b><br>
      <img src="docs/screenshots/session_types.png" width="230" alt="Four sessions of Batalha, each with the icon of its kind: an endurance stint, a sprint race, a qualifying and practice"><br>
      Hourglass: endurance stint. Flag: sprint race. Stopwatch: qualifying. Graduation cap: practice.
    </td>
  </tr>
</table>

### See where the fastest laps brake

Turn on "Assistance" in the settings. The page of a track then shows where the five
fastest published laps slow down, or the fastest on your phone when there are none.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Brake zones</b><br>
      <img src="docs/screenshots/brake_zones.png" width="230" alt="Track page of Euroindy Batalha with red, blue and yellow stretches on the line that was driven"><br>
      Red is braking, blue is releasing the brake down to the slowest point, and in yellow the kart slows down gently. White lines show where each lap began to brake. These are simulated laps.
    </td>
    <td width="50%" align="center" valign="top">
      <b>While you drive</b><br>
      <img src="docs/screenshots/brake_cue.png" width="400" alt="Live timing with a red frame: bars at both sides that are full, joined at the top"><br>
      Bars at both sides fill up from below. When the red frame closes at the top, brake. Yellow means slow down gently, and blue runs down while you release the brake.
    </td>
  </tr>
</table>

- **The cue follows your speed:** arrive slower than the fast laps and it comes later. Brake
  earlier and it disappears. It counts on 0.2 seconds of delay between kart and screen, which
  is an estimate. Switch it off with "Brake cues while driving"; it is also off in the wet.
- **Which laps:** the five fastest [published laps](#fastest-laps), one kind of
  kart at a time. With fewer than three there, it uses your own laps and those of sessions you
  downloaded from friends. Wet laps do not count.
- **How exact:** GPS can be a metre or more off. In a yellow zone it cannot tell lifting off
  from braking lightly.

## Fastest laps

Every track has a top 20 of laps that you and your friends published, for each layout,
kind of kart and weather. One driver can hold several places. Open it from the track page
with "Fastest laps".

<table>
  <tr>
    <td align="center" valign="top">
      <b>The top 20</b><br>
      <img src="docs/screenshots/fastest_laps.png" width="230" alt="The fastest laps at Batalha with 390 cc karts in clear weather: Ana first, with a picture, and Rui second"><br>
      Tap a lap to compare it with your best one on the map.
    </td>
  </tr>
</table>

- **Add your laps:** open a session, set its kart and weather, and turn on "Leaderboard".
  If a friend drove, type their name. Turning it off takes the laps away again.
- **What others see:** the time, line and speed of laps in the top 20. The rest of the
  session stays private. Simulated laps do not count.
- Needs a sign-in, see [Friends and sync](#friends-and-sync).

## Euroindy's leaderboard

At Batalha the app can also show Euroindy's own live timing (from Racefacer). Open it
from the track page with "Sync with live timing".

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>The leaderboard</b><br>
      <img src="docs/screenshots/leaderboard.png" width="230" alt="The leaderboard of a heat, with your row in purple"><br>
      Your row is purple. Drivers stay on the board after they finish.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Your position while you drive</b><br>
      <img src="docs/screenshots/board_numbers.png" width="230" alt="The big numbers dashboard with third place of four and the gap to the driver in front at the top"><br>
      At the top: your place, the driver in front, and the gap.
    </td>
  </tr>
</table>

- **Finding you:** the app looks for your best lap, a name you confirmed, or your name
  on the server.
- **Your position** appears in every dashboard once you turn on "Leaderboard position"
  in the dashboard menu.

## Friends and sync

The app works without an account and without a connection. An account adds what is below, and
20 MB for your sessions in the cloud. Press "Sign in" on the first page to see what you get, and
use Google or Microsoft. Anyone can make one. It is on our default
server, unless you choose another one on that page. To run your own, see
[`server`](server/README.md).

<table>
  <tr>
    <td align="center" valign="top">
      <b>What an account adds</b><br>
      <img src="docs/screenshots/account.png" width="230" alt="Account page: you do not need an account, then what one adds, such as the cloud, friends, leaderboards, team races and more tracks"><br>
      Nothing asks you to sign in. This page opens when you press "Sign in".
    </td>
  </tr>
</table>

<table>
  <tr>
    <td width="33%" align="center" valign="top">
      <b>Against a friend's lap</b><br>
      <img src="docs/screenshots/compare_friend.png" width="230" alt="Your lap against Ana's on the satellite photo of Batalha"><br>
      Your lap and Ana's, compared like two of your own.
    </td>
    <td width="33%" align="center" valign="top">
      <b>Hand over a stint</b><br>
      <img src="docs/screenshots/transfer.png" width="230" alt="Choosing the friend who drove and the part between two pit stops"><br>
      Ana drove laps on your phone, so you offer that part to them.
    </td>
    <td width="33%" align="center" valign="top">
      <b>Accept your laps</b><br>
      <img src="docs/screenshots/offer.png" width="230" alt="A session recorded by Ana, with buttons to accept or decline"><br>
      What your friend sees: laps that someone else recorded for them.
    </td>
  </tr>
</table>

### Friends

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>A friend request</b><br>
      <img src="docs/screenshots/friend_request.png" width="230" alt="Friends page: Vlad wants to be your friend, with buttons to accept or decline, and the switch for being watched live"><br>
      On the Friends page, which the button at the top right opens. The number on that button says that something waits for you.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Add a friend</b><br>
      <img src="docs/screenshots/friend_add.png" width="230" alt="The code of Ana typed in, the button to send a request, and your own code below"><br>
      Type their code, or send them yours.
    </td>
  </tr>
</table>

- **By code:** everyone has a code of eight characters. Whoever gets yours can send you a
  request, and nothing is shared until you accept it. If you decline, the other person is not
  told and cannot ask again. Type their code if you change your mind.
- **Friends watch you live** while your phone records, as long as it has internet. The switch
  "Friends can watch me live" on the Friends page turns that off. It is on at first, but a phone
  that had the app before version 1.49 keeps the choice it had.
- **Remove a friend** with the button at the top of their page. Both of you stop seeing each
  other's sessions and drives at once. What was downloaded stays.

### Delete your account

<table>
  <tr>
    <td align="center" valign="top">
      <b>What goes and what stays</b><br>
      <img src="docs/screenshots/delete_account.png" width="230" alt="Delete account page: what is deleted from the server, what stays, and a button to download a session that is only in the cloud"><br>
      Under Settings > Account and sync > Delete account.
    </td>
  </tr>
</table>

- **At once and for good:** your sessions, profile, friends, leaderboard laps and place in
  team events go from the server. What is on your phones stays there.
- **Your events** go to whoever joined the team after you. In a pit plan you become "Former
  driver", so that the team can race on.

### Driver profile

<table>
  <tr>
    <td width="33%" align="center" valign="top">
      <b>Your own</b><br>
      <img src="docs/screenshots/profile_edit.png" width="230" alt="The page with Ana's picture, name, a link to SWS and a name on Instagram"><br>
      The button with the badge, at the top of the Friends page.
    </td>
    <td width="33%" align="center" valign="top">
      <b>Crop your picture</b><br>
      <img src="docs/screenshots/crop.png" width="230" alt="The chosen picture with a circle on it, a slider to zoom, and the button Use picture"><br>
      Drag and zoom until the circle shows what you want.
    </td>
    <td width="33%" align="center" valign="top">
      <b>What friends see</b><br>
      <img src="docs/screenshots/profile_friend.png" width="230" alt="Ana's page with picture, name, and buttons for SWS and Instagram"><br>
      Press a friend on the Friends page. The buttons open their pages.
    </td>
  </tr>
</table>

- **Name, picture, favourite track and links:** SWS, Racefacer, Instagram, Facebook, YouTube and TikTok, all
  optional. For SWS and Racefacer paste the link of your page; for the others your name there
  is enough. A link can only lead to the site it is for.
- **Public or private:** you choose when you make your account. With a public one, everyone who uses the same server can open your profile, for example
  by pressing your picture on a leaderboard or your name in an event. Turn "Public profile"
  off and only your friends can. Your name stays in events and on leaderboards, and only
  friends see the sessions you share and watch you live.
- **The picture** is made small on your phone first, without where or when it was taken.

### Share and compare

- **Sharing:** every friend has a profile with their tracks and the sessions they share.
  Download one to look at it, or to put your lap against theirs. Sessions stay private
  until you share them, and then only your friends see them. You can share at most two simulated sessions.
- **Endurance races:** when you share a RaceBox and phone, "Change driver" in live
  timing starts a new session for the friend who gets in, without a gap. Or cut a stint
  out of a saved session afterwards, from one pit stop to the next. Your friend accepts
  or declines it in their own app, and until then it stays with you.

### Room in the cloud

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>What a session takes</b><br>
      <img src="docs/screenshots/storage_sessions.png" width="230" alt="Three sessions of Batalha, each with its size on the phone and in the cloud, and one that is not in the cloud"><br>
      In every list of your sessions: on the phone, and in the cloud. The yellow cloud means that there was no room.
    </td>
    <td width="50%" align="center" valign="top">
      <b>How full it is</b><br>
      <img src="docs/screenshots/storage_sync.png" width="230" alt="Sync page with a red bar, 19.1 of 20 MB used by 19 sessions"><br>
      Under Settings > Sync.
    </td>
  </tr>
</table>

- **Smaller in the cloud:** the app packs a session before it uploads it and unpacks it after
  a download, on its own. Nothing in it is lost.
- **Delete** in the menu of a session asks from where:
  - **From the cloud:** it stays on your phones that have it, and a grey crossed-out cloud marks
    it. "Put in the cloud" sends it up again, and so does sharing it. Without a copy in the
    cloud, a lost phone can mean a lost session.
  - **From this phone:** it stays in the list, and a tap downloads it again. Until then your
    ghost and the comparison with your best lap use the sessions that are on the phone.
  - **Everywhere:** from the cloud and from all your phones, for good.
- **When the cloud is full,** new sessions stay on your phone and everything else goes on
  syncing. Nothing is deleted. They go up by themselves once there is room.
- **When the whole server is full, down or too busy,** the app says so, and your sessions are
  safe on your phone. If the owner of the server asks for support, there is a button for it,
  also under Settings > About.

## Sport

Set up a team for a race and watch each other live. Everyone signs in to the same server,
and only the team sees the event. When you make one, choose its kind:

- **Normal race:** everyone drives at the same time. You watch all of them on one map.
- **Endurance:** the team takes turns in one kart. You watch whoever is driving.

Both can have a **qualifying**: set its length, and the event shows it with the planned start.
Races are often late, so the plan starts nothing: the driver says when the race comes next, and
the laps from before are marked as qualifying in the results.

### Watch a normal race

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Everyone on one map</b><br>
      <img src="docs/screenshots/race_watch.png" width="230" alt="Three karts with names on the satellite photo of Batalha, and below them the list with positions, last laps and best laps"><br>
      Every driver who streams has a colour. Tap one for the full view, or the eye to hide them.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Who is who</b><br>
      <img src="docs/screenshots/race_link.png" width="230" alt="Choosing which name on the leaderboard is Tiago, with the most likely one at the top"><br>
      Link each friend to their name on the track's leaderboard, and their position shows.
    </td>
  </tr>
</table>

- **Without a RaceBox** a friend still shows in the list with position and lap times, once
  linked. Only the kart on the map is missing.
- **Nobody is linked by a guess.** The app suggests a name, and someone in the team
  confirms it. A name like "Kart 12" counts for one heat only.
- **Positions** come from the track's own live timing, so for now only at Batalha. It
  changes every 10 to 15 seconds, so positions trail the map a little.
- **At other tracks** the list goes by best lap.

### Plan the pit stops of an endurance race

The card at the top of the event says what goes on, who is next, and has the one button that
you need now. Tap it for the whole plan. Everyone in the team sees the same plan and race
clock, and anyone can change them.

<table>
  <tr>
    <td width="33%" align="center" valign="top">
      <b>The plan</b><br>
      <img src="docs/screenshots/pit_plan.png" width="230" alt="A 7 hour race with 14 stops as a coloured strip, and the rules below it"><br>
      Race length, longest stint and time in the pit. More rules wait below them.
    </td>
    <td width="33%" align="center" valign="top">
      <b>Drivers and rotation</b><br>
      <img src="docs/screenshots/pit_drivers.png" width="230" alt="Four drivers with pictures, and the choice between a fixed number of stops, the fewest stops and equal drive time"><br>
      Choose a number of stops, the fewest stops or equal drive time.
    </td>
    <td width="33%" align="center" valign="top">
      <b>The race</b><br>
      <img src="docs/screenshots/pit_race.png" width="230" alt="The race board: 6:01:38 left, Ana on track in stint 2, box now, Tiago next"><br>
      Who drives, when to box, who is next, and the real race against the plan.
    </td>
  </tr>
</table>

- **Change any stint:** tap it for another driver or length. Colours warn you when a stint
  breaks a rule.
- **During the race,** one press logs that the kart came in, another that it went out. The
  frame turns yellow three minutes before a stop and red when it is due.
- **Forgot to press?** Tap a time in the pit log to put it right, or add the stop later.
  Everything after it is worked out again.
- **If you change the rules during the race,** only the stints that have not begun change.
- **Without a connection** your changes stay on the phone and go to the team later.
- **Drivers without the app** can be in the plan too.

### Let the race run by itself

An endurance event has three switches under "Automatic", when you make it and later on the
"Race" page of the pit plan. Each one can also stay by hand.

- **Race start:** once the driver or the team says that the race comes next, the race clock
  starts when the kart leaves the grid.
- **Pit stops:** each stop is logged when the kart drives into the pit zone and out of it.
- **Driver changes:** whoever the plan has next gets in without a question, and the laps
  are theirs. When it is off, the pit screen asks.

The phone in the kart does all that, once you press "Start driving" in the event. Outside an
endurance event, "Detect pit stops" in the settings shows you the time in the pit.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Choose what is automatic</b><br>
      <img src="docs/screenshots/event_automatic.png" width="230" alt="A new endurance event with a qualifying of 20 minutes, and switches for race start, pit stops and driver changes"><br>
      When you make the event. Anyone in the team can change it later.
    </td>
    <td width="50%" align="center" valign="top">
      <b>The race on the event page</b><br>
      <img src="docs/screenshots/event_race.png" width="230" alt="Ana drives, box in 20 minutes, Vlad next, and the button Ana is in the pit"><br>
      What goes on, what comes next, and the button for it.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>The qualifying is over</b><br>
      <img src="docs/screenshots/detect_before.png" width="400" alt="Live timing with a strip at the top that asks race next, and the button Get ready"><br>
      Shows while the kart stands. Press it when the race comes next.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Ready for the race</b><br>
      <img src="docs/screenshots/detect_ready.png" width="400" alt="Live timing with a green strip: ready for the race, the clock starts when you leave the grid, with Start now and Not yet"><br>
      Drive off from the grid, or press "Start now".
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <b>Off the grid</b><br>
      <img src="docs/screenshots/detect_started.png" width="400" alt="Live timing with a green strip at the top: race started, and Undo"><br>
      The clock counts from the moment the kart moved. Undo it within 5 seconds if it was not the start.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Into the pit</b><br>
      <img src="docs/screenshots/detect_entered.png" width="400" alt="A blue screen that says Pit, your pit time is running, with an Undo button and a bar for the time left"><br>
      The pit time counts from the entry line. Undo it within 5 seconds if it is wrong.
    </td>
    <td width="50%" align="center" valign="top">
      <b>In the pit</b><br>
      <img src="docs/screenshots/detect_pit.png" width="400" alt="The pit dashboard with 0:42 left to wait, and a strip at the top that asks whether Ana is the next driver"><br>
      How long to wait, and who gets in. Tap the name or "Deny" to choose someone else.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Out again</b><br>
      <img src="docs/screenshots/detect_out.png" width="400" alt="Live timing with a green strip at the top: pit time 1:08, and Undo"><br>
      Your dashboard comes back with the pit time. It is red when that was too short.
    </td>
    <td width="50%" align="center" valign="top">
      <b>The pit zone</b><br>
      <img src="docs/screenshots/detect_zone.png" width="230" alt="The pit zone of Batalha on the satellite photo, with a dot at each corner"><br>
      Under Tracks, "Edit the track" in the menu, then Pit. Batalha has a zone, for other tracks draw one.
    </td>
  </tr>
</table>

- **From the qualifying to the race:** when the kart stands, the driver sees "Get ready". After
  that there are "Start now", for a rolling start or when the switch is off, and "Not yet".
  After a formation lap the clock starts again when the kart leaves the same place.
- **Racing past does not count.** The kart has to be in the zone and go slower than 25 km/h.
  A walk with the RaceBox does not end the stop: only driving out does.
- **Late to undo?** "Not a stop" on the pit dashboard and "Undo last" in the pit plan
  still work after the 5 seconds, and the buttons in the pit plan work as before.
- **The next driver,** when driver changes are not automatic, gets the laps from the moment you accept. Without an answer it is the
  one from the plan once the kart goes out. Laps of a driver without the app stay with you.
- **Try it with the simulated kart:** it stops on the grid until the race starts, and comes in after its first lap, then every third.

### One driver against the best lap

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>The event</b><br>
      <img src="docs/screenshots/comp_event.png" width="230" alt="An event at Batalha with its team code, Ana's lap to beat and three team members"><br>
      Send the team code to your teammates. The lap to beat is Ana's.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Watch one driver</b><br>
      <img src="docs/screenshots/comp_watch.png" width="230" alt="Vlad's kart on the satellite photo, with their line in white over Ana's in purple, and the gap to Ana"><br>
      Vlad's line is white, Ana's is purple. Below: the gap, and where the last lap lost time.
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <b>What the driver sees</b><br>
      <img src="docs/screenshots/comp_driver.png" width="560" alt="Live timing in landscape with the delta to Ana's lap"><br>
      The usual live timing, with the delta to Ana's lap. "vs Ana" switches to your own best.
    </td>
  </tr>
</table>

### Tell the driver something

"Message" below the live picture sends the driver a message with one tap. It fills the
screen in the kart, whichever dashboard is on.

<table>
  <tr>
    <td width="30%" align="center" valign="top" rowspan="2">
      <b>What the team sends</b><br>
      <img src="docs/screenshots/comp_messages.png" width="230" alt="The messages to choose from: a red Box, a yellow Box, and a button to write another one"><br>
      The ready messages, or write one.
    </td>
    <td width="70%" align="center" valign="top">
      <b>Urgent</b><br>
      <img src="docs/screenshots/comp_driver_urgent.png" width="400" alt="Box, return to pit on your next lap, in white on a red screen"><br>
      Flashes red for 5 seconds, or until the driver taps Dismiss.
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <b>Normal</b><br>
      <img src="docs/screenshots/comp_driver_normal.png" width="400" alt="Box, return to pit on your next lap, in black on a yellow screen"><br>
      Yellow for 3 seconds, or until the driver taps Dismiss.
    </td>
  </tr>
</table>

- **Did it arrive?** Below the button you see whether each message was shown. The phone
  in the kart needs internet for it. A message that cannot be shown within 15 seconds
  never appears, so an old "Box" does not come up a lap later.
- **Only the team** of the event can send messages.
- **Your own ready messages** are under Settings > Team messages, a list for each kind.

### Good to know

- **Start in the event:** press "Start driving" on its page. A session started on the
  Drive tab is not part of the event.
- **Lap to beat:** the fastest lap that someone shares, or the one your team picks.
  Everyone chooses whether to share their own.
- **Internet comes and goes?** The event and the lap to beat are kept on the phone.
  Give the phone in the kart a hotspot and the team sees you again about a second later.
  Without one you still get your delta, and the drive is recorded as always.
- **Outside an event** your friends can watch, unless you turn off "Friends can watch me
  live" on the Friends page.

## Settings and updates

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Settings</b><br>
      <img src="docs/screenshots/settings.png" width="230" alt="Settings for live timing, and the pages Dashboards, Sync, Backup and Team messages"><br>
      How live timing starts, which best lap it compares with, and the ghost's head start.
    </td>
    <td width="50%" align="center" valign="top">
      <b>Dashboards</b><br>
      <img src="docs/screenshots/dashboards.png" width="230" alt="Three picked dashboards as small pictures, each with its place in the order, a remove button and a handle"><br>
      Your dashboards for live timing. Drag them into your order, and add more from a gallery with a picture of each.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>Visual</b><br>
      <img src="docs/screenshots/visual.png" width="230" alt="Sliders for line width, opacity, triangle size and magnifier, with a preview on the map"><br>
      How the map looks: track and lap lines, kart triangles and the magnifier. The map above shows each change.
    </td>
    <td width="50%" align="center" valign="top">
      <b>About</b><br>
      <img src="docs/screenshots/about.png" width="230" alt="About page with the versions of the app and the server, and a button that checks for updates"><br>
      Your version, the one your server runs, and the button that looks for a newer app.
    </td>
  </tr>
</table>

### Back up your sessions

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>All sessions</b><br>
      <img src="docs/screenshots/backup.png" width="230" alt="Backup page with buttons to save three sessions to a file, share them, or choose a file to restore"><br>
      Under Settings > Backup. The file also has your own tracks and pit zones.
    </td>
    <td width="50%" align="center" valign="top">
      <b>One session</b><br>
      <img src="docs/screenshots/export_session.png" width="230" alt="A pane over a session of Batalha that offers to save or share it"><br>
      "Export to a file" in the menu of a session, to send it to someone.
    </td>
  </tr>
</table>

- **The file** is a zip with everything the RaceBox sent, so nothing is lost.
- **Restoring** only adds sessions that are not on the phone. It changes and deletes nothing.
- **A friend's file** becomes your own sessions, with their laps among your best ones.
- **Not in the file:** settings, events, and sessions you downloaded from friends.

### Import from RaceChrono

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <b>What is in the file</b><br>
      <img src="docs/screenshots/import_question.png" width="230" alt="A question whether to import one session of Batalha, with its date, laps and best lap"><br>
      Under Settings > Backup. KarTommy finds the track and the laps itself, and asks before it adds anything.
    </td>
    <td width="50%"></td>
  </tr>
</table>

- **Export it as NMEA** in RaceChrono, then choose the .nmea file, or a zip with one or more of them.
- **The track** is the one with the most laps in the drive, in the direction it was driven. At a place that KarTommy does not know, open the session and choose or draw one.
- **It becomes your own session**, with its laps among your best ones.
- **Lap times** can differ a little from RaceChrono's, because KarTommy uses its own start line.
- **Not in such a file:** the G-force sensor and how exact the GPS was. The G-forces KarTommy shows come from speed and direction, so they work.

### Updates (Android)

The app looks for a new version each time you open it, and asks if you want it. You can also look yourself under Settings > About > Check for updates. It
downloads the version from the releases here, and Android asks to install it.

## What comes next

Ideal lap and export for other programs, phone-free recording on the Mini S, then video and
heart rate.

## For developers

[Working on KarTommy](docs/development.md) explains how to
[build the app](docs/development.md#build-it),
[publish a version](docs/development.md#publish-a-version) and
[find your way in the code](docs/development.md#how-it-is-built).
The sync server has [its own page](server/README.md).

## License

You may use, change and share KarTommy for noncommercial purposes, under the
[PolyForm Noncommercial License 1.0.0](LICENSE.md). For commercial use, ask the owner
first. Fonts, map pictures and other parts made by others keep
[their own terms](NOTICE.md). The app lists the licenses under Settings > About > Licenses.
