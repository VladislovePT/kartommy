import 'dart:async';
import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/outline.dart';
import '../core/pit_zone.dart';
import '../core/sample.dart';
import '../core/track.dart';
import '../core/track_draft.dart';
import '../core/venues.dart';
import '../data/store.dart';
import 'glass.dart';
import 'home_screen.dart';
import 'pages.dart';
import 'profile_screen.dart';
import 'theme.dart';
import 'track_detail_screen.dart';
import 'track_map.dart';

enum _Part {
  lines('Lines'),
  outline('Outline'),
  corners('Corners'),
  pit('Pit'),
  details('Details');

  const _Part(this.label);

  final String label;
}

/// Builds a track or changes one: its lines, outline, corners, pit zone and
/// details. Only the start line and a name are needed. Everything goes under
/// the crosshair, or where the RaceBox is now. Pops with the [Track].
class TrackBuilderScreen extends StatefulWidget {
  const TrackBuilderScreen(
    this.app,
    this.draft, {
    super.key,
    this.isNew = false,
    this.trace = const [],
    this.keep,
  });

  final AppController app;
  final TrackDraft draft;
  final bool isNew;

  /// A recorded drive to build the track from.
  final List<Sample> trace;

  /// Gets the track instead of saving it on this phone. Needs one with an
  /// outline.
  final ValueChanged<Venue>? keep;

  /// A new track, from a drive if there is one.
  static Widget fresh(AppController app, {List<Sample> trace = const []}) =>
      TrackBuilderScreen(
        app,
        TrackDraft(id: newId()),
        isNew: true,
        trace: trace,
      );

  static String newId() => '${DateTime.now().millisecondsSinceEpoch}';

  /// Changes a track that the user made with only its lines.
  static Widget ofTrack(AppController app, Track track) => TrackBuilderScreen(
    app,
    TrackDraft.ofTrack(track, pit: app.pitZone(track)),
  );

  static Widget ofVenue(AppController app, Venue venue) => TrackBuilderScreen(
    app,
    TrackDraft.ofVenue(
      venue,
      layouts: app.layoutsOf(venue),
      pit: app.pitZone(venue.layouts.first),
    ),
  );

  @override
  State<TrackBuilderScreen> createState() => _TrackBuilderScreenState();
}

class _TrackBuilderScreenState extends State<TrackBuilderScreen> {
  final _map = MapController();
  late final TrackDraft _draft = widget.draft;
  late final _name = TextEditingController(text: _draft.name);
  late final _place = TextEditingController(text: _draft.place);
  late final _karts = TextEditingController(text: _draft.karts.join(', '));
  late final _website = TextEditingController(text: _draft.website);
  late final _about = TextEditingController(text: _draft.description);
  late List<Sample> _trace = widget.trace;

  _Part _part = _Part.lines;

  /// The chosen line, corner of the track and corner of the pit zone. Line 0 is
  /// start/finish.
  int _line = 0, _corner = 0, _pit = 0;

  /// The points of an outline that is being drawn by hand.
  Outline? _drawing;

  /// Earlier outlines, to go back to.
  final List<Outline> _before = [];
  bool _loading = false, _saving = false;

  /// Everything that can be lost, to notice changes.
  String get _state => jsonEncode([
    for (final c in [_name, _place, _karts, _website, _about]) c.text,
    _draft.finish?.toJson(),
    for (final s in _draft.sectors) s.toJson(),
    identityHashCode(_draft.outline),
    for (final c in _draft.corners) [c.latitude, c.longitude],
    _draft.pit?.toJson(),
    _draft.bothWays,
    _drawing?.length,
  ]);
  late final String _first;

  @override
  void initState() {
    super.initState();
    _first = _state;
  }

