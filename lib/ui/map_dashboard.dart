import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../live_session.dart';
import 'board_strip.dart';
import 'close_up_map.dart';
import 'plain_dashboard.dart';
import 'theme.dart';

/// Live timing with the track close up beside or below the figures.
class MapDashboard extends StatelessWidget {
  const MapDashboard({
    super.key,
    required this.app,
    required this.session,
    required this.status,
    required this.delta,
    required this.ghost,
    required this.onGhost,
    required this.onEnd,
    required this.onTurn,
    this.still,
  });

  final AppController app;
  final LiveSession session;

  /// Asked for with every reading, because only the figures are built again
  /// then.
  final LiveStatus Function() status;

  /// In seconds, as shown.
  final double? Function() delta;

  /// Shows the ghost kart on the map.
  final bool ghost;
  final VoidCallback onGhost, onEnd, onTurn;

  /// For a picture that does not move, see [CloseUpMap.still].
  final List<Sample>? still;

  LapTimer? get _timer => session.timer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final size = room.biggest;
      final upright = size.height > size.width;
      final safe = MediaQuery.paddingOf(context);
      // On a small phone the figures need the room of the map.
      final map =
          session.info.track != null &&
          (ghost ||
              size.longestSide >= 740 &&
                  MediaQuery.textScalerOf(context).scale(1) < 1.25);
      // A larger phone gives the map more than the delta.
      final roomy = size.longestSide >= 740;
      final side = !map || upright
          ? 0.0
          : max(250.0, size.width * (roomy ? 0.52 : 0.42)) + safe.right;
      // The footer is solid, so the map ends where it begins.
      final figures = upright && !map
          ? 0.0
          : max(
              (size.height * (upright ? 0.1 : 0.19)).clamp(
                upright ? 76.0 : 60.0,
                130.0,
              ),
              // Larger text needs more, most of all for the sectors.
              20 + MediaQuery.textScalerOf(context).scale(45),
            );
      final footer = safe.bottom + figures + (upright ? _slabs : 0);
      // Without a map the buttons need less, and the sectors get the rest.
      final buttons = upright
          ? size.width
          : map
          ? max(250.0, size.width * 0.42) + safe.right
          : 260 + safe.right;
      final mapHeight = upright
          ? size.height * (roomy ? 0.5 : 0.4)
          : size.height - footer;
      return Stack(
        children: [
          if (map)
            Positioned(
              right: 0,
              bottom: footer,
              left: upright ? 0 : null,
              width: upright ? null : side + 30,
              height: mapHeight,
              child: CloseUpMap(
                app,
                session,
                upright: upright,
                ghost: ghost,
                still: still,
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: footer,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black,
                border: Border(top: BorderSide(color: Kt.line, width: 2)),
              ),
            ),
          ),
          Positioned.fill(
            child: ListenableBuilder(
              listenable: Listenable.merge([app, app.latest]),
              builder: (context, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        max(20, safe.left),
                        max(12, safe.top + (upright ? 12 : 0)),
                        side > 0 ? side : max(20, safe.right),
                        upright && map ? mapHeight + 4 : 12,
                      ),
                      child: _figures(context, map: map, upright: upright),
                    ),
                  ),
                  if (figures > 0)
                    SizedBox(
                      height: figures,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          max(20, safe.left),
                          map && upright ? 10 : 6,
                          upright ? max(6, safe.right) : buttons + 4,
                          !map
                              ? 0
                              : upright
                              ? 8
                              : 6,
                        ),
                        child: !map
                            ? _sectors()
                            : _comparing
                            ? _row()
                            : _times(),
                      ),
                    ),
                  SizedBox(height: safe.bottom + (upright ? _slabs : 0)),
                ],
              ),
            ),
          ),
          // Outside the builder: the buttons stay while the figures run.
          Positioned(
            right: 0,
            bottom: 0,
            width: buttons,
            height: footer - (upright ? figures : 0) - 2,
            child: ListenableBuilder(
              listenable: app,
              builder: (context, _) =>
                  _buttons(safe, width: buttons, slanted: !upright),
            ),
          ),
        ],
      );
    },
  );

  /// The height of the buttons where they have a row of their own.
  static const _slabs = 60.0;

  /// Everything above the footer. That has the times when there is a map, and
  /// sideways the sectors when there is none.
  Widget _figures(
    BuildContext context, {
    required bool map,
    required bool upright,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _header(context),
      SizedBox(height: upright ? 10 : 4),
      Expanded(flex: 5, child: _main()),
      if (!map) ...[
        SizedBox(height: upright ? 16 : 10),
        Expanded(
          flex: upright ? 4 : 2,
          child: _comparing && !upright ? _row() : _times(),
        ),
        if (upright) ...[const SizedBox(height: 8), _sectors()],
      ],
    ],
  );

  bool get _comparing => _timer != null && session.delta?.reference != null;

  /// The three times that matter most, next to each other.
  Widget _row() {
    final t = _timer!;
    return Row(
      children: [
        for (final (flex, label, value, color) in [
          (
            4,
            'Lap ${t.currentLapNumber}',
            formatTenths(t.currentLapUs),
            Kt.text,
          ),
          (
            4,
            'Predicted',
            formatTenths(delta() == null ? null : session.delta!.predictedUs),
            _deltaColour(delta()),
          ),
          (5, 'Best lap', formatLap(t.best?.durationUs), Kt.best),
        ])
          Expanded(
            flex: flex,
            child: Padding(
              padding: const EdgeInsets.only(right: 14),
              child: _big(label, value, color: color),
            ),
          ),
      ],
    );
  }

  Widget _header(BuildContext context) {
    final venue = app.liveBoard
        ? AppController.boardVenue(session.info.track)
        : null;
    if (venue == null) return _state();
    final strip = BoardStrip(
      app,
      venue,
      text: Kt.text,
      muted: Kt.muted,
      ahead: Kt.good,
      behind: Kt.danger,
    );
    // A small phone sideways has no room for one more line.
    if (MediaQuery.sizeOf(context).height < 360 &&
        status().level == LiveLevel.good) {
      return _state(instead: strip);
    }
    return Column(children: [_state(), strip]);
  }

  /// [instead] takes the place of the words.
  Widget _state({Widget? instead}) {
    final (:text, :level) = status();
    final color = switch (level) {
      LiveLevel.good => Kt.good,
      LiveLevel.waiting => Kt.slow,
      LiveLevel.problem => Kt.danger,
    };
    return Row(
      children: [
        Icon(Icons.circle, size: 12, color: color),
        const SizedBox(width: 8),
        Expanded(
          child:
              instead ??
              Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
        ),
        // A problem needs the room, and the speed is often out of date then.
        if (level != LiveLevel.problem) ...[
          const SizedBox(width: 12),
          Text(
            '${(app.latest.value?.speedKmh ?? 0).round()} km/h',
            style: Kt.time(25),
          ),
        ],
        TurnButton(onPressed: onTurn, color: Kt.text),
        LiveStyleMenu(app, color: Kt.text),
      ],
    );
  }

  Widget _big(String label, String value, {Color color = Kt.text}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Kt.label.copyWith(fontSize: 16),
      ),
      Expanded(
        child: SizedBox.expand(
          child: FittedBox(
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              // The digits alone, without the room for letters like g.
              textHeightBehavior: const TextHeightBehavior(),
              style: Kt.time(100, color: color).copyWith(height: 0.86),
            ),
          ),
        ),
      ),
    ],
  );

  /// The delta, or the running lap while there is nothing to compare with.
  Widget _main() {
    final t = _timer, reference = session.delta?.reference;
    if (t == null) return _big('No track chosen', 'REC', color: Kt.good);
    if (!t.running) return _big('Cross the start line to begin', '0:00.0');
    if (reference == null) {
      return _big(
        'Lap ${t.currentLapNumber}. Your delta starts next lap',
        formatTenths(t.currentLapUs),
      );
    }
    final delta = this.delta();
    final against = TargetMenu.against(app, session.delta!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _big(
            'Delta to $against, ${formatLap(reference.lap.durationUs)}',
            formatLiveDelta(delta),
            color: _deltaColour(delta),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 24,
          child: CustomPaint(
            painter: _DeltaBar(
              session.delta!.seconds ?? 0,
              _deltaColour(delta),
            ),
          ),
        ),
      ],
    );
  }

  static Color _deltaColour(double? delta) =>
      delta == null || delta.abs() < 0.005
      ? Kt.text
      : delta < 0
      ? Kt.good
      : Kt.danger;

  Widget _times() {
    final t = _timer;
    if (t == null) {
      return const Text(
        'Drive a few laps. You can put the start line on the recording '
        'afterwards and get all your lap times.',
        style: TextStyle(fontSize: 18),
      );
    }
    final last = t.laps.lastOrNull, best = t.best;
    final comparing = session.delta?.reference != null;
    Widget row(Widget left, Widget right) => Expanded(
      child: Row(
        children: [
          Expanded(child: left),
          const SizedBox(width: 16),
          Expanded(child: right),
        ],
      ),
    );
    return Column(
      children: [
        // The running lap is already the large figure otherwise.
        if (comparing)
          row(
            _big('Lap ${t.currentLapNumber}', formatTenths(t.currentLapUs)),
            _big(
              'Predicted',
              formatTenths(delta() == null ? null : session.delta!.predictedUs),
              color: _deltaColour(delta()),
            ),
          ),
        row(
          _big(
            last?.approximate ?? false ? 'Last, weak GPS' : 'Last lap',
            formatLap(last?.durationUs),
            color: last == null
                ? Kt.text
                : identical(last, best)
                ? Kt.best
                : Kt.slow,
          ),
          _big('Best lap', formatLap(best?.durationUs), color: Kt.best),
        ),
      ],
    );
  }

  Widget _sectors() {
    final t = _timer;
    if (t == null || t.track.sectors.isEmpty) return const SizedBox(height: 8);
    final now = t.currentSectorsUs, last = t.laps.lastOrNull?.sectorsUs;
    return Row(
      children: [
        for (var i = 0; i <= t.track.sectors.length; i++)
          Expanded(
            child: Builder(
              builder: (context) {
                // This lap's time once the sector is done, the last lap's until then.
                final fresh = i < now.length;
                final value = fresh ? now[i] : last?[i];
                final best = t.bestSectorUs(i);
                final color = !fresh || value == null
                    ? Kt.muted
                    : best == null || value <= best
                    ? Kt.best
                    : Kt.slow;
                return Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.only(top: 8),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: color, width: 5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('S${i + 1}', style: Kt.label),
                      FittedBox(
                        child: Text(
                          formatLap(value),
                          style: Kt.time(24, color: color),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  /// Solid blocks side by side, up to the edges of the screen. [slanted] is
  /// for the left one, when the times are beside it.
  Widget _buttons(
    EdgeInsets safe, {
    required double width,
    required bool slanted,
  }) {
    Widget slab(
      Widget child, {
      Color color = _slab,
      bool first = false,
      bool last = false,
    }) => Material(
      // The shape is not to change slowly when the phone is turned.
      animationDuration: Duration.zero,
      color: color,
      shape: _Slab(left: !first || slanted, right: !last),
      child: child,
    );
    final foot = EdgeInsets.only(bottom: safe.bottom);
    // The blocks reach the edge, their words stay clear of the camera.
    final left = slanted ? foot : foot + EdgeInsets.only(left: safe.left);
    final right = foot + EdgeInsets.only(right: safe.right);
    final timed = _timer != null;
    // The words get the same room in both wide blocks.
    final words =
        (width - _ghostWidth - safe.right - (slanted ? 0 : safe.left)) / 2;
    int flex(double beside) => max(1, (words + beside).round());
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (timed) ...[
          Expanded(
            flex: flex(slanted ? 0 : safe.left),
            child: Padding(
              padding: EdgeInsets.only(left: slanted ? _Slab.slant / 2 : 0),
              child: slab(
                first: true,
                TargetMenu(
                  app,
                  child: Padding(
                    padding: left,
                    child: _caption(
                      TargetMenu.label(app),
                      Kt.text,
                      arrow: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: _ghostWidth,
            child: slab(
              color: ghost ? Kt.best : _slab,
              Tooltip(
                message: ghost ? 'Hide the ghost kart' : 'Ghost kart',
                child: InkWell(
                  onTap: onGhost,
                  child: Padding(
                    padding: foot,
                    child: Center(
                      child: GhostIcon(color: ghost ? Colors.black : Kt.best),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        if (!timed && slanted) const SizedBox(width: _Slab.slant / 2),
        Expanded(
          flex: flex(safe.right),
          child: slab(
            color: Kt.slow,
            first: !timed,
            last: true,
            InkWell(
              onTap: onEnd,
              child: Padding(
                padding: timed || slanted
                    ? right
                    : right + EdgeInsets.only(left: safe.left),
                child: _caption('End session', Colors.black),
              ),
            ),
          ),
        ),
      ],
    );
  }

  static const _ghostWidth = 68.0;
  static const _slab = Color(0xFF1F262F);

  static Widget _caption(String text, Color color, {bool arrow = false}) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  text,
                  style: Kt.time(
                    21,
                    color: color,
                  ).copyWith(fontStyle: FontStyle.italic),
                ),
                if (arrow) Icon(Icons.expand_more, size: 20, color: color),
              ],
            ),
          ),
        ),
      );
}

/// A block with sides that lean to the right. They cross the edge of the box
/// halfway up, so blocks next to each other leave an even gap.
class _Slab extends ShapeBorder {
  const _Slab({required this.left, required this.right});

  /// Whether that side leans. Otherwise it is straight, at the screen's edge.
  final bool left, right;

  /// How much further right the top is than the bottom.
  static const slant = 24.0;
  static const _gap = 2.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    const lean = slant / 2;
    final l = left ? lean : 0.0, r = right ? lean : 0.0;
    final x = rect.left + (left ? _gap : 0);
    final end = rect.right - (right ? _gap : 0);
    return Path()
      ..moveTo(x + l, rect.top)
      ..lineTo(end + r, rect.top)
      ..lineTo(end - r, rect.bottom)
      ..lineTo(x - l, rect.bottom)
      ..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

/// Fills to the left when ahead and to the right when behind. Full at one
/// second.
class _DeltaBar extends CustomPainter {
  _DeltaBar(this.seconds, this.color);

  final double seconds;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const corner = Radius.circular(9);
    final middle = size.width / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, corner),
      Paint()..color = const Color(0xFF1C222A),
    );
    final end = middle + seconds.clamp(-1.0, 1.0) * middle;
    canvas.drawRRect(
      RRect.fromLTRBR(
        min(middle, end),
        0,
        max(middle, end),
        size.height,
        corner,
      ),
      Paint()..color = color,
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(middle, size.height / 2),
        width: 2,
        height: size.height,
      ),
      Paint()..color = Kt.text,
    );
  }

  @override
  bool shouldRepaint(_DeltaBar old) =>
      old.seconds != seconds || old.color != color;
}
