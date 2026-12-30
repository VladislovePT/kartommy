import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../competition/pit_plan.dart';
import '../competition/pit_watch.dart';
import 'message_banner.dart';
import 'pit_parts.dart';
import 'theme.dart';

/// Shows the pit dashboard while the kart is in the pit, and for a moment
/// afterwards how long the stop took. Otherwise [child].
class PitLayer extends StatelessWidget {
  const PitLayer(
    this.pit, {
    super.key,
    required this.onEnd,
    required this.child,
  });

  final PitWatch? pit;
  final VoidCallback onEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pit = this.pit;
    if (pit == null) return child;
    return ListenableBuilder(
      listenable: pit,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (pit.atPit)
            PitDashboard(pit, onEnd: onEnd)
          else if (pit.notice == PitNotice.left)
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: _out(pit),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _out(PitWatch pit) {
    final asked = pit.race?.plan.rules.pitMs ?? 0;
    final short = asked - pit.lastMs;
    return MessageBanner(
      label: [
        'Out of the pit',
        if (short > 0) '${formatSpan(short)} too short',
        if (pit.approximate) 'GPS was gone, check the time',
      ].join(', '),
      title: 'Pit time ${formatSpan(pit.lastMs)}',
      color: short > 0 ? Kt.danger : Kt.good,
      answers: [('Undo', pit.undo)],
      left: pit.noticeLeft,
      of: PitWatch.undoTime,
    );
  }
}

/// What counts in the pit: when the kart may go, and who gets in.
class PitDashboard extends StatefulWidget {
  const PitDashboard(this.pit, {super.key, required this.onEnd});

  final PitWatch pit;
  final VoidCallback onEnd;

  @override
  State<PitDashboard> createState() => _PitDashboardState();
}

class _PitDashboardState extends State<PitDashboard> {
  late final Timer _timer;

  PitWatch get _pit => widget.pit;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _other(PitDriver planned) async {
    final id = await chooseDriver(
      context,
      _pit.room!,
      title: 'Who gets in?',
      current: planned.id,
    );
    final driver = id == null ? null : _pit.room!.plan.driver(id);
    if (driver != null) _pit.accept(driver);
  }

  @override
  Widget build(BuildContext context) {
    final race = _pit.race, asking = _pit.asking;
    final inPit = race?.inPit ?? false;
    final time = inPit ? race!.inPitMs : _pit.now - _pit.since;
    final wait = inPit ? race!.plan.rules.pitMs - time : 0;
    final go = inPit && wait <= 0;
    final color = go
        ? Kt.good
        : inPit
        ? Kt.slow
        : Kt.text;
    final next = inPit ? race!.next : null;
    // Rounded up, so that it never says 0:00 too soon.
    final big = !inPit
        ? formatSpan(time)
        : go
        ? 'GO'
        : formatSpan((wait / 1000).ceil() * 1000);
    final clock = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          !inPit
              ? 'Time in the pit'
              : go
              ? 'The time in the pit is done'
              : 'Wait before going out',
          style: Kt.label.copyWith(fontSize: 18),
        ),
        Flexible(
          child: FittedBox(
            child: Text(
              big,
              textScaler: TextScaler.noScaling,
              style: Kt.time(200, color: color).copyWith(height: 0.95),
            ),
          ),
        ),
      ],
    );
    final facts = [
      if (inPit) ('In the pit', formatSpan(time)),
      if (next != null) ...[
        // Otherwise the banner names them.
        if (asking == null) ('Gets in', driverName(race!.plan, next.driver)),
        ('Their stint', next.last ? 'To the flag' : formatSpan(next.plannedMs)),
      ],
      if (race != null) ('Race left', formatSpan(race.leftMs)),
    ];
    return Material(
      color: Kt.background,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: LayoutBuilder(
            builder: (context, room) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (asking != null)
                  MessageBanner(
                    label: 'Next driver',
                    title: asking.name,
                    answers: [
                      ('Accept', () => _pit.accept(asking)),
                      ('Deny', () => _other(asking)),
                    ],
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: room.maxWidth > room.maxHeight
                        ? Row(
                            children: [
                              Expanded(flex: 3, child: clock),
                              if (facts.isNotEmpty) ...[
                                const SizedBox(width: 20),
                                Expanded(flex: 2, child: _Facts(facts)),
                              ],
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 3, child: clock),
                              if (facts.isNotEmpty)
                                Expanded(flex: 3, child: _Facts(facts)),
                            ],
                          ),
                  ),
                ),
                if (!inPit && _pit.room != null)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'The race clock is not running, so this stop is not in '
                      'the pit log.',
                      textAlign: TextAlign.center,
                      style: Kt.label,
                    ),
                  ),
                Row(
                  children: [
                    for (final (i, (text, onPressed)) in [
                      ('Not a stop', _pit.notAStop),
                      ('Went out', _pit.wentOut),
                      ('End session', widget.onEnd),
                    ].indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: onPressed,
                          child: FittedBox(child: Text(text)),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Label and value below each other, as large as the room allows.
class _Facts extends StatelessWidget {
  const _Facts(this.facts);

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) => FittedBox(
    alignment: Alignment.centerLeft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, value) in facts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Kt.label),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Kt.time(32),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
