import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../competition/pit_plan.dart';
import '../competition/plan_room.dart';
import '../competition/team_event.dart';
import '../core/lap_timer.dart';
import '../core/track.dart';
import 'event_parts.dart';
import 'event_screen.dart';
import 'glass.dart';
import 'kart_picker.dart';
import 'pages.dart';
import 'pit_parts.dart';
import 'theme.dart';

/// Makes an event, or changes one.
class EventEditScreen extends StatefulWidget {
  const EventEditScreen(this.app, {super.key, this.event});

  final AppController app;
  final TeamEvent? event;

  @override
  State<EventEditScreen> createState() => _EventEditScreenState();
}

class _EventEditScreenState extends State<EventEditScreen> {
  AppController get app => widget.app;

  late final _name = TextEditingController(text: widget.event?.name);
  late Track? _track = widget.event?.track ?? app.selectedTrack;
  late String? _kart = widget.event == null
      ? app.selectedKart
      : widget.event!.kart;
  late EventKind _kind = widget.event?.kind ?? EventKind.race;
  late DateTime _at = widget.event?.at ?? _nextSaturday();
  late Qualifying? _qualifying = widget.event?.qualifying;
  bool _share = true, _busy = false;

  /// For the pit plan of a new endurance race.
  int _raceMs = const PitRules().raceMs;
  late Automation _auto = Automation(stops: app.detectPits);

  /// The same one for every try, so that a second try after a lost answer does
  /// not make a second event.
  late final _id = widget.event?.id ?? _newId();

  static String _newId() {
    final random = Random.secure();
    return [
      '${DateTime.now().millisecondsSinceEpoch}-',
      for (var i = 0; i < 8; i++) random.nextInt(16).toRadixString(16),
    ].join();
  }

