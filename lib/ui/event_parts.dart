import 'package:material_ui/material_ui.dart';

import '../competition/pit_plan.dart' show formatMinutes, formatSpan;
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
  const Avatar(
    this.name, {
    super.key,
    required this.id,
    this.size = 40,
    this.photo,
  });

  final String name, id;
  final double size;

  /// Instead of the letter.
  final ImageProvider? photo;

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
      child: switch (photo) {
        final photo? => ClipOval(
          child: Image(
            image: ResizeImage(
              photo,
              width: (size * MediaQuery.devicePixelRatioOf(context)).round(),
            ),
            key: ValueKey(photo),
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _letter,
          ),
        ),
        null => _letter,
      },
    ),
  );

  Widget get _letter => Text(
    name.characters.firstOrNull?.toUpperCase() ?? '?',
    textScaler: TextScaler.noScaling,
    style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w700),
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

/// What comes before the race. The times are only the plan, because races seldom
/// start on time, so nothing is counted once the event should have begun.
class Before extends StatelessWidget {
  const Before(this.event, this.now, {super.key, this.stage});

  final TeamEvent event;
  final DateTime now;

  /// What the team said that goes on.
  final String? stage;

  static String _long(Duration d) => d.inDays > 0
      ? '${d.inDays} ${d.inDays == 1 ? 'day' : 'days'}'
      : formatSpan(d.inMilliseconds);

  @override
  Widget build(BuildContext context) {
    final qualifying = event.qualifying;
    final left = event.at.difference(now);
    final title =
        stage ??
        (left.isNegative
            ? qualifying == null
                  ? null
                  : 'Before the race'
            : 'Race planned in ${_long(left)}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge!.copyWith(
              color: stage == null ? null : Kt.good,
              fontFeatures: Kt.digits,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Text(
          [
            'Planned: ',
            if (qualifying != null)
              '${formatMinutes(qualifying.ms)} min of qualifying, ',
            'race at ${formatClock(event.at)}',
          ].join(),
          style: Kt.label,
        ),
      ],
    );
  }
}
