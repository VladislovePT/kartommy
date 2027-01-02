import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/kart.dart';
import '../core/lap_timer.dart';
import '../core/session_type.dart';
import '../core/weather.dart';
import '../data/store.dart';
import '../sync/driver_profile.dart';
import '../sync/friends.dart';
import '../sync/sync_controller.dart';
import 'driver_profile_screen.dart';
import 'event_parts.dart';
import 'friend_requests.dart';
import 'glass.dart';
import 'home_screen.dart';
import 'kart_picker.dart';
import 'pages.dart';
import 'session_screen.dart';
import 'session_type_picker.dart';
import 'storage.dart';
import 'theme.dart';

/// All sessions of one person at one track with one kind of kart.
class TrackSessions {
  TrackSessions(this.sessions, {this.mine = _any});

  /// Newest first.
  final List<SessionInfo> sessions;

  /// Leaves out what is waiting for the friend who drove it.
  final bool Function(SessionInfo session) mine;

  static bool _any(SessionInfo _) => true;

  String? get kart => sessions.first.kart;

  String get name => sessions.first.track?.name ?? 'No track';

  /// Simulated laps only count where nobody drove.
  int? get bestUs =>
      _best(sessions.where((s) => !s.simulated && mine(s))) ??
      _best(sessions.where(mine));

  static int? _best(Iterable<SessionInfo> sessions) => sessions
      .map((s) => s.bestLapUs)
      .nonNulls
      .fold(null, (a, b) => a == null || b < a ? b : a);

  /// What was driven most recently comes first.
  static List<TrackSessions> group(
    Iterable<SessionInfo> sessions, {
    bool Function(SessionInfo session) mine = _any,
  }) {
    final tracks = <(String?, String?), List<SessionInfo>>{};
    for (final s in sessions) {
      (tracks[(s.track?.id, kartKey(s.kart))] ??= []).add(s);
    }
    return [for (final t in tracks.values) TrackSessions(t, mine: mine)];
  }
}

String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// Fetches what is new, by pulling the list down.
class PullToSync extends StatelessWidget {
  const PullToSync(this.sync, {super.key, required this.child});

  final SyncController? sync;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (sync) {
    final sync? when sync.signedIn => RefreshIndicator(
      onRefresh: sync.syncNow,
      child: child,
    ),
    _ => child,
  };
}

/// A friend with what they share.
class FriendTile extends StatelessWidget {
  const FriendTile(this.app, this.friend, {super.key});

  final AppController app;
  final Friend friend;

  @override
  Widget build(BuildContext context) {
    final sessions = [for (final s in friend.sessions) s.info];
    final tracks = {
      for (final s in sessions)
        if (s.track case final track?) track.id,
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Avatar(
          friend.name,
          id: friend.id,
          photo: app.sync?.picture(friend.id),
        ),
        title: Text(friend.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          friend.gone && (app.sync?.signedIn ?? false)
              ? 'Not a friend any more. What you downloaded is still here.'
              : sessions.isEmpty
              ? 'Nothing shared yet'
              : [
                  count(sessions.length, 'session', 'sessions'),
                  if (tracks.isNotEmpty)
                    count(tracks.length, 'track', 'tracks'),
                ].join(', '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => FriendScreen(app, friend.id)),
        ),
      ),
    );
  }
}

/// What one friend shares.
class FriendScreen extends StatelessWidget {
  const FriendScreen(this.app, this.friendId, {super.key});

  final AppController app;
  final String friendId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app, app.sync, app.sync?.friends]),
    builder: (context, _) => ListPage(
      app: app,
      title: switch (app.sync?.friends.byId(friendId)) {
        final friend? when friend.gone => friend.name,
        _ => 'Driver profile',
      },
      actions: [
        if (app.sync?.friends case final list?
            when list.code != null && list.byId(friendId)?.gone == false)
          GlassIconButton(
            tooltip: 'Remove friend',
            onPressed: () => removeFriend(context, app, list.byId(friendId)!),
            icon: Icons.person_remove_outlined,
          ),
      ],
      body: (context, padding) => PullToSync(
        app.sync,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: padding,
          children: [
            if (app.sync?.friends.byId(friendId) case final friend?
                when !friend.gone) ...[
              DriverCard(
                Driver(friend.id, friend.name, friend.profile),
                photo: app.sync!.picture(friendId),
              ),
              const SizedBox(height: 16),
            ],
            PersonSessions(app, friendId: friendId),
          ],
        ),
      ),
    ),
  );
}

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Whether there is a name that friends see.
bool canRename(AppController app) => switch (app.sync) {
  final sync? => sync.signedIn && sync.friends.myName != null,
  null => false,
};

/// Opens the user's own profile. A server from before 1.50 has only the name.
Future<void> editProfile(BuildContext context, AppController app) async {
  final sync = app.sync!;
  if (sync.friends.mine != null) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => DriverProfileScreen(app)),
    );
  }
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(sync.friends.myName ?? ''),
  );
  if (name == null) return;
  final problem = await sync.rename(name);
  if (problem != null && context.mounted) _say(context, problem);
}

/// The tracks and karts of one person, with the sessions driven there.
class PersonSessions extends StatefulWidget {
  const PersonSessions(
    this.app, {
    super.key,
    this.friendId,
    this.where,
    this.at,
  });

  final AppController app;

  /// Null for the user's own sessions.
  final String? friendId;

  /// Leaves out other sessions.
  final bool Function(SessionInfo session)? where;

  /// The name of the page's track. Groups are then called after their kart.
  final String? at;

  @override
  State<PersonSessions> createState() => _PersonSessionsState();
}

class _PersonSessionsState extends State<PersonSessions> {
  /// The session being downloaded.
  String? _loading;

  AppController get app => widget.app;
  SyncController? get _sync => app.sync;

