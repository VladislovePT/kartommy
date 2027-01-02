import 'dart:convert';

/// What the privacy policy needs to know about whoever runs the server. It comes
/// from the settings, so that no name or address is in this repository.
class PrivacySettings {
  const PrivacySettings({
    required this.name,
    required this.email,
    required this.backupDays,
  });

  final String name, email;

  /// How long copies of the server are kept. 0 when there are none.
  final int backupDays;

  /// Null when nothing is set. Throws a [FormatException] when only a part is,
  /// because a policy with a gap is worse than none.
  static PrivacySettings? parse(String name, String email, String days) {
    final all = [name, email, days].map((s) => s.trim()).toList();
    if (all.every((s) => s.isEmpty)) return null;
    final backups = int.tryParse(all[2]);
    if (all[0].isEmpty ||
        !RegExp(r'^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$').hasMatch(all[1]) ||
        backups == null ||
        backups < 0) {
      throw const FormatException(
        'The privacy policy needs PRIVACY_NAME, PRIVACY_EMAIL and '
        'PRIVACY_BACKUP_DAYS (0 for no backups).',
      );
    }
    return PrivacySettings(name: all[0], email: all[1], backupDays: backups);
  }
}

String _e(String text) => const HtmlEscape().convert(text);

/// The date at the top. Change it with the text.
const privacyUpdated = '2 January 2027';

