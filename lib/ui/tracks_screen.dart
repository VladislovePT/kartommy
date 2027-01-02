import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/track.dart';
import '../core/venues.dart';
import 'pages.dart';
import 'supported_tracks_screen.dart';
import 'theme.dart';
import 'track_detail_screen.dart';
import 'track_icon.dart';
import 'track_builder_screen.dart';

class TracksScreen extends StatelessWidget {
  const TracksScreen(this.app, {super.key});

  final AppController app;

  Future<void> _edit(BuildContext context, [Track? track]) =>
      Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => track == null
              ? TrackBuilderScreen.fresh(app)
              : TrackBuilderScreen.ofTrack(app, track),
        ),
      );

  Future<void> _delete(BuildContext context, Track track) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${track.name}?'),
        content: const Text('Sessions you recorded there keep their laps.'),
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
    if (yes ?? false) await app.deleteTrack(track);
  }

  /// Closes this list too when a track was chosen on the track page.
  Future<void> _open(BuildContext context, Widget page) async {
    final chosen = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if ((chosen ?? false) && context.mounted) Navigator.pop(context);
  }

  /// Also when the user changed it.
  static bool _supported(Venue venue) =>
      officialVenues.any((v) => v.id == venue.id);

  Widget _venue(BuildContext context, Venue v) => _tile(
    selected: allLayouts(v)
        .any((l) => l.layouts.any((t) => t.id == app.selectedTrack?.id)),
    icon: (color) => TrackIcon(v, color: color),
    title: v.name,
    subtitle: [
      v.place.isEmpty ? 'Your own track' : v.place,
      if (allLayouts(v).length case final n when n > 1) '$n layouts',
    ].join('\n'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => _open(context, TrackDetailScreen(app, v)),
  );

  Widget _tile({
    required bool selected,
    required Widget Function(Color color) icon,
    required String title,
    required String subtitle,
    required Widget trailing,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      clipBehavior: Clip.antiAlias,
      shape: selected
          ? const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(22)),
              side: BorderSide(color: Kt.slow, width: 1.5),
            )
          : null,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: SizedBox(
          width: TrackIcon.size,
          child: Center(child: icon(selected ? Kt.slow : Kt.good)),
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: selected
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_circle,
                    color: Kt.slow,
                    semanticLabel: 'Chosen',
                  ),
                  const SizedBox(width: 4),
                  trailing,
                ],
              )
            : trailing,
        onTap: onTap,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListPage(
    app: app,
    title: 'Tracks',
    floating: FloatingActionButton.extended(
      shape: const StadiumBorder(),
      backgroundColor: Kt.slow,
      foregroundColor: Colors.black,
      onPressed: () => _edit(context),
      icon: const Icon(Icons.add),
      label: const Text('New track'),
    ),
    body: (context, padding) => ListenableBuilder(
      listenable: app,
      builder: (context, _) => ListView(
        padding: padding + const EdgeInsets.only(bottom: 80),
        children: [
          const _Heading('Supported tracks'),
          for (final v in mainVenues)
            if (_supported(v)) _venue(context, v),
          OutlinedButton.icon(
            onPressed: () => _open(context, SupportedTracksScreen(app)),
            icon: const Icon(Icons.search),
            label: const Text('Find more tracks'),
          ),
          const SizedBox(height: 16),
          const _Heading('Your own tracks'),
          if (app.ownTracks.isEmpty && venues.every(_supported))
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text(
                'None yet. Add one here, or record a session without a track '
                'and draw the lines on it afterwards.',
                style: Kt.label,
              ),
            ),
          for (final v in mainVenues)
            if (!_supported(v)) _venue(context, v),
          for (final t in app.ownTracks)
            _tile(
              selected: app.selectedTrack?.id == t.id,
              icon: (color) => Icon(Icons.flag_outlined, color: color),
              title: t.name,
              subtitle: t.sectors.isEmpty
                  ? 'No sectors'
                  : '${t.sectors.length + 1} sectors',
              trailing: PopupMenuButton<void>(
                itemBuilder: (_) => [
                  PopupMenuItem(
                    onTap: () => _edit(context, t),
                    child: const Text('Edit'),
                  ),
                  PopupMenuItem(
                    onTap: () => _delete(context, t),
                    child: const Text('Delete'),
                  ),
                ],
              ),
              onTap: () {
                app.selectTrack(t);
                Navigator.pop(context);
              },
            ),
          if (app.selectedTrack != null)
            TextButton(
              onPressed: () {
                app.selectTrack(null);
                Navigator.pop(context);
              },
              child: const Text('Record without a track'),
            ),
        ],
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}
