import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../competition/pit_plan.dart';
import '../competition/plan_room.dart';
import 'event_parts.dart' show SectionTitle;
import 'pit_parts.dart';
import 'pit_screen.dart';
import 'theme.dart';

/// The next thing to press in the race. Null after the flag.
({String text, VoidCallback? press})? nextStep(PlanRoom room, PitView view) {
  VoidCallback? on(PitPlan Function(PitPlan p, int now) apply) => room.canChange
      ? () {
          // The moment of the press, however late the server hears of it.
          final now = pitNow();
          room.change((p) => apply(p, now));
        }
      : null;
  if (!view.started) {
    // Otherwise the kart would start the clock on its way to the qualifying.
    if ((room.plan.auto?.start ?? false) && !room.plan.ready) {
      return (
        text: 'Get ready for the race',
        press: on((p, _) => p.clock.started ? p : p.copyWith(ready: true)),
      );
    }
    return (
      text: 'Start the race clock',
      press: on((p, now) => p.startRace(now)),
    );
  }
  if (!view.running) return null;
  final index = view.index;
  return view.inPit
      ? (
          text: '${driverName(room.plan, view.next!.driver)} is out',
          press: on((p, now) => p.pitOut(index, now)),
        )
      : (
          text: '${driverName(room.plan, view.current.driver)} is in the pit',
          press: on((p, now) => p.pitIn(index, now)),
        );
}

/// The race as it goes: who drives, when to come in, and the pit log.
class PitRaceView extends StatelessWidget {
  const PitRaceView(this.room, this.view, this.at, {super.key});

  final PlanRoom room;
  final PitView view;

  /// When the race should start.
  final DateTime at;

