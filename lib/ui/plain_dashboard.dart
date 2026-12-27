import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/live_style.dart';
import '../core/sample.dart';
import '../live_session.dart';
import 'arcade_road.dart';
import 'board_strip.dart';
import 'dashboard_art.dart';
import 'driver_picker.dart';
import 'segment_digits.dart';
import 'theme.dart';
import 'tommy_face.dart';

/// The state of the recording in a few words.
typedef LiveStatus = ({String text, LiveLevel level});

enum LiveLevel { good, waiting, problem }

/// The running lap without the last two digits, which change too fast to read.
String formatTenths(int? us) {
  final time = formatLap(us);
  return us == null ? time : time.substring(0, time.length - 2);
}

String formatLiveDelta(double? delta) {
  if (delta == null) return '–';
  final digits = delta.abs().toStringAsFixed(2);
  if (digits == '0.00') return digits;
  return '${delta < 0 ? '−' : '+'}$digits';
}

extension LiveStyleLabel on LiveStyle {
  String get title => switch (this) {
    LiveStyle.map => 'Track close up',
    LiveStyle.numbers => 'Big numbers',
    LiveStyle.lights => 'Dash lights',
    LiveStyle.white => 'White, for daytime',
    LiveStyle.colour => 'Full colour, for daytime',
    LiveStyle.dial => 'Two needles',
    LiveStyle.painted => 'Painted track',
    LiveStyle.arcade => 'Arcade road',
    LiveStyle.tower => 'Timing tower',
    LiveStyle.grip => 'Grip circle',
    LiveStyle.tommy => 'Tommy the cat',
    LiveStyle.lcd => 'Retro LCD, for daytime',
  };

  IconData get icon => switch (this) {
    LiveStyle.map => Icons.route,
    LiveStyle.numbers => Icons.pin_outlined,
    LiveStyle.lights => Icons.linear_scale,
    LiveStyle.white => Icons.wb_sunny_outlined,
    LiveStyle.colour => Icons.contrast,
    LiveStyle.dial => Icons.speed,
    LiveStyle.painted => Icons.format_paint_outlined,
    LiveStyle.arcade => Icons.sports_esports_outlined,
    LiveStyle.tower => Icons.format_list_numbered,
    LiveStyle.grip => Icons.track_changes,
    LiveStyle.tommy => Icons.pets,
    LiveStyle.lcd => Icons.calculate_outlined,
  };

  /// For the phone's own icons, where they show on the dashboard.
  SystemUiOverlayStyle get bars => switch (this) {
    LiveStyle.white ||
    LiveStyle.colour ||
    LiveStyle.lcd => SystemUiOverlayStyle.dark,
    _ => SystemUiOverlayStyle.light,
  };
}

/// Chooses the live dashboard.
class LiveStyleMenu extends StatelessWidget {
  const LiveStyleMenu(this.app, {super.key, required this.color});

  final AppController app;
  final Color color;

  @override
  Widget build(BuildContext context) => PopupMenuButton<Object>(
    tooltip: 'Dashboard',
    initialValue: app.liveStyle,
    onSelected: (choice) => switch (choice) {
      final LiveStyle style => app.setLiveStyle(style),
      'driver' => chooseDriver(context, app),
      _ => app.setLiveBoard(!app.liveBoard),
    },
    padding: EdgeInsets.zero,
    itemBuilder: (_) => [
      if (app.teamLapOf case final name?)
        PopupMenuItem(
          value: DeltaTarget.team,
          child: Text('Lap to beat: $name'),
        ),
      for (final style in app.dashboards.picked)
        PopupMenuItem(
          value: style,
          child: Row(
            children: [
              Icon(
                style.icon,
                color: style == app.liveStyle ? Kt.slow : Kt.muted,
              ),
              const SizedBox(width: 14),
              Flexible(child: Text(style.title)),
            ],
          ),
        ),
      if (AppController.boardVenue(app.live?.info.track) != null) ...[
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'leaderboard',
          child: Row(
            children: [
              Icon(
                app.liveBoard ? Icons.check_box : Icons.check_box_outline_blank,
                color: app.liveBoard ? Kt.slow : Kt.muted,
              ),
              const SizedBox(width: 14),
              const Flexible(child: Text('Leaderboard position')),
            ],
          ),
        ),
      ],
      if (app.canTransfer) ...[
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'driver',
          child: Row(
            children: [
              Icon(Icons.swap_horiz_rounded, color: Kt.muted),
              SizedBox(width: 14),
              Flexible(child: Text('Change driver')),
            ],
          ),
        ),
      ],
    ],
    child: SizedBox(
      width: 48,
      height: 44,
      child: Icon(Icons.dashboard_outlined, color: color),
    ),
  );
}

