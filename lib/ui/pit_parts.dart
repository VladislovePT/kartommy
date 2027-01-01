import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../competition/pit_plan.dart';
import '../competition/plan_room.dart';
import 'theme.dart';

const _colors = [
  Color(0xFFE2453D),
  Color(0xFF3D86F0),
  Color(0xFFE89A00),
  Color(0xFF27AE67),
  Color(0xFF9B5DE0),
  Color(0xFF14AEC2),
  Color(0xFFE0669C),
  Color(0xFF93A61A),
];

/// The colour of a driver in the strips and bars, by the place in the team.
Color driverColor(PitPlan plan, String id) {
  final i = plan.indexOf(id);
  if (i < 0) return Kt.muted;
  return i < _colors.length
      ? _colors[i]
      : HSLColor.fromAHSL(1, i * 137.5 % 360, 0.6, 0.55).toColor();
}

String driverName(PitPlan plan, String id) => plan.driver(id)?.name ?? '?';

/// "12:04", or with seconds.
String formatWall(DateTime at, {bool seconds = false}) {
  final d = at.toLocal();
  return [
    d.hour,
    d.minute,
    if (seconds) d.second,
  ].map((n) => '$n'.padLeft(2, '0')).join(':');
}

/// "7 h", "2 h 30 min" or "45 min".
String formatHours(int ms) {
  final all = (ms / PitRules.minute).round(), h = all ~/ 60, m = all % 60;
  return [if (h > 0) '$h h', if (m > 0 || h == 0) '$m min'].join(' ');
}

/// The picture of a driver, or the first letter, on the driver's colour.
class DriverFace extends StatelessWidget {
  const DriverFace(this.plan, this.id, {super.key, this.photo, this.size = 36});

  final PitPlan plan;
  final String id;
  final File? photo;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: driverColor(plan, id),
      ),
      child: ClipOval(
        child: switch (photo) {
          final file? => Picture(file, width: size),
          null => Center(
            child: Text(
              driverName(plan, id).characters.firstOrNull?.toUpperCase() ?? '?',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.42,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        },
      ),
    ),
  );
}

/// A picture from this phone, no larger in memory than it shows.
class Picture extends StatelessWidget {
  const Picture(this.file, {super.key, required this.width});

  final File file;
  final double width;

  @override
  Widget build(BuildContext context) => Image.file(
    file,
    // Never the face of the driver before, while this one loads.
    key: ValueKey(file.path),
    fit: BoxFit.cover,
    alignment: const Alignment(0, -0.5),
    width: double.infinity,
    height: double.infinity,
    cacheWidth: (width * MediaQuery.devicePixelRatioOf(context) * 1.4).round(),
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

/// The whole race from left to right: every stint in the colour of its driver,
/// and the stops between them.
class PitStrip extends StatelessWidget {
  const PitStrip(this.view, {super.key, required this.real, this.height = 46});

  final PitView view;

  /// What happens, with what is still to come fainter. Otherwise the plan.
  final bool real;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: real ? 'The race so far and to come' : 'The planned stints',
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _StripPainter(view, real)),
    ),
  );
}

class _StripPainter extends CustomPainter {
  _StripPainter(this.view, this.real);

  final PitView view;
  final bool real;

