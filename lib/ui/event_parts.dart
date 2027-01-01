import 'package:material_ui/material_ui.dart';

import '../competition/pit_plan.dart' show formatSpan;
import '../competition/team_event.dart';
import '../core/venues.dart';
import 'theme.dart';
import '../core/track.dart';

const _days = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "23 January", with the year when it is another one.
String formatDay(DateTime utc) {
  final d = utc.toLocal();
  final year = d.year == DateTime.now().year ? '' : ' ${d.year}';
  return '${d.day} ${_months[d.month - 1]}$year';
}

/// "Saturday 23 January, 21:00", or [short] with "Sat".
String formatStart(DateTime utc, {bool short = false}) {
  final d = utc.toLocal();
  final day = _days[d.weekday - 1];
  return '${short ? day.substring(0, 3) : day} ${formatDay(d)}, '
      '${formatClock(d)}';
}

String formatClock(DateTime utc) {
  final d = utc.toLocal();
  return [d.hour, d.minute].map((n) => '$n'.padLeft(2, '0')).join(':');
}

/// Track and kart in one line.
String formatPlace(Track track, String? kart) => [track.name, ?kart].join(', ');

/// The first letter of a name on a colour that stays the same for that person.
class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, required this.id, this.size = 40});

  final String name, id;
  final double size;

  static const _colors = [
    Color(0xFF3B6CB7),
    Color(0xFF7E57C2),
    Color(0xFF2A8276),
    Color(0xFFA85A2A),
    Color(0xFFAD3F6B),
    Color(0xFF5B7A2E),
  ];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _colors[id.codeUnits.fold(0, (a, b) => a + b) % _colors.length],
      ),
      child: Text(
        name.characters.firstOrNull?.toUpperCase() ?? '?',
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// What a member is called on this phone.
String nameOf(TeamMember m) => m.me ? 'You' : m.name;

/// A heading between cards.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// Whether two tracks have the same shape on the map.
bool samePlace(Track a, Track b) =>
    a.id == b.id || venueOf(a) != null && venueOf(a) == venueOf(b);

/// Above the button at the bottom of the pages about events.
void say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(
    SnackBar(
      content: Text(text),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 88),
    ),
  );

/// What comes before the race: the times, and how long until the next one.
class Before extends StatelessWidget {
  const Before(this.event, this.now, {super.key});

  final TeamEvent event;
  final DateTime now;

  /// What goes on, and what comes next after how long.
  static (String, String, Duration)? _phase(TeamEvent e, DateTime now) {
    final race = ('Race starts in', e.at.difference(now));
    if (e.qualifyingTimes case (final start, final end)) {
      if (now.isBefore(start)) {
        return ('', 'Qualifying starts in', start.difference(now));
      }
      if (now.isBefore(end)) {
        return ('Qualifying', 'left', end.difference(now));
      }
    }
    return race.$2.isNegative ? null : ('', race.$1, race.$2);
  }

  static String _long(Duration d) => d.inDays > 0
      ? '${d.inDays} ${d.inDays == 1 ? 'day' : 'days'}'
      : formatSpan(d.inMilliseconds);

  @override
  Widget build(BuildContext context) {
    final times = event.qualifyingTimes, phase = _phase(event, now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (phase case (final running, final text, final left)) ...[
          Text(
            running.isEmpty
                ? '$text ${_long(left)}'
                : '$running, ${_long(left)} $text',
            style: Theme.of(context).textTheme.titleLarge!.copyWith(
              color: running.isEmpty ? null : Kt.good,
              fontFeatures: Kt.digits,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Text(
          [
            if (times case (final start, final end))
              'Qualifying ${formatClock(start)} to ${formatClock(end)}',
            'race at ${formatClock(event.at)}',
          ].join(', '),
          style: Kt.label,
        ),
      ],
    );
  }
}