/// Turns live timing between portrait and landscape.
class TurnButton extends StatelessWidget {
  const TurnButton({super.key, required this.onPressed, required this.color});

  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: MediaQuery.orientationOf(context) == Orientation.landscape
        ? 'Turn to portrait'
        : 'Turn to landscape',
    onPressed: onPressed,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 48, height: 44),
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: Icon(Icons.screen_rotation, color: color),
  );
}

/// Chooses the lap that the delta compares with.
class TargetMenu extends StatelessWidget {
  const TargetMenu(this.app, {super.key, required this.child});

  final AppController app;
  final Widget child;

  static String label(AppController app) => switch (app.target) {
    DeltaTarget.session => 'vs session',
    DeltaTarget.team when app.teamLapOf != null => 'vs ${app.teamLapOf}',
    // While the team has no lap, it is as without an event.
    _ => 'vs best ever',
  };

  /// What the delta that is shown compares with.
  static String against(AppController app, LiveDelta delta) => delta.againstTeam
      ? app.teamLapOf ?? 'the team'
      : delta.againstEarlier
      ? 'best ever'
      : 'best';

  @override
  Widget build(BuildContext context) => PopupMenuButton<DeltaTarget>(
    initialValue: app.target,
    tooltip: 'Choose what the delta compares with',
    onSelected: app.setTarget,
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: DeltaTarget.session,
        child: Text('Best lap of this session'),
      ),
      PopupMenuItem(
        value: DeltaTarget.ever,
        child: Text(['Best lap ever here', ?app.live?.info.kart].join(', ')),
      ),
    ],
    child: child,
  );
}

class _Palette {
  const _Palette({
    required this.background,
    required this.text,
    required this.muted,
    required this.ahead,
    required this.behind,
    required this.best,
    required this.waiting,
    required this.empty,
    required this.button,
    required this.end,
    required this.endText,
    this.outline = Colors.transparent,
  });

  /// [empty] is the unlit part of a bar, and the lines between rows.
  final Color background, text, muted, ahead, behind, best, waiting, empty;
  final Color button, end, endText, outline;

  static const dark = _Palette(
    background: Colors.black,
    text: Kt.text,
    muted: Kt.muted,
    ahead: Kt.good,
    behind: Kt.danger,
    best: Kt.best,
    waiting: Kt.slow,
    empty: Color(0xFF1C222A),
    button: Color(0xFF1B2027),
    end: Color(0xFF1B2027),
    endText: Kt.slow,
  );

  static const _ink = Color(0xFF0B0E12);
  static const white = _Palette(
    background: Colors.white,
    text: _ink,
    muted: Color(0xFF3E4752),
    ahead: Color(0xFF00853E),
    behind: Color(0xFFC81E1E),
    best: Color(0xFF7A1FD6),
    waiting: Color(0xFF8A5A00),
    empty: Color(0xFFD5DBE2),
    button: Colors.white,
    end: _ink,
    endText: Colors.white,
    outline: _ink,
  );

  static const _segments = Color(0xFF161D12);
  static const lcd = _Palette(
    background: Color(0xFFB7C3A1),
    text: _segments,
    muted: Color(0xFF38422F),
    ahead: _segments,
    behind: _segments,
    best: _segments,
    waiting: _segments,
    empty: Color(0x1F161D12),
    button: Color(0xFFB7C3A1),
    end: _segments,
    endText: Color(0xFFD5DFC2),
    outline: _segments,
  );

  /// Black on one bright colour, which itself says ahead or behind.
  static _Palette on(Color background) => _Palette(
    background: background,
    text: Colors.black,
    muted: Colors.black,
    ahead: Colors.black,
    behind: Colors.black,
    best: Colors.black,
    waiting: Colors.black,
    empty: const Color(0x40000000),
    button: background,
    end: Colors.black,
    endText: Colors.white,
    outline: Colors.black,
  );
}