  @override
  void paint(Canvas canvas, Size size) {
    final race = view.plan.rules.raceMs;
    double x(int ms) => ms / race * size.width;
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
    );
    canvas.drawRect(Offset.zero & size, Paint()..color = Kt.line);
    for (final p in view.strip(real: real)) {
      final box = Rect.fromLTRB(x(p.from), 0, x(p.to), size.height);
      final driver = p.driver;
      if (driver == null) {
        // A stop is only a few pixels wide.
        canvas.drawRect(
          box,
          Paint()..color = p.coming ? const Color(0x59FFFFFF) : Colors.white70,
        );
        continue;
      }
      final color = driverColor(view.plan, driver);
      canvas.drawRect(
        box,
        Paint()..color = p.coming ? color.withValues(alpha: 0.38) : color,
      );
      _write(canvas, box, driverName(view.plan, driver), p.coming);
    }
    canvas.restore();
    if (view.started) {
      final now = x(view.now).clamp(1.5, size.width - 1.5);
      canvas.drawRect(
        Rect.fromLTRB(now - 3, -4, now + 3, size.height + 4),
        Paint()..color = Colors.black,
      );
      canvas.drawRect(
        Rect.fromLTRB(now - 1.5, -4, now + 1.5, size.height + 4),
        Paint()..color = Kt.slow,
      );
    }
  }

  static void _write(Canvas canvas, Rect box, String name, bool coming) {
    if (box.width < 16) return;
    TextPainter text(String s) => TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: 'Barlow Semi Condensed',
          fontWeight: FontWeight.w700,
          fontSize: 13,
          color: coming ? Colors.white70 : Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    var painter = text(name);
    if (painter.width > box.width - 6) {
      painter.dispose();
      painter = text(name.characters.firstOrNull ?? '');
    }
    painter.paint(
      canvas,
      Offset(box.left + 4, box.bottom - painter.height - 3),
    );
    painter.dispose();
  }

  @override
  bool shouldRepaint(_StripPainter old) => true;
}

/// Clock times below a strip.
class StripTimes extends StatelessWidget {
  const StripTimes(this.view, this.planned, {super.key});

  final PitView view;

  /// When the race should start.
  final DateTime planned;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, room) {
        final race = view.plan.rules.raceMs;
        final scale = MediaQuery.textScalerOf(context).scale(13);
        final most = max(2, room.maxWidth ~/ (scale * 4.4));
        const steps = [5, 10, 15, 30, 60, 120, 180, 240, 360, 720, 1440];
        final step =
            steps.firstWhere(
              (m) => race / (m * PitRules.minute) <= most - 1,
              orElse: () => 1440,
            ) *
            PitRules.minute;
        final marks = [
          for (var ms = 0; ms < race - step * 0.7; ms += step) ms,
          race,
        ];
        return SizedBox(
          height: scale * 1.6,
          child: Stack(
            children: [
              for (final ms in marks)
                Align(
                  alignment: Alignment(ms / race * 2 - 1, 0),
                  child: Text(
                    formatWall(view.clockAt(ms, planned)),
                    style: Kt.label.copyWith(
                      fontSize: 13,
                      fontFeatures: Kt.digits,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// A name, a bar, and what the bar shows in words.
class DriverBar extends StatelessWidget {
  const DriverBar({
    super.key,
    required this.name,
    required this.color,
    required this.share,
    required this.text,
    this.mark,
    this.strong = false,
    this.alert = false,
  });

  final String name, text;
  final Color color;

  /// From 0 to 1.
  final double share;

  /// Where a line crosses the bar.
  final double? mark;
  final bool strong, alert;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(text, style: Kt.time(17, color: alert ? Kt.danger : Kt.text)),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 10,
          width: double.infinity,
          child: CustomPaint(painter: _BarPainter(share, color, mark)),
        ),
      ],
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.share, this.color, this.mark);

  final double share;
  final Color color;
  final double? mark;

  @override
  void paint(Canvas canvas, Size size) {
    void bar(double width, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, width, size.height),
        const Radius.circular(5),
      ),
      Paint()..color = color,
    );
    bar(size.width, Kt.line);
    if (share > 0) bar(max(6, size.width * min(1, share)), color);
    if (mark case final mark?) {
      canvas.drawRect(
        Rect.fromLTWH(size.width * mark.clamp(0, 1) - 1, -3, 2, 16),
        Paint()..color = Kt.text,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.share != share || old.color != color || old.mark != mark;
}

/// Asks for one line of text. [check] says what is wrong with it.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String value = '',
  String? help,
  int? maxLength,
  bool number = false,
  bool mayBeEmpty = false,
  String? Function(String text)? check,
}) => showDialog<String>(
  context: context,
  builder: (_) => _AskText(
    title: title,
    value: value,
    help: help,
    maxLength: maxLength,
    number: number,
    mayBeEmpty: mayBeEmpty,
    check: check,
  ),
);

class _AskText extends StatefulWidget {
  const _AskText({
    required this.title,
    required this.value,
    required this.help,
    required this.maxLength,
    required this.number,
    required this.mayBeEmpty,
    required this.check,
  });

  final String title, value;
  final String? help;
  final int? maxLength;
  final bool number, mayBeEmpty;
  final String? Function(String text)? check;

  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _text = TextEditingController(text: widget.value)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.value.length,
    );
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final text = _text.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final problem = text.isEmpty && !widget.mayBeEmpty
        ? 'Type something first.'
        : widget.check?.call(text);
    if (problem != null) return setState(() => _problem = problem);
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _text,
      autofocus: true,
      maxLength: widget.maxLength,
      // The keyboard for dates also has a colon.
      keyboardType: widget.number ? TextInputType.datetime : null,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        helperText: widget.help,
        helperMaxLines: 4,
        errorText: _problem,
        errorMaxLines: 4,
        counterText: '',
      ),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: const Text('OK')),
    ],
  );
}

