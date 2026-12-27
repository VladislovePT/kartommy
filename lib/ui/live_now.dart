import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../live/live_sender.dart';
import '../live/live_watcher.dart';
import '../sync/access_login.dart';
import '../sync/sync_server.dart';
import 'theme.dart';
import 'watch_screen.dart';

/// Who can be watched right now, and the switch for being watched.
class LiveNow extends StatefulWidget {
  const LiveNow(this.app, {super.key});

  final AppController app;

  @override
  State<LiveNow> createState() => _LiveNowState();
}

class _LiveNowState extends State<LiveNow> {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Timer? _timer;
  bool _asking = false;
  List<LiveDrive> _drives = const [];
  String? _problem;

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _ask());
    unawaited(_ask());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _client.close(force: true);
    super.dispose();
  }

  Future<void> _ask() async {
    final state = WidgetsBinding.instance.lifecycleState;
    if (_asking ||
        state != null && state != AppLifecycleState.resumed ||
        _timer!.tick > 0 && ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final server = app.sync?.serverVia(_client);
    if (server == null) return;
    _asking = true;
    var drives = _drives;
    String? problem;
    try {
      final answer = await server.liveStreams().timeout(
        const Duration(seconds: 12),
      );
      drives = [
        for (final s in answer['streams'] as List) ?LiveDrive.fromServer(s),
      ];
    } on ItemRefused catch (e) {
      drives = const [];
      if (e.status == 404) {
        problem =
            'Your server needs an update before you can watch each other '
            'live. Run its installer again.';
      }
    } on SyncProblem catch (e) {
      problem = e.message;
    } catch (e) {
      debugPrint('Who is live is not known: $e');
      drives = const [];
    } finally {
      _asking = false;
    }
    if (!mounted) return;
    setState(() {
      _drives = drives;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in _drives) ...[_tile(d), const SizedBox(height: 10)],
        ListenableBuilder(
          listenable: Listenable.merge([app, app.sender]),
          builder: (context, _) => Card(
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              value: app.watchable,
              onChanged: app.setWatchable,
              title: const Text('Friends can watch me live'),
              subtitle: Text(
                [
                  'While this phone records and has internet.',
                  ?_report(app.sender),
                ].join('\n'),
              ),
            ),
          ),
        ),
        if (_problem case final problem?)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(problem, style: Kt.label),
          ),
      ],
    ),
  );

  Widget _tile(LiveDrive d) => Card(
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: Icon(
        Icons.sensors,
        color: d.seen < LiveWatcher.staleAfter ? Kt.good : Kt.muted,
      ),
      title: Text(
        d.mine && d.info.driver == null
            ? 'You, on another phone'
            : '${d.driver} is driving',
      ),
      subtitle: Text(
        [
          d.info.track?.name ?? 'No track',
          ?d.info.kart,
          if (d.info.simulated) 'simulated',
          if (LapTimer.bestOf(d.info.laps) case final best?)
            'best ${formatLap(best.durationUs)}',
          if (d.seen >= LiveWatcher.staleAfter)
            'last seen ${formatAgo(d.seen)} ago',
        ].join(', '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => WatchScreen(app, d)),
      ),
    ),
  );

  /// How the last drive went, to find out how good the connection is.
  static String? _report(LiveSender sender) {
    final r = sender.report;
    if (r == null || sender.active) return null;
    return 'Last drive ${formatAgo(r.length)}: ${switch (r.gaps) {
      0 => 'always connected.',
      1 => 'offline once, for ${formatAgo(r.longest)}.',
      final n => 'offline $n times, at most ${formatAgo(r.longest)}.',
    }}';
  }
}

/// "40 s", "12 min" or "1 h 5 min".
String formatAgo(Duration d) => d.inSeconds < 100
    ? '${d.inSeconds} s'
    : d.inMinutes < 60
    ? '${d.inMinutes} min'
    : '${d.inHours} h ${d.inMinutes % 60} min';
