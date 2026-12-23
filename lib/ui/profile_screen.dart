import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../data/store.dart';
import '../sync/friends.dart';
import '../sync/sync_controller.dart';
import 'home_screen.dart';
import 'session_screen.dart';
import 'theme.dart';

/// All sessions of one person at one track.
class TrackSessions {
  TrackSessions(this.sessions);

  /// Newest first.
  final List<SessionInfo> sessions;

  String get name => sessions.first.track?.name ?? 'No track';

  int? get bestUs => sessions
      .map((s) => s.bestLapUs)
      .nonNulls
      .fold(null, (a, b) => a == null || b < a ? b : a);

  /// The track driven most recently comes first.
  static List<TrackSessions> group(Iterable<SessionInfo> sessions) {
    final tracks = <String?, List<SessionInfo>>{};
    for (final s in sessions) {
      (tracks[s.track?.id] ??= []).add(s);
    }
    return [for (final t in tracks.values) TrackSessions(t)];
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

/// One person: the user, or a friend with what they share.
class ProfileTile extends StatelessWidget {
  const ProfileTile(this.app, {super.key, this.friend});

  final AppController app;
  final Friend? friend;

  @override
  Widget build(BuildContext context) {
    final friend = this.friend;
    final sessions = friend == null
        ? app.sessions
        : [for (final s in friend.sessions) s.info];
    final tracks = {
      for (final s in sessions)
        if (s.track case final track?) track.id,
    };
    final name = friend?.name ?? app.sync?.friends.myName ?? 'You';
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: friend == null ? Kt.slow : Kt.line,
          foregroundColor: friend == null ? Colors.black : Kt.text,
          child: Text(name.characters.first.toUpperCase()),
        ),
        title: Text(
          friend == null && name != 'You' ? '$name (you)' : name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          sessions.isEmpty
              ? friend == null
                    ? 'Your recorded sessions will appear here'
                    : 'Nothing shared yet'
              : [
                  count(sessions.length, 'session', 'sessions'),
                  if (tracks.isNotEmpty)
                    count(tracks.length, 'track', 'tracks'),
                ].join(', '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => ProfileScreen(app, friendId: friend?.id),
          ),
        ),
      ),
    );
  }
}

/// The tracks of one person, with the sessions driven there.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen(this.app, {super.key, this.friendId});

  final AppController app;

  /// Null for the user's own profile.
  final String? friendId;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  /// The session being downloaded.
  String? _loading;

  AppController get app => widget.app;
  SyncController? get _sync => app.sync;

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _open(SessionInfo session, Friend? friend) async {
    if (friend != null && !_sync!.friends.isDownloaded(friend, session)) {
      if (_loading != null) return;
      setState(() => _loading = session.id);
      final problem = await _sync!.download(friend, session);
      if (!mounted) return;
      setState(() => _loading = null);
      if (problem != null) return _say(problem);
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SessionScreen(app, session, friend: friend),
      ),
    );
  }

  Future<void> _rename() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(_sync!.friends.myName ?? ''),
    );
    if (name == null || !mounted) return;
    final problem = await _sync!.rename(name);
    if (problem != null && mounted) _say(problem);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app, _sync, _sync?.friends]),
    builder: (context, _) {
      final sync = _sync;
      final id = widget.friendId;
      final friend = id == null ? null : sync?.friends.byId(id);
      final tracks = TrackSessions.group(
        id == null
            ? app.sessions
            : [for (final s in friend?.sessions ?? const []) s.info],
      );
      return Scaffold(
        appBar: AppBar(
          title: Text(id == null ? 'Your sessions' : friend?.name ?? 'Friend'),
          actions: [
            if (id == null &&
                sync != null &&
                sync.signedIn &&
                sync.friends.myName != null)
              IconButton(
                tooltip: 'Name friends see',
                onPressed: _rename,
                icon: const Icon(Icons.badge_outlined),
              ),
          ],
        ),
        body: PullToSync(
          sync,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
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
          ),
        ),
      );
    },
  );

  Widget _track(TrackSessions t, Friend? friend, {required bool open}) => Card(
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      key: PageStorageKey(t.sessions.first.track?.id ?? 'none'),
      initiallyExpanded: open,
      shape: const Border(),
      leading: const Icon(Icons.flag, color: Kt.muted),
      title: Text(t.name),
      subtitle: Text(
        [
          count(t.sessions.length, 'session', 'sessions'),
          if (t.bestUs case final best?) 'best ${formatLap(best)}',
        ].join(', '),
        style: const TextStyle(fontFeatures: Kt.digits),
      ),
      children: [for (final s in t.sessions) _session(s, friend, t.bestUs)],
    ),
  );

  Widget _session(SessionInfo s, Friend? friend, int? best) {
    final downloaded = friend == null || _sync!.friends.isDownloaded(friend, s);
    return ListTile(
      title: Text(formatDate(s.startedAt)),
      subtitle: Text(
        [
          count(s.lapCount, 'lap', 'laps'),
          if (friend == null && s.shared) 'shared',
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
                20,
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
