import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/brake_zones.dart';
import '../core/track.dart';
import '../core/track_draft.dart';
import '../core/venues.dart';
import '../sync/track_review.dart';
import 'brake_zones.dart';
import 'event_parts.dart';
import 'glass.dart';
import 'lap_boards_screen.dart';
import 'leaderboard_screen.dart';
import 'pages.dart';
import 'profile_screen.dart';
import 'send_track_dialog.dart';
import 'theme.dart';
import 'track_builder_screen.dart';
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
  /// The layout that is shown, and in which direction.
  late String _shown =
      allLayouts(widget.venue).where(_isSelected).firstOrNull?.id ??
      widget.venue.id;
  late int _layout = _venue.layouts
      .indexWhere((t) => t.id == widget.app.selectedTrack?.id)
      .clamp(0, _venue.layouts.length - 1);

  bool _isSelected(Venue v) =>
      v.layouts.any((t) => t.id == widget.app.selectedTrack?.id);
  bool _drawing = true;

  Track get _track {
    final layouts = widget.app.layoutsOf(_venue);
    // The other direction may be gone after a change.
    return layouts[_layout.clamp(0, layouts.length - 1)];
  }

  Future<void> _use() async {
    await widget.app.selectTrack(_track);
    if (mounted) Navigator.pop(context, true);
  }

  /// As it is now, also after the user changed it on this page.
  Venue get _venue =>
      venues.where((v) => v.id == _shown).firstOrNull ??
      venues.where((v) => v.id == widget.venue.id).firstOrNull ??
      widget.venue;

  bool get _isMain => mainOf(_venue).id == _venue.id;

  void _show(Venue venue) => setState(() {
    _shown = venue.id;
    _layout = 0;
  });

  /// The supported version, if there is one.
  Venue? get _official =>
      officialVenues.where((v) => v.id == _venue.id).firstOrNull;

  Future<Track?> _build(Widget page) =>
      Navigator.push<Track>(context, MaterialPageRoute(builder: (_) => page));

  Future<void> _edit() =>
      _build(TrackBuilderScreen.ofVenue(widget.app, _venue));

  /// Shows the new layout once it is saved.
  Future<void> _another() async {
    final app = widget.app;
    final all = allLayouts(_venue);
    final from = await showModalBottomSheet<(Venue?,)>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Start the new layout from')),
            for (final v in all)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text('A copy of ${layoutName(v)}'),
                onTap: () => Navigator.pop(context, (v,)),
              ),
            ListTile(
              leading: const Icon(Icons.map_outlined),
              title: const Text('An empty map'),
              onTap: () => Navigator.pop(context, (null,)),
            ),
          ],
        ),
      ),
    );
    if (from == null || !mounted) return;
    final id = TrackBuilderScreen.newId();
    final track = await _build(
      TrackBuilderScreen(app, switch (from.$1) {
        final v? => TrackDraft.copyOf(
          v,
          id,
          layouts: app.layoutsOf(v),
          pit: app.pitZone(v.layouts.first),
        ),
        null => TrackDraft.besides(_venue, id),
      }, isNew: true),
    );
    final made = venues.where((v) => v.id == id).firstOrNull;
    if (track != null && made != null && mounted) _show(made);
  }

  Future<bool> _ask(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _reset() async {
    if (await _ask(
      'Back to the official version?',
      'Your changes to this track are deleted. Sessions keep their laps.',
      'Reset',
    )) {
      await widget.app.resetVenue(_venue);
    }
  }

  TrackReview? get _review => widget.app.sync?.review;

  /// Tells what went wrong, or [done].
  Future<void> _tell(Future<String?> action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    say(messenger, await action ?? done);
  }

  Future<void> _takeOff() async {
    if (await _ask(
      'Take ${_venue.name} off the official list?',
      'Nobody can download it any more. It stays on the phones that have it.',
      'Take it off',
    )) {
      await _tell(
        widget.app.sync!.takeOffTrack(_venue),
        '${_venue.name} is off the official list.',
      );
    }
  }

  Future<void> _before() async {
    if (await _ask(
      'Bring the version before back?',
      'Everyone who has this track gets it at the next sync.',
      'Bring it back',
    )) {
      await _tell(
        widget.app.sync!.trackBefore(_venue),
        'The version before is the official one again.',
      );
    }
  }

  Future<void> _delete() async {
    final yes = await _ask(
      'Delete ${_venue.name}?',
      'Sessions you recorded there keep their laps.',
      'Delete',
    );
    if (!yes || !mounted) return;
    await _gone(widget.app.resetVenue);
  }

  /// Goes back to the track when it was one of its layouts, else to the list.
  Future<void> _gone(Future<void> Function(Venue) take) {
    final venue = _venue, others = allLayouts(venue);
    others.removeWhere((v) => v.id == venue.id);
    _isMain ? Navigator.pop(context) : _show(others.first);
    return take(venue);
  }

  Future<void> _remove() async {
    final edited = widget.app.isEdited(_venue);
    final yes = await _ask(
      'Remove ${_venue.name}?',
      'Sessions you recorded there keep their laps. You can download the '
          'track again.${edited ? ' Your changes to it are deleted.' : ''}',
      'Remove',
    );
    if (!yes || !mounted) return;
    await _gone(widget.app.removeDownload);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.app, _review]),
    builder: (context, _) {
      final sent = _review?.of(_venue.id);
      final waiting = sent?.state == SentState.waiting;
      final venue = _venue, track = _track, official = _official;
      final edited = official != null && widget.app.isEdited(venue);
      final main = mainOf(venue), all = allLayouts(venue);
      final what = _isMain ? 'track' : 'layout';
      final timed = AppController.boardVenue(track);
      final outline = [
        for (final (lat, lon) in venue.outline) LatLng(lat, lon),
      ];
      return ZoneFinder(
        widget.app,
        track,
        builder: (context, finder) => MapPage(
          bar: TopBar(
            title: main.name,
            actions: [
              GlassMenu<VoidCallback>(
                onSelected: (action) => action(),
                items: (_) => [
                  PopupMenuItem(
                    value: () => setState(() => _drawing = !_drawing),
                    child: Text(
                      _drawing ? 'Hide the layout' : 'Show the layout',
                    ),
                  ),
                  PopupMenuItem(value: _edit, child: Text('Edit the $what')),
                  PopupMenuItem(
                    value: _another,
                    child: const Text('Add another layout'),
                  ),
                  if (edited || official == null)
                    PopupMenuItem(
                      value: () =>
                          TextActionDialog.sendIn(context, widget.app, venue),
                      child: Text(
                        sent == null ? 'Send in for review' : 'Send in again',
                      ),
                    ),
                  if (waiting)
                    PopupMenuItem(
                      value: () => _tell(
                        widget.app.sync!.takeBackTrack(venue.id),
                        'Taken back.',
                      ),
                      child: const Text('Take back from review'),
                    ),
                  if (official != null && (_review?.admin ?? false)) ...[
                    PopupMenuItem(
                      value: _before,
                      child: const Text('Undo the last official change'),
                    ),
                    PopupMenuItem(
                      value: _takeOff,
                      child: const Text('Take off the official list'),
                    ),
                  ],
                  if (edited)
                    PopupMenuItem(
                      value: _reset,
                      child: const Text('Back to the official version'),
                    ),
                  if (official == null)
                    PopupMenuItem(
                      value: _delete,
                      child: Text(_isMain ? 'Delete' : 'Delete this layout'),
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
            // Moves to the layout that was chosen.
            key: ValueKey(venue.id),
            insets: covered,
            center: outline.first,
            fit: outline,
            finish: _drawing ? track.finish : null,
            // Yellow, like the zones where the kart slows down.
            sectors: _drawing && finder?.zones == null
                ? track.sectors
                : const [],
            overlays: _drawing
                ? [
                    TrackOutline(outline),
                    if (finder?.zones case final zones?)
                      BrakeZonesLayer(zones)
                    else if (widget.app.pitZone(track) case final zone?)
                      PitZoneLayer(zone),
                    _corners(venue, finder?.zones),
                  ]
                : const [],
          ),
          children: [
            if (all.length > 1) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final v in all)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(layoutName(v)),
                          selected: v.id == venue.id,
                          onSelected: (_) => _show(v),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (venue.layouts.length > 1) ...[
              _Choice(
                Tabs(
                  venue.clockwise
                      ? const {0: 'Clockwise', 1: 'Anticlockwise'}
                      : const {0: 'Anticlockwise', 1: 'Clockwise'},
                  _layout.clamp(0, 1),
                  (i) => setState(() => _layout = i),
                ),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton(onPressed: _use, child: const Text('Use this track')),
            if (edited) ...[
              const SizedBox(height: 8),
              Text(
                official.version > venue.version
                    ? 'There is a newer official version of this track. You see '
                          'your own; the menu brings the official one back.'
                    : 'You changed this track. The menu brings the official '
                          'version back.',
                style: Kt.label,
              ),
            ],
            if (waiting || sent?.state == SentState.returned) ...[
              const SizedBox(height: 8),
              Text(
                waiting
                    ? 'Sent in. It waits for a review.'
                    : 'Your track was sent back. '
                          '${sent!.reason.isEmpty ? 'Change it and send it in '
                                    'again.' : sent.reason}',
                style: waiting ? Kt.label : const TextStyle(color: Kt.losing),
              ),
            ],
            if (timed != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LeaderboardScreen(widget.app, timed),
                  ),
                ),
                icon: const Icon(Icons.sync),
                label: const Text('Sync with live timing'),
              ),
            ],
            if (widget.app.sync?.signedIn ?? false) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LapBoardsScreen(widget.app, track),
                  ),
                ),
                icon: const Icon(Icons.emoji_events_outlined),
                label: const Text('Fastest laps'),
              ),
            ],
            if (finder != null) ...[
              const SizedBox(height: 12),
              BrakeZonesKey(finder),
            ],
            const SizedBox(height: 20),
            PersonSessions(
              widget.app,
              key: ValueKey(venue.id),
              at: venue.name,
              where: (s) => venue.layouts.any((t) => t.id == s.track?.id),
            ),
            const SizedBox(height: 12),
            if (venue.description.isNotEmpty) ...[
              Text(
                venue.description,
                style: const TextStyle(fontSize: 16, height: 1.45),
              ),
              const SizedBox(height: 16),
            ],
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
            if (venue.note.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(venue.note, style: Kt.label),
            ],
          ],
        ),
      );
    },
  );

  Widget _corners(Venue venue, BrakeZones? zones) => MarkerLayer(
    rotate: true,
    markers: [
      for (final c in venue.corners)
        Marker(
          point: switch (zones?.beside(c.latitude, c.longitude, 8)) {
            (final lat, final lon) => LatLng(lat, lon),
            null => LatLng(c.latitude, c.longitude),
          },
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
