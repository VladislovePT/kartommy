# KarTommy server

Keeps your tracks and sessions on your own machine, so that all your phones have
them. It runs in Docker behind a Cloudflare Tunnel. Cloudflare Access does the
login, so there is no password or key in the app, in this repository or on the
server.

Managed OAuth, the part of Cloudflare Access that lets apps log in, was announced
as an open beta. It works with this server, but Cloudflare may still change it.

## Set it up

You need a Debian 12 or 13 machine (or any machine with Docker), a domain at
Cloudflare, and a tunnel (`cloudflared`). The examples use `kart.example.com`.

1. **Access application.** In Cloudflare, go to Zero Trust > Access controls >
   Applications and add a self-hosted application for `kart.example.com`, with a
   policy that allows only the Google accounts you choose.
2. **Login for apps.** Edit the application and turn on **Managed OAuth** under
   Advanced settings. Add these to the allowed redirect URIs:

       pt.kartommy.kartommy://signin
       https://kart.example.com/signin

   The first one is exactly as it is here. The second one is an address of your own
   server, which sends the browser on to the app. Cloudflare shows it when it asks to
   allow KarTommy, instead of "null". It needs server 1.32.2 or later: with an older
   one, update the server before you add it, or signing in stops at that address.

   The grant session duration is how long a phone stays signed in.
3. **Start the server.** Copy the AUD tag from the application's Additional
   settings. On a fresh Debian, as root, this installs Docker and the server, and
   asks for what it needs:

       apt-get update && apt-get install -y curl
       curl -fsSL https://raw.githubusercontent.com/VladislovePT/kartommy/main/server/install.sh -o install.sh
       bash install.sh

   In an LXC container on Proxmox, first turn on "Nesting" and "keyctl" under
   Options > Features and restart the container.

   Where Docker is already installed, you can also do it by hand:

       git clone https://github.com/VladislovePT/kartommy.git
       cd kartommy/server
       cp .env.example .env      # fill in your team address and the AUD tag
       docker compose up -d --build

4. **Tunnel.** Point `kart.example.com` at the address the installer shows. By
   hand that is `http://localhost:8080`, or, when `cloudflared` runs on another
   machine, set `BIND=0.0.0.0` in `.env` and use this machine's address. If
   `cloudflared` runs in Docker on this machine, put it on the same Docker network
   and use `http://kartommy:8080`.
5. **App.** Settings > Sync with your server, type `kart.example.com`, sign in.

Opening `https://kart.example.com/api/me` in a browser should show your email
address after the login.

| Message | What to check |
| --- | --- |
| "This server does not offer a login for apps" | Managed OAuth is off, or the address is wrong |
| "Cloudflare did not accept the app" | The redirect URIs in step 2 |
| "Cloudflare does not allow this account" | The policy of the Access application |
| "Your server refused the login" | The rest of the message says why. Correct the settings with `bash install.sh --configure` |
| "Your server cannot be reached" | The container or the tunnel is not running |

To change the settings: `bash install.sh --configure`.

## Update it