/// The policy of the default server. Keep it true: whoever changes what the
/// server or the app keeps, shows or sends somewhere changes this too.
String privacyText(PrivacySettings who) {
  final name = _e(who.name);
  final mail = '<a href="mailto:${_e(who.email)}">${_e(who.email)}</a>';
  final backups = switch (who.backupDays) {
    0 => 'We make none',
    1 => '1 day',
    final days => '$days days',
  };
  return '''
<p>Last changed on $privacyUpdated</p>
<p>You can use KarTommy without an account, and then your sessions stay on your phone.
If you sign in, we store what you sync so that you can use cloud storage and the social
features. We do not sell your data or show ads.</p>
<p>This policy covers the KarTommy app and our default server,
kartommy.vladislove.win. KarTommy is open to self-hosting: if you sign in to somebody
else's server, that person is responsible for your data there, and this policy does not
cover it.</p>

<h2>Who is responsible</h2>
<p>$name, Portugal. For anything about your data, write to $mail.</p>

<h2>Without an account</h2>
<p>Sessions, laps, tracks and settings are kept on your phone. We do not receive them.
When you look for tracks to download, the app asks our server for them, without saying
who you are. Your phone's own backup, such as Google or iCloud backup, may include
your sessions if you have that turned on.</p>
<p>The app does contact some other services directly. They see your IP address and what
was asked for:</p>
<table>
<tr><th>Service</th><th>When</th><th>What it can tell</th></tr>
<tr><td>Esri</td><td>You look at a satellite map</td><td>Which area you look at</td></tr>
<tr><td>OpenStreetMap</td><td>You look at a street map</td><td>Which area you look at</td></tr>
<tr><td>GitHub</td><td>The app looks for a new version</td><td>That you use KarTommy</td></tr>
<tr><td>Racefacer</td><td>You open a track's live timing</td><td>Which track you follow</td></tr>
</table>
<p>The app talks to your RaceBox over Bluetooth. It does not record your phone's own
location.</p>

<h2>With an account</h2>
<table>
<tr><th>What we store</th><th>Details</th></tr>
<tr><td>Your sign-in</td><td>With Google: your email address and Google's number for
your account. With Microsoft: your email address and an identifier made from your account
number. Your first name becomes the name in your profile.</td></tr>
<tr><td>Signed-in phones</td><td>A fingerprint of each phone's key, when it signed in and
roughly when it was last used.</td></tr>
<tr><td>Sessions you sync</td><td>Date and time, track, kart, weather, laps, the name of
your RaceBox (which contains its serial number) and the recording: position, speed,
height, direction, acceleration and rotation, 25 times a second.</td></tr>
<tr><td>Tracks</td><td>Tracks you make, and those you send in for review.</td></tr>
<tr><td>Your profile</td><td>Name, whether it is public, and if you add them: picture,
favourite track and links to your other pages.</td></tr>
<tr><td>Friends</td><td>Your friend code, your friends, and requests you sent or
declined.</td></tr>
<tr><td>Team events</td><td>Members, roles, results, shared best laps, pit plans and
pictures of drivers or the team.</td></tr>
</table>
<p>You need an account only for syncing and the social features. Your sign-in details
are needed for the account itself, and the rest is up to you.</p>
<p>If you add a picture or the name of somebody else, such as a teammate, please ask
them first.</p>

<h2>Who can see it</h2>
<table>
<tr><th>What</th><th>Who sees it</th></tr>
<tr><td>Sessions</td><td>Only you, unless you share them with friends, hand them to
another driver or publish laps</td></tr>
<tr><td>Driver profile</td><td>Everyone signed in to the server, or only your friends.
You choose when you make the account, and can change it in the app</td></tr>
<tr><td>Published laps</td><td>Everyone signed in, if they are in the top 20 of a track:
the driver's name, your picture if your profile is visible to them, the date, kart,
weather and time, and the recording of that lap</td></tr>
<tr><td>Live drives</td><td>Your friends, unless you turn "Friends can watch me live" off.
A drive in a team event is only for that team</td></tr>
<tr><td>Team events</td><td>The team of that event</td></tr>
<tr><td>Tracks you send in</td><td>The people who review tracks, with your name. An
approved track goes to everyone</td></tr>
</table>
<p>With a private profile, others still see your name in events and on leaderboards.
Your name starts as your first name from Google or Microsoft, and you can change it in
your profile. If there is none, others see the part of your email address before the @.
Otherwise, other people do not see your email address, and never the serial number of
your RaceBox. If you stop sharing something, others can no longer download it, but copies
they already have stay on their phones.</p>
<p>The person who runs the server can technically reach everything stored on it. We only
look when it is needed to fix a problem, keep the server safe or answer your request.</p>

<h2>What we do with your Google or Microsoft account</h2>
<p>We only use it to know who you are. We ask for your email address and basic profile,
and nothing else. We get no password and cannot read your mail, files or contacts.</p>
<ul>
<li><b>Use:</b> your email address or account number finds your KarTommy account again,
and your first name is the name you begin with.</li>
<li><b>Storage:</b> we keep what is listed under "Your sign-in" above, on our server.
Google and Microsoft also send your full name and may send the address of your profile
picture. We do not keep those.</li>
<li><b>Sharing:</b> we do not sell this data, use it for ads or AI training, or give it to
other companies. Cloudflare carries it, as described below. Other people only see what the
table above says.</li>
</ul>
<p>KarTommy's use of information received from Google APIs follows the
<a href="https://developers.google.com/terms/api-services-user-data-policy">Google API
Services User Data Policy</a>, including the Limited Use requirements.</p>

<h2>Training an AI coach</h2>
<p><b>We do not use your sessions to train AI today.</b> Later we may build an AI coach
that helps drivers find time on track, and it would need real sessions to learn from.</p>
<p>If we do, we will ask you first. It will be a separate choice that is off until you
turn it on, you can turn it off again at any time, and everything else works the same
without it. Before that, this policy will say exactly which data is used and how.</p>
<p>We will also tell you first if we ever want to use your data for another new
purpose.</p>

<h2>Why we are allowed to use your data</h2>
<table>
<tr><th>Purpose</th><th>Legal basis in the GDPR</th></tr>
<tr><td>Your account, cloud storage and the social features</td><td>We need it to provide
what you signed up for, article 6(1)(b)</td></tr>
<tr><td>Keeping the server safe and working</td><td>Our legitimate interest in a secure
service, article 6(1)(f)</td></tr>
<tr><td>Training an AI coach, if we ever do</td><td>Only your consent, article 6(1)(a),
asked separately</td></tr>
</table>
<p>We do not make automated decisions about you that have legal or similarly serious
effects.</p>

<h2>Companies that help us</h2>
<ul>
<li><b>Cloudflare</b> carries all traffic between the app and our server, so it processes
your IP address and what is sent. It is a US company. It relies on the EU-US Data Privacy
Framework and the EU's standard contractual clauses, as its
<a href="https://www.cloudflare.com/trust-hub/gdpr/">GDPR page</a> explains.</li>
<li><b>Google or Microsoft</b> learn that you signed in to KarTommy. Their own privacy
policies apply.</li>
</ul>
<p>The server itself is run by us in Portugal.</p>

<h2>How long we keep it</h2>
<table>
<tr><th>What</th><th>How long</th></tr>
<tr><td>Your account, profile, friends and sessions</td><td>Until you delete them or your
account</td></tr>
<tr><td>Deleted sessions and tracks</td><td>The content goes at once. A mark with a random
ID stays, so that your other phones delete it too</td></tr>
<tr><td>Live drives and team messages</td><td>Only in memory: 10 minutes after the drive,
or 3 hours after the phone went silent</td></tr>
<tr><td>Sessions offered to another driver</td><td>The copy is deleted when it is accepted,
declined or taken back</td></tr>
<tr><td>Team events</td><td>Until the captain deletes the event, or the last member deletes
their account</td></tr>
<tr><td>Signed-in phones</td><td>Until you sign out. After 400 days without use, the phone
has to sign in again</td></tr>
<tr><td>IP addresses, to stop abuse</td><td>Only in memory, and gone when
the server restarts at the latest</td></tr>
<tr><td>The email address or account number of a blocked account</td><td>As long as it is
blocked, also after the account is deleted, so that it cannot come back</td></tr>
<tr><td>Error logs, which can contain an email address</td><td>Limited in size, and deleted
with every update of the server</td></tr>
<tr><td>Backups of the server</td><td>$backups</td></tr>
</table>

<h2>Your rights</h2>
<p>You can ask us for a copy of your data, to correct it, to delete it, to limit how we
use it, or to give it to you in a form you can take elsewhere. You can object to what we
do on the basis of our legitimate interest, and withdraw consent at any time. Withdrawing
it does not change what was done before.</p>
<p>You can do much of this in the app: change your profile, delete sessions, save your
sessions to files, and delete your account under Settings &gt; Account and sync &gt; Delete
account. For the rest, write to $mail. We answer within one month.</p>
<p>Deleting your account takes effect at once, and removes your sessions, tracks, profile,
friends, leaderboard laps and drives in team events. This stays:</p>
<ul>
<li>what is saved on your phones</li>
<li>what friends downloaded, or accepted from you</li>
<li>tracks you sent in that were approved, without your name</li>
<li>a team event you made, which goes to the next person in the team, and your stints in
its pit plan, as "Former driver"</li>
${who.backupDays == 0 ? '' : '<li>older backups of the server, until they expire</li>'}
</ul>
<p>You can also complain to the Portuguese data protection authority, the
<a href="https://www.cnpd.pt">CNPD</a>, or to the authority in the country where you
live.</p>

<h2>Age</h2>
<p>You have to be at least 13 to make an account. In some countries the age is higher, up
to 16, and below it a parent has to agree. You can use the app without an account at any
age.</p>

<h2>Safety</h2>
<p>Data travels encrypted between the app, Cloudflare and our server. We store no
passwords, and only fingerprints of the keys that keep your phones signed in. While you
sign in, the page uses one cookie, which is needed for that and nothing else. No system is
perfectly safe. If something goes wrong that puts you at high risk, we will tell you.</p>

<h2>Changes</h2>
<p>When we change this policy, we update it here with the new date. We announce important
changes before they take effect.</p>
''';
}
