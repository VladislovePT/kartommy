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
          else if (pit.notice case final notice?
              when notice != PitNotice.entered)
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: notice == PitNotice.left ? _out(pit) : _started(pit),
                ),
              ),
            )
          else if (_stage(pit) case final banner?)
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: banner,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The way from the qualifying to the race, in the hands of the driver. Out of
  /// sight while the qualifying is driven.
  Widget? _stage(PitWatch pit) => switch (pit.stage) {
    RaceStage.before when pit.still => MessageBanner(
      label: 'Press when the race comes next',
      title: 'Race next?',
      answers: [('Get ready', pit.getReady)],
    ),
    RaceStage.ready => MessageBanner(
      label: pit.waitsForStart
          ? 'The clock starts when you leave the grid'
          : 'Press when the race starts',
      title: 'Ready for the race',
      color: Kt.good,
      answers: [
        ('Start now', pit.startNow),
        ('Not yet', () => pit.getReady(on: false)),
      ],
    ),
    _ => null,
  };

  Widget _started(PitWatch pit) => MessageBanner(
    label: pit.room == null
        ? 'Your laps count for the race from here'
        : 'The race clock runs, for the whole team',
    title: pit.room == null ? 'Race next' : 'Race started',
    color: Kt.good,
    answers: [('Undo', pit.undo)],
    left: pit.noticeLeft,
    of: PitWatch.undoTime,
  );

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
      if (inPit) ('In the pit', _Facts.value(formatSpan(time))),
      if (next != null) ...[
        // Otherwise the banner names them.
        if (asking == null)
          (
            'Gets in',
            _DriverMenu(
              _pit,
              next.driver,
              _Facts.value(driverName(race!.plan, next.driver)),
            ),
          ),
        (
          'Their stint',
          _Facts.value(next.last ? 'To the flag' : formatSpan(next.plannedMs)),
        ),
      ],
      if (race != null) ('Race left', _Facts.value(formatSpan(race.leftMs))),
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
                    wrapTitle: (name) => _DriverMenu(_pit, asking.id, name),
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

/// The name of the next driver, which opens a list to choose someone else.
/// Whoever is chosen there gets in, without another question.
class _DriverMenu extends StatelessWidget {
  const _DriverMenu(this.pit, this.current, this.name);

  final PitWatch pit;

  /// The id of the driver.
  final String current;
  final Widget name;

  @override
  Widget build(BuildContext context) {
    final room = pit.room!;
    return PopupMenuButton<PitDriver>(
      tooltip: 'Choose the driver',
      initialValue: room.plan.driver(current),
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 260),
      onSelected: pit.accept,
      itemBuilder: (_) => [
        for (final d in room.plan.drivers)
          PopupMenuItem(
            value: d,
            // Large, for gloves.
            height: 64,
            child: Row(
              children: [
                DriverFace(room.plan, d.id, photo: room.photo(d.id)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    d.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Kt.time(24),
                  ),
                ),
                if (d.id == current)
                  const Icon(Icons.check_rounded, color: Kt.slow),
              ],
            ),
          ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: name),
          const Icon(Icons.arrow_drop_down_rounded, size: 34, color: Kt.text),
        ],
      ),
    );
  }
}

/// Label and value below each other, as large as the room allows.
class _Facts extends StatelessWidget {
  const _Facts(this.facts);

  final List<(String, Widget)> facts;

  static Widget value(String text) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Kt.time(32),
  );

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
                  child: value,
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