/// Asks for a length of time.
Future<int?> askSpan(
  BuildContext context, {
  required String title,
  required int ms,
  String help = 'Minutes, such as 28 or 28:30.',
  int least = 0,
  int most = PitRules.longestRace,
}) async {
  final text = await askText(
    context,
    title: title,
    value: ms % PitRules.minute == 0 ? formatMinutes(ms) : formatSpan(ms),
    help: help,
    number: true,
    check: (text) => switch (parseSpan(text)) {
      null => 'Type minutes, such as 28 or 28:30.',
      final v when v < least => 'At least ${formatMinutes(least)} minutes.',
      final v when v > most => 'At most ${formatMinutes(most)} minutes.',
      _ => null,
    },
  );
  return text == null ? null : parseSpan(text);
}

Future<int?> askNumber(
  BuildContext context, {
  required String title,
  required int value,
  String? help,
  required int most,
}) async {
  final text = await askText(
    context,
    title: title,
    value: '$value',
    help: help,
    number: true,
    check: (text) => switch (int.tryParse(text)) {
      final v? when v >= 0 && v <= most => null,
      _ => 'Type a number from 0 to $most.',
    },
  );
  return text == null ? null : int.parse(text);
}

/// Reads "14:05" or "14:05:30" as the moment closest to [near].
int? parseWall(String text, int near) {
  final m = RegExp(r'^(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?$')
      .firstMatch(text.trim());
  if (m == null) return null;
  final [h, min, s] = [
    for (final g in [1, 2, 3]) int.parse(m[g] ?? '0'),
  ];
  if (h > 23 || min > 59 || s > 59) return null;
  final day = DateTime.fromMillisecondsSinceEpoch(near);
  final all = [
    for (final d in [-1, 0, 1])
      DateTime(
        day.year,
        day.month,
        day.day + d,
        h,
        min,
        s,
      ).millisecondsSinceEpoch,
  ];
  return all.reduce((a, b) => (a - near).abs() <= (b - near).abs() ? a : b);
}

/// Asks for a time of the clock, closest to [near]. Null when it stays the same,
/// unless that was only a [guess].
Future<int?> askWall(
  BuildContext context, {
  required String title,
  required int near,
  bool guess = false,
  LogProblem? Function(int wall)? check,
}) async {
  final old = formatWall(
    DateTime.fromMillisecondsSinceEpoch(near),
    seconds: true,
  );
  final text = await askText(
    context,
    title: title,
    value: old,
    help: 'Time of day, such as 14:05 or 14:05:30.',
    number: true,
    check: (text) {
      final wall = parseWall(text, near);
      if (wall == null) return 'Type a time, such as 14:05 or 14:05:30.';
      return text == old && !guess ? null : check?.call(wall)?.text;
    },
  );
  return text == null || text == old && !guess ? null : parseWall(text, near);
}

