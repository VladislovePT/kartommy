import 'dart:math';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../competition/pit_plan.dart';
import '../competition/plan_room.dart';
import '../competition/team_event.dart';
import 'event_parts.dart';
import 'pit_parts.dart';
import 'pit_screen.dart';
import 'profile_screen.dart' show count;
import 'theme.dart';

/// The rules, the drivers and the stints, which everyone in the team can change.
class PitPlanView extends StatelessWidget {
  const PitPlanView(
    this.room,
    this.view,
    this.event, {
    super.key,
    required this.change,
    required this.onUndo,
  });

  final PlanRoom room;
  final PitView view;
  final TeamEvent event;

  /// Changes the plan in a way that can be undone.
  final void Function(PitPlan Function(PitPlan plan) apply) change;
  final VoidCallback? onUndo;

  PitPlan get plan => room.plan;
  PitRules get rules => plan.rules;
  bool get can => room.canChange;

  void _rules(PitRules Function(PitRules r) apply) {
    final now = pitNow();
    change((p) => p.withRules(apply(p.rules), now));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, page) {
      final rulesPart = [
        _figures(),
        const SectionTitle('Race and rules'),
        _ruleCard(context),
        const SectionTitle('Drivers, in turn'),
        _drivers(context),
        const SectionTitle('Rotation'),
        _rotation(context),
      ];
      final stints = [
        const SectionTitle('Stints'),
        _schedule(context),
        const SizedBox(height: 12),
        _verdict(),
        const SectionTitle('Drive time per driver'),
        _totals(),
      ];
      Widget column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
      return page.maxWidth < 700
          ? column([...rulesPart, ...stints])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: column(rulesPart)),
                const SizedBox(width: 16),
                Expanded(child: column(stints)),
              ],
            );
    },
  );

  Widget _figures() {
    final rows = view.rows, stops = rows.length - 1;
    final average = rows.fold(0, (a, r) => a + max(0, r.ms)) ~/ rows.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Wrap(
          spacing: 26,
          runSpacing: 12,
          children: [
            for (final (value, label) in [
              (formatHours(rules.raceMs), 'race'),
              ('$stops', stops == 1 ? 'stop' : 'stops'),
              (formatSpan(stops * rules.pitMs), 'in the pit'),
              (formatSpan(average), 'average stint'),
            ])
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: Kt.time(26)),
                  Text(label, style: Kt.label),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static const _line = Divider(height: 1, indent: 16, endIndent: 16);

  Widget _row(String title, String value, VoidCallback onTap, {String? more}) =>
      ListTile(
        title: Text(title),
        subtitle: more == null ? null : Text(more),
        trailing: Text(value, style: Kt.time(20, color: Kt.slow)),
        onTap: can ? onTap : null,
      );

  Widget _ruleCard(BuildContext context) {
    String minutes(int ms) => '${formatMinutes(ms)} min';
    String limit(int ms) => ms == 0 ? 'Off' : minutes(ms);
    Future<void> span(
      String title,
      int ms,
      PitRules Function(PitRules r, int ms) apply, {
      int least = 0,
      String help = 'Minutes, such as 28 or 28:30.',
    }) async {
      final v = await askSpan(
        context,
        title: title,
        ms: ms,
        least: least,
        help: help,
      );
      if (v != null) _rules((r) => apply(r, v));
    }

    const off = 'Minutes, such as 28 or 28:30. 0 switches it off.';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            title: const Text('Team name'),
            subtitle: Text(plan.team.isEmpty ? 'Not set' : plan.team),
            trailing: const Icon(Icons.edit_outlined),
            onTap: can
                ? () async {
                    final name = await askText(
                      context,
                      title: 'Team name',
                      value: plan.team,
                      maxLength: 40,
                      mayBeEmpty: true,
                    );
                    if (name != null) change((p) => p.copyWith(team: name));
                  }
                : null,
          ),
          _line,
          ListTile(
            title: const Text('Team picture'),
            subtitle: Text(
              room.photos.containsKey(SharedPlan.team)
                  ? 'At the top of this page'
                  : 'Not set',
            ),
            trailing: const Icon(Icons.photo_outlined),
            onTap: can
                ? () => _picture(context, SharedPlan.team, 'Team picture')
                : null,
          ),
          _line,
          _row('Race length', formatHours(rules.raceMs), () async {
            final v = await askHours(
              context,
              title: 'Race length',
              ms: rules.raceMs,
            );
            if (v != null) _rules((r) => r.copyWith(raceMs: v));
          }),
          _line,
          ListTile(
            title: const Text('Planned start'),
            subtitle: const Text('The captain sets it under Change event.'),
            trailing: Text(formatWall(event.at), style: Kt.time(20)),
          ),
          _line,
          _row(
            'Longest stint',
            minutes(rules.maxStintMs),
            () => span(
              'Longest stint',
              rules.maxStintMs,
              (r, ms) => r.copyWith(maxStintMs: ms),
              least: PitRules.minute,
            ),
            more: 'Then a driver has to stop.',
          ),
          _line,
          _row(
            'Time in the pit',
            minutes(rules.pitMs),
            () => span(
              'Time in the pit',
              rules.pitMs,
              (r, ms) => r.copyWith(pitMs: ms),
            ),
            more: 'For each stop. The race clock goes on.',
          ),
          ExpansionTile(
            title: const Text('More rules'),
            subtitle: const Text('They warn you, if your race has them.'),
            shape: const Border(),
            children: [
              _row(
                'Shortest stint',
                limit(rules.minStintMs),
                () => span(
                  'Shortest stint',
                  rules.minStintMs,
                  (r, ms) => r.copyWith(minStintMs: ms),
                  help: off,
                ),
              ),
              _row(
                'Fewest stops allowed',
                rules.minStops == 0 ? 'Off' : '${rules.minStops}',
                () async {
                  final v = await askNumber(
                    context,
                    title: 'Fewest stops allowed',
                    value: rules.minStops,
                    help: '0 switches it off.',
                    most: PitRules.mostStops,
                  );
                  if (v != null) _rules((r) => r.copyWith(minStops: v));
                },
              ),
              _row(
                'Everyone drives at least',
                limit(rules.minDriveMs),
                () => span(
                  'Everyone drives at least',
                  rules.minDriveMs,
                  (r, ms) => r.copyWith(minDriveMs: ms),
                  help: off,
                ),
              ),
              _row(
                'Everyone drives at most',
                limit(rules.maxDriveMs),
                () => span(
                  'Everyone drives at most',
                  rules.maxDriveMs,
                  (r, ms) => r.copyWith(maxDriveMs: ms),
                  help: off,
                ),
              ),
              SwitchListTile(
                title: const Text('Another driver after every stop'),
                value: rules.mustChange,
                onChanged: can
                    ? (on) => _rules((r) => r.copyWith(mustChange: on))
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Chooses, or takes away, the picture of a driver or the team.
  Future<void> _picture(BuildContext context, String who, String title) async {
    final messenger = ScaffoldMessenger.of(context);
    if (room.photos.containsKey(who)) {
      final remove = await showModalBottomSheet<bool>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.photo_outlined),
                title: const Text('Choose another picture'),
                onTap: () => Navigator.pop(context, false),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remove the picture'),
                onTap: () => Navigator.pop(context, true),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
      if (remove == null) return;
      if (remove) {
        final problem = await room.setPhoto(who, null);
        if (problem != null) say(messenger, problem);
        return;
      }
    }
    String? problem;
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 80,
        requestFullMetadata: false,
      );
      if (file == null) return;
      problem = await room.setPhoto(who, await file.readAsBytes());
    } catch (e) {
      debugPrint('No picture: $e');
      problem = 'This picture could not be read. Try another one.';
    }
    if (problem != null) say(messenger, problem);
  }

  Widget _drivers(BuildContext context) {
    final missing = [
      for (final d in PlanRoom.crew(event))
        if (plan.driver(d.id) == null) d,
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, d) in plan.drivers.indexed) ...[
            if (i > 0) _line,
            ListTile(
              leading: DriverFace(plan, d.id, photo: room.photo(d.id)),
              title: Text(d.name),
              subtitle: d.member == null ? const Text('Without the app') : null,
              trailing: const Icon(Icons.more_horiz_rounded),
              onTap: can ? () => _driver(context, i, d) : null,
            ),
          ],
          if (plan.drivers.length < PitPlan.maxDrivers) ...[
            for (final d in missing) ...[
              _line,
              ListTile(
                leading: const Icon(Icons.person_add_alt_outlined),
                title: Text('Add ${d.name}'),
                subtitle: const Text('In the team, but not in the plan'),
                onTap: can ? () => _add(d) : null,
              ),
            ],
            _line,
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add a driver without the app'),
              onTap: can
                  ? () async {
                      final name = await askText(
                        context,
                        title: 'Name of the driver',
                        maxLength: 40,
                      );
                      if (name != null) _add(PitDriver(_newId(), name));
                    }
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  static String _newId() =>
      'd${DateTime.now().millisecondsSinceEpoch}'
      '${Random.secure().nextInt(1 << 20).toRadixString(16)}';

  void _add(PitDriver d) {
    final now = pitNow();
    change((p) => p.addDriver(d, now));
  }

  Future<void> _driver(BuildContext context, int i, PitDriver d) async {
    final last = plan.drivers.length - 1;
    final drove = plan.hasDriven(d.id, pitNow());
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        Widget item(IconData icon, String text, String? value) => ListTile(
          leading: Icon(icon),
          title: Text(text),
          enabled: value != null,
          onTap: () => Navigator.pop(context, value),
        );
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  d.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              item(Icons.photo_outlined, 'Picture', 'picture'),
              item(Icons.edit_outlined, 'Change the name', 'name'),
              item(
                Icons.arrow_upward_rounded,
                'Drives earlier',
                i > 0 ? 'up' : null,
              ),
              item(
                Icons.arrow_downward_rounded,
                'Drives later',
                i < last ? 'down' : null,
              ),
              item(
                Icons.person_remove_outlined,
                drove
                    ? 'Drove already, so stays in the plan'
                    : 'Take out of the plan',
                last > 0 && !drove ? 'remove' : null,
              ),
            ],
          ),
        );
      },
    );
    if (!context.mounted) return;
    final now = pitNow();
    switch (action) {
      case 'picture':
        await _picture(context, d.id, d.name);
      case 'name':
        final name = await askText(
          context,
          title: 'Name of the driver',
          value: d.name,
          maxLength: 40,
        );
        if (name != null) change((p) => p.rename(d.id, name));
      case 'up':
        change((p) => p.moveDriver(d.id, p.indexOf(d.id) - 1, now));
      case 'down':
        change((p) => p.moveDriver(d.id, p.indexOf(d.id) + 1, now));
      case 'remove':
        change((p) => p.removeDriver(d.id, now));
    }
  }

  Widget _rotation(BuildContext context) {
    final now = view.wall;
    final all = {
      for (final r in Rotation.values) r: PitView.preview(plan, r, now),
    };
    final extra = all[Rotation.equal]!.stops - all[Rotation.fewest]!.stops;
    void stops(int by) => _rules(
      (r) => r.copyWith(rotation: Rotation.stops, stops: r.stops + by),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final MapEntry(key: r, value: x) in all.entries) ...[
            if (r != Rotation.values.first) _line,
            ListTile(
              leading: Icon(
                r == rules.rotation
                    ? Icons.check_circle
                    : Icons.circle_outlined,
                color: Kt.slow,
              ),
              title: Text(r.label),
              subtitle: Text(
                '${count(x.stops, 'stop', 'stops')}, '
                '${formatSpan(x.pitMs)} in the pit. '
                '${x.most - x.least < 3000 ? '${formatSpan(x.least)} each' : '${formatSpan(x.least)} to ${formatSpan(x.most)} each'}.',
              ),
              onTap: can ? () => _rules((o) => o.copyWith(rotation: r)) : null,
            ),
            if (r == Rotation.stops)
              Padding(
                padding: const EdgeInsets.fromLTRB(60, 0, 16, 10),
                child: Row(
                  children: [
                    IconButton.outlined(
                      tooltip: 'One stop less',
                      onPressed: can && rules.stops > 0
                          ? () => stops(-1)
                          : null,
                      icon: const Icon(Icons.remove),
                    ),
                    TextButton(
                      onPressed: can
                          ? () async {
                              final v = await askNumber(
                                context,
                                title: 'Number of stops',
                                value: rules.stops,
                                most: PitRules.mostStops,
                              );
                              if (v == null) return;
                              _rules(
                                (o) => o.copyWith(
                                  rotation: Rotation.stops,
                                  stops: v,
                                ),
                              );
                            }
                          : null,
                      child: Text('${rules.stops}', style: Kt.time(26)),
                    ),
                    IconButton.outlined(
                      tooltip: 'One stop more',
                      onPressed: can ? () => stops(1) : null,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              ),
          ],
          if (extra > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Text(
                'Equal time costs ${count(extra, 'more stop', 'more stops')}, '
                'about ${formatSpan(extra * rules.pitMs)} of the race.',
                style: Kt.label,
              ),
            ),
        ],
      ),
    );
  }

  void _again() {
    final now = pitNow();
    change((p) => p.replanned(now));
  }

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    String clock(int ms) => formatWall(view.clockAt(ms, event.at));
    await Clipboard.setData(
      ClipboardData(
        text: [
          plan.team.isEmpty ? event.name : '${plan.team}, ${event.name}',
          '${formatHours(rules.raceMs)} from ${clock(0)}, longest stint '
              '${formatMinutes(rules.maxStintMs)} min, '
              '${formatMinutes(rules.pitMs)} min in the pit',
          for (final r in view.rows)
            '${r.index + 1}. ${clock(r.startMs)}–'
                '${r.last ? 'flag' : clock(r.endMs)}  '
                '${driverName(plan, r.driver)} (${formatSpan(r.ms)})',
        ].join('\n'),
      ),
    );
    say(messenger, 'Copied. Paste it in a chat, for example.');
  }

  Widget _schedule(BuildContext context) {
    Widget button(String text, IconData icon, VoidCallback? onTap) =>
        ActionChip(
          avatar: Icon(icon, size: 18, color: Kt.text),
          label: Text(text),
          onPressed: onTap,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            button(
              view.started ? 'Plan the rest again' : 'Plan again',
              Icons.autorenew_rounded,
              can && !view.over ? _again : null,
            ),
            button('Undo', Icons.undo_rounded, can ? onUndo : null),
            button(
              'Add stint',
              Icons.add,
              can && !view.over
                  ? () {
                      final now = pitNow();
                      change((p) => p.addStint(now));
                    }
                  : null,
            ),
            button('Copy as text', Icons.copy, () => _copy(context)),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final r in view.rows) ...[
                if (r.index > 0) const Divider(height: 1),
                _stint(context, r),
              ],
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            'Tap a stint to change its driver or length. The last one runs to '
            'the flag.',
            style: Kt.label,
          ),
        ),
      ],
    );
  }

  Widget _stint(BuildContext context, StintRow r) {
    final warnings = view.warnings[r.index];
    final bad = warnings.any((w) => w.level == WarningLevel.bad);
    final begun = r.begun && view.started;
    return Material(
      color: warnings.isEmpty
          ? Colors.transparent
          : (bad ? Kt.danger : Kt.slow).withValues(alpha: 0.14),
      child: InkWell(
        onTap: can ? () => _change(context, r) : null,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: driverColor(plan, r.driver), width: 6),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
          child: Row(
            children: [
              SizedBox(
                width: 32,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${r.index + 1}',
                    style: Kt.time(22, color: Kt.muted),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driverName(plan, r.driver),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    Text(
                      [
                        '${formatWall(view.clockAt(r.startMs, event.at))} to '
                            '${r.last ? 'the flag' : formatWall(view.clockAt(r.endMs, event.at))}',
                        if (begun) r.done ? 'driven' : 'on track',
                      ].join(', '),
                      style: Kt.label.copyWith(fontFeatures: Kt.digits),
                    ),
                    for (final w in warnings)
                      Text(
                        w.text,
                        style: TextStyle(
                          color: w.level == WarningLevel.bad
                              ? Kt.danger
                              : Kt.slow,
                        ),
                      ),
                  ],
                ),
              ),
              Text(formatSpan(r.ms), style: Kt.time(22)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _change(BuildContext context, StintRow r) async {
    final i = r.index;
    final what = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: Text(
                'Stint ${i + 1}, ${driverName(plan, r.driver)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.sports_motorsports_outlined),
              title: Text(r.done ? 'Somebody else drove' : 'Change driver'),
              onTap: () => Navigator.pop(context, 'driver'),
            ),
            if (!r.last && !r.done)
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: const Text('Change length'),
                onTap: () => Navigator.pop(context, 'length'),
              ),
            if (plan.canRemove(i, pitNow()))
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remove'),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (what == null || !context.mounted) return;
    switch (what) {
      case 'driver':
        final id = await chooseDriver(
          context,
          room,
          title: 'Who drives stint ${i + 1}?',
          current: r.driver,
        );
        if (id != null) change((p) => p.setDriver(i, id));
      case 'length':
        final ms = await askSpan(
          context,
          title: 'Length of stint ${i + 1}',
          ms: r.plannedMs,
          least: 1000,
        );
        if (ms != null) change((p) => p.setLength(i, ms));
      case 'remove':
        final now = pitNow();
        change((p) => p.removeStint(i, now));
    }
  }

  Widget _verdict() {
    final look = view.warnings.where((w) => w.isNotEmpty).length;
    final lines = [
      if (look > 0)
        look == 1
            ? '1 stint needs a look. It is coloured above.'
            : '$look stints need a look. They are coloured above.',
      ...view.problems,
    ];
    final ok = lines.isEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              ok ? Icons.check_circle_outline : Icons.warning_amber_rounded,
              color: ok ? Kt.good : Kt.losing,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                ok ? 'The plan fits all the rules.' : lines.join('\n'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _totals() {
    final all = view.totals, average = view.averageDriveMs;
    final most = [
      1,
      rules.maxDriveMs,
      for (final t in all.values) t.ms,
    ].reduce(max);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final d in plan.drivers)
              DriverBar(
                name: d.name,
                color: driverColor(plan, d.id),
                share: all[d.id]!.ms / most,
                mark: average / most,
                text:
                    '${formatSpan(all[d.id]!.ms)}, '
                    '${count(all[d.id]!.stints, 'stint', 'stints')}',
              ),
            const SizedBox(height: 6),
            Text(
              'The white line is the average, ${formatSpan(average)}.',
              style: Kt.label,
            ),
          ],
        ),
      ),
    );
  }
}
