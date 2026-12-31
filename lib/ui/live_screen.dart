import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_controller.dart';
import '../core/live_style.dart';
import '../device/kart_device.dart';
import '../live/live_sender.dart';
import '../live_session.dart';
import 'cue_layer.dart';
import 'driver_picker.dart';
import 'map_dashboard.dart';
import 'message_view.dart';
import 'pit_dashboard.dart';
import 'plain_dashboard.dart';
import 'session_screen.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen(this.app, {super.key});

  final AppController app;

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  /// Kept after stopping, so the screen does not go blank while it closes.
  late LiveSession _last = widget.app.live!;

  /// Another one after a change of driver.
  LiveSession get _session => _last = widget.app.live ?? _last;
  bool _stopping = false;

  /// Shows the ghost kart on the map.
  bool _ghost = false;

  /// The delta as shown. It follows five times a second, because digits that
  /// change 25 times a second cannot be read.
  double? _delta;
  int _deltaAt = 0;

  /// Kept until the delta is clearly on the other side, so that a bright screen
  /// does not flicker between two colours in a close lap.
  bool? _ahead;

  /// Redraws a plain dashboard about eight times a second, not for all 25
  /// readings.
  final _tick = ValueNotifier(0);
  int _tickAt = 0;

  @override
  void initState() {
    super.initState();
    widget.app.latest.addListener(_follow);
    // No notification bar or buttons; a swipe from the edge shows them briefly.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _hold(upright: widget.app.liveUpright);
    WakelockPlus.enable().catchError((Object _) {});
  }

  /// Keeps the screen this way up, however the phone is held. Landscape works
  /// both ways round.
  void _hold({required bool upright}) => SystemChrome.setPreferredOrientations(
    upright
        ? const [DeviceOrientation.portraitUp]
        : const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
  );

  /// Goes by what is on the screen, because a tablet may not allow turning.
  void _turn() => _hold(
    upright: MediaQuery.orientationOf(context) == Orientation.landscape,
  );

  void _follow() {
    final now = widget.app.latest.value?.timeUs ?? 0;
    _followDelta(now);
    if ((now - _tickAt).abs() >= 100000) {
      _tickAt = now;
      _tick.value++;
    }
  }

  void _followDelta(int now) {
    final delta = _session.delta?.seconds;
    if ((now - _deltaAt).abs() < 200000 &&
        (delta == null) == (_delta == null)) {
      return;
    }
    _delta = delta;
    _deltaAt = now;
    if (delta == null) {
      _ahead = null;
    } else if (delta.abs() >= 0.03) {
      _ahead = delta < 0;
    }
  }

  @override
  void dispose() {
    widget.app.latest.removeListener(_follow);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // The other screens follow the phone.
    SystemChrome.setPreferredOrientations(const []);
    _tick.dispose();
    WakelockPlus.disable().catchError((Object _) {});
    super.dispose();
  }

  final _sinceTap = Stopwatch();
  Offset _tapAt = Offset.zero;

  /// Two taps bring the next dashboard. Counted here and not with onDoubleTap,
  /// which would make every button wait for a second tap. Taps on a button
  /// never get here.
  void _onTap(TapUpDetails tap) {
    final second =
        _sinceTap.isRunning &&
        _sinceTap.elapsed < const Duration(milliseconds: 400) &&
        (tap.globalPosition - _tapAt).distance < 80;
    _tapAt = tap.globalPosition;
    _sinceTap
      ..reset()
      ..start();
    if (!second) return;
    _sinceTap.stop();
    widget.app.setLiveStyle(widget.app.dashboards.after(widget.app.liveStyle));
  }

  Future<void> _stop() async {
    if (_stopping) return;
    final end = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End this session?'),
        content: const Text('It is saved on this phone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep driving'),
          ),
          if (widget.app.canTransfer)
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Change driver'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End session'),
          ),
        ],
      ),
    );
    if (end == null || !mounted) return;
    if (!end) return chooseDriver(context, widget.app);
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
      backgroundColor: Colors.black,
      body: ListenableBuilder(
        listenable: widget.app,
        builder: (context, dashboard) => DriverMessages(
          widget.app.sender.inbox,
          pit: widget.app.pit,
          child: PitLayer(
            widget.app.pit,
            onEnd: _stop,
            child: CueLayer(widget.app, child: dashboard!),
          ),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: _onTap,
          child: ListenableBuilder(
            listenable: widget.app,
            builder: (context, _) => widget.app.liveStyle == LiveStyle.map
                ? MapDashboard(
                    app: widget.app,
                    session: _session,
                    status: () => _status,
                    delta: () => _delta,
                    ghost: _ghost,
                    onGhost: () => setState(() => _ghost = !_ghost),
                    onEnd: _stop,
                    onTurn: _turn,
                  )
                : ListenableBuilder(
                    listenable: _tick,
                    builder: (context, _) =>
                        AnnotatedRegion<SystemUiOverlayStyle>(
                          value: widget.app.liveStyle.bars,
                          child: PlainDashboard(
                            app: widget.app,
                            session: _session,
                            style: widget.app.liveStyle,
                            status: _status,
                            delta: _delta,
                            ahead: _ahead,
                            onEnd: _stop,
                            onTurn: _turn,
                          ),
                        ),
                  ),
          ),
        ),
      ),
    ),
  );

  LiveStatus get _status {
    final app = widget.app;
    return switch (app) {
      _ when _session.recorder.error != null => (
        text: 'Not saving! Is the phone full?',
        level: LiveLevel.problem,
      ),
      _ when app.link != LinkState.connected => (
        text: 'RaceBox lost, reconnecting',
        level: LiveLevel.problem,
      ),
      _ when !app.receiving => (
        text: 'No data from RaceBox',
        level: LiveLevel.problem,
      ),
      _ when !app.ready => (text: 'Waiting for GPS', level: LiveLevel.waiting),
      _ => (
        text: [
          ['Recording', ?app.liveDriver?.name].join(' '),
          ?_watchers,
        ].join(', '),
        level: LiveLevel.good,
      ),
    };
  }

  /// Whether others can see the drive now. Never a problem for the driver:
  /// timing and recording do not need it.
  String? get _watchers {
    final sender = widget.app.sender;
    return switch (sender.state) {
      SenderState.off => null,
      SenderState.connecting || SenderState.offline => 'offline',
      SenderState.live when sender.watching > 0 =>
        '${sender.watching} watching',
      SenderState.live => 'live',
      SenderState.signIn => 'not live: sign in again',
      SenderState.serverTooOld => 'not live: update the server',
    };
  }
}