/// Lets the user pick a driver of the plan.
Future<String?> chooseDriver(
  BuildContext context,
  PlanRoom room, {
  required String title,
  required String current,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        for (final d in room.plan.drivers)
          ListTile(
            leading: DriverFace(room.plan, d.id, photo: room.photo(d.id)),
            title: Text(d.name),
            trailing: d.id == current
                ? const Icon(Icons.check_rounded, color: Kt.slow)
                : null,
            onTap: () => Navigator.pop(context, d.id),
          ),
      ],
    ),
  ),
);

/// Reads "7", "7.5" or "2:30" as hours and minutes.
int? parseHours(String text) {
  final span = parseSpan(text);
  return span == null || text.split(':').length > 2 ? null : span * 60;
}

/// Asks for hours and minutes.
Future<int?> askHours(
  BuildContext context, {
  required String title,
  required int ms,
}) async {
  final minutes = (ms / PitRules.minute).round();
  final text = await askText(
    context,
    title: title,
    value: '${minutes ~/ 60}:${'${minutes % 60}'.padLeft(2, '0')}',
    help: 'Hours and minutes, such as 7:00 or 2:30.',
    number: true,
    check: (text) => switch (parseHours(text)) {
      final v? when v >= PitRules.minute && v <= PitRules.longestRace => null,
      _ => 'Type hours and minutes, such as 7:00. At most 48:00.',
    },
  );
  return text == null ? null : parseHours(text);
}

/// What goes by itself in an endurance race.
class AutomationCard extends StatelessWidget {
  const AutomationCard(
    this.auto, {
    super.key,
    required this.zone,
    required this.onChanged,
  });

  final Automation auto;

  /// Whether the pit zone of the track is known.
  final bool zone;
  final ValueChanged<Automation>? onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tile(
      String title,
      String text,
      bool value,
      Automation Function(bool on) change,
    ) => SwitchListTile(
      title: Text(title),
      subtitle: Text(text),
      value: value,
      onChanged: onChanged == null ? null : (on) => onChanged!(change(on)),
    );
    const line = Divider(height: 1, indent: 16, endIndent: 16);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          tile(
            'Race start',
            'Say when the race comes next. Then the clock starts when the kart '
                'leaves the grid.',
            auto.start,
            (on) => auto.copyWith(start: on),
          ),
          line,
          tile(
            'Pit stops',
            'Logged when the kart drives into the pit zone and out of it.',
            auto.stops,
            (on) => auto.copyWith(stops: on),
          ),
          line,
          tile(
            'Driver changes',
            'The next driver of the plan gets in, without a question. The laps '
                'are for whoever drives.',
            auto.swaps,
            (on) => auto.copyWith(swaps: on),
          ),
          if (!zone && (auto.start || auto.stops))
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                'This track has no pit zone yet, so the start and the stops stay '
                'by hand. Draw it under Tracks, on the phone in the kart.',
                style: TextStyle(color: Kt.losing),
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: Text(
              'The phone in the kart does it, once you press Start driving in '
              'this event. The buttons keep working.',
              style: Kt.label,
            ),
          ),
        ],
      ),
    );
  }
}

/// Switches on that this phone notices pit stops by itself.
class PitDetectTile extends StatelessWidget {
  const PitDetectTile(this.app, {super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: SwitchListTile(
      title: const Text('Detect pit stops'),
      subtitle: const Text(
        'For the phone in the kart, from the next session on. The track needs '
        'a pit zone. Batalha has one, for others draw it under Tracks. An '
        'endurance event has its own switches for this.',
      ),
      value: app.detectPits,
      onChanged: app.setDetectPits,
    ),
  );
}
