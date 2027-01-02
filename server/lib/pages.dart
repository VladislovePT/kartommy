import 'dart:convert';
import 'dart:io';

import 'logo.dart';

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
.or{display:flex;align-items:center;gap:12px;margin:12px 0 20px;color:#bfc8d3}
.or:before,.or:after{content:"";flex:1;height:1px;background:#2b323c}
.bad{color:#ff8a8a}
.links{display:flex;flex-wrap:wrap;gap:8px 24px;margin-top:8px}
.links a{padding:8px 0}
.small{margin:20px 0 0;font-size:14px}
''';

String _page(String title, String body, {String head = ''}) =>
    '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>$title</title>
$head
<style>$_style</style>
</head>
<body>
<main>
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

String _usernameField(String value) =>
    '<label>Username<input name="username" value="${_e(value)}" required '
    'maxlength="30" autocomplete="username" autocapitalize="none" '
    'autocorrect="off" spellcheck="false"></label>';

String _passwordField(String label, String name, String kind) =>
    '<label>$label<input type="password" name="$name" required '
    'maxlength="200" autocomplete="$kind-password"></label>';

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
const _standard = 'kartommy.vladislove.win';

/// Says whose server this is, and that there can be others.
String _whose(String server) =>
    '<p class="small">${server == _standard ? 'You are signing in to the default KarTommy server, $_standard.' : 'You are signing in to the KarTommy server ${_e(server)}.'} '
    'You can also <a href="https://github.com/VladislovePT/kartommy/tree/main/server">'
    'host your own</a> and choose it in the app.</p>';

String signInPage(
  String token, {
  required String server,
  required bool google,
  required bool microsoft,
  required bool passwords,
  String? problem,
  String username = '',
}) {
  final t = Uri.encodeQueryComponent(token);
  return _page('Sign in to KarTommy', '''
${_problem(problem)}
${google ? '<a class="b w" href="/oauth/google?t=$t">$_google Continue with Google</a>' : ''}
${microsoft ? '<a class="b w" href="/oauth/microsoft?t=$t">$_microsoft Continue with Microsoft</a>' : ''}
${passwords ? '''
${google || microsoft ? '<div class="or">or</div>' : ''}
<form method="post" action="/oauth/password">
${_token(token)}
${_usernameField(username)}
${_passwordField('Password', 'password', 'current')}
<button>Sign in</button>
</form>
<div class="links"><a href="/oauth/new?t=$t">Create an account</a>
<a href="/oauth/change?t=$t">Change password</a></div>''' : ''}
${_whose(server)}
''');
}

String _back(String token) =>
    '<div class="links"><a href="/oauth/start?t=${Uri.encodeQueryComponent(token)}">'
    'Back to sign in</a></div>';

String newAccountPage(
  String token, {
  required String server,
  required bool asksCode,
  String? problem,
  String username = '',
  String code = '',
  bool? public,
}) => _page('Create an account', '''
<p>There is no email address in this account, so keep the password safe. Only the
owner of this server can give you a new one.</p>
${_problem(problem)}
<form method="post" action="/oauth/new">
${_token(token)}
${_usernameField(username)}
${_passwordField('Password, at least 10 characters', 'password', 'new')}
${_profileChoice(public)}
${asksCode ? _codeField(code) : ''}
<button>Create account</button>
</form>
${_back(token)}
${_whose(server)}
''');

String changePasswordPage(
  String token, {
  String? problem,
  String username = '',
}) => _page('Change password', '''
<p>Your other phones have to sign in again afterwards.</p>
${_problem(problem)}
<form method="post" action="/oauth/change">
${_token(token)}
${_usernameField(username)}
${_passwordField('Password now', 'password', 'current')}
${_passwordField('New password, at least 10 characters', 'new', 'new')}
<button>Change password</button>
</form>
${_back(token)}
''');

/// For somebody new who came with Google or Microsoft.
String welcomePage(
  String token, {
  required String server,
  required bool asksCode,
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
<button>Create account</button>
</form>
${_back(token)}
${_whose(server)}
''');

String donePage(String back) => _page(
  'You are signed in',
  '<p>Go back to the app to continue.</p>'
      '<a class="b main" href="${_e(back)}">Open KarTommy</a>',
  head: '<meta http-equiv="refresh" content="0;url=${_e(back)}">',
);

String messagePage(String text) => _page('KarTommy', '<p>${_e(text)}</p>');
