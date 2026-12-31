import 'dart:async';
import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/brake_zones.dart';
import '../core/kart.dart';
import '../core/lap_timer.dart';
import '../core/track.dart';
import '../sync/lap_boards.dart';
import 'theme.dart';

extension ZoneLook on ZoneKind {
  Color get color => switch (this) {
    ZoneKind.brake => Kt.danger,
    ZoneKind.release => Kt.release,
    ZoneKind.slow => Kt.slow,
  };

  String get label => switch (this) {
    ZoneKind.brake => 'Brake',
    ZoneKind.release => 'Release',
    ZoneKind.slow => 'Slow down',
  };
}

/// Switches the brake zones on, and the cues while driving.
class AssistanceTile extends StatelessWidget {
  const AssistanceTile(this.app, {super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        SwitchListTile(
          title: const Text('Assistance'),
          subtitle: const Text(
            'Shows on the page of a track where the fastest published laps '
            'brake, release and slow down. Without those it uses the laps on '
            'this phone.',
          ),
          value: app.assistance,
          onChanged: app.setAssistance,
        ),
        if (app.assistance)
          SwitchListTile(
            title: const Text('Brake cues while driving'),
            subtitle: const Text(
              'Bars at both sides of live timing fill up until it is time to '
              'brake. From the next session on, not in the wet.',
            ),
            value: app.brakeCues,
            onChanged: app.setBrakeCues,
          ),
      ],
    ),
  );
}

/// Finds the brake zones of [track] for one kind of kart, and finds them again
/// when there are other laps. Gives [builder] null while that is off.
class ZoneFinder extends StatefulWidget {
  const ZoneFinder(this.app, this.track, {super.key, required this.builder});

  final AppController app;
  final Track track;
  final Widget Function(BuildContext context, ZoneFinderState? zones) builder;

  @override
  State<ZoneFinder> createState() => ZoneFinderState();
}

class ZoneFinderState extends State<ZoneFinder> {
  BrakeZones? zones;
  bool searching = false;

  /// The zones come from the leaderboard and not from laps on this phone.
  bool published = false;

  /// The kart that the user tapped.
  ({String? name})? _picked;
  String? _key, _asked;
  List<LapSource> _sources = const [];
  List<LapBoard> _boards = const [];
  late final LapBoards? _all = widget.app.sync?.boards;

  @override
  void initState() {
    super.initState();
    _all?.addListener(_changed);
  }

  @override
  void dispose() {
    _all?.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  /// The karts that were driven here.
  List<String?> get karts {
    final names = <String?, String?>{};
    for (final kart in [
      for (final b in _boards) b.kart,
      for (final s in _sources) s.info.kart,
    ]) {
      names.putIfAbsent(kartKey(kart), () => kart);
    }
    return names.values.toList();
  }

  /// The one that was tapped, else the user's own, else the first one.
  String? get kart {
    final all = karts, picked = _picked;
    if (picked != null && all.any((k) => sameKart(k, picked.name))) {
      return picked.name;
    }
    final own = widget.app.kartAt(widget.track);
    return all.any((k) => sameKart(k, own)) ? own : all.firstOrNull;
  }

  /// The laps come from the simulated kart.
  bool get simulated => !published && _sources.any((s) => s.info.simulated);

  void pick(String? kart) => setState(() => _picked = (name: kart));

  void _look() {
    final app = widget.app, track = widget.track, sync = app.sync;
    if (_asked != track.id && sync != null && sync.signedIn) {
      _asked = track.id;
      // Not while building. Tells through the listener when there is news.
      Future(() => sync.refreshBoards(track.id));
    }
    _sources = app.lapSources(track);
    _boards = app.zoneBoards(track);
    final kart = this.kart;
    final from = [
      for (final s in _sources)
        if (sameKart(s.info.kart, kart)) s,
    ];
    final board = _boards.where((b) => sameKart(b.kart, kart)).firstOrNull;
    final key = jsonEncode([
      track.toJson(),
      kartKey(kart),
      for (final l in board?.laps ?? const <BoardLap>[]) l.key,
      for (final s in from) [s.file.path, s.info.bestLapUs, s.info.lapCount],
    ]);
    if (key == _key) return;
    _key = key;
    zones = null;
    searching = true;
    unawaited(_find(key, kart));
  }

  Future<void> _find(String key, String? kart) async {
    final found = await widget.app.bestZones(widget.track, kart);
    if (!mounted || _key != key) return;
    setState(() {
      zones = found.zones;
      published = found.published;
      searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.app.assistance) return widget.builder(context, null);
    _look();
    return widget.builder(context, this);
  }
}

/// The zones on the map, on the line that was driven.
class BrakeZonesLayer extends StatelessWidget {
  const BrakeZonesLayer(this.zones, {super.key});

  final BrakeZones zones;

  /// Metres.
  static const _width = 4.2;

  static LatLng _at((double, double) p) => LatLng(p.$1, p.$2);

  @override
  Widget build(BuildContext context) => PolylineLayer(
    polylines: [
      Polyline(
        points: [for (final p in zones.line) _at(p)],
        color: Colors.white70,
        strokeWidth: 1.5,
      ),
      for (final z in zones.zones)
        Polyline(
          points: [for (final p in z.line) _at(p)],
          color: z.kind.color.withValues(alpha: 0.88),
          strokeWidth: _width,
          useStrokeWidthInMeter: true,
          strokeCap: StrokeCap.butt,
        ),
      for (final z in zones.zones)
        for (final (a, b) in z.starts)
          Polyline(
            points: [_at(a), _at(b)],
            color: Colors.white,
            strokeWidth: 1,
          ),
    ],
  );
}

/// What the colours mean and which laps they come from.
class BrakeZonesKey extends StatelessWidget {
  const BrakeZonesKey(this.finder, {super.key});

  final ZoneFinderState finder;

  @override
  Widget build(BuildContext context) {
    final zones = finder.zones, karts = finder.karts;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Brake zones'),
            const SizedBox(height: 10),
            if (karts.length > 1) ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final k in karts)
                    ChoiceChip(
                      label: Text(k ?? 'Kart not set'),
                      selected: sameKart(k, finder.kart),
                      onSelected: (_) => finder.pick(k),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            if (zones != null) ...[
              Wrap(
                spacing: 18,
                runSpacing: 6,
                children: [
                  for (final kind in ZoneKind.values)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 18, height: 10, color: kind.color),
                        const SizedBox(width: 7),
                        Text(kind.label),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Text(_about(zones), style: Kt.label),
          ],
        ),
      ),
    );
  }

  String _about(BrakeZones? zones) {
    if (zones == null) {
      return finder.searching
          ? 'Reading the laps…'
          : 'This needs at least ${BrakeZones.fewestLaps} good laps with the '
                'same kart in this direction, published or on this phone. '
                'Wet laps do not count.';
    }
    final first = formatLap((zones.laps.first.time.last * 1e6).round());
    final last = formatLap((zones.laps.last.time.last * 1e6).round());
    return 'From the ${zones.laps.length} fastest '
        '${finder.published ? 'published laps' : '${finder.simulated ? 'simulated ' : ''}laps on this phone'}, '
        '$first to $last. White lines show where each lap began to brake. In a yellow '
        'zone they lifted or braked lightly; GPS cannot tell which.';
  }
}
