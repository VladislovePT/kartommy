import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../sync/transfers.dart';
import 'friend_requests.dart';
import 'glass.dart';
import 'live_now.dart';
import 'pages.dart';
import 'profile_screen.dart';
import 'sign_in_invite.dart';
import 'theme.dart';
import 'transfer_tiles.dart';

/// How many friend requests, and sessions that friends recorded while the user
/// drove, wait for an answer.
int waitingFriends(AppController app) => switch (app.sync) {
  final sync? => sync.transfers.received.length + sync.friends.received.length,
  null => 0,
};

/// The friends of the user, and what they ask.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen(this.app, {super.key});

  final AppController app;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    // Requests and answers may have come since the last sync.
    unawaited(app.sync?.refreshFriends());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      app,
      app.sync,
      app.sync?.friends,
      app.sync?.transfers,
    ]),
    builder: (context, _) => ListPage(
      app: app,
      title: 'Friends',
      actions: [
        if (canRename(app))
          GlassIconButton(
            tooltip: 'Your driver profile',
            onPressed: () => editProfile(context, app),
            icon: Icons.badge_outlined,
          ),
      ],
      body: (context, padding) => PullToSync(
        app.sync,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: padding,
          children: _list(context),
        ),
      ),
    ),
  );

  List<Widget> _list(BuildContext context) {
    final sync = app.sync;
    final list = sync?.friends;
    final friends = list?.people ?? const [];
    final hint = sync == null || !sync.signedIn
        ? null
        : sync.friends.serverTooOld ||
              sync.friends.code == null && sync.lastSync != null
        ? 'Your server needs an update before you can choose your '
              'friends. Until then nobody can watch you live.'
        : sync.transfers.serverTooOld
        ? 'Your server needs an update before you can hand sessions to the '
              'friend who drove. Run its installer again.'
        : friends.isEmpty && sync.lastSync != null
        ? 'Nobody here yet. Add a friend with their code, or send them yours.'
        : null;
    final offers = sync?.transfers.received ?? const <OfferedSession>[];
    return [
      for (final o in offers)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OfferTile(app, o, key: ValueKey(o.id)),
        ),
      for (final p in list?.received ?? const <Person>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: RequestTile(app, p, key: ValueKey(p.id)),
        ),
      if (sync != null && sync.signedIn)
        LiveNow(app)
      else
        SignInInvite(
          sync,
          'Share sessions with friends, compare your laps and watch each other '
          'live. This needs an account.',
        ),
      if (list?.code != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.person_add_alt_1, color: Kt.slow),
              title: const Text('Add a friend'),
              subtitle: const Text('With their code, or send them yours.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(builder: (_) => AddFriendScreen(app)),
              ),
            ),
          ),
        ),
      for (final f in friends)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FriendTile(app, f),
        ),
      for (final p in list?.sent ?? const <Person>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AskedTile(app, p, key: ValueKey(p.id)),
        ),
      if (hint != null) Text(hint, style: Kt.label),
    ];
  }
}