  PitPlan get plan => room.plan;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, page) {
      final now = [
        PitBoard(room, view),
        const SizedBox(height: 12),
        _buttons(context),
      ];
      final rest = [
        const SectionTitle('Coming up'),
        _coming(),
        const SectionTitle('Stints so far'),
        _stints(),
        if (view.started) ...[
          const SectionTitle('Pit log'),
          _PitLog(room, view),
        ],
      ];
      Widget column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
      return page.maxWidth < 700
          ? column([...now, ...rest])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: column(now)),
                const SizedBox(width: 16),
                Expanded(child: column(rest)),
              ],
            );
    },
  );

  Future<void> _reset(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset the race?'),
        content: const Text(
          'The race clock and the whole pit log go away for everyone in the '
          'team. The plan stays.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (sure ?? false) room.change((p) => p.resetRace());
  }

  Widget _buttons(BuildContext context) {
    VoidCallback? on(PitPlan Function(PitPlan p, int now) apply) =>
        room.canChange
        ? () {
            // The moment of the press, however late the server hears of it.
            final now = pitNow();
            room.change((p) => apply(p, now));
          }
        : null;
    final step = nextStep(room, view);
    final big = step == null
        ? null
        : FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(66),
            ),
            onPressed: step.press,
            child: Text(step.text, textAlign: TextAlign.center),
          );
    if (!view.started) {
      return Column(
        children: [
          big!,
          if (plan.ready) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: on(
                  (p, _) => p.clock.started ? p : p.copyWith(ready: false),
                ),
                child: const Text('The race does not start yet'),
              ),
            ),
          ],
        ],
      );
    }
    final stops = view.stops, inPit = view.inPit;
    return Column(
      children: [
        if (big != null) ...[big, const SizedBox(height: 10)],
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: stops == 0
                    ? null
                    : on((p, _) => p.undoLast(stops, inPit: inPit)),
                child: const FittedBox(child: Text('Undo last')),
              ),
            ),
            if (view.running) ...[
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: view.paused
                      ? on((p, now) => p.resume(now))
                      : on((p, now) => p.pause(now)),
                  child: FittedBox(
                    child: Text(view.paused ? 'Resume clock' : 'Pause clock'),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: room.canChange ? () => _reset(context) : null,
                child: const FittedBox(child: Text('Reset')),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _coming() {
    final rows = view.rows
        .where((r) => !view.over && (!view.started || r.index > view.index))
        .take(5)
        .toList();
    return Card(
      child: Column(
        children: [
          if (rows.isEmpty)
            const ListTile(title: Text('No more planned stints')),
          for (final r in rows)
            ListTile(
              dense: true,
              leading: DriverFace(plan, r.driver, photo: room.photo(r.driver)),
              title: Text(driverName(plan, r.driver)),
              subtitle: Text('Stint ${r.index + 1}'),
              trailing: _Fitted(
                children: [
                  Text(
                    formatWall(view.clockAt(r.startMs, at)),
                    style: Kt.time(20),
                  ),
                  Text(
                    r.last ? 'to the flag' : formatSpan(r.ms),
                    style: Kt.label.copyWith(fontFeatures: Kt.digits),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _stints() => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final r in view.rows)
            DriverBar(
              name: '${r.index + 1}  ${driverName(plan, r.driver)}',
              color: driverColor(plan, r.driver),
              share: r.plannedMs <= 0 ? 0 : _driven(r) / r.plannedMs,
              text:
                  '${r.begun && view.started ? formatSpan(_driven(r)) : '–'}'
                  ' / ${r.plannedMs > 0 ? formatSpan(r.plannedMs) : '–'}',
              strong: view.running && !view.inPit && r.index == view.index,
              alert:
                  view.started &&
                  r.plannedMs > 0 &&
                  _driven(r) > r.plannedMs + 5000,
            ),
          const SizedBox(height: 6),
          const Text(
            'The real time of each stint against its plan. Red ran longer than '
            'planned.',
            style: Kt.label,
          ),
        ],
      ),
    ),
  );

  int _driven(StintRow r) => !view.started || !r.begun
      ? 0
      : r.done
      ? r.ms
      : max(0, view.now - r.startMs);
}

/// The large board: readable from a few steps away.
class PitBoard extends StatelessWidget {
  const PitBoard(this.room, this.view, {super.key});

  final PlanRoom room;
  final PitView view;

  PitPlan get _plan => room.plan;

  @override
  Widget build(BuildContext context) {
    final flash = view.wall ~/ 500 % 2 == 0;
    final edge = view.inPit && view.running
        ? view.inPitMs < _plan.rules.pitMs
              ? Kt.slow
              : Kt.good
        : switch (view.call) {
            BoxCall.none => Kt.cardLine,
            BoxCall.soon => Kt.slow,
            BoxCall.now => Kt.danger,
            BoxCall.overLimit => flash ? Kt.danger : Kt.text,
          };
    final stint = !view.started
        ? view.rows.first
        : view.inPit
        ? view.next
        : view.current;
    final photo = stint == null || view.over ? null : room.photo(stint.driver);
    return LayoutBuilder(
      builder: (context, box) {
        final side = min(box.maxWidth * 0.36, 240.0);
        return Container(
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: edge, width: 4),
          ),
          decoration: BoxDecoration(
            color: Kt.raised,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Stack(
            children: [
              if (photo != null)
                Positioned(
                  top: 0,
                  right: 0,
                  bottom: 0,
                  width: side,
                  child: ClipPath(
                    clipper: const _Slant(0),
                    child: ColoredBox(
                      color: driverColor(_plan, stint!.driver),
                      child: ClipPath(
                        clipper: const _Slant(8),
                        child: Picture(photo, width: side),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  18,
                  photo == null ? 20 : side + 4,
                  18,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _words(context, stint),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _words(BuildContext context, StintRow? stint) {
    final rules = _plan.rules;
    if (!view.started) {
      return [
        _big('Ready to start', formatSpan(rules.raceMs)),
        _driver('Drives first', stint!.driver),
        _facts([
          (
            'First stop',
            view.rows.length == 1 ? 'None' : formatSpan(stint.ms),
            null,
          ),
          ('Stops', '${view.rows.length - 1}', null),
          ('Longest stint', formatSpan(rules.maxStintMs), null),
        ]),
      ];
    }
    if (view.over) {
      return [
        _big('The race is over', 'Flag'),
        _facts([('Stops made', '${view.stops}', null)]),
      ];
    }
    final left = ('Race left', formatSpan(view.leftMs), null);
    if (view.inPit) {
      final wait = rules.pitMs - view.inPitMs;
      return [
        _big(
          view.paused ? 'In the pit, clock paused' : 'In the pit',
          wait > 0 ? formatSpan(wait) : 'Go',
          color: wait > 0 ? Kt.slow : Kt.good,
        ),
        Text(
          wait > 0
              ? 'until the time in the pit is done'
              : '${formatSpan(view.inPitMs)} in the pit',
          style: Kt.label,
        ),
        _driver('Goes out next', stint!.driver, tap: () => _next(context)),
        _facts([
          left,
          (
            'Next stint',
            stint.last ? 'To the flag' : formatSpan(stint.plannedMs),
            null,
          ),
        ]),
      ];
    }
    final box = view.boxInMs, limit = view.limitInMs, flag = view.toFlag;
    return [
      _big(
        view.paused ? 'Race left, clock paused' : 'Race left',
        formatSpan(view.leftMs),
      ),
      _driver('On track, stint ${view.index + 1}', stint!.driver),
      _facts([
        (
          'Box in',
          flag
              ? 'To the flag'
              : box <= 0
              ? 'Box now'
              : formatSpan(box),
          flag
              ? null
              : box <= 0
              ? Kt.danger
              : view.call == BoxCall.soon
              ? Kt.slow
              : null,
        ),
        (
          'Limit in',
          flag ? '–' : formatSpan(limit),
          !flag && limit <= 3 * PitRules.minute ? Kt.danger : null,
        ),
        ('Stint time', formatSpan(view.stintMs), null),
      ]),
      if (view.next case final next? when !flag)
        _driver(
          'Next driver',
          next.driver,
          small: true,
          tap: () {
            _next(context);
          },
        ),
    ];
  }

  Future<void> _next(BuildContext context) async {
    final next = view.next;
    if (next == null || !room.canChange) return;
    final id = await chooseDriver(
      context,
      room,
      title: 'Who drives stint ${next.index + 1}?',
      current: next.driver,
    );
    if (id != null) room.change((p) => p.setDriver(next.index, id));
  }

  static Widget _big(String label, String value, {Color color = Kt.text}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Kt.label),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: Kt.time(68, color: color)),
          ),
        ],
      );

  Widget _driver(
    String label,
    String id, {
    bool small = false,
    VoidCallback? tap,
  }) => InkWell(
    onTap: tap,
    child: Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Kt.label),
          Row(
            children: [
              Container(
                width: small ? 14 : 20,
                height: small ? 14 : 20,
                decoration: BoxDecoration(
                  color: driverColor(_plan, id),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  driverName(_plan, id),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Kt.time(small ? 22 : 34),
                ),
              ),
              if (tap != null) const Icon(Icons.expand_more, color: Kt.muted),
            ],
          ),
        ],
      ),
    ),
  );

  static Widget _facts(List<(String, String, Color?)> facts) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Wrap(
      spacing: 24,
      runSpacing: 10,
      children: [
        for (final (label, value, color) in facts)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Kt.label),
              Text(value, style: Kt.time(28, color: color ?? Kt.text)),
            ],
          ),
      ],
    ),
  );
}

/// Two lines at the end of a row, smaller when the letters are large.
class _Fitted extends StatelessWidget {
  const _Fitted({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: children,
    ),
  );
}

/// Cuts off a corner on the left, so that the edge leans like a flag.
class _Slant extends CustomClipper<Path> {
  const _Slant(this.inset);

  final double inset;

  @override
  Path getClip(Size size) => Path()
    ..moveTo(size.width * 0.28 + inset, 0)
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(inset, size.height)
    ..close();

  @override
  bool shouldReclip(_Slant old) => old.inset != inset;
}

/// What was logged, and how to put it right.
class _PitLog extends StatelessWidget {
  const _PitLog(this.room, this.view);

  final PlanRoom room;
  final PitView view;

  PitPlan get _plan => room.plan;
  RaceClock get _clock => _plan.clock;

  static String _wall(int ms) =>
      formatWall(DateTime.fromMillisecondsSinceEpoch(ms), seconds: true);

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        ListTile(
          leading: const Icon(Icons.flag_outlined),
          title: const Text('Race started'),
          trailing: Text(_wall(_clock.start!), style: Kt.time(20)),
          onTap: room.canChange ? () => _start(context) : null,
        ),
        for (final (i, s) in _clock.stops.indexed.toList().reversed) ...[
          const Divider(height: 1, indent: 16, endIndent: 16),
          _stop(context, i, s),
        ],
        const Divider(height: 1, indent: 16, endIndent: 16),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('Add a forgotten stop'),
          onTap: room.canChange ? () => _missed(context) : null,
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Text(
            'Tap a time to put it right. Everything after it is worked out '
            'again.',
            style: Kt.label,
          ),
        ),
      ],
    ),
  );

  Widget _stop(BuildContext context, int i, Span s) {
    final took = s.to == null
        ? null
        : _clock.raceAt(s.to!) - _clock.raceAt(s.from);
    final short = took != null && took < _plan.rules.pitMs - 500;
    return ListTile(
      title: Text(
        'Stop ${i + 1}: ${driverName(_plan, _plan.stints[i].driver)} to '
        '${driverName(_plan, _plan.stints[i + 1].driver)}',
      ),
      subtitle: Text(
        took == null
            ? 'In at ${_wall(s.from)}, still in the pit'
            : 'In ${_wall(s.from)}, out ${_wall(s.to!)}',
      ),
      trailing: took == null
          ? null
          : _Fitted(
              children: [
                Text(
                  formatSpan(took),
                  style: Kt.time(20, color: short ? Kt.danger : Kt.text),
                ),
                if (short)
                  const Text(
                    'too short',
                    style: TextStyle(color: Kt.danger, fontSize: 13),
                  ),
              ],
            ),
      onTap: room.canChange ? () => _edit(context, i, s) : null,
    );
  }

  Future<void> _start(BuildContext context) async {
    final wall = await askWall(
      context,
      title: 'Race started at',
      near: _clock.start!,
      check: (wall) => _plan.problemWithStart(wall, pitNow()),
    );
    if (wall == null) return;
    final now = pitNow();
    room.change((p) => p.setStart(wall, now));
  }

  Future<void> _edit(BuildContext context, int i, Span old) async {
    final what = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.login),
              title: Text('Came in at ${_wall(old.from)}'),
              onTap: () => Navigator.pop(context, 'in'),
            ),
            if (old.to case final to?)
              ListTile(
                leading: const Icon(Icons.logout),
                title: Text('Went out at ${_wall(to)}'),
                onTap: () => Navigator.pop(context, 'out'),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('There was no stop'),
              onTap: () => Navigator.pop(context, 'none'),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (what == null || !context.mounted) return;
    if (what == 'none') return room.change((p) => p.removeStop(i, old));
    Span with_(int wall) =>
        what == 'in' ? (from: wall, to: old.to) : (from: old.from, to: wall);
    final wall = await askWall(
      context,
      title: what == 'in' ? 'Came in at' : 'Went out at',
      near: what == 'in' ? old.from : old.to!,
      check: (wall) => i >= _clock.stops.length
          ? LogProblem.order
          : _plan.problemWithStop(i, with_(wall), pitNow()),
    );
    if (wall == null) return;
    final now = pitNow();
    // Not when somebody else changed the same stop meanwhile.
    room.change(
      (p) => i < p.clock.stops.length && p.clock.stops[i] == old
          ? p.setStop(i, with_(wall), now)
          : p,
    );
  }

  Future<void> _missed(BuildContext context) async {
    final from = await askWall(
      context,
      title: 'Came in at',
      near: pitNow() - _plan.rules.pitMs - PitRules.minute,
      guess: true,
      check: (wall) =>
          _plan.problemWithMissed((from: wall, to: wall + 1000), pitNow()),
    );
    if (from == null || !context.mounted) return;
    final to = await askWall(
      context,
      title: 'Went out at',
      near: from + max(1000, _plan.rules.pitMs),
      guess: true,
      check: (wall) =>
          _plan.problemWithMissed((from: from, to: wall), pitNow()),
    );
    if (to == null) return;
    final now = pitNow();
    room.change((p) => p.addMissed((from: from, to: to), now));
  }
}
