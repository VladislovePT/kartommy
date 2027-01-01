import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../competition/pit_plan.dart';
import '../competition/plan_room.dart';
import '../competition/team_event.dart';
import 'event_parts.dart';
import 'pit_parts.dart';
import 'pit_race_view.dart';
import 'pit_screen.dart';
import 'profile_screen.dart' show count;
import 'theme.dart';

/// An endurance race in short, on the page of the event: what goes on, what to
/// press next, and what goes by itself.
class PitCard extends StatefulWidget {
  const PitCard(this.app, this.event, this.room, {super.key});

  final AppController app;
  final TeamEvent event;
  final PlanRoom room;

  @override
  State<PitCard> createState() => _PitCardState();
}

class _PitCardState extends State<PitCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static String _facts(PitPlan plan, PitView view) =>
      '${formatHours(plan.rules.raceMs)}, '
      '${count(plan.drivers.length, 'driver', 'drivers')}, '
      '${count(view.rows.length - 1, 'stop', 'stops')}';

  /// What goes on in the race, and what comes next.
  static (String, String) _status(PitPlan plan, PitView view) {
    if (view.over) {
      return ('The race is over', count(view.stops, 'stop', 'stops'));
    }
    final left = '${formatSpan(view.leftMs)} left';
    final next = view.next;
    if (view.inPit) {
      final wait = plan.rules.pitMs - view.inPitMs;
      return (
        'In the pit, ${driverName(plan, next!.driver)} next',
        '${wait > 0 ? 'May go in ${formatSpan(wait)}' : 'May go now'}, $left',
      );
    }
    final who = driverName(plan, view.current.driver);
    final then = next == null ? '' : ', ${driverName(plan, next.driver)} next';
    return switch (view.call) {
      BoxCall.now ||
      BoxCall.overLimit => ('$who drives, box now', '$left$then'),
      _ when view.toFlag => ('$who drives to the flag', left),
      _ => ('$who drives, box in ${formatSpan(view.boxInMs)}', '$left$then'),
    };
  }

  /// Nobody has to remember which buttons they still have to press.
  String _automatic(Automation auto) {
    final zone = widget.app.pitZone(widget.event.track) != null;
    final all = [
      if (auto.start && zone) 'race start',
      if (auto.stops && zone) 'pit stops',
      if (auto.swaps) 'driver changes',
    ];
    return all.isEmpty
        ? 'Nothing is automatic. Tap to change that under Race.'
        : 'Automatic: ${all.join(', ')}';
  }

  void _open() => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => PitScreen(widget.app, widget.event.id)),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.room,
    builder: (context, _) {
      final e = widget.event, plan = widget.room.plan;
      final view = plan.at(pitNow()), now = DateTime.now();
      final step = nextStep(widget.room, view);
      final auto = automationOf(widget.app, plan);
      final waits =
          !view.started && auto.start && widget.app.pitZone(e.track) != null;
      // A clock that somebody starts days before the race is a slip.
      final soon = now.isAfter(e.begins.subtract(const Duration(hours: 3)));
      final (title, more) = view.started ? _status(plan, view) : ('', '');
      return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _open,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(child: Text('Pit plan', style: Kt.label)),
                    Text(_facts(plan, view), style: Kt.label),
                    const Icon(Icons.chevron_right, color: Kt.muted),
                  ],
                ),
                const SizedBox(height: 4),
                if (view.started) ...[
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge!.copyWith(
                      fontFeatures: Kt.digits,
                      color: switch (view.call) {
                        BoxCall.now || BoxCall.overLimit => Kt.danger,
                        BoxCall.soon => Kt.slow,
                        BoxCall.none => null,
                      },
                    ),
                  ),
                  Text(more, style: Kt.label.copyWith(fontFeatures: Kt.digits)),
                ] else
                  Before(
                    e,
                    now,
                    stage: plan.ready ? 'Ready for the race' : null,
                  ),
                const SizedBox(height: 12),
                PitStrip(view, real: view.started, height: 28),
                const SizedBox(height: 10),
                Text(
                  waits
                      ? plan.ready
                            ? '${_automatic(auto)}. The clock starts when the kart '
                                  'leaves the grid.'
                            : '${_automatic(auto)}. Press when the race comes next, here '
                                  'or in the kart. Then the clock starts when the kart '
                                  'leaves the grid.'
                      : _automatic(auto),
                  style: Kt.label,
                ),
                if (step != null && (view.started || soon)) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: step.press,
                      child: Text(step.text, textAlign: TextAlign.center),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
