import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../live/live_watcher.dart';
import '../sync/access_login.dart';
import '../sync/sync_server.dart';

/// Asks the server every few seconds who is driving, for as long as it can be
/// seen.
class LiveDrives extends StatefulWidget {
  const LiveDrives(this.app, {super.key, required this.builder, this.onDrives});

  final AppController app;

  /// Told after every answer of the server, outside of building.
  final ValueChanged<List<LiveDrive>>? onDrives;

  /// Gets the drives that the user may watch, and what is wrong if anything.
  final Widget Function(
    BuildContext context,
    List<LiveDrive> drives,
    String? problem,
  )
  builder;

  @override
  State<LiveDrives> createState() => _LiveDrivesState();
}

class _LiveDrivesState extends State<LiveDrives> {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Timer? _timer;
  bool _asking = false;
  List<LiveDrive> _drives = const [];
  String? _problem;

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
    final server = widget.app.sync?.serverVia(_client);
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
    widget.onDrives?.call(drives);
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _drives, _problem);
}
