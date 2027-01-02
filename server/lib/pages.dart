import 'dart:convert';
import 'dart:io';

import 'logo.dart';
import 'privacy.dart';

/// The pages that the browser shows while somebody signs in. They work without
/// scripts.
String _e(String text) => const HtmlEscape().convert(text);

void sendLogo(HttpResponse response) {
  response.headers
    ..contentType = ContentType('image', 'webp')
    ..contentLength = logo.length
    ..set('cache-control', 'public, max-age=86400')
    ..set('x-content-type-options', 'nosniff');
  response.add(logo);
}

const _style = '''
*{box-sizing:border-box}
body{margin:0;min-height:100vh;background:#0b0d10;color:#f4f6f8;
font:17px/1.45 system-ui,-apple-system,Roboto,sans-serif;
display:flex;justify-content:center;padding:32px 20px}
main{width:100%;max-width:380px}
img{display:block;width:200px;height:auto;margin:0 auto 24px}
h1{font-size:24px;margin:0 0 8px}
h2{font-size:19px;margin:28px 0 6px}
p{margin:0 0 20px;color:#bfc8d3}
a{color:#7fbdff}
.b,button{display:flex;align-items:center;justify-content:center;gap:12px;
width:100%;min-height:52px;margin:0 0 12px;padding:12px 16px;border-radius:14px;
border:1px solid #2b323c;background:#171b21;color:#f4f6f8;
font-family:inherit;font-size:17px;font-weight:600;line-height:1.2;text-decoration:none;cursor:pointer}
.b:focus-visible,button:focus-visible,input:focus-visible{outline:3px solid #4da3ff;
outline-offset:2px}
button,.main{background:#f4f6f8;border-color:#f4f6f8;color:#0b0d10}
.w{background:#fff;border-color:#fff;color:#1f1f1f}
label{display:block;margin:0 0 14px;color:#bfc8d3;font-size:15px}
input{display:block;width:100%;min-height:50px;margin-top:6px;padding:10px 14px;
border-radius:12px;border:1px solid #4a5563;background:#171b21;color:#f4f6f8;
font:17px system-ui,-apple-system,Roboto,sans-serif}
fieldset{margin:0 0 16px;padding:0;border:0}
legend{padding:0;margin:0 0 8px;color:#bfc8d3;font-size:15px}
fieldset p{margin:0;font-size:14px}
.c{display:flex;gap:12px;margin:0 0 8px;padding:12px 14px;border-radius:12px;
border:1px solid #4a5563;background:#171b21;cursor:pointer}
.c:has(:checked){border-color:#f4f6f8}
.c input{flex:none;width:22px;min-height:22px;height:22px;margin:0;accent-color:#4da3ff;color-scheme:dark}
.c b{display:block;color:#f4f6f8;font-size:17px}
.bad{color:#ff8a8a}
.links{display:flex;flex-wrap:wrap;gap:8px 24px;margin-top:8px}
.links a{padding:8px 0}
main.wide{max-width:680px}
main.wide li{margin:0 0 8px;color:#bfc8d3}
table{width:100%;border-collapse:collapse;margin:0 0 20px;font-size:15px}
th,td{padding:8px 10px 8px 0;border-bottom:1px solid #2b323c;text-align:left;
vertical-align:top;color:#bfc8d3;overflow-wrap:break-word}
th{color:#f4f6f8}
.small{margin:20px 0 0;font-size:14px}
''';

String _page(
  String title,
  String body, {
  String head = '',
  bool search = false,
  bool wide = false,
}) =>
    '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