  static DateTime _nextSaturday() {
    final now = DateTime.now();
    final days = (DateTime.saturday - now.weekday) % 7;
    return DateTime(now.year, now.month, now.day + (days == 0 ? 7 : days), 10);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _chooseTrack() async {
    final tracks = [
      ...app.tracks,
      if (_track case final t? when !app.tracks.any((o) => o.id == t.id)) t,
    ];
    final chosen = await showModalBottomSheet<Track>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Which track?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final t in tracks)
              ListTile(
                leading: Icon(
                  t.id == _track?.id
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                  color: Kt.slow,
                ),
                title: Text(t.name),
                onTap: () => Navigator.pop(context, t),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      if (_track == null || !samePlace(chosen, _track!)) _kart = null;
      _track = chosen;
    });
  }

  Future<void> _chooseKart() async {
    final chosen = await chooseKart(
      context,
      app,
      track: _track,
      current: _kart,
    );
    if (chosen != null && mounted) setState(() => _kart = chosen.name);
  }

  Future<void> _chooseTime() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: _at.isBefore(now) ? _at : now,
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(
      () =>
          _at = DateTime(day.year, day.month, day.day, time.hour, time.minute),
    );
  }

  Future<void> _chooseLength() async {
    final ms = await askHours(context, title: 'Race length', ms: _raceMs);
    if (ms != null && mounted) setState(() => _raceMs = ms);
  }

  Future<void> _chooseQualifying() async {
    final ms = await askSpan(
      context,
      title: 'Qualifying length',
      ms: _qualifying!.ms,
      help: 'Minutes, such as 15.',
      least: Qualifying.shortest,
      most: Qualifying.longest,
    );
    if (ms == null || !mounted) return;
    setState(
      () => _qualifying = Qualifying(ms: ms, breakMs: _qualifying!.breakMs),
    );
  }

  Future<void> _chooseBreak() async {
    final ms = await askSpan(
      context,
      title: 'Break before the race',
      ms: _qualifying!.breakMs,
      help: 'Minutes from the end of the qualifying to the start of the race.',
      most: Qualifying.longest,
    );
    if (ms == null || !mounted) return;
    setState(() => _qualifying = Qualifying(ms: _qualifying!.ms, breakMs: ms));
  }

  /// The times that follow from the lengths.
  String get _qualifyingText {
    final q = _qualifying;
    if (q == null) return 'The laps that decide the grid.';
    final end = _at.subtract(Duration(milliseconds: q.breakMs));
    final start = end.subtract(Duration(milliseconds: q.ms));
    return '${formatClock(start)} to ${formatClock(end)}, race at '
        '${formatClock(_at)}';
  }

  Future<void> _save() async {
    final sync = app.sync!, messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    var problem = await sync.saveEvent(
      _id,
      name: _name.text,
      kind: _kind,
      track: _track!,
      kart: _kart,
      at: _at,
      qualifying: _qualifying,
    );
    final event = sync.events[_id];
    if (problem == null &&
        widget.event == null &&
        event != null &&
        event.kind == EventKind.endurance) {
      // The page of the event sends it.
      final plan = PitPlan.fresh(PlanRoom.crew(event));
      await sync.events.putPlan(
        _id,
        event.pit,
        draft: plan
            .withRules(
              plan.rules.copyWith(
                raceMs: _raceMs,
                // Two an hour, as in the plan that everyone begins with.
                stops: (_raceMs * 2 / PitRules.hour).round(),
              ),
              0,
            )
            .copyWith(auto: _auto),
      );
    }
    if (problem == null && widget.event == null && _share && event != null) {
      problem = await sync.setSharesLap(event, true);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) return say(messenger, problem);
    if (event != null && event.kind != _kind) {
      say(
        messenger,
        'Saved as a ${event.kind.label.toLowerCase()}. Your server needs an '
        'update for ${_kind.label.toLowerCase()} events.',
      );
    } else if (event != null && event.qualifying != _qualifying) {
      say(
        messenger,
        'Saved without the qualifying. Your server needs an update for that.',
      );
    }
    if (widget.event != null) return Navigator.pop(context);
    await Navigator.pushReplacement<void, void>(
      context,
      MaterialPageRoute(builder: (_) => EventScreen(app, _id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = _track;
    final best = track == null ? null : app.bestFor(track, _kart);
    final old = widget.event;
    final moved =
        old != null && (old.track.id != track?.id || old.kart != _kart);
    return ListPage(
      app: app,
      title: old == null ? 'New event' : 'Change event',
      bottom: ListenableBuilder(
        listenable: _name,
        builder: (context, _) => FilledButton(
          onPressed: _busy || track == null || _name.text.trim().isEmpty
              ? null
              : _save,
          child: Text(old == null ? 'Create event' : 'Save'),
        ),
      ),
      body: (context, padding) => ListView(
        padding: padding,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: TextField(
                controller: _name,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'For example Leiria night race',
                  counterText: '',
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                children: [
                  SizedBox(
                    height: 52,
                    child: Tabs(
                      {for (final k in EventKind.values) k: k.label},
                      _kind,
                      (k) => setState(() => _kind = k),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: Text(_kind.explanation, style: Kt.label),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _choice(
                  Icons.flag_outlined,
                  'Track',
                  track?.name ?? 'Choose a track',
                  _chooseTrack,
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                _choice(
                  Icons.sports_motorsports_outlined,
                  'Kart',
                  _kart ?? 'Not set',
                  track == null ? null : _chooseKart,
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                _choice(
                  Icons.calendar_today_outlined,
                  'Race starts',
                  formatStart(_at),
                  _chooseTime,
                ),
                if (old == null && _kind == EventKind.endurance) ...[
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  _choice(
                    Icons.hourglass_empty_rounded,
                    'Race length',
                    formatHours(_raceMs),
                    _chooseLength,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.timer_outlined),
                  title: const Text('Qualifying'),
                  subtitle: Text(_qualifyingText),
                  value: _qualifying != null,
                  onChanged: (on) => setState(
                    () => _qualifying = on ? const Qualifying() : null,
                  ),
                ),
                if (_qualifying case final q?) ...[
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  _choice(
                    Icons.hourglass_empty_rounded,
                    'Length',
                    '${formatMinutes(q.ms)} min',
                    _chooseQualifying,
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  _choice(
                    Icons.pause_rounded,
                    'Break before the race',
                    '${formatMinutes(q.breakMs)} min',
                    _chooseBreak,
                  ),
                ],
              ],
            ),
          ),
          if (old == null && _kind == EventKind.endurance) ...[
            const SectionTitle('Automatic'),
            AutomationCard(
              _auto,
              zone: track == null || app.pitZone(track) != null,
              onChanged: (auto) => setState(() => _auto = auto),
            ),
          ],
          const SizedBox(height: 12),
          if (old == null)
            ShareSwitch(
              value: _share,
              bestUs: best,
              onChanged: (on) => setState(() => _share = on),
            )
          else if (moved)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Best laps of the team are for one track and kart. After this '
                'change every phone sends its best lap there.',
                style: Kt.label,
              ),
            ),
          const SizedBox(height: 12),
          const Card(
            child: ListTile(
              leading: Icon(Icons.visibility_outlined),
              title: Text('Only the team can watch'),
              subtitle: Text(
                'Others on your server see nothing of this event.',
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _choice(
    IconData icon,
    String label,
    String value,
    VoidCallback? onTap,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(label, style: Kt.label),
    subtitle: Text(
      value,
      style: const TextStyle(
        color: Kt.text,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    ),
    trailing: const Icon(Icons.expand_more),
    enabled: onTap != null,
    onTap: onTap,
  );
}

/// Lets the team have the user's best lap.
class ShareSwitch extends StatelessWidget {
  const ShareSwitch({
    super.key,
    required this.value,
    required this.bestUs,
    required this.onChanged,
  });

  final bool value;

  /// The user's best lap with this track and kart.
  final int? bestUs;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: SwitchListTile(
      value: value,
      onChanged: onChanged,
      secondary: const Icon(Icons.timer_outlined),
      title: const Text('Share my best lap here'),
      subtitle: Text(
        bestUs == null
            ? 'You have none here with this kart yet. The team gets it once '
                  'you have driven.'
            : 'Lets the team drive and compare against your '
                  '${formatLap(bestUs)}.',
      ),
    ),
  );
}