On GitHub, open
[Actions > Update server](https://github.com/VladislovePT/kartommy/actions/workflows/server.yml)
and press "Run workflow". It tests the version on `main` and marks it with the tag
`server-live`. Your server looks at that tag every five minutes, so nothing has to be
opened for GitHub and no password is stored there. The server then

- waits while someone is driving live (a phone that was silent for 15 minutes does
  not count),
- builds the new version and starts it,
- goes back to the version before when the new one does not start.

The app shows which version runs under Settings > About, and whether `main` has a newer
server. It compares the files of the server, so a new version of the app alone does not
count. `https://kart.example.com/api/me` shows the version too. What happened is in
`journalctl -u kartommy-update` on the server. Pressing the button again tries again.

`install.sh` sets this up. A server from before this existed needs the commands of
step 3 once more, including the download; your settings and data are kept. Whoever
can press that button decides what runs on your server. To turn it off:

    systemctl disable --now kartommy-update.timer

You can still update by hand with `bash install.sh`, or without the installer with
`git pull` and `docker compose up -d --build`. That does not wait for anyone.

## Your data

It is in the Docker volume `kartommy`, in one folder per email address. Recordings are kept
small: 46 minutes of a RaceChrono import went from 6.0 MB to 0.28 MB, and real RaceBox drives,
which also have shaking sensors in them, should take 1 to 2 MB an hour. Nothing is lost by it.
Recordings from before 1.45 are made small the first time that version starts. To make a copy:

    cd /opt/kartommy/server
    docker compose cp kartommy:/data ./backup

## Storage limit

Each person can keep 100 MB of recordings. What does not fit any more stays on their phone,
and nothing is deleted. To change that, add these lines to `.env`, or edit them:

    cd /opt/kartommy/server
    nano .env

    STORAGE_MB=250
    STORAGE_MB_FOR=you@example.com=0,ana@example.com=1000

The first is for everybody, in MB, and 0 means no limit. The second is for some people. Then:

    docker compose up -d --no-build

A lower limit deletes nothing either: it only stops new recordings. Only the recordings of
someone's sessions count, not tracks, events or offers to friends.

## Supported tracks

The officially supported tracks are the files in `tracks`, one for each track. They are
part of the server, so a new or changed one reaches the phones after "Update server",
without a new version of the app. Raise `version` in the file with every change: phones
that have the track fetch the higher one at their next sync. `flutter test
test/supported_tracks_test.dart` in the main folder checks the files.

People can also build a track in the app and send it in. To be the one who approves
those, put your email address in the settings on the server:

    cd /opt/kartommy/server
    grep -q '^ADMINS=' .env || echo 'ADMINS=you@example.com' >> .env
    nano .env      # for more people, put a comma between the addresses
    docker compose up -d --no-build

Under Tracks, the app then shows an admin what is waiting. What is approved goes to every
phone without an update of the server and is kept in `/data/supported`, with the earlier
versions in `/data/supported/earlier`. Of a track that is also in `tracks`, the higher
`version` counts. An admin can bring the version before back, or take a track off the
list, in the menu of the track.

A name is shown to the admin, not the email address. Links to live timing do not come
from people, only from the files in `tracks`.

## Sharing with friends

People become friends with a request that the other one accepts. To send one you need
the other person's code, which is in the app under Friends > Add a friend. There is no
list of everyone to search. Friends see each other's driver profile, the
sessions that the other one chose to share, and their live drives. Everything else stays private.

A driver profile has a name, a picture, a favourite track and links. Everyone you let in can
open it, unless its owner turns "Public profile" off. Then only friends can. It is not on the
web: the picture needs a sign-in too.

When a server from before version 1.49 is updated, everyone on it becomes friends with
everyone else, because they could see each other until then. Whoever comes later starts
without friends.

Who is friends with whom is in `friends.json` in the folder of each person. The name is the part of the email address before the @ until it is changed in the app,
under your own profile. The links are beside it in `profile.json`, and the picture is `photo.jpg`. The full email address and the serial number of the
RaceBox are not shown to others.

When someone stops sharing or deletes a session, it can no longer be downloaded,
but copies already on a friend's phone stay there.

Someone you no longer let in keeps their folder, so friends still see what they shared.
Delete that folder in `/data` and restart the container to remove it, also from the lists
of their friends.

## Leaderboards of published laps

Someone can put the fastest laps of a session on the leaderboard of its track. Everyone
you let in sees those in the top 20, with the driver's name, and can download the
recording of just that lap. The server keeps no copy: it reads them from the sessions,
so a lap is gone as soon as its session is deleted or no longer published.

## Handing a session to the friend who drove

A session, or a part of one, can be offered to a friend or a teammate in an event. Only that
person sees the offer, with your name. The recording waits in `/data/transfers`. Once it
is accepted it belongs to them, and your phones take it out of your sessions. When it is
declined or taken back, the copy is deleted.

## Watching live

Someone who has friends sends each drive to the server while it goes on, unless they
turned off "Friends can watch me live". Only their friends can watch it. This is only kept in memory: it is
gone ten minutes after the drive, or when the container restarts. The phone in the
kart sends once a second and viewers ask for news, both as ordinary requests, so
Cloudflare needs no other settings.

A drive that is part of an event can only be watched by the team of that event. The same
people can send its driver messages, which are only kept in memory too.

## Team events

Whoever has the six-character code can join the team of an event, once you let them in
through Cloudflare Access. Only the team sees the event, its drives and the best laps
that members share for it. Events are kept in `/data/events`: one file each, and a
recording of one lap for everyone who shares theirs. The pit plan of an endurance race
is in the event's file, and pictures of drivers and the team are next to the laps.
Deleting an event in the app deletes all of it.

## How it works

- Cloudflare signs a note with the person's email address for every request. The
  server checks the signature, the team, the application and the time, and refuses
  everything else, also when someone gets around the tunnel.
- The app sends what changed on the phone since the last time and fetches the
  rest. If the same thing changed on two phones, the last one to sync wins.
- A deleted item leaves a mark, so that other phones delete it too. Something that
  is only missing is never taken as deleted.

Tests: `dart pub get`, then `dart test`. `flutter test` in the main folder also
tests the app against this server.
