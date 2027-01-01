import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_controller.dart';
import '../competition/pit_plan.dart';
import '../competition/plan_room.dart';
import '../competition/team_event.dart';
import 'event_parts.dart' show SectionTitle;
import 'glass.dart';
import 'pages.dart';
import 'pit_parts.dart';
import 'pit_plan_view.dart';
import 'pit_race_view.dart';
import 'theme.dart';

/// What goes by itself, as far as this phone knows.
Automation automationOf(AppController app, PitPlan plan) =>
    plan.auto ?? Automation(stops: app.detectPits);

int pitNow() => DateTime.now().millisecondsSinceEpoch;

/// The pit wall of an endurance race: the plan, and the race as it goes.
class PitScreen extends StatefulWidget {
  const PitScreen(this.app, this.id, {super.key});

  final AppController app;

  /// Of the event.
  final String id;

  @override
  State<PitScreen> createState() => _PitScreenState();
}

class _PitScreenState extends State<PitScreen> {
  late final room = PlanRoom.of(widget.app.sync!, widget.id);
  late bool _race = room.plan.clock.started;
  Timer? _timer;

  /// Earlier plans, for this page only.
  final List<PitPlan> _before = [];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (room.plan.clock.started) setState(() {});
    });
    WakelockPlus.enable().catchError((Object _) {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    room.release();
    WakelockPlus.disable().catchError((Object _) {});
    super.dispose();
  }

  void _plan(PitPlan Function(PitPlan plan) apply) {
    final old = room.plan;
    room.change(apply);
    if (identical(old, room.plan)) return;
    _before.add(old);
    if (_before.length > 30) _before.removeAt(0);
  }

  void _undo() {
    final old = _before.removeLast();
    room.change((p) => p.withPlanOf(old));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: room,
    builder: (context, _) {
      final e = widget.app.sync!.events[widget.id];
      return ListPage(
        app: widget.app,
        title: e == null
            ? 'Pit plan'
            : room.plan.team.isEmpty
            ? e.name
            : room.plan.team,
        // In sight all the time, because the plan is a long page.
        bottom: e == null
            ? null
            : DecoratedBox(
                decoration: const ShapeDecoration(
                  shape: StadiumBorder(),
                  color: Kt.raised,
                ),
                child: GlassTabs<bool>(
                  values: const {false: 'Plan', true: 'Race'},
                  selected: _race,
                  onChanged: (race) => setState(() => _race = race),
                ),
              ),
        body: (context, padding) => ListView(
          // Begins at the top.
          key: ValueKey(_race),
          padding: padding,
          children: e == null
              ? const [
                  Text(
                    'This event was deleted, or you are no longer in its team.',
                    style: Kt.label,
                  ),
                ]
              : _content(e),
        ),
      );
    },
  );

  List<Widget> _content(TeamEvent e) {
    final plan = room.plan, view = plan.at(pitNow());
    final team = room.photo(SharedPlan.team);
    return [
      if (team != null) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(height: 120, child: Picture(team, width: 420)),
        ),
        const SizedBox(height: 12),
      ],
      _shared(),
      const SizedBox(height: 10),
      _strips(view, e.at),
      const SizedBox(height: 12),
      if (_race) ...[
        PitRaceView(room, view, e.at),
        const SizedBox(height: 16),
        const SectionTitle('Automatic'),
        AutomationCard(
          automationOf(widget.app, plan),
          zone: widget.app.pitZone(e.track) != null,
          onChanged: room.canChange
              ? (auto) => room.change((p) => p.copyWith(auto: auto))
              : null,
        ),
      ] else
        PitPlanView(
          room,
          view,
          e,
          change: _plan,
          onUndo: _before.isEmpty ? null : _undo,
        ),
    ];
  }

  Widget _shared() {
    final state = room.state;
    final color = switch (state) {
      RoomState.shared => Kt.good,
      RoomState.connecting => Kt.muted,
      _ => Kt.danger,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 10, color: color),
              const SizedBox(width: 8),
              Expanded(child: Text(state.text, style: Kt.label)),
            ],
          ),
          if (room.lostDraft)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Changes that you made without a connection were left out, '
                'because the team changed the plan meanwhile. Check the times.',
                style: TextStyle(color: Kt.losing),
              ),
            ),
        ],
      ),
    );
  }

  Widget _strips(PitView view, DateTime at) {
    final off = view.offsetMs, both = view.started;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (both) ...[
              const Text('Plan', style: Kt.label),
              const SizedBox(height: 4),
            ],
            PitStrip(view, real: false, height: both ? 34 : 46),
            if (both) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(
                    child: Text('Real, faint is to come', style: Kt.label),
                  ),
                  Text(
                    off.abs() < 5000
                        ? 'On plan'
                        : '${formatSpan(off.abs())} '
                              '${off > 0 ? 'behind' : 'ahead of'} plan',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: off.abs() < 5000
                          ? Kt.text
                          : off > 0
                          ? Kt.losing
                          : Kt.good,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              PitStrip(view, real: true, height: 34),
            ],
            const SizedBox(height: 4),
            StripTimes(view, at),
          ],
        ),
      ),
    );
  }
}
