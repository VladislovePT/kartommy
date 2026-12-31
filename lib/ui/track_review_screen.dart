import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/track_draft.dart';
import '../core/venues.dart';
import '../sync/track_review.dart';
import 'home_screen.dart';
import 'pages.dart';
import 'send_track_dialog.dart';
import 'theme.dart';
import 'track_builder_screen.dart';
import 'track_detail_screen.dart';
import 'track_map.dart';

String _kind(TrackSubmission s) => s.now != null
    ? 'Update'
    : s.main != null
    ? 'New layout'
    : 'New track';

/// The tracks that people sent in, for an admin.
class TrackReviewsScreen extends StatefulWidget {
  const TrackReviewsScreen(this.app, {super.key});

  final AppController app;

  @override
  State<TrackReviewsScreen> createState() => _TrackReviewsScreenState();
}

class _TrackReviewsScreenState extends State<TrackReviewsScreen> {
  bool _loading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final problem = await widget.app.sync!.refreshReview();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) => ListPage(
    app: widget.app,
    title: 'Review tracks',
    body: (context, padding) => ListenableBuilder(
      listenable: widget.app.sync!.review,
      builder: (context, _) {
        final waiting = widget.app.sync!.review.waiting;
        return ListView(
          padding: padding,
          children: [
            const Text(
              'Tracks that people sent in. What you approve is offered to '
              'everyone on your server.',
              style: Kt.label,
            ),
            const SizedBox(height: 16),
            if (_problem case final problem?) ...[
              Text(problem, style: const TextStyle(color: Kt.danger)),
              const SizedBox(height: 16),
            ],
            for (final s in waiting)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    title: Text(s.venue.name),
                    subtitle: Text(
                      '${_kind(s)} from ${s.by}, '
                      '${formatDate(s.at)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TrackReviewScreen(widget.app, s),
                      ),
                    ),
                  ),
                ),
              ),
            if (waiting.isEmpty)
              _loading
                  ? const Center(child: CircularProgressIndicator())
                  : const Text('Nothing is waiting for you.', style: Kt.label),
          ],
        );
      },
    ),
  );
}

/// One of them on the map, over the version that it would replace.
class TrackReviewScreen extends StatefulWidget {
  const TrackReviewScreen(this.app, this.submission, {super.key});

  final AppController app;
  final TrackSubmission submission;

  @override
  State<TrackReviewScreen> createState() => _TrackReviewScreenState();
}

class _TrackReviewScreenState extends State<TrackReviewScreen> {
  /// With the changes of the admin.
  Venue? _corrected;
  bool _busy = false;
  String? _problem;

  TrackSubmission get _sent => widget.submission;
  Venue get _venue => _corrected ?? _sent.venue;

  Future<void> _approve() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Approve ${_venue.name}?'),
        content: Text(
          _sent.now == null
              ? 'Everyone on your server can download it then.'
              : 'Everyone who has this track gets the new version at the next '
                    'sync.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Not yet'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (!(yes ?? false) || !mounted) return;
    setState(() => _busy = true);
    final problem = await widget.app.sync!.approveTrack(
      _sent,
      corrected: _corrected,
    );
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context);
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  Future<void> _return() async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => TextActionDialog(
        title: 'Send it back?',
        text: '${_sent.by} can change it and send it in again.',
        label: 'What should be different?',
        action: 'Send back',
        run: (reason) => widget.app.sync!.returnTrack(_sent, reason),
      ),
    );
    if ((done ?? false) && mounted) Navigator.pop(context);
  }

  Future<void> _correct() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => TrackBuilderScreen(
        widget.app,
        TrackDraft.ofVenue(_venue),
        keep: (venue) => setState(() => _corrected = venue),
      ),
    ),
  );

  static List<LatLng> _line(Venue v) => [
    for (final (lat, lon) in v.outline) LatLng(lat, lon),
  ];

  @override
  Widget build(BuildContext context) {
    final venue = _venue, now = _sent.now, track = venue.layouts.first;
    final outline = _line(venue);
    final changes = now == null ? const <String>[] : changesBetween(now, venue);
    return MapPage(
      bar: TopBar(title: venue.name),
      map: (context, covered) => TrackMap(
        insets: covered,
        center: outline.first,
        fit: outline,
        finish: track.finish,
        sectors: track.sectors,
        overlays: [
          TrackOutline(outline),
          if (now != null)
            PolylineLayer(
              polylines: [
                for (final (line, color) in [
                  (_line(now), Kt.losing),
                  (outline, Colors.white),
                ])
                  Polyline(
                    points: [...line, line.first],
                    color: color,
                    strokeWidth: 2.5,
                  ),
              ],
            ),
          if (venue.pit case final zone?) PitZoneLayer(zone),
          MarkerLayer(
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
          ),
        ],
      ),
      children: [
        Text(
          '${_kind(_sent)} from ${_sent.by}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (_sent.note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(_sent.note, style: const TextStyle(fontSize: 16, height: 1.45)),
        ],
        if (now == null && _sent.main != null) ...[
          const SizedBox(height: 8),
          Text('It becomes another layout of ${_sent.main}.', style: Kt.label),
        ] else if (now == null && _sent.near.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Already supported at this place: ${_sent.near.join(', ')}. If '
            'the start lines are close together, this one is shown as another '
            'layout.',
            style: const TextStyle(color: Kt.losing),
          ),
        ],
        if (now != null) ...[
          const SizedBox(height: 8),
          if (now.version > venue.version)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'It was made from an older version. Approving it may undo what '
                'changed since.',
                style: TextStyle(color: Kt.losing),
              ),
            ),
          const Text(
            'White is the new outline. Orange shows where the official one is '
            'different.',
            style: Kt.label,
          ),
          const SizedBox(height: 8),
          if (changes.isEmpty)
            const Text('Nothing is different from the official version.')
          else
            for (final c in changes)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('•  $c'),
              ),
        ],
        const SizedBox(height: 16),
        if (_problem case final problem?) ...[
          Text(problem, style: const TextStyle(color: Kt.danger)),
          const SizedBox(height: 8),
        ],
        FilledButton(
          onPressed: _busy ? null : _approve,
          child: Text(
            _busy
                ? 'Approving…'
                : _corrected == null
                ? 'Approve'
                : 'Approve with your corrections',
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy ? null : _correct,
          child: const Text('Correct it'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy ? null : _return,
          child: const Text('Send it back'),
        ),
        const SizedBox(height: 20),
        for (final (label, value) in [
          ('Place', venue.place),
          ...venue.facts,
          ('Directions', venue.layouts.length > 1 ? 'Both ways' : 'One way'),
        ])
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
        if (venue.description.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            venue.description,
            style: const TextStyle(fontSize: 16, height: 1.45),
          ),
        ],
      ],
    );
  }
}