/// Live timing without satellite photos or glass, which keeps the drawing work
/// low.
class PlainDashboard extends StatelessWidget {
  const PlainDashboard({
    super.key,
    required this.app,
    required this.session,
    required this.style,
    required this.status,
    required this.delta,
    required this.ahead,
    required this.onEnd,
    required this.onTurn,
    this.still,
  });

  final AppController app;
  final LiveSession session;
  final LiveStyle style;
  final LiveStatus status;

  /// In seconds, as shown.
  final double? delta;

  /// Chooses the colour of the whole screen. Null while there is no delta.
  final bool? ahead;
  final VoidCallback onEnd, onTurn;

  /// For a picture that does not move, see [ArcadeRoad.still].
  final List<Sample>? still;

  LapTimer? get _timer => session.timer;

  _Palette get _look => switch (style) {
    LiveStyle.white => _Palette.white,
    LiveStyle.lcd => _Palette.lcd,
    LiveStyle.colour => _Palette.on(switch (ahead) {
      true => const Color(0xFF2EE56F),
      false => const Color(0xFFFF8A5C),
      null => const Color(0xFFFFE14D),
    }),
    _ => _Palette.dark,
  };

  Color get _deltaColour => delta == null || delta!.abs() < 0.005
      ? _look.text
      : delta! < 0
      ? _look.ahead
      : _look.behind;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _look.background,
      child: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: LayoutBuilder(
          builder: (context, room) {
            final upright = room.maxHeight > room.maxWidth;
            return switch (style) {
              LiveStyle.lights => upright ? _lightsUpright() : _lightsWide(),
              LiveStyle.white => upright ? _whiteUpright() : _whiteWide(),
              LiveStyle.lcd => upright ? _lcdUpright() : _lcdWide(),
              LiveStyle.numbers ||
              LiveStyle.colour ||
              LiveStyle.map => upright ? _numbersUpright() : _numbersWide(),
              _ => upright ? _artUpright() : _artWide(),
            };
          },
        ),
      ),
    );
  }

  Widget _numbersWide() => Column(
    children: [
      _header(),
      Expanded(
        child: Row(
          children: [
            Expanded(flex: 11, child: _main()),
            const SizedBox(width: 24),
            Expanded(
              flex: 5,
              child: Column(
                children: [
                  Expanded(child: _lap()),
                  const SizedBox(height: 8),
                  Expanded(child: _predicted()),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      _footer(),
    ],
  );

  Widget _numbersUpright() => Column(
    children: [
      _header(),
      const SizedBox(height: 10),
      Expanded(flex: 5, child: _main()),
      const SizedBox(height: 14),
      Expanded(flex: 5, child: _lap()),
      const SizedBox(height: 14),
      Expanded(flex: 4, child: _predicted()),
      const SizedBox(height: 14),
      Expanded(flex: 3, child: _pair(_best(), _last())),
      const SizedBox(height: 14),
      _buttons(),
    ],
  );

  Widget _lightsWide() => Column(
    children: [
      Expanded(flex: 2, child: _lightBar(10)),
      _header(),
      Expanded(
        flex: 5,
        child: Row(
          children: [
            Expanded(flex: 5, child: _main()),
            const SizedBox(width: 20),
            Expanded(flex: 4, child: _lap()),
            const SizedBox(width: 20),
            Expanded(flex: 4, child: _predicted()),
          ],
        ),
      ),
      const SizedBox(height: 8),
      _sectors(44),
      const SizedBox(height: 10),
      _footer(),
    ],
  );

  Widget _lightsUpright() => Column(
    children: [
      Expanded(flex: 2, child: _lightBar(7)),
      _header(),
      Expanded(flex: 5, child: _main()),
      const SizedBox(height: 14),
      Expanded(flex: 5, child: _lap()),
      const SizedBox(height: 14),
      _sectors(50),
      const SizedBox(height: 14),
      Expanded(flex: 3, child: _pair(_predicted(), _best())),
      const SizedBox(height: 14),
      _buttons(),
    ],
  );

  Widget _whiteWide() => Row(
    children: [
      Expanded(
        flex: 2,
        child: Column(
          children: [
            _header(),
            Expanded(child: _main()),
            const SizedBox(height: 12),
            _bar(28),
            const SizedBox(height: 14),
            _buttons(),
          ],
        ),
      ),
      const SizedBox(width: 32),
      Expanded(child: _rows()),
    ],
  );

  Widget _whiteUpright() => Column(
    children: [
      _header(),
      const SizedBox(height: 10),
      Expanded(flex: 3, child: _main()),
      const SizedBox(height: 16),
      _bar(36),
      const SizedBox(height: 12),
      Expanded(flex: 5, child: _rows()),
      const SizedBox(height: 12),
      _buttons(),
    ],
  );

  Widget _lcdWide() => Column(
    children: [
      _header(),
      Expanded(flex: 2, child: _stairs()),
      const SizedBox(height: 10),
      Expanded(
        flex: 6,
        child: Row(
          children: [
            Expanded(flex: 7, child: _main()),
            const SizedBox(width: 24),
            Expanded(
              flex: 5,
              child: Column(
                children: [
                  Expanded(child: _lap()),
                  const SizedBox(height: 6),
                  Expanded(child: _predicted()),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      _footer(),
    ],
  );

  Widget _lcdUpright() => Column(
    children: [
      _header(),
      const SizedBox(height: 6),
      Expanded(flex: 4, child: _stairs()),
      const SizedBox(height: 14),
      Expanded(flex: 5, child: _main()),
      const SizedBox(height: 14),
      Expanded(flex: 4, child: _lap()),
      const SizedBox(height: 14),
      Expanded(flex: 4, child: _predicted()),
      const SizedBox(height: 14),
      Expanded(flex: 3, child: _pair(_best(), _last())),
      const SizedBox(height: 14),
      _buttons(),
    ],
  );

  Widget _stairs() => SpeedStairs(
    kmh: app.latest.value?.speedKmh ?? 0,
    top: speedScale(session.topSpeed),
    color: _look.text,
  );

  /// The picture beside the figures.
  Widget _artWide() => Column(
    children: [
      _header(),
      const SizedBox(height: 4),
      Expanded(
        child: Row(
          children: [
            Expanded(flex: 6, child: _art()),
            const SizedBox(width: 24),
            Expanded(
              flex: 5,
              child: Column(
                children: [
                  Expanded(flex: 4, child: _main()),
                  const SizedBox(height: 8),
                  Expanded(flex: 3, child: _pair(_lap(), _predicted())),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      _footer(),
    ],
  );

  Widget _artUpright() => Column(
    children: [
      _header(),
      const SizedBox(height: 8),
      Expanded(flex: 9, child: _art()),
      const SizedBox(height: 14),
      Expanded(flex: 4, child: _main()),
      const SizedBox(height: 14),
      Expanded(flex: 3, child: _pair(_lap(), _predicted())),
      const SizedBox(height: 14),
      _buttons(),
    ],
  );

  Widget _art() {
    final delta = session.delta;
    return switch (style) {
      LiveStyle.dial => SpeedDial(session, app.latest.value),
      LiveStyle.painted => PaintedTrack(session, app.latest.value),
      LiveStyle.arcade => ArcadeRoad(app, session, still: still),
      LiveStyle.grip => GripCircle(session.grip),
      LiveStyle.tower => TimingTower(
        session,
        predictedUs: _predictedUs,
        against: delta != null && (delta.againstTeam || delta.againstEarlier)
            ? TargetMenu.against(app, delta)
            : null,
      ),
      LiveStyle.tommy => TommyFace(
        session,
        delta: delta?.reference == null ? null : this.delta,
        timeUs: app.latest.value?.timeUs ?? 0,
        awake: status.level == LiveLevel.good,
      ),
      _ => const SizedBox.shrink(),
    };
  }

  Widget _header() {
    final venue = app.liveBoard
        ? AppController.boardVenue(session.info.track)
        : null;
    if (venue == null) return _status();
    return Column(
      children: [
        _status(),
        BoardStrip(
          app,
          venue,
          text: _look.text,
          muted: _look.muted,
          ahead: _look.ahead,
          behind: _look.behind,
        ),
      ],
    );
  }

  Widget _status() {
    final look = _look;
    final color = switch (status.level) {
      LiveLevel.good => look.ahead,
      LiveLevel.waiting => look.waiting,
      LiveLevel.problem => look.behind,
    };
    final good = status.level == LiveLevel.good;
    // The colour of the screen cannot show a problem here, so words do.
    final verdict = style == LiveStyle.colour && good
        ? switch (ahead) {
            true => 'Ahead',
            false => 'Behind',
            null => null,
          }
        : null;
    return Row(
      children: [
        if (verdict == null) ...[
          Icon(
            good ? Icons.circle : Icons.warning_rounded,
            size: good ? 12 : 22,
            color: color,
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: verdict == null
              ? Text(
                  status.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                )
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    verdict,
                    style: TextStyle(
                      color: color,
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
        ),
        // A problem needs the room, and the speed is often out of date then.
        if (status.level != LiveLevel.problem && style != LiveStyle.dial)
          Text(
            '${(app.latest.value?.speedKmh ?? 0).round()} km/h',
            style: Kt.time(23, color: look.text),
          ),
        TurnButton(onPressed: onTurn, color: look.text),
        LiveStyleMenu(app, color: look.text),
      ],
    );
  }

  /// The delta, or what to wait for while there is none.
  Widget _main() {
    final t = _timer, reference = session.delta?.reference;
    if (t == null) return _figure('No track chosen', 'REC', _look.ahead);
    if (!t.running) {
      return _figure('Cross the start line to begin', '0:00.0', _look.text);
    }
    if (reference == null) {
      return _figure('Your delta starts next lap', '–', _look.text);
    }
    final best = TargetMenu.against(app, session.delta!);
    final d = delta ?? 0;
    final words = d <= -0.005
        ? 'Ahead of $best'
        : d >= 0.005
        ? 'Behind $best'
        : 'Delta to $best';
    return _figure(
      '$words, ${formatLap(reference.lap.durationUs)}',
      formatLiveDelta(delta),
      style == LiveStyle.white ? _look.text : _deltaColour,
      labelColour: style == LiveStyle.white ? _deltaColour : null,
    );
  }

  int? get _predictedUs => delta == null ? null : session.delta!.predictedUs;

  String get _lapName =>
      _timer?.running ?? false ? 'Lap ${_timer!.currentLapNumber}' : 'This lap';

  Widget _lap() =>
      _figure(_lapName, formatTenths(_timer?.currentLapUs), _look.text);

  Widget _predicted() =>
      _figure('Predicted', formatTenths(_predictedUs), _deltaColour);

  Widget _best() =>
      _figure('Best lap', formatLap(_timer?.best?.durationUs), _look.best);

  Lap? get _lastLap => _timer?.laps.lastOrNull;

  String get _lastName =>
      _lastLap?.approximate ?? false ? 'Last, weak GPS' : 'Last lap';

  Widget _last() =>
      _figure(_lastName, formatLap(_lastLap?.durationUs), _look.text);

  static Widget _pair(Widget left, Widget right) => Row(
    children: [
      Expanded(child: left),
      const SizedBox(width: 20),
      Expanded(child: right),
    ],
  );

  /// As large as its room allows.
  Widget _figure(
    String label,
    String value,
    Color color, {
    Color? labelColour,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Kt.label.copyWith(
          fontSize: 16,
          color: labelColour ?? _look.muted,
        ),
      ),
      const SizedBox(height: 3),
      Expanded(child: SizedBox.expand(child: _digits(value, color))),
    ],
  );

  Widget _digits(
    String value,
    Color color, {
    Alignment alignment = Alignment.centerLeft,
  }) => FittedBox(
    alignment: alignment,
    child: style == LiveStyle.lcd
        ? SegmentDigits(value, color: color)
        : Text(value, style: Kt.time(100, color: color).copyWith(height: 0.86)),
  );

  Widget _rows() {
    final look = _look;
    final rows = [
      (_lapName, formatTenths(_timer?.currentLapUs), look.text),
      ('Predicted', formatTenths(_predictedUs), _deltaColour),
      (_lastName, formatLap(_lastLap?.durationUs), look.text),
      ('Best lap', formatLap(_timer?.best?.durationUs), look.best),
    ];
    return Column(
      children: [
        for (final (i, (label, value, color)) in rows.indexed)
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: i == 0
                    ? null
                    : Border(top: BorderSide(color: look.empty, width: 2)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          label,
                          style: Kt.label.copyWith(
                            fontSize: 16,
                            color: look.muted,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: SizedBox.expand(
                        child: _digits(
                          value,
                          color,
                          alignment: Alignment.centerRight,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _sectors(double height) {
    final t = _timer, look = _look;
    if (t == null || t.track.sectors.isEmpty) return const SizedBox();
    final now = t.currentSectorsUs, last = _lastLap?.sectorsUs;
    return SizedBox(
      height: height,
      child: Row(
        children: [
          for (var i = 0; i <= t.track.sectors.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Builder(
                builder: (context) {
                  // This lap's time once the sector is done, the last lap's
                  // until then.
                  final done = i < now.length;
                  final value = done ? now[i] : last?[i];
                  final best = t.bestSectorUs(i);
                  final fill = !done || value == null
                      ? look.empty
                      : best == null || value <= best
                      ? look.best
                      : look.waiting;
                  final color = done
                      ? Colors.black
                      : i == now.length && t.running
                      ? look.text
                      : look.muted;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(10),
                      border: i == now.length && t.running
                          ? Border.all(color: look.text, width: 2)
                          : null,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          Text(
                            'S${i + 1}',
                            style: Kt.label.copyWith(color: color),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            formatLap(value),
                            style: Kt.time(30, color: color),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _lightBar(int each) => SizedBox.expand(
    child: CustomPaint(painter: _LightBar(delta ?? 0, each, _look)),
  );

  Widget _bar(double height) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(painter: _Bar(delta ?? 0, _look)),
  );

  /// The best and last lap beside the buttons, sideways.
  Widget _footer() => SizedBox(
    height: 56,
    child: Row(
      children: [
        Expanded(flex: 2, child: _best()),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: _last()),
        const SizedBox(width: 12),
        Expanded(flex: 5, child: _buttons()),
      ],
    ),
  );

  Widget _buttons() {
    final look = _look;
    Widget button(Color fill, Color border, Widget child) => Expanded(
      child: Material(
        color: fill,
        shape: StadiumBorder(side: BorderSide(color: border, width: 2)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(height: 56, child: child),
      ),
    );
    Widget caption(String text, Color color) => Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        if (_timer != null) ...[
          button(
            look.button,
            look.outline,
            TargetMenu(app, child: caption(TargetMenu.label(app), look.text)),
          ),
          const SizedBox(width: 12),
        ],
        button(
          look.end,
          look.end,
          InkWell(onTap: onEnd, child: caption('End session', look.endText)),
        ),
      ],
    );
  }
}

/// Lights up from the middle: to the left when ahead, to the right when behind.
/// Every light is five hundredths of a second.
class _LightBar extends CustomPainter {
  _LightBar(double seconds, this.each, this.look)
    : lit = (seconds / 0.05).round().clamp(-each, each);

  final int lit, each;
  final _Palette look;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 5.0, centre = 8.0;
    final width = (size.width - centre - gap * 2 * each) / (2 * each);
    void light(double left, double width, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 0, width, size.height),
        const Radius.circular(5),
      ),
      Paint()..color = color,
    );
    final middle = size.width / 2;
    light(middle - centre / 2, centre, look.text);
    for (var i = 0; i < each; i++) {
      final away = centre / 2 + gap + i * (width + gap);
      light(middle - away - width, width, i < -lit ? look.ahead : look.empty);
      light(middle + away, width, i < lit ? look.behind : look.empty);
    }
  }

  @override
  bool shouldRepaint(_LightBar old) =>
      old.lit != lit || old.each != each || old.look != look;
}

/// Fills to the left when ahead and to the right when behind. Full at one
/// second.
class _Bar extends CustomPainter {
  _Bar(this.seconds, this.look);

  final double seconds;
  final _Palette look;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    final end = middle + seconds.clamp(-1.0, 1.0) * middle;
    canvas.drawRect(Offset.zero & size, Paint()..color = look.empty);
    canvas.drawRect(
      Rect.fromLTRB(min(middle, end), 0, max(middle, end), size.height),
      Paint()..color = seconds < 0 ? look.ahead : look.behind,
    );
    canvas.drawRect(
      Rect.fromLTRB(middle - 2, -5, middle + 2, size.height + 5),
      Paint()..color = look.text,
    );
  }

  @override
  bool shouldRepaint(_Bar old) => old.seconds != seconds || old.look != look;
}
