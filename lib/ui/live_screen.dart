import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../device/kart_device.dart';
import 'session_screen.dart';
import 'theme.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen(this.app, {super.key});

  final AppController app;

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  /// Kept after stopping, so the screen does not go blank while it closes.
  late final LiveSession _session = widget.app.live!;
  bool _stopping = false;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((Object _) {});
  }

  @override
  void dispose() {
    WakelockPlus.disable().catchError((Object _) {});
    super.dispose();
  }

  Future<void> _stop() async {
    if (_stopping) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End this session?'),
        content: const Text('It is saved on this phone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep driving'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End session'),
          ),
        ],
      ),
    );
    if (!(yes ?? false) || !mounted) return;
    _stopping = true;
    final info = await widget.app.stopSession();
    if (!mounted || info == null) return;
    await Navigator.pushReplacement<void, void>(
      context,
      MaterialPageRoute(builder: (_) => SessionScreen(widget.app, info)),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _stop();
    },
    child: Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.app, widget.app.latest]),
          builder: (context, _) => OrientationBuilder(
            builder: (context, orientation) => Padding(
              padding: const EdgeInsets.all(16),
              child: orientation == Orientation.portrait
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _header(),
                        Expanded(flex: 3, child: _current()),
                        Expanded(flex: 3, child: _lastAndBest()),
                        _sectors(),
                        const SizedBox(height: 16),
                        _stopButton(),
                      ],
                    )
                  : Column(
                      children: [
                        _header(),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(flex: 3, child: _current()),
                              const SizedBox(width: 24),
                              Expanded(flex: 2, child: _lastAndBest()),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(child: _sectors()),
                            const SizedBox(width: 16),
                            _stopButton(),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    ),
  );

  LapTimer? get _timer => _session.timer;

  Widget _header() {
    final app = widget.app;
    final (text, color) = switch (app) {
      _ when _session.recorder.error != null => (
        'Not saving! Is the phone full?',
        Kt.danger,
      ),
      _ when app.link != LinkState.connected => (
        'RaceBox lost, reconnecting',
        Kt.danger,
      ),
      _ when !app.receiving => ('No data from RaceBox', Kt.danger),
      _ when !app.ready => ('Waiting for GPS', Kt.slow),
      _ => ('Recording', Kt.good),
    };
    return Row(
      children: [
        Icon(Icons.circle, size: 12, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: color, fontSize: 16)),
        ),
        Text(
          '${(app.latest.value?.speedKmh ?? 0).round()} km/h',
          style: Kt.time(22),
        ),
      ],
    );
  }

  Widget _big(String label, String value, {Color color = Kt.text}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Kt.label.copyWith(fontSize: 16)),
      Expanded(
        child: SizedBox.expand(
          child: FittedBox(
            alignment: Alignment.centerLeft,
            child: Text(value, style: Kt.time(100, color: color)),
          ),
        ),
      ),
    ],
  );

  Widget _current() {
    final t = _timer;
    if (t == null) return _big('No track chosen', 'REC', color: Kt.good);
    if (!t.running) return _big('Cross the start line to begin', '0:00.0');
    // Tenths are enough to read at speed.
    final time = formatLap(t.currentLapUs);
    return _big(
      'Lap ${t.currentLapNumber}',
      time.substring(0, time.length - 2),
    );
  }

  Widget _lastAndBest() {
    final t = _timer;
    if (t == null) {
      return const Text(
        'Drive a few laps. You can put the start line on the recording '
        'afterwards and get all your lap times.',
        style: TextStyle(fontSize: 18),
      );
    }
    final last = t.laps.lastOrNull, best = t.best;
    final previousBest = t.previousBest;
    final delta = last == null || previousBest == null
        ? null
        : last.durationUs - previousBest.durationUs;
    final color = last == null
        ? Kt.text
        : identical(last, best)
        ? Kt.best
        : Kt.slow;
    return Column(
      children: [
        Expanded(
          flex: 3,
          child: _big(
            last?.approximate ?? false ? 'Last lap, weak GPS' : 'Last lap',
            formatLap(last?.durationUs),
            color: color,
          ),
        ),
        Expanded(
          flex: 2,
          child: Row(
            children: [
              Expanded(
                child: _big(
                  'Best',
                  formatLap(best?.durationUs),
                  color: Kt.best,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _big(
                  'Last vs best before',
                  delta == null ? '–' : formatDelta(delta),
                  color: delta == null
                      ? Kt.text
                      : delta < 0
                      ? Kt.good
                      : Kt.slow,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectors() {
    final t = _timer;
    if (t == null || t.track.sectors.isEmpty) return const SizedBox(height: 8);
    final now = t.currentSectorsUs, last = t.laps.lastOrNull?.sectorsUs;
    return Row(
      children: [
        for (var i = 0; i <= t.track.sectors.length; i++)
          Expanded(
            child: Builder(
              builder: (context) {
                // This lap's time once the sector is done, the last lap's until then.
                final fresh = i < now.length;
                final value = fresh ? now[i] : last?[i];
                final best = t.bestSectorUs(i);
                final color = !fresh || value == null
                    ? Kt.muted
                    : best == null || value <= best
                    ? Kt.best
                    : Kt.slow;
                return Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.only(top: 8),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: color, width: 4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('S${i + 1}', style: Kt.label),
                      FittedBox(
                        child: Text(
                          formatLap(value),
                          style: Kt.time(24, color: color),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _stopButton() =>
      OutlinedButton(onPressed: _stop, child: const Text('End session'));
}
