import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../core/track.dart';
import '../core/venues.dart';
import '../data/store.dart';
import '../sync/track_review.dart';
import 'pages.dart';
import 'profile_screen.dart';
import 'supported_tracks_screen.dart';
import 'theme.dart';
import 'track_detail_screen.dart';
import 'track_icon.dart';
import 'track_builder_screen.dart';
import 'track_review_screen.dart';

/// All tracks, each opening a page with the user's sessions there.
class TrackList extends StatelessWidget {
  const TrackList(this.app, {super.key, required this.onChosen});

  final AppController app;

  /// A track was picked for the next session.
  final VoidCallback onChosen;

  Future<void> _open(BuildContext context, Widget page) async {
    final chosen = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (chosen ?? false) onChosen();
  }

  @override
  Widget build(BuildContext context) => switch (app.sync?.review) {
    final review? => ListenableBuilder(
      listenable: review,
      builder: (context, _) => _list(context, review),
    ),
    null => _list(context, null),
  };

  Widget _list(BuildContext context, TrackReview? review) {
    final builtIn = {
      for (final v in venues)
        for (final t in v.layouts) t.id,
    };
    // Sessions keep a copy of their track, also after it was deleted.
    final others = <String, Track>{for (final t in app.ownTracks) t.id: t};
    for (final s in app.sessions) {
      final track = s.track;
      if (track != null && !builtIn.contains(track.id)) {
        others.putIfAbsent(track.id, () => track);
      }
    }
    bool loose(SessionInfo s) => s.track == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in review?.mine ?? const <SentTrack>[])
          if (s.state == SentState.approved)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.verified, color: Kt.good),
                  title: Text('${s.venue.name} was approved'),
                  subtitle: const Text(
                    'Thank you! It is officially supported now.',
                  ),
                  trailing: IconButton(
                    tooltip: 'Close',
                    onPressed: () => app.sync!.takeBackTrack(s.id),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
            ),
        if (review != null && review.admin) ...[
          FilledButton.icon(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => TrackReviewsScreen(app)),
            ),
            icon: const Icon(Icons.rate_review_outlined),
            label: Text(
              review.waiting.isEmpty
                  ? 'Review tracks'
                  : 'Review tracks (${review.waiting.length})',
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (final (v, layouts) in [
          for (final v in mainVenues) (v, allLayouts(v)),
        ])
          _tile(
            icon: TrackIcon(v),
            name: v.name,
            place: [
              v.place.isEmpty ? 'Your own track' : v.place,
              if (layouts.length > 1) '${layouts.length} layouts',
              for (final l in layouts)
                ?switch (review?.of(l.id)?.state) {
                  SentState.waiting => 'Waiting for a review',
                  SentState.returned => 'Sent back, open it to see why',
                  _ => null,
                },
            ].join('\n'),
            where: (s) =>
                layouts.any((l) => l.layouts.any((t) => t.id == s.track?.id)),
            onTap: () => _open(context, TrackDetailScreen(app, v)),
          ),
        for (final t in others.values)
          _tile(
            icon: const Icon(Icons.flag_outlined, color: Kt.good),
            name: t.name,
            place: 'Your own track',
            where: (s) => s.track?.id == t.id,
            onTap: () => _open(context, OwnTrackScreen(app, t)),
          ),
        if (app.sessions.any(loose))
          _tile(
            icon: const Icon(Icons.question_mark_rounded, color: Kt.good),
            name: 'Without a track',
            place: '',
            where: loose,
            onTap: () => _open(context, OwnTrackScreen(app, null)),
          ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: () => _open(context, SupportedTracksScreen(app)),
          icon: const Icon(Icons.search),
          label: const Text('Find more tracks'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => TrackBuilderScreen.fresh(app)),
          ),
          icon: const Icon(Icons.add),
          label: const Text('New track'),
        ),
      ],
    );
  }

  Widget _tile({
    required Widget icon,
    required String name,
    required String place,
    required bool Function(SessionInfo) where,
    required VoidCallback onTap,
  }) {
    final here = app.sessions.where(where).toList();
    // Laps of different layouts cannot be compared.
    final shapes = {
      for (final s in here)
        if (s.track case final track?) venueOf(track)?.id ?? track.id,
    };
    final best = here.isEmpty || shapes.length > 1
        ? null
        : TrackSessions(here, mine: app.isMine).bestUs;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 6,
          ),
          leading: SizedBox(
            width: TrackIcon.size,
            child: Center(child: icon),
          ),
          title: Text(name),
          subtitle: Text(
            [
              if (place.isNotEmpty) place,
              here.isEmpty
                  ? 'No sessions yet'
                  : count(here.length, 'session', 'sessions'),
            ].join('\n'),
          ),
          trailing: best == null
              ? const Icon(Icons.chevron_right)
              : Text(formatLap(best), style: Kt.time(25, color: Kt.best)),
          onTap: onTap,
        ),
      ),
    );
  }
}

/// The sessions at a track that somebody drew, or those without a track. Pops
/// with true when the user picks it for the next session.
class OwnTrackScreen extends StatelessWidget {
  const OwnTrackScreen(this.app, this.track, {super.key});

  final AppController app;
  final Track? track;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final current = app.ownTracks.where((t) => t.id == track?.id).firstOrNull;
      return ListPage(
        app: app,
        title: current?.name ?? track?.name ?? 'Without a track',
        body: (context, padding) => ListView(
          padding: padding,
          children: [
            // Not for one that was deleted.
            if (current != null) ...[
              FilledButton(
                onPressed: () async {
                  await app.selectTrack(current);
                  if (context.mounted) Navigator.pop(context, true);
                },
                child: const Text('Use this track'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TrackBuilderScreen.ofTrack(app, current),
                  ),
                ),
                child: const Text('Edit the track'),
              ),
              const SizedBox(height: 20),
            ],
            PersonSessions(
              app,
              at: track?.name ?? 'No track',
              where: (s) => s.track?.id == track?.id,
            ),
          ],
        ),
      );
    },
  );
}
