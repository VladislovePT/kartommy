import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../device/kart_device.dart';
import '../live_session.dart';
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

  /// The delta as shown. It follows five times a second, because digits that
  /// change 25 times a second cannot be read.
  double? _delta;
  int _deltaAt = 0;

  @override
  void initState() {
    super.initState();
    widget.app.latest.addListener(_followDelta);
    WakelockPlus.enable().catchError((Object _) {});
  }

  void _followDelta() {
    final now = widget.app.latest.value?.timeUs ?? 0;
    final delta = _session.delta?.seconds;
    if ((now - _deltaAt).abs() < 200000 &&
        (delta == null) == (_delta == null)) {
      return;
    }
    _delta = delta;
    _deltaAt = now;
  }

  @override
  void dispose() {
    widget.app.latest.removeListener(_followDelta);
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
                        const SizedBox(height: 12),
                        Expanded(flex: 5, child: _main()),
                        const SizedBox(height: 12),
                        Expanded(flex: 4, child: _times()),
                        _sectors(),
                        const SizedBox(height: 16),
                        _buttons(),
                      ],
                    )
                  : Column(
                      children: [
                        _header(),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(flex: 3, child: _main()),
                              const SizedBox(width: 24),
                              Expanded(flex: 2, child: _times()),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: _sectors()),
                            const SizedBox(width: 16),
                            _buttons(),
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

  static String _tenths(int? us) {
    final time = formatLap(us);
    return us == null ? time : time.substring(0, time.length - 2);
  }

  /// The delta, or the running lap while there is nothing to compare with.
  Widget _main() {
    final t = _timer, reference = _session.delta?.reference;
    if (t == null) return _big('No track chosen', 'REC', color: Kt.good);
    if (!t.running) return _big('Cross the start line to begin', '0:00.0');
    if (reference == null) {
      return _big(
        'Lap ${t.currentLapNumber}. Your delta starts next lap',
        _tenths(t.currentLapUs),
      );
    }
    final delta = _delta;
    final against = _session.delta!.againstEarlier ? 'best ever' : 'best';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _big(
            'Delta to $against, ${formatLap(reference.lap.durationUs)}',
            _seconds(delta),
            color: _deltaColour(delta),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 28,
          child: CustomPaint(
            painter: _DeltaBar(
              _session.delta!.seconds ?? 0,
              _deltaColour(delta),
            ),
          ),
        ),
      ],
    );
  }

  static String _seconds(double? delta) {
    if (delta == null) return '–';
    final digits = delta.abs().toStringAsFixed(2);
    if (digits == '0.00') return digits;
    return '${delta < 0 ? '−' : '+'}$digits';
  }

  static Color _deltaColour(double? delta) =>
      delta == null || delta.abs() < 0.005
      ? Kt.text
      : delta < 0
      ? Kt.good
      : Kt.danger;

  Widget _times() {
    final t = _timer;
    if (t == null) {
      return const Text(
        'Drive a few laps. You can put the start line on the recording '
        'afterwards and get all your lap times.',
        style: TextStyle(fontSize: 18),
      );
    }
    final last = t.laps.lastOrNull, best = t.best;
    final comparing = _session.delta?.reference != null;
    Widget row(Widget left, Widget right) => Expanded(
      child: Row(
        children: [
          Expanded(child: left),
          const SizedBox(width: 16),
          Expanded(child: right),
        ],
      ),
    );
    return Column(
      children: [
        // The running lap is already the large figure otherwise.
        if (comparing)
          row(
            _big('Lap ${t.currentLapNumber}', _tenths(t.currentLapUs)),
            _big(
              'Predicted',
              _tenths(_delta == null ? null : _session.delta!.predictedUs),
              color: _deltaColour(_delta),
            ),
          ),
        row(
          _big(
            last?.approximate ?? false ? 'Last, weak GPS' : 'Last lap',
            formatLap(last?.durationUs),
            color: last == null
                ? Kt.text
                : identical(last, best)
                ? Kt.best
                : Kt.slow,
          ),
          _big('Best lap', formatLap(best?.durationUs), color: Kt.best),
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

  Widget _buttons() => Wrap(
    spacing: 12,
    runSpacing: 8,
    alignment: WrapAlignment.spaceBetween,
    children: [
      if (_timer != null)
        PopupMenuButton<DeltaTarget>(
          initialValue: widget.app.target,
          tooltip: 'Choose what the delta compares with',
          onSelected: widget.app.setTarget,
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: DeltaTarget.session,
              child: Text('Best lap of this session'),
            ),
            PopupMenuItem(
              value: DeltaTarget.ever,
              child: Text('Best lap ever here'),
            ),
          ],
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: const ShapeDecoration(
              shape: StadiumBorder(side: BorderSide(color: Kt.line)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.app.target == DeltaTarget.session
                      ? 'vs session'
                      : 'vs best ever',
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
      OutlinedButton(onPressed: _stop, child: const Text('End session')),
    ],
  );
}

/// Fills to the left when ahead and to the right when behind. Full at one
/// second.
class _DeltaBar extends CustomPainter {
  _DeltaBar(this.seconds, this.color);

  final double seconds;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const corner = Radius.circular(6);
    final middle = size.width / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, corner),
      Paint()..color = Kt.panel,
    );
    final end = middle + seconds.clamp(-1.0, 1.0) * middle;
    canvas.drawRRect(
      RRect.fromLTRBR(
        min(middle, end),
        0,
        max(middle, end),
        size.height,
        corner,
      ),
      Paint()..color = color,
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(middle, size.height / 2),
        width: 2,
        height: size.height,
      ),
      Paint()..color = Kt.text,
    );
  }

  @override
  bool shouldRepaint(_DeltaBar old) =>
      old.seconds != seconds || old.color != color;
}
