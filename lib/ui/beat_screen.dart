import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../competition/team_event.dart';
import '../core/lap_timer.dart';
import 'event_parts.dart';
import 'pages.dart';
import 'theme.dart';

/// Chooses the lap that the whole team compares with.
class BeatScreen extends StatefulWidget {
  const BeatScreen(this.app, this.id, {super.key});

  final AppController app;

  /// Of the event.
  final String id;

  @override
  State<BeatScreen> createState() => _BeatScreenState();
}

class _BeatScreenState extends State<BeatScreen> {
  late String? _chosen = _event?.beatId;
  bool _busy = false;

  AppController get app => widget.app;
  TeamEvent? get _event => app.sync!.events[widget.id];

  Future<void> _use(TeamEvent e, String? person) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await app.sync!.setBeat(e, person);
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) return say(messenger, problem);
    Navigator.pop(context);
  }

  Future<void> _ask(TeamEvent e, TeamMember m) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await app.sync!.askForLap(e, m);
    if (mounted) setState(() => _busy = false);
    say(messenger, problem ?? '${m.name} sees that in the event.');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.sync!.events,
    builder: (context, _) {
      final e = _event;
      final laps = e?.ranking ?? const <TeamMember>[];
      // They may have stopped sharing it.
      final chosen = laps.where((m) => m.id == _chosen).firstOrNull;
      return ListPage(
        app: app,
        title: 'Lap to beat',
        bottom: e == null || laps.isEmpty
            ? null
            : FilledButton(
                onPressed: _busy ? null : () => _use(e, chosen?.id),
                child: Text(
                  chosen == null
                      ? 'Always use the fastest lap'
                      : chosen.me
                      ? 'Use your lap'
                      : 'Use the lap of ${chosen.name}',
                ),
              ),
        body: (context, padding) => ListView(
          padding: padding,
          children: [
            if (e != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: Text(
                  'Best laps at ${formatPlace(e.track, e.kart)}, from everyone '
                  'who shares them.',
                  style: Kt.label,
                ),
              ),
              if (laps.isNotEmpty)
                _option(
                  null,
                  chosen == null,
                  const Text('Always the fastest'),
                  'Changes when someone beats it',
                  laps.first.lap!.us,
                ),
              for (final m in laps)
                _option(
                  m,
                  chosen?.id == m.id,
                  Text(nameOf(m)),
                  [
                    formatDay(m.lap!.at),
                    if (m.lap!.simulated) 'simulated',
                  ].join(', '),
                  m.lap!.us,
                ),
              for (final m in e.members)
                if (m.lap == null) _without(e, m),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Text(
                  'Drivers can also choose their own best lap on their phone.',
                  style: Kt.label,
                ),
              ),
            ],
          ],
        ),
      );
    },
  );

  Widget _option(
    TeamMember? member,
    bool chosen,
    Widget title,
    String subtitle,
    int us,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Card(
      clipBehavior: Clip.antiAlias,
      shape: chosen
          ? const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(22)),
              side: BorderSide(color: Kt.slow, width: 1.5),
            )
          : null,
      child: ListTile(
        selected: chosen,
        selectedColor: Kt.text,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              chosen ? Icons.check_circle : Icons.circle_outlined,
              color: chosen ? Kt.slow : Kt.muted,
            ),
            const SizedBox(width: 12),
            if (member != null)
              Avatar(
                member.name,
                id: member.id,
                photo: app.sync?.picture(member.id, member.photo),
              )
            else
              const SizedBox(width: 40, child: Icon(Icons.bolt_rounded)),
          ],
        ),
        title: title,
        subtitle: Text(subtitle),
        trailing: Text(
          formatLap(us),
          style: Kt.time(28, color: chosen ? Kt.best : Kt.text),
        ),
        onTap: () => setState(() => _chosen = member?.id),
      ),
    ),
  );

  Widget _without(TeamEvent e, TeamMember m) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Card(
      child: ListTile(
        leading: Avatar(
          m.name,
          id: m.id,
          photo: app.sync?.picture(m.id, m.photo),
        ),
        title: Text(nameOf(m)),
        subtitle: Text(
          m.shares ? 'Has no lap here yet' : 'Has not shared a lap here',
        ),
        trailing: m.me || m.shares
            ? null
            : OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(64, 44),
                ),
                onPressed: _busy ? null : () => _ask(e, m),
                child: const Text('Ask'),
              ),
      ),
    ),
  );
}
