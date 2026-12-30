import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../competition/pit_plan.dart';
import '../competition/plan_room.dart';
import '../competition/team_event.dart';
import 'pit_parts.dart';
import 'pit_screen.dart';
import 'profile_screen.dart' show count;
import 'theme.dart';

/// The pit plan in short, on the page of the event.
class PitCard extends StatefulWidget {
  const PitCard(this.app, this.event, {super.key});

  final AppController app;
  final TeamEvent event;

  @override
  State<PitCard> createState() => _PitCardState();
}

class _PitCardState extends State<PitCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_plan.at(pitNow()).running) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  PitPlan get _plan {
    final e = widget.event;
    return widget.app.sync?.events.drafts[e.id]?.plan ??
        e.pit.plan ??
        PitPlan.fresh(PlanRoom.crew(e));
  }

  static String _status(PitPlan plan, PitView view) {
    if (!view.started) {
      return '${formatHours(plan.rules.raceMs)}, '
          '${count(plan.drivers.length, 'driver', 'drivers')}, '
          '${count(view.rows.length - 1, 'stop', 'stops')}';
    }
    if (view.over) return 'Race over, ${count(view.stops, 'stop', 'stops')}';
    final next = view.next;
    if (view.inPit) return 'In the pit, ${driverName(plan, next!.driver)} next';
    final who = driverName(plan, view.current.driver);
    return switch (view.call) {
      BoxCall.now || BoxCall.overLimit => '$who drives, box now',
      _ when view.toFlag => '$who drives to the flag',
      _ => '$who drives, box in ${formatSpan(view.boxInMs)}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan, view = plan.at(pitNow());
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => PitScreen(widget.app, widget.event.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Pit plan', style: Kt.label),
                        const SizedBox(height: 2),
                        Text(
                          _status(plan, view),
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Kt.muted),
                ],
              ),
              const SizedBox(height: 12),
              PitStrip(view, real: view.started, height: 28),
            ],
          ),
        ),
      ),
    );
  }
}
