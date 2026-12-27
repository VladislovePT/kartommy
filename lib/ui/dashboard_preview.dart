import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/live_style.dart';
import '../core/race_simulator.dart';
import '../core/sample.dart';
import '../core/venues.dart';
import '../data/store.dart';
import '../live_session.dart';
import 'glass.dart';
import 'map_dashboard.dart';
import 'plain_dashboard.dart';
import 'theme.dart';

/// One moment of a simulated drive at Batalha, for pictures of the dashboards.
class PreviewDrive {
  PreviewDrive() {
    final sim = RaceSimulator(
      batalha.outline,
      startUs: DateTime.utc(2026).microsecondsSinceEpoch,
      laps: 3,
      mistakes: exampleMistakes,
    );
    final timer = session.timer!;
    for (var i = 0; i / 25 < sim.duration; i++) {
      final sample = sim.sampleAt(i / 25);
      session.add(sample);
      readings.add(sample);
      if (timer.currentLapNumber == 3 && timer.currentLapUs! > _moment) break;
    }
    readings.removeRange(0, readings.length - 100);
    app.latest.value = readings.last;
  }

  /// Into the third lap, which is ahead of the best one there.
  static const _moment = 31800000;

  /// Never loaded, connected or saved. It only shows the drive to the
  /// dashboards, without the user's own settings and sessions.
  final app = AppController(Store(Directory('preview')));

  final session = LiveSession(
    SessionInfo(
      id: 'preview',
      startedAt: DateTime.utc(2026),
      deviceName: 'Preview',
      track: batalha.layouts.first,
      simulated: true,
    ),
    _NotSaved(),
  );

  /// The last four seconds.
  final readings = <Sample>[];

  void dispose() => app.dispose();
}

class _NotSaved implements SessionRecorder {
  @override
  Object? error;

  @override
  void add(Uint8List frame) {}

  @override
  Future<void> close() async {}
}

/// A dashboard as it looks while driving, made small.
class DashboardPreview extends StatelessWidget {
  const DashboardPreview(
    this.drive,
    this.style, {
    super.key,
    required this.upright,
  });

  final PreviewDrive drive;
  final LiveStyle style;
  final bool upright;

  static void _nothing() {}

  @override
  Widget build(BuildContext context) {
    const LiveStatus status = (text: 'Recording', level: LiveLevel.good);
    final size = upright ? const Size(360, 780) : const Size(780, 360);
    final delta = drive.session.delta!.seconds;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: upright ? 100 : 320),
      child: AspectRatio(
        aspectRatio: size.aspectRatio,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Kt.cardLine),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: ExcludeSemantics(
              child: ExcludeFocus(
                child: IgnorePointer(
                  child: GlassScope(
                    full: false,
                    child: RepaintBoundary(
                      child: FittedBox(
                        child: SizedBox.fromSize(
                          size: size,
                          child: MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              size: size,
                              padding: EdgeInsets.zero,
                              viewPadding: EdgeInsets.zero,
                              textScaler: TextScaler.noScaling,
                            ),
                            child: Material(
                              color: Colors.black,
                              child: style == LiveStyle.map
                                  ? MapDashboard(
                                      app: drive.app,
                                      session: drive.session,
                                      status: () => status,
                                      delta: () => delta,
                                      ghost: false,
                                      onGhost: _nothing,
                                      onEnd: _nothing,
                                      onTurn: _nothing,
                                      still: drive.readings,
                                    )
                                  : PlainDashboard(
                                      app: drive.app,
                                      session: drive.session,
                                      style: style,
                                      status: status,
                                      delta: delta,
                                      ahead: delta == null ? null : delta < 0,
                                      onEnd: _nothing,
                                      onTurn: _nothing,
                                      still: drive.readings,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
