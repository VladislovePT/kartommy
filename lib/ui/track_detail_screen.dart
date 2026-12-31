import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/track.dart';
import '../core/venues.dart';
import 'glass.dart';
import 'leaderboard_screen.dart';
import 'pages.dart';
import 'pit_zone_screen.dart';
import 'profile_screen.dart';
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
    return widget.app.tracks.firstWhere(
      (t) => t.id == id,
      // While the page of a track that was just removed closes.
      orElse: () => widget.venue.layouts[_layout],
    );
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

  Future<void> _remove() async {
    final venue = widget.venue;
    final moved = venue.layouts.any(widget.app.isAdjusted);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${venue.name}?'),
        content: Text(
          'Sessions you recorded there keep their laps. You can download the '
          'track again.${moved ? ' The lines you moved are deleted.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!(yes ?? false) || !mounted) return;
    Navigator.pop(context);
    await widget.app.removeDownload(venue);
  }

  Future<void> _pitZone() => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => PitZoneScreen(widget.app, _track)),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final venue = widget.venue, track = _track;
      final outline = [
        for (final (lat, lon) in venue.outline) LatLng(lat, lon),
      ];
      return MapPage(
        bar: TopBar(
          title: venue.name,
          actions: [
            GlassMenu<VoidCallback>(
              onSelected: (action) => action(),
              items: (_) => [
                PopupMenuItem(
                  value: () => setState(() => _drawing = !_drawing),
                  child: Text(_drawing ? 'Hide the layout' : 'Show the layout'),
                ),
                PopupMenuItem(
                  value: _adjust,
                  child: const Text('Adjust the lines'),
                ),
                PopupMenuItem(
                  value: _pitZone,
                  child: Text(
                    widget.app.pitZone(track) == null
                        ? 'Draw the pit zone'
                        : 'Adjust the pit zone',
                  ),
                ),
                if (widget.app.isAdjusted(track))
                  PopupMenuItem(
                    value: () => widget.app.deleteTrack(track),
                    child: const Text('Reset the lines'),
                  ),
                if (widget.app.supported.canRemove(venue))
                  PopupMenuItem(
                    value: _remove,
                    child: const Text('Remove from my tracks'),
                  ),
              ],
            ),
          ],
        ),
        map: (context, covered) => TrackMap(
          insets: covered,
          center: outline.first,
          fit: outline,
          finish: _drawing ? track.finish : null,
          sectors: _drawing ? track.sectors : const [],
          overlays: _drawing
              ? [
                  TrackOutline(outline),
                  if (widget.app.pitZone(track) case final zone?)
                    PitZoneLayer(zone),
                  _corners(venue),
                ]
              : const [],
        ),
        children: [
          if (venue.layouts.length > 1) ...[
            _Choice(
              Tabs(
                venue.clockwise
                    ? const {0: 'Clockwise', 1: 'Anticlockwise'}
                    : const {0: 'Anticlockwise', 1: 'Clockwise'},
                _layout,
                (i) => setState(() => _layout = i),
              ),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton(onPressed: _use, child: const Text('Use this track')),
          if (widget.app.isAdjusted(track)) ...[
            const SizedBox(height: 8),
            const Text(
              'You moved the lines here, so updates of this track do not change '
              'them. "Reset the lines" in the menu brings the official ones '
              'back.',
              style: Kt.label,
            ),
          ],
          if (venue.timing != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => LeaderboardScreen(widget.app, venue),
                ),
              ),
              icon: const Icon(Icons.sync),
              label: const Text('Sync with live timing'),
            ),
          ],
          const SizedBox(height: 20),
          PersonSessions(
            widget.app,
            at: venue.name,
            where: (s) => venue.layouts.any((t) => t.id == s.track?.id),
          ),
          const SizedBox(height: 12),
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
                  SizedBox(width: 130, child: Text(label, style: Kt.label)),
                  Expanded(child: SelectableText(value)),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(venue.note, style: Kt.label),
        ],
      );
    },
  );

  Widget _corners(Venue venue) => MarkerLayer(
    rotate: true,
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

/// Holds [Tabs] on a pane.
class _Choice extends StatelessWidget {
  const _Choice(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    height: 48,
    decoration: const ShapeDecoration(
      shape: StadiumBorder(side: BorderSide(color: Kt.cardLine)),
      color: Kt.card,
    ),
    child: child,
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
      borderRadius: BorderRadius.circular(11),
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