  Future<void> _leave() async {
    final leave =
        _state == _first ||
        (await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Leave without saving?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Leave'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Keep editing'),
                  ),
                ],
              ),
            ) ??
            false);
    if (leave && mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    for (final c in [_name, _place, _karts, _website, _about]) {
      c.dispose();
    }
    _hush?.cancel();
    _map.dispose();
    super.dispose();
  }

  (double, double) get _cross {
    final c = _map.camera.center;
    return (c.latitude, c.longitude);
  }

  void _go((double, double) to) =>
      _map.move(LatLng(to.$1, to.$2), _map.camera.zoom);

  String? _said;
  Timer? _hush;

  /// On the map, because the next step is on the panel below it.
  void _say(String text) {
    _hush?.cancel();
    _hush = Timer(const Duration(seconds: 5), () {
      setState(() => _said = null);
    });
    setState(() => _said = text);
  }

  Future<void> _save() async {
    // The keyboard would cover what is said on the map.
    FocusScope.of(context).unfocus();
    _draft
      ..name = _name.text
      ..place = _place.text
      ..website = _website.text
      ..description = _about.text
      ..karts = [
        for (final k in _karts.text.split(','))
          if (k.trim().isNotEmpty) k.trim(),
      ];
    final problem = _drawing != null
        ? 'Finish the outline first.'
        : _draft.problem;
    if (problem != null) return _say(problem);
    if (_saving) return;
    final app = widget.app, venue = _draft.venue;
    if (widget.keep case final keep?) {
      if (venue == null) return _say('The track needs an outline.');
      keep(venue);
      return Navigator.pop(context, venue.layouts.first);
    }
    _saving = true;
    final track = venue?.layouts.first ?? _draft.track;
    if (venue != null) {
      await app.saveVenue(venue);
    } else {
      await app.saveTrack(track);
      final pit = _draft.pit;
      // One nearby may already have a zone, which is not this one's.
      if (!(widget.isNew && pit == null) &&
          !identical(pit, app.pitZone(track))) {
        await app.setPitZone(track, pit);
      }
    }
    if (mounted) Navigator.pop(context, track);
  }

  // Lines

  Gate? get _gate =>
      _line == 0 ? _draft.finish : _draft.sectors.elementAtOrNull(_line - 1);

  void _setGate(Gate gate) => setState(() {
    if (_line == 0) {
      _draft.finish = gate;
    } else if (_line <= _draft.sectors.length) {
      _draft.sectors[_line - 1] = gate;
    } else {
      _draft.sectors.add(gate);
    }
  });

  void _placeLine() {
    var place = _cross;
    var heading = _gate?.heading ?? 0;
    // Close to a recorded drive, use its exact position and direction. Else
    // those of the outline.
    Sample? nearest;
    var distance = 15.0;
    for (final s in _trace) {
      if (!s.usable || s.speed < 3) continue;
      final d = toMetres(s.latitude, s.longitude, place.$1, place.$2).magnitude;
      if (d < distance) (nearest, distance) = (s, d);
    }
    if (nearest != null) {
      place = (nearest.latitude, nearest.longitude);
      heading = nearest.heading;
    } else if (_draft.outline.isNotEmpty) {
      final (i, away) = nearestOn(_draft.outline, place);
      if (away < 15) {
        place = _draft.outline[i];
        heading = headingOn(_draft.outline, i);
      }
    }
    _setGate(
      Gate(
        latitude: place.$1,
        longitude: place.$2,
        heading: heading,
        width: _gate?.width ?? 16,
      ),
    );
  }

  void _placeLineAt(Sample s) {
    _setGate(
      Gate(
        latitude: s.latitude,
        longitude: s.longitude,
        // A parked kart has no direction, so keep the one already set.
        heading: s.headingKnown ? s.heading : _gate?.heading ?? 0,
        width: _gate?.width ?? 16,
      ),
    );
    _go((s.latitude, s.longitude));
  }

  List<Widget> _lines() {
    final gate = _gate, sectors = _draft.sectors;
    return [
      _chips([
        for (var i = 0; i <= sectors.length + 1; i++)
          (
            i == 0
                ? 'Start/finish'
                : i <= sectors.length
                ? 'Sector line $i'
                : 'Add sector line',
            _line == i,
            () => setState(() => _line = i),
          ),
      ]),
      const SizedBox(height: 12),
      _placeButtons(
        gate == null ? 'Place here' : 'Move here',
        _placeLine,
        'At the kart',
        _placeLineAt,
      ),
      if (gate != null) ...[
        const SizedBox(height: 8),
        _slider(
          'Direction',
          gate.heading % 360,
          0,
          360,
          '°',
          (v) => _setGate(gate.copyWith(heading: v)),
        ),
        _slider(
          'Width',
          gate.width,
          6,
          40,
          ' m',
          (v) => _setGate(gate.copyWith(width: v)),
        ),
        if (_line > 0)
          TextButton(
            onPressed: () => setState(() {
              sectors.removeAt(_line - 1);
              _line = 0;
            }),
            child: const Text('Remove this line'),
          ),
        if (_draft.outline.isNotEmpty)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _draft.bothWays,
            onChanged: (on) => setState(() => _draft.bothWays = on ?? false),
            title: const Text('Karts also drive the other way round'),
          ),
      ] else
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'Move the map until the cross is on the track, then place the line. '
            'The short stroke must point the way you drive.',
            style: Kt.label,
          ),
        ),
    ];
  }

  // Outline

  void _setOutline(Outline outline) => setState(() {
    if (_draft.outline.isNotEmpty) _before.add(_draft.outline);
    _draft.outline = outline;
  });

  /// Sessions that may have been driven here.
  List<SessionInfo> get _drives {
    final finish = _draft.finish;
    return [
      for (final s in widget.app.sessions.where(widget.app.isHere))
        if (finish == null ||
            s.track == null ||
            toMetres(
                  s.track!.finish.latitude,
                  s.track!.finish.longitude,
                  finish.latitude,
                  finish.longitude,
                ).magnitude <
                2000)
          s,
    ];
  }

  Future<void> _chooseDrive() async {
    final session = await showModalBottomSheet<SessionInfo>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final s in _drives)
              ListTile(
                title: Text(s.track?.name ?? 'Without a track'),
                subtitle: Text(
                  '${formatDate(s.startedAt)}, '
                  '${count(s.lapCount, 'lap', 'laps')}',
                ),
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        ),
      ),
    );
    if (session == null || !mounted) return;
    setState(() => _loading = true);
    var samples = const <Sample>[];
    try {
      samples = await widget.app.store.loadSamples(session.id);
    } catch (e) {
      debugPrint('Could not read a drive: $e');
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _trace = samples;
    });
    final first = samples.where((s) => s.usable && s.speed > 5).firstOrNull;
    if (first == null) return _say('Nobody drives in this recording.');
    if (_draft.finish == null) {
      _go((first.latitude, first.longitude));
      setState(() => _part = _Part.lines);
      return _say('Now place the start line on this drive.');
    }
    _takeLap();
  }

  void _takeLap() {
    final finish = _draft.finish;
    if (finish == null) return _say('Place the start/finish line first.');
    final timer = LapTimer.replay(
      Track(id: '', name: '', finish: finish),
      _trace,
    );
    final lap = timer.best ?? timer.laps.firstOrNull;
    final outline = lap == null ? null : outlineOfLap(_trace, lap);
    if (outline == null) {
      return _say('There is no full lap over this start line in the drive.');
    }
    _setOutline(outline);
    _say('Taken from a lap of ${formatLap(lap!.durationUs)}.');
  }

  void _pull() {
    final next = pulled(_draft.outline, _cross);
    next == null
        ? _say('Move the cross closer to the outline.')
        : _setOutline(next);
  }

  List<Widget> _outline() {
    if (_loading) return const [Center(child: CircularProgressIndicator())];
    if (_drawing case final points?) {
      return [
        Text(
          'Point ${points.length + 1}. Go round the track in driving direction '
          'and add a point at least in every corner and on every straight.',
          style: Kt.label,
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => setState(() => _drawing = [...points, _cross]),
          child: const Text('Add a point here'),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: () => setState(
                () => _drawing = points.isEmpty
                    ? null
                    : points.sublist(0, points.length - 1),
              ),
              child: Text(points.isEmpty ? 'Cancel' : 'Undo'),
            ),
            TextButton(
              onPressed: points.length < 4
                  ? null
                  : () {
                      _drawing = null;
                      _setOutline(drawnOutline(points));
                    },
              child: const Text('Close the loop'),
            ),
          ],
        ),
      ];
    }
    final has = _draft.outline.isNotEmpty;
    final fromDrive = [
      if (_trace.isNotEmpty)
        (has ? OutlinedButton.new : FilledButton.new)(
          onPressed: _takeLap,
          child: const Text('Take it from this drive'),
        ),
      if (_drives.isNotEmpty)
        OutlinedButton(
          onPressed: _chooseDrive,
          child: Text(
            _trace.isEmpty ? 'Take it from a drive' : 'Choose another drive',
          ),
        ),
      OutlinedButton(
        onPressed: () => setState(() => _drawing = const []),
        child: Text(has ? 'Draw it again by hand' : 'Draw it by hand'),
      ),
    ];
    return [
      Text(
        has
            ? 'About ${outlineLength(_draft.outline).round()} m. Where it is '
                  'wrong, put the cross on the middle of the track and pull the '
                  'outline there.'
            : 'The shape of the track, for the maps and dashboards. The best lap '
                  'of a drive gives it at once.',
        style: Kt.label,
      ),
      const SizedBox(height: 12),
      if (has) ...[
        FilledButton(
          onPressed: _pull,
          child: const Text('Pull the outline here'),
        ),
        if (_before.isNotEmpty)
          TextButton(
            onPressed: () =>
                setState(() => _draft.outline = _before.removeLast()),
            child: const Text('Undo'),
          ),
        const SizedBox(height: 8),
      ],
      for (final b in fromDrive)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: b),
    ];
  }

  // Corners

  void _setCorners(List<(double, double)> places, [(double, double)? chosen]) =>
      setState(() {
        _draft.setCorners(places);
        final i = _draft.corners.indexWhere(
          (c) => (c.latitude, c.longitude) == chosen,
        );
        _corner = i < 0 ? 0 : i;
      });

  void _findCorners() {
    final found = findCorners(_draft.outline);
    if (found.isEmpty) return _say('No corners found.');
    _setCorners(found);
    _say(
      'Found ${count(found.length, 'corner', 'corners')}. Correct them '
      'where you know better.',
    );
  }

  List<Widget> _corners() {
    if (_draft.outline.isEmpty) {
      return const [
        Text(
          'Corners need an outline, because they are numbered along it.',
          style: Kt.label,
        ),
      ];
    }
    final corners = _draft.corners;
    final places = [for (final c in corners) (c.latitude, c.longitude)];
    return [
      if (corners.isNotEmpty) ...[
        _chips([
          for (final (i, c) in corners.indexed)
            (
              c.name,
              i == _corner,
              () {
                setState(() => _corner = i);
                _go(places[i]);
              },
            ),
        ]),
        const SizedBox(height: 12),
      ] else ...[
        FilledButton(
          onPressed: _findCorners,
          child: const Text('Find the corners'),
        ),
        const SizedBox(height: 8),
      ],
      Row(
        children: [
          if (corners.isNotEmpty) ...[
            Expanded(
              child: FilledButton(
                onPressed: () {
                  final to = _cross;
                  _setCorners([...places]..[_corner] = to, to);
                },
                child: Text(
                  'Move ${corners[_corner].name} here',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: OutlinedButton(
              onPressed: () {
                final to = _cross;
                _setCorners([...places, to], to);
              },
              child: const Text('Add one here', textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
      if (corners.isNotEmpty)
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: () => _setCorners([...places]..removeAt(_corner)),
              child: Text('Remove ${corners[_corner].name}'),
            ),
            TextButton(
              onPressed: _findCorners,
              child: const Text('Find them again'),
            ),
          ],
        ),
    ];
  }

  // Pit zone

  void _setPit(List<(double, double)> corners) =>
      setState(() => _draft.pit = PitZone(corners));

  void _selectPit(int i) {
    setState(() => _pit = i);
    _go(_draft.pit!.corners[i]);
  }

  /// Halfway to the next one.
  void _addPitCorner() {
    final corners = _draft.pit!.corners;
    final (a, b) = (corners[_pit], corners[(_pit + 1) % corners.length]);
    _setPit(
      [...corners]..insert(_pit + 1, ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2)),
    );
    _selectPit(_pit + 1);
  }

  void _movePit((double, double) to) =>
      _setPit([..._draft.pit!.corners]..[_pit] = to);

  List<Widget> _pits() {
    final corners = _draft.pit?.corners;
    if (corners == null) {
      return [
        const Text(
          'For finding pit stops. Move the map until the cross is in the middle '
          'of the pit lane.',
          style: Kt.label,
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () {
            final (lat, lon) = _cross;
            _pit = 0;
            _setPit(PitZone.box(lat, lon, _draft.finish?.heading ?? 0).corners);
          },
          child: const Text('Draw the zone here'),
        ),
      ];
    }
    return [
      Text(
        'Corner ${_pit + 1} of ${corners.length}. Tap another corner on the map '
        'to choose it. The ends of the zone belong on the lines where the pit '
        'time begins and ends.',
        style: Kt.label,
      ),
      const SizedBox(height: 12),
      _placeButtons(
        'Move here',
        () => _movePit(_cross),
        'At the RaceBox',
        (s) => _movePit((s.latitude, s.longitude)),
      ),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: [
          TextButton(
            onPressed: _addPitCorner,
            child: const Text('Add a corner'),
          ),
          TextButton(
            onPressed: corners.length > 3
                ? () {
                    final left = [...corners]..removeAt(_pit);
                    _pit %= left.length;
                    _setPit(left);
                  }
                : null,
            child: const Text('Remove this corner'),
          ),
          TextButton(
            onPressed: () => setState(() => _draft.pit = null),
            child: const Text('Remove the zone'),
          ),
        ],
      ),
    ];
  }

  // Details

  List<Widget> _details() {
    if (_draft.outline.isEmpty) {
      return const [
        Text(
          'With an outline the track gets a page of its own, with these details.',
          style: Kt.label,
        ),
      ];
    }
    Widget field(TextEditingController c, String label, {int lines = 1}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12, top: 4),
          child: TextField(
            controller: c,
            minLines: 1,
            maxLines: lines,
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
            ),
          ),
        );
    return [
      field(_place, 'Town and country'),
      field(_karts, 'Karts, such as 270 cc, 390 cc'),
      field(_website, 'Website'),
      field(_about, 'About the track', lines: 5),
    ];
  }

  // Everything together

  Widget _chips(List<(String, bool, VoidCallback)> chips) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (label, selected, choose) in chips)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: selected,
                  onSelected: (_) => choose(),
                ),
              ),
          ],
        ),
      );

  Widget _placeButtons(
    String here,
    VoidCallback place,
    String at,
    ValueChanged<Sample> placeAt,
  ) => Row(
    children: [
      Expanded(
        child: FilledButton(
          onPressed: place,
          child: Text(here, textAlign: TextAlign.center),
        ),
      ),
      const SizedBox(width: 8),
      ValueListenableBuilder<Sample?>(
        valueListenable: widget.app.latest,
        builder: (context, kart, _) => OutlinedButton(
          onPressed: kart == null || !kart.usable ? null : () => placeAt(kart),
          child: Text(at, textAlign: TextAlign.center),
        ),
      ),
    ],
  );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    String unit,
    ValueChanged<double> onChanged,
  ) => Row(
    children: [
      SizedBox(width: 84, child: Text(label, style: Kt.label)),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ),
      SizedBox(
        width: 48,
        child: Text('${value.round()}$unit', textAlign: TextAlign.end),
      ),
    ],
  );

  static Marker _marker(
    (double, double) at,
    int number, {
    required bool active,
    VoidCallback? onTap,
  }) => Marker(
    point: LatLng(at.$1, at.$2),
    width: 40,
    height: 40,
    child: _Dot(number, active: active, onTap: onTap),
  );

  List<Widget> _overlays() {
    final outline = [for (final (lat, lon) in _draft.outline) LatLng(lat, lon)];
    return [
      if (outline.isNotEmpty && _drawing == null) ...[
        TrackOutline(outline),
        // The middle, to see exactly where it runs.
        PolylineLayer(
          polylines: [
            Polyline(
              points: [...outline, outline.first],
              color: Colors.white,
              strokeWidth: 2,
            ),
          ],
        ),
      ],
      if (_drawing case final points? when points.isNotEmpty) ...[
        PolylineLayer(
          polylines: [
            Polyline(
              points: [for (final (lat, lon) in points) LatLng(lat, lon)],
              color: Colors.white,
              strokeWidth: 3,
            ),
          ],
        ),
        MarkerLayer(
          markers: [
            for (final (i, p) in points.indexed)
              _marker(p, i + 1, active: i == points.length - 1),
          ],
        ),
      ],
      if (_draft.pit case final pit? when _part == _Part.pit) ...[
        PitZoneLayer(pit),
        MarkerLayer(
          rotate: true,
          markers: [
            for (final (i, p) in pit.corners.indexed)
              _marker(p, i + 1, active: i == _pit, onTap: () => _selectPit(i)),
          ],
        ),
      ],
      if (_part == _Part.corners)
        MarkerLayer(
          rotate: true,
          markers: [
            for (final (i, c) in _draft.corners.indexed)
              Marker(
                point: LatLng(c.latitude, c.longitude),
                width: 34,
                height: 22,
                child: CornerLabel(
                  c.name,
                  color: i == _corner ? Kt.slow : Kt.text,
                ),
              ),
          ],
        ),
    ];
  }

  LatLng get _start {
    final kart = widget.app.latest.value;
    if (_draft.finish case final f?) return LatLng(f.latitude, f.longitude);
    if (kart != null && kart.positionValid) {
      return LatLng(kart.latitude, kart.longitude);
    }
    return const LatLng(38.75, -9.2);
  }

  /// Stays the same while the map is in use.
  late final LatLng _center = _start;
  late final List<LatLng> _fit = [
    for (final (lat, lon) in _draft.outline) LatLng(lat, lon),
  ];

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _leave();
    },
    child: Scaffold(
      // The name field is at the top, so the keyboard may cover the map. The
      // details are at the bottom and need the room above it.
      resizeToAvoidBottomInset: _part == _Part.details,
      appBar: TopBar(
        title:
            '${widget.isNew ? 'New' : 'Edit'} '
            '${_draft.isLayout ? 'layout' : 'track'}',
        actions: [
          Glass(
            radius: 24,
            child: SizedBox(
              height: 48,
              child: TextButton(
                onPressed: _save,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('Save', style: TextStyle(fontSize: 17)),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: _draft.isLayout ? 'Layout name' : 'Track name',
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: widget.app.latest,
              builder: (context, kart, _) => Stack(
                children: [
                  TrackMap(
                    controller: _map,
                    center: _center,
                    trace: _trace,
                    fitTrace: widget.trace.isNotEmpty && widget.isNew,
                    fit: _fit,
                    finish: _draft.finish,
                    sectors: _draft.sectors,
                    kart: kart,
                    overlays: _overlays(),
                  ),
                  const IgnorePointer(
                    child: Center(
                      child: Icon(
                        Icons.add,
                        size: 44,
                        color: Colors.white,
                        shadows: [Shadow(blurRadius: 4)],
                      ),
                    ),
                  ),
                  if (_said case final said?)
                    Positioned(
                      left: 12,
                      right: 52,
                      bottom: 12,
                      child: Semantics(
                        liveRegion: true,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Kt.raised,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(said),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          ConstrainedBox(
            // Always leaves room for the map, also with large text.
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.45,
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 48,
                      child: Tabs(
                        {for (final p in _Part.values) p: p.label},
                        _part,
                        (p) => setState(() => _part = p),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...switch (_part) {
                      _Part.lines => _lines(),
                      _Part.outline => _outline(),
                      _Part.corners => _corners(),
                      _Part.pit => _pits(),
                      _Part.details => _details(),
                    },
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The pit lane on the map.
class PitZoneLayer extends StatelessWidget {
  const PitZoneLayer(this.zone, {super.key});

  final PitZone zone;

  @override
  Widget build(BuildContext context) => PolygonLayer(
    polygons: [
      Polygon(
        points: [for (final (lat, lon) in zone.corners) LatLng(lat, lon)],
        color: Kt.slow.withValues(alpha: 0.35),
        borderColor: Kt.slow,
        borderStrokeWidth: 2.5,
      ),
    ],
  );
}

class _Dot extends StatelessWidget {
  const _Dot(this.number, {required this.active, this.onTap});

  final int number;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label: 'Point $number',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Container(
          width: active ? 24 : 16,
          height: active ? 24 : 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? Kt.danger : Kt.slow,
            border: Border.all(color: Colors.black, width: 2),
          ),
        ),
      ),
    ),
  );
}