  bool _onlyInCloud(SessionInfo session) =>
      _sync != null && !app.isHere(session);

  Future<void> _open(SessionInfo session, Friend? friend) async {
    if (friend != null && !_sync!.friends.isDownloaded(friend, session)) {
      if (_loading != null) return;
      setState(() => _loading = session.id);
      final problem = await _sync!.download(friend, session);
      if (!mounted) return;
      setState(() => _loading = null);
      if (problem != null) return _say(context, problem);
    }
    if (friend == null && _onlyInCloud(session)) {
      if (_loading != null) return;
      setState(() => _loading = session.id);
      final problem = await _sync!.fetchOwn(session);
      if (!mounted) return;
      setState(() => _loading = null);
      if (problem != null) return _say(context, problem);
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SessionScreen(app, session, friend: friend),
      ),
    );
  }

  Future<void> _chooseKart(List<SessionInfo> sessions) async {
    final chosen = await chooseKart(
      context,
      app,
      track: sessions.first.track,
      current: null,
    );
    if (chosen != null) await app.setKart(sessions, chosen.name);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      app,
      _sync,
      _sync?.friends,
      _sync?.transfers,
    ]),
    builder: (context, _) {
      final id = widget.friendId;
      final friend = id == null ? null : _sync?.friends.byId(id);
      final sessions = id == null
          ? app.sessions
          : [
              for (final s in friend?.sessions ?? const <SharedSession>[])
                s.info,
            ];
      final tracks = TrackSessions.group(
        sessions.where(widget.where ?? (_) => true),
        mine: id == null ? app.isMine : (_) => true,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tracks.isEmpty)
            Text(
              id == null
                  ? 'Your recorded sessions will appear here.'
                  : 'Nothing shared at the moment.',
              style: Kt.label,
            ),
          for (final (i, t) in tracks.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _track(t, friend, open: i == 0),
            ),
        ],
      );
    },
  );

  /// "390 cc", or "390 cc, anticlockwise" for another way round.
  String _kartAndLayout(TrackSessions t) {
    final prefix = '${widget.at}, ';
    return [
      t.kart ?? 'Kart not set',
      if (t.name.startsWith(prefix)) t.name.substring(prefix.length),
    ].join(', ');
  }

  Widget _track(TrackSessions t, Friend? friend, {required bool open}) => Card(
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      key: PageStorageKey(
        '${t.sessions.first.track?.id ?? 'none'}/${kartKey(t.kart) ?? ''}',
      ),
      initiallyExpanded: open,
      shape: const Border(),
      leading: Icon(
        widget.at == null ? Icons.flag_rounded : Icons.sports_motorsports,
        color: Kt.muted,
      ),
      title: Text(widget.at == null ? t.name : _kartAndLayout(t)),
      subtitle: Text(
        [
          if (widget.at == null) t.kart ?? 'Kart not set',
          count(t.sessions.length, 'session', 'sessions'),
          if (t.bestUs case final best?) 'best ${formatLap(best)}',
        ].join(', '),
        style: const TextStyle(fontFeatures: Kt.digits),
      ),
      children: [
        // Sessions from before karts could be chosen.
        if (friend == null && t.kart == null)
          ListTile(
            leading: const Icon(Icons.sports_motorsports, color: Kt.slow),
            title: Text(
              t.sessions.length == 1
                  ? 'Choose the kart'
                  : 'Choose the kart for all ${t.sessions.length}',
            ),
            onTap: () => _chooseKart(t.sessions),
          ),
        for (final s in t.sessions) _session(s, friend, t.bestUs),
      ],
    ),
  );

  /// With how much room the user's own sessions take, here and on the server.
  Widget _details(SessionInfo s, Friend? friend, String text) {
    final here = friend == null ? app.sizeHere(s) : null;
    final cloud = friend == null ? _sync?.cloud?.sizes[s.id] : null;
    if (here == null && cloud == null) return Text(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text),
        const SizedBox(height: 3),
        SessionSizes(
          here: here,
          cloud: cloud,
          noRoom: _sync?.withoutRoom.contains(s.id) ?? false,
          keptOut: (_sync?.signedIn ?? false) && !s.inCloud,
        ),
      ],
    );
  }

  Widget _session(SessionInfo s, Friend? friend, int? best) {
    final downloaded = friend == null
        ? !_onlyInCloud(s)
        : _sync!.friends.isDownloaded(friend, s);
    final type = app.typeOf(s);
    return ListTile(
      leading: SessionTypeIcon(type),
      title: Text(formatDate(s.startedAt)),
      subtitle: _details(
        s,
        friend,
        [
          if (type != SessionType.practice) ?type?.label,
          count(s.lapCount, 'lap', 'laps'),
          if (s.weather == Weather.wet) 'wet',
          if (s.simulated) 'simulated',
          if (friend == null && s.shared) 'shared',
          if (friend == null && s.from != null) 'from ${s.from}',
          if (friend == null)
            if (app.driverOf(s) case final driver?) 'driven by ${driver.name}',
          if (friend != null && downloaded) 'downloaded',
        ].join(', '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s.bestLapUs != null)
            Text(
              formatLap(s.bestLapUs),
              style: Kt.time(
                25,
                color: s.bestLapUs == best ? Kt.best : Kt.text,
              ),
            ),
          if (!downloaded) ...[
            const SizedBox(width: 12),
            SizedBox.square(
              dimension: 24,
              child: _loading == s.id
                  ? const CircularProgressIndicator(strokeWidth: 3)
                  : const Icon(Icons.download, semanticLabel: 'Download'),
            ),
          ],
        ],
      ),
      onTap: () => _open(s, friend),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.name);

  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final name = _text.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Name friends see'),
    content: TextField(
      controller: _text,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.words,
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
