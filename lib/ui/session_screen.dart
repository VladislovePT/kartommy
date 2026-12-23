import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/sample.dart';
import '../core/track.dart';
import '../data/store.dart';
import 'all_laps_screen.dart';
import 'home_screen.dart';
import 'lap_map_screen.dart';
import 'theme.dart';
import 'track_edit_screen.dart';
import 'track_map.dart';

class SessionScreen extends StatefulWidget {
  const SessionScreen(this.app, this.session, {super.key});

  final AppController app;
  final SessionInfo session;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  late SessionInfo _session = widget.session;
  List<Sample>? _samples;
  LapTimer? _timer;
  int? _selectedLap;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final samples = await widget.app.store.loadSamples(_session.id);
    if (!mounted) return;
    setState(() {
      _samples = samples;
      _useTrack(_session.track);
    });
  }

  void _useTrack(Track? track) {
    _timer = track == null ? null : LapTimer.replay(track, _samples!);
    _selectedLap = _timer?.best?.number;
  }

  Future<void> _retime(Track track) async {
    final updated = await widget.app.retime(_session, track, _samples!);
    if (!mounted) return;
    setState(() {
      _session = updated;
      _useTrack(track);
    });
  }

  Future<void> _newTrack() async {
    final track = await Navigator.push<Track>(
      context,
      MaterialPageRoute(
        builder: (_) => TrackEditScreen(widget.app, trace: _samples!),
      ),
    );
    if (track != null) await _retime(track);
  }

  Future<void> _editTrack() async {
    final track = await Navigator.push<Track>(
      context,
      MaterialPageRoute(
        builder: (_) => TrackEditScreen(
          widget.app,
          track: _session.track,
          trace: _samples!,
        ),
      ),
    );
    if (track != null) await _retime(track);
  }

  Future<void> _chooseTrack() async {
    final track = await showModalBottomSheet<Track>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final t in widget.app.tracks)
              ListTile(
                title: Text(t.name),
                onTap: () => Navigator.pop(context, t),
              ),
          ],
        ),
      ),
    );
    if (track != null) await _retime(track);
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this session?'),
        content: const Text('The recording cannot be brought back.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!(yes ?? false) || !mounted) return;
    Navigator.pop(context);
    await widget.app.deleteSession(_session);
  }

  @override
  Widget build(BuildContext context) {
    final samples = _samples;
    return Scaffold(
      appBar: AppBar(
        title: Text(_session.track?.name ?? 'No track'),
        actions: [
          if (samples != null)
            PopupMenuButton<void>(
              itemBuilder: (_) => [
                if (_session.track != null)
                  PopupMenuItem(
                    onTap: _editTrack,
                    child: const Text('Adjust the lines'),
                  ),
                if (widget.app.tracks.isNotEmpty)
                  PopupMenuItem(
                    onTap: _chooseTrack,
                    child: const Text('Use another track'),
                  ),
                PopupMenuItem(
                  onTap: _delete,
                  child: const Text('Delete session'),
                ),
              ],
            ),
        ],
      ),
      body: samples == null
          ? const Center(child: CircularProgressIndicator())
          : _content(samples),
    );
  }

  Widget _content(List<Sample> samples) {
    final positions = samples.where((s) => s.positionValid).toList();
    final timer = _timer;
    final lap = timer?.laps.where((l) => l.number == _selectedLap).firstOrNull;
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (positions.isNotEmpty)
          SizedBox(
            height: 280,
            child: TrackMap(
              center: LatLng(
                positions.first.latitude,
                positions.first.longitude,
              ),
              fitTrace: true,
              trace: positions,
              highlight: lap == null
                  ? const []
                  : [
                      for (final s in positions)
                        if (s.timeUs >= lap.startUs && s.timeUs <= lap.endUs) s,
                    ],
              finish: _session.track?.finish,
              sectors: _session.track?.sectors ?? const [],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${formatDate(_session.startedAt)}, ${_session.deviceName}',
                style: Kt.label,
              ),
              const SizedBox(height: 16),
              if (positions.isEmpty)
                const Text('This session has no GPS positions.')
              else if (timer == null) ...[
                const Text(
                  'Put a start/finish line on this drive to get your '
                  'lap times.',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _newTrack,
                  child: const Text('Make a track from this drive'),
                ),
              ] else if (timer.laps.isEmpty)
                const Text(
                  'No full laps. If you did drive some, check the start '
                  'line and its direction with "Adjust the lines" in the menu.',
                )
              else ...[
                if (LapMapScreen.canCompare(timer)) ...[
                  FilledButton.icon(
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LapMapScreen(
                          app: widget.app,
                          timer: timer,
                          samples: samples,
                          lapNumber: _selectedLap,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.compare_arrows),
                    label: const Text('Compare laps on the track'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AllLapsScreen(
                          app: widget.app,
                          timer: timer,
                          samples: samples,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.layers_outlined),
                    label: const Text('See all laps together'),
                  ),
                  const SizedBox(height: 20),
                ],
                _laps(timer),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _laps(LapTimer timer) {
    final best = timer.best;
    final sectors = timer.track.sectors.isEmpty
        ? 0
        : timer.track.sectors.length + 1;
    final bestSectors = [
      for (var i = 0; i < sectors; i++) timer.bestSectorUs(i),
    ];
    Text cell(String text, Color color, {double size = 16}) => Text(
      text,
      style: TextStyle(
        fontSize: size,
        color: color,
        fontFeatures: Kt.digits,
        fontWeight: size > 16 ? FontWeight.w700 : FontWeight.w400,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (best != null) ...[
          const Text('Best lap', style: Kt.label),
          Text(formatLap(best.durationUs), style: Kt.time(44, color: Kt.best)),
          const SizedBox(height: 16),
        ],
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            showCheckboxColumn: false,
            horizontalMargin: 8,
            columnSpacing: 22,
            columns: [
              const DataColumn(label: Text('Lap')),
              const DataColumn(label: Text('Time'), numeric: true),
              const DataColumn(label: Text('Gap'), numeric: true),
              for (var i = 0; i < sectors; i++)
                DataColumn(label: Text('S${i + 1}'), numeric: true),
            ],
            rows: [
              for (final l in timer.laps)
                DataRow(
                  selected: l.number == _selectedLap,
                  onSelectChanged: (_) =>
                      setState(() => _selectedLap = l.number),
                  cells: [
                    DataCell(cell('${l.number}', Kt.muted)),
                    DataCell(
                      cell(
                        '${l.approximate ? '≈ ' : ''}${formatLap(l.durationUs)}',
                        identical(l, best) ? Kt.best : Kt.text,
                        size: 17,
                      ),
                    ),
                    DataCell(
                      cell(
                        best == null || identical(l, best)
                            ? ''
                            : formatDelta(l.durationUs - best.durationUs),
                        Kt.muted,
                      ),
                    ),
                    for (var i = 0; i < sectors; i++)
                      DataCell(
                        cell(
                          formatLap(l.sectorsUs[i]),
                          l.sectorsUs[i] != null &&
                                  l.sectorsUs[i] == bestSectors[i] &&
                                  !l.approximate
                              ? Kt.best
                              : Kt.text,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Text('Tap a lap to see its line on the map.', style: Kt.label),
        if (timer.laps.any((l) => l.approximate))
          const Text(
            '≈ means the GPS dropped out at a timing line.',
            style: Kt.label,
          ),
      ],
    );
  }
}