${search ? '' : '<meta name="robots" content="noindex">'}
<title>$title</title>
$head
<style>$_style</style>
</head>
<body>
<main${wide ? ' class="wide"' : ''}>
<img src="/oauth/logo" alt="KarTommy" width="200" height="109">
<h1>$title</h1>
$body
</main>
</body>
</html>
''';

String _problem(String? text) =>
    text == null ? '' : '<p class="bad" role="alert">${_e(text)}</p>';

String _token(String token) =>
    '<input type="hidden" name="t" value="${_e(token)}">';

String _codeField(String value) =>
    '<label>Code of a friend<input name="code" value="${_e(value)}" required '
    'maxlength="20" autocomplete="off" autocapitalize="characters" '
    'autocorrect="off" spellcheck="false"></label>';

/// Nothing is chosen at first, so that nobody is public without knowing.
String _profileChoice(bool? public) {
  String choice(String value, String title, String text, bool chosen) =>
      '<label class="c"><input type="radio" name="profile" value="$value" '
      'required${chosen ? ' checked' : ''}><span><b>$title</b>$text</span>'
      '</label>';
  return '<fieldset><legend>Who can open your driver profile?</legend>'
      '${choice('public', 'Everyone', 'Anybody with an account here, for example from a leaderboard.', public == true)}'
      '${choice('private', 'Only friends', 'Others still see your name in events and on leaderboards.', public == false)}'
      '<p>You can change this in the app at any time.</p></fieldset>';
}

const _google =
    '<svg width="20" height="20" viewBox="0 0 48 48" aria-hidden="true">'
    '<path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 '
    '2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 '
    '17.74 9.5 24 9.5z"/><path fill="#4285F4" d="M46.98 '
    '24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 '
    '7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"/><path fill="#FBBC05" '
    'd="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C'
    '.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"/><path '
    'fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 '
    '1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 '
    '14.62 48 24 48z"/></svg>';

const _microsoft =
    '<svg width="20" height="20" viewBox="0 0 21 21" aria-hidden="true">'
    '<path fill="#f25022" d="M1 1h9v9H1z"/><path fill="#7fba00" '
    'd="M11 1h9v9h-9z"/><path fill="#00a4ef" d="M1 11h9v9H1z"/>'
    '<path fill="#ffb900" d="M11 11h9v9h-9z"/></svg>';

/// The server that the app uses unless somebody types another address.
const standardServer = 'kartommy.vladislove.win';

/// Says whose server this is, and that there can be others.
String _whose(String server, {bool signingIn = true, required bool privacy}) =>
    '<p class="small">${server == standardServer ? '${signingIn ? 'You are signing in to' : 'This is'} the default KarTommy server, $standardServer.' : '${signingIn ? 'You are signing in to' : 'This is'} the KarTommy server ${_e(server)}.'} '
    'You can also <a href="https://github.com/VladislovePT/kartommy/tree/main/server">'
    'host your own</a> and choose it in the app.</p>'
    '${privacy ? '<p class="small"><a href="/privacy">Privacy policy</a></p>' : ''}';

String signInPage(
  String token, {
  required String server,
  required bool google,
  required bool microsoft,
  required bool privacy,
  String? problem,
}) {
  final t = Uri.encodeQueryComponent(token);
  return _page('Sign in to KarTommy', '''
<p>This makes an account when you have none yet.</p>
${_problem(problem)}
${google ? '<a class="b w" href="/oauth/google?t=$t">$_google Continue with Google</a>' : ''}
${microsoft ? '<a class="b w" href="/oauth/microsoft?t=$t">$_microsoft Continue with Microsoft</a>' : ''}
${_whose(server, privacy: privacy)}
''');
}

String _back(String token) =>
    '<div class="links"><a href="/oauth/start?t=${Uri.encodeQueryComponent(token)}">'
    'Back to sign in</a></div>';

/// For somebody new who came with Google or Microsoft.
String welcomePage(
  String token, {
  required String server,
  required bool asksCode,
  required bool privacy,
  String? problem,
  String code = '',
  bool? public,
}) => _page('Welcome', '''
<p>You are new here, so this makes an account for you.${asksCode ? ' Type the code of a friend who already uses KarTommy. They find it in the app under Friends &gt; Add a friend.' : ''}</p>
${_problem(problem)}
<form method="post" action="/oauth/join">
${_token(token)}
${asksCode ? _codeField(code) : ''}
${_profileChoice(public)}
${privacy ? '<p>You have to be at least 13 to make an account.</p>' : ''}
<button>Create account</button>
</form>
${_back(token)}
${_whose(server, privacy: privacy)}
''');

String donePage(String back) => _page(
  'You are signed in',
  '<p>Go back to the app to continue.</p>'
      '<a class="b main" href="${_e(back)}">Open KarTommy</a>',
  head: '<meta http-equiv="refresh" content="0;url=${_e(back)}">',
);

/// What somebody sees who opens the address of the server. Google wants such a page
/// before it shows the name of the app: what it does and why it asks who you are.
String homePage(String server, {required bool privacy}) => _page('KarTommy', '''
<p>A kart lap timer for Android and iPhone. It reads a RaceBox Mini or Mini S over
Bluetooth, shows your lap times and the gap to your best lap while you drive, and
afterwards where on the track you won or lost time.</p>
<a class="b main" href="https://github.com/VladislovePT/kartommy/releases/latest">Get
the app</a>
<h2>What an account is for</h2>
<p>The app works without one. With an account, this server keeps your sessions for all
your phones. You can also share them with friends, watch each other live, put laps on
the leaderboards and plan races with a team.</p>
<h2>Why it asks for your Google or Microsoft account</h2>
<p>Only to know who you are. The server finds your account again by your email address
at Google, or by the ID that Microsoft gives you for KarTommy. Your first name is the
name you begin with, and you can change it. The server gets no password and cannot read
your mail, files or contacts. You can delete your account in the app.</p>
${_whose(server, signingIn: false, privacy: privacy)}
''', search: true);

String privacyPage(PrivacySettings who) =>
    _page('Privacy policy', privacyText(who), search: true, wide: true);

String messagePage(String text) => _page('KarTommy', '<p>${_e(text)}</p>');
