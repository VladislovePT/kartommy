# KarTommy server

Keeps your tracks and sessions on your own machine, so that all your phones have
them. It runs in Docker behind a Cloudflare Tunnel. People sign in with Google
or Microsoft. There is no password or key of yours in the app,
in this repository or on the server.

A server from before version 1.52 leaves the login to Cloudflare Access. It keeps working
that way until you [move the login](#move-the-login-from-cloudflare-access).

## Set it up

You need a Debian 12 or 13 machine (or any machine with Docker), a domain at
Cloudflare, and a tunnel (`cloudflared`). The examples use `kart.example.com`. Choose at
least one way to sign in. The server has no passwords of its own.

1. **Google.** In the [Google Cloud console](https://console.cloud.google.com/auth/overview),
   make a project and set up "Google Auth Platform" with the audience "External". Under
   Audience, press "Publish app", so that not only test users get in. Under Clients, create
   one of the type "Web application" with this authorized redirect URI:

       https://kart.example.com/oauth/google

   Copy the client ID. The server does not need the client secret.
2. **Microsoft.** In the [Microsoft Entra admin center](https://entra.microsoft.com), which
   needs an Azure account, go to Entra ID > App registrations > New registration and choose
   "Personal accounts only". Under Authentication, add the platform "Web" with this redirect
   URI and turn on "ID tokens (used for implicit and hybrid flows)":

       https://kart.example.com/oauth/microsoft

   Copy the application (client) ID. It needs no secret either.
3. **Start the server.** On a fresh Debian, as root, this installs Docker and the server, and
   asks for what it needs:

       apt-get update && apt-get install -y curl
       curl -fsSL https://raw.githubusercontent.com/VladislovePT/kartommy/main/server/install.sh -o install.sh
       bash install.sh

   In an LXC container on Proxmox, first turn on "Nesting" and "keyctl" under
   Options > Features and restart the container.

   Where Docker is already installed, you can also do it by hand:

       git clone https://github.com/VladislovePT/kartommy.git
       cd kartommy/server
       cp .env.example .env      # fill in the address and the ways to sign in
       docker compose up -d --build

4. **Tunnel.** Point `kart.example.com` at the address the installer shows. By
   hand that is `http://localhost:8080`, or, when `cloudflared` runs on another
   machine, set `BIND=0.0.0.0` in `.env` and use this machine's address. If
   `cloudflared` runs in Docker on this machine, put it on the same Docker network
   and use `http://kartommy:8080`.
5. **App.** Settings > Account and sync, type `kart.example.com`, sign in.

`https://kart.example.com/healthz` shows whether the server can be reached, and its version.

| Message | What to check |
| --- | --- |
| "This server does not offer a login for apps" | `PUBLIC_URL` is not set, Cloudflare Access is still in front, or the address is wrong |
| Google says "redirect_uri_mismatch", or Microsoft something like it | The redirect URI in step 1 or 2. It has to be exactly the same |
| Microsoft says that "response_type" is not allowed | "ID tokens" in step 2 is off |
| "Your server cannot be reached" | The container or the tunnel is not running |

To change the settings: `bash install.sh --configure`.

## Who can sign in

- **Anyone** can make an account, unless `SIGN_UP=code` is in `.env`. Then somebody new needs
  the code of a friend who already has one, and the friend gets a friend request from them.
  The code is in the app under Friends > Add a friend. With that, make your own account
  before you turn it on, or sign in with Google and an address in `ADMINS`.
- **Google** leads to the account of that email address, also one from Cloudflare Access.
- **Microsoft** always has an account of its own, also when the address is the same as at
  Google, because Microsoft does not promise that the address belongs to that person. Only
  personal accounts work, not those of a company or school.

A phone stays signed in until it signs out or was not used for 400 days.

To keep someone out, add their email address to `.env`, or the name of their folder (see
[Your data](#your-data)), and run `docker compose up -d --no-build`:

    BLOCKED=someone@example.com,other@example.com

They cannot sign in or make a new account with it, their laps leave the leaderboards, and the
only thing that their phone can still do is delete the account.

## Move the login from Cloudflare Access

Everyone who signed in with Google keeps everything, and signs in once more on each phone.

1. Update the server. The login does not change yet.
2. Do steps 1 and 2 of the setup, for the ways to sign in that you want.
3. On the server, as root. It asks for the settings and keeps those of Cloudflare Access:

       bash /opt/kartommy/server/install.sh --configure

4. In Cloudflare, go to Zero Trust > Access controls > Applications and give the
   application another address that you do not use, such as `unused.example.com`. From then on
   people reach the login of the server itself. To go back, give it the old address again.
5. In the app, press "Sign in". With an app from before 1.52, first sign out under
   Settings > Sync with your server. Nothing is deleted by that.
6. When all is well, delete the application in Cloudflare, and the lines with `ACCESS_` in
   `.env`.

To keep using Cloudflare Access, change nothing. Managed OAuth has to stay on there, with
`pt.kartommy.kartommy://signin` and `https://kart.example.com/signin` as the allowed
redirect URIs.

## Show your own name at Google and Microsoft

Signing in works without this. It is about what people read on the way.

- **Microsoft:** under Branding & properties of the application, press "Configure a domain"
  next to Publisher domain and verify `kart.example.com`. The server already has the file
  that Microsoft looks for, with your client ID in it. The blue "verified" mark is
  something else: it needs a company in Microsoft's partner program.
- **Google** shows the address of the server until it has checked your branding. Under
  Branding, fill in the name, the logo and the home page `https://kart.example.com`, which
  the server has too. Show in [Search Console](https://search.google.com/search-console)
  that the domain is yours. Google also requires a privacy policy on the same domain with a
  link on the home page: see below.

## Privacy policy

The text in `lib/privacy.dart` is that of the default server, `kartommy.vladislove.win`.
It appears at `/privacy`, with links on the home page and the sign-in pages, once these are
in `.env` there, followed by `docker compose up -d --no-build`:

    PRIVACY_NAME=Your full name
    PRIVACY_EMAIL=privacy@example.com
    PRIVACY_BACKUP_DAYS=0

Everybody can read the name and the address on that page. The last one is how many days you
keep copies of the server, and 0 means that you make none. On any other server these do
nothing: whoever runs it answers for the data there and needs a policy of their own.

A change in what the app or the server keeps, shows or sends somewhere belongs in that text
too, with the new date.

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
count. `https://kart.example.com/healthz` shows the version too. What happened is in
`journalctl -u kartommy-update` on the server. Pressing the button again tries again.

`install.sh` sets this up. A server from before this existed needs the commands of
step 3 once more, including the download; your settings and data are kept. Whoever
can press that button decides what runs on your server. To turn it off:

    systemctl disable --now kartommy-update.timer

You can still update by hand with `bash install.sh`, or without the installer with
`git pull` and `docker compose up -d --build`. That does not wait for anyone.

## Your data

It is in the Docker volume `kartommy`, in one folder per person: the email address, or a number that ends in
`@microsoft`. Recordings are kept
small: 46 minutes of a RaceChrono import went from 6.0 MB to 0.28 MB, and real RaceBox drives,
which also have shaking sensors in them, should take 1 to 2 MB an hour. Nothing is lost by it.
Recordings from before 1.45 are made small the first time that version starts. To make a copy:

    cd /opt/kartommy/server
    docker compose cp kartommy:/data ./backup

## Storage limit

Each person can keep 20 MB, which should be 10 to 20 hours of driving. What does not fit any more stays on their phone,
and nothing is deleted. To change that, add these lines to `.env`, or edit them:

    cd /opt/kartommy/server
    nano .env

    STORAGE_MB=50
    STORAGE_MB_FOR=you@example.com=0,ana@example.com=1000

The first is for everybody, in MB, and 0 means no limit. The second is for some people. Then:

    docker compose up -d --no-build

A lower limit deletes nothing either: it only stops what is new. Recordings, tracks and the
summaries of sessions count. Sessions offered to others may take as much again until they are
answered, and the laps and pictures in the events of one captain 50 MB.

**All people together** can keep 6 GB. When that is full, new sessions stay on the phones, and
the app says that the server is full. Choose a number that leaves about 5 GB of the disk free
for the system and for building updates. 0 means no limit:

    SERVER_GB=6

If you have a page where people can help to pay for the server, the app shows a button for it
under Settings > About, and when the server is full, down or too busy:

    SUPPORT_URL=https://example.com/support

One account can ask about 25 times a second for long, which is far more than the app does.

`docker system df` shows how much the builds of Docker take. An update removes what no build
used for a week, also of other projects in the same Docker. Everything can go with
`docker builder prune`.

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

A driver profile has a name, a picture, a favourite track and links. Everyone with an account here can
open it, unless its owner chose "Only friends" when they made the account, or turned "Public profile" off in the app. It is not on the
web: the picture needs a sign-in too.

When a server from before version 1.49 is updated, everyone on it becomes friends with
everyone else, because they could see each other until then. Whoever comes later starts
without friends.

Who is friends with whom is in `friends.json` in the folder of each person. The name is the part of the email address before the @ until it is changed in the app,
under your own profile. The links are beside it in `profile.json`, and the picture is `photo.jpg`. The full email address and the serial number of the
RaceBox are not shown to others.

When someone stops sharing or deletes a session, it can no longer be downloaded,
but copies already on a friend's phone stay there.

People can delete their own account in the app, under Settings > Account and sync. Their folder
goes, and so does what is about them in events, offers, tracks that wait for a review, and the
lists of their friends. Your own copies of `/data` still have it. This does not work for who
comes through Cloudflare Access, because their other phones would stay signed in and send
everything again.

To remove somebody and what they shared yourself, stop the server, delete their folder in `/data` and
start it again. They are then gone from the lists of their friends too.

## Leaderboards of published laps

Someone can put the fastest laps of a session on the leaderboard of its track. Everyone
with an account here sees those in the top 20, with the driver's name, and can download the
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

Whoever has the six-character code can join the team of an event, once they have
an account here. Only the team sees the event, its drives and the best laps
that members share for it. Events are kept in `/data/events`: one file each, and a
recording of one lap for everyone who shares theirs. The pit plan of an endurance race
is in the event's file, and pictures of drivers and the team are next to the laps.
Deleting an event in the app deletes all of it.

## How it works

- The app opens the sign-in page of the server in the browser (OAuth 2.1 with PKCE). Google
  and Microsoft send a signed note with who it is by way of the browser. The server checks
  the signature, and that the note was made for this login. So it needs no secret of its own.
- Each phone gets a key. The server keeps only a fingerprint of it, in `phones.json`.
- Behind Cloudflare Access, the server checks the note that Cloudflare signs for every
  request instead.
- The app sends what changed on the phone since the last time and fetches the
  rest. If the same thing changed on two phones, the last one to sync wins.
- A deleted item leaves a mark, so that other phones delete it too. Something that
  is only missing is never taken as deleted.

Tests: `dart pub get`, then `dart test`. `flutter test` in the main folder also
tests the app against this server.
