import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/track.dart';
import '../core/venues.dart';
import 'theme.dart';
import 'track_edit_screen.dart';
import 'track_map.dart';

/// Shows a track on the satellite photo with its details. Pops with true when
/// the user picks it for the next session.
class TrackDetailScreen extends StatefulWidget {
  const TrackDetailScreen(this.app, this.venue, {super.key});

  final AppController app;
  final Venue venue;

  @override
  State<TrackDetailScreen> createState() => _TrackDetailScreenState();
}

class _TrackDetailScreenState extends State<TrackDetailScreen> {
  late int _layout = widget.venue.layouts
      .indexWhere((t) => t.id == widget.app.selectedTrack?.id)
      .clamp(0, widget.venue.layouts.length - 1);
  bool _drawing = true;

  Track get _track {
    final id = widget.venue.layouts[_layout].id;
    return widget.app.tracks.firstWhere((t) => t.id == id);
  }

  Future<void> _use() async {
    await widget.app.selectTrack(_track);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _adjust() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => TrackEditScreen(widget.app, track: _track),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final venue = widget.venue, track = _track;
      final outline = [
        for (final (lat, lon) in venue.outline) LatLng(lat, lon),
      ];
      return Scaffold(
        appBar: AppBar(
          title: Text(venue.name),
          actions: [
            IconButton(
              tooltip: _drawing ? 'Hide the layout' : 'Show the layout',
              onPressed: () => setState(() => _drawing = !_drawing),
              icon: Icon(
                _drawing
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
            PopupMenuButton<void>(
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: _adjust,
                  child: const Text('Adjust the lines'),
                ),
                if (widget.app.isAdjusted(track))
                  PopupMenuItem(
                    onTap: () => widget.app.deleteTrack(track),
                    child: const Text('Reset the lines'),
                  ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              flex: 5,
              child: TrackMap(
                center: outline.first,
                fit: outline,
                finish: _drawing ? track.finish : null,
                sectors: _drawing ? track.sectors : const [],
                overlays: _drawing
                    ? [_outline(outline), _corners(venue)]
                    : const [],
              ),
            ),
            Expanded(
              flex: 6,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (venue.layouts.length > 1) ...[
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Clockwise')),
                        ButtonSegment(value: 1, label: Text('Anticlockwise')),
                      ],
                      selected: {_layout},
                      onSelectionChanged: (s) =>
                          setState(() => _layout = s.first),
                    ),
                    const SizedBox(height: 12),
                  ],
                  FilledButton(
                    onPressed: _use,
                    child: const Text('Use this track'),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    venue.description,
                    style: const TextStyle(fontSize: 16, height: 1.45),
                  ),
                  const SizedBox(height: 16),
                  for (final (label, value) in venue.facts)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 130,
                            child: Text(label, style: Kt.label),
                          ),
                          Expanded(child: SelectableText(value)),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(venue.note, style: Kt.label),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _outline(List<LatLng> outline) => PolylineLayer(
    polylines: [
      Polyline(
        points: [...outline, outline.first],
        color: Colors.white.withValues(alpha: 0.85),
        strokeWidth: 3,
        borderColor: Colors.black54,
        borderStrokeWidth: 1.5,
      ),
    ],
  );

  Widget _corners(Venue venue) => MarkerLayer(
    markers: [
      for (final c in venue.corners)
        Marker(
          point: LatLng(c.latitude, c.longitude),
          width: 34,
          height: 22,
          child: CornerLabel(c.name),
        ),
    ],
  );
}

class CornerLabel extends StatelessWidget {
  const CornerLabel(this.text, {super.key, this.color = Kt.text});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Kt.background.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Center(
      child: Text(
        text,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: 12,
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
